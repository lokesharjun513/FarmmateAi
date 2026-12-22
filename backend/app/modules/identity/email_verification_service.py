"""Service layer for email verification operations.

Handles the business logic for email verification during registration:

- OTP generation and challenge management
- Email delivery via the configured provider (Brevo/SMTP/disabled)
- Account activation on successful verification
- Rate limiting and cooldown enforcement
- Atomic database operations to prevent race conditions

Key design principles:
- Never store plaintext OTPs; always hash before persistence
- Use atomic database operations to prevent race conditions
- Rate limit per user account
- Never reveal whether an account exists through error messages
- Email delivery failures are caught and reported as generic errors
- Registration OTPs and password-reset OTPs have separate purposes
  and cannot be used interchangeably
"""

import logging
from datetime import datetime, timezone

from app.shared.exceptions import (
    EmailAlreadyExistsError,
    MobileAlreadyExistsError,
)
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from ...core.config import settings
from ...core.email import (
    DELIVERY_ACCEPTED,
    DELIVERY_DISABLED,
    DELIVERY_QUEUED,
    DisabledEmailService,
    EmailError,
    SmtpEmailService,
    get_email_service,
)
from ...shared.auth_error_codes import (
    OTP_EXPIRED,
    OTP_INCORRECT,
    OTP_MAX_ATTEMPTS,
    OTP_NOT_REQUESTED,
    OtpVerificationResult,
)
from ..identity.jwt import create_access_token
from ..identity.models import User
from ..identity.repository import UserRepository
from ..identity.security import hash_password
from .email_verification_models import (
    generate_otp,
    verify_otp,
)
from .email_verification_repository import (
    EmailVerificationChallengeRepository,
)

logger = logging.getLogger(__name__)


# ============================================================================
# EMAIL DELIVERY
# ============================================================================


def _delivery_status(result: object) -> str:
    return result if result in (DELIVERY_ACCEPTED, DELIVERY_DISABLED) else DELIVERY_ACCEPTED


def _queued_delivery_status() -> str:
    """Report handoff status without claiming provider acceptance.

    Unauthenticated resend responses are returned before the background
    delivery task contacts the provider. ``queued`` is identical for all
    identifiers and never claims the provider accepted the message.
    """
    service = get_email_service()
    if isinstance(service, DisabledEmailService):
        return DELIVERY_DISABLED
    if isinstance(service, SmtpEmailService) and not settings.SMTP_ENABLED:
        return DELIVERY_DISABLED
    return DELIVERY_QUEUED


def send_email_verification_otp(email: str, otp: str) -> str:
    """Send an email verification OTP to the specified address."""
    expiry_minutes = settings.OTP_EXPIRE_MINUTES
    html_content = f"""
    <div style="font-family: system-ui, sans-serif; max-width: 600px; margin: 0 auto;
                padding: 20px; background-color: #f0f4ed; border-radius: 8px;">
      <div style="text-align: center; margin-bottom: 30px;">
        <h1 style="color: #233d21; font-size: 24px; margin: 10px 0;">
          FarmMate AI
        </h1>
      </div>
      <p style="color: #17251a; font-size: 16px; line-height: 1.5;">
        Your email verification code is:
      </p>
      <div style="text-align: center; margin: 25px 0;">
        <span style="font-size: 32px; font-weight: bold; color: #233d21;">
          {otp}
        </span>
      </div>
      <p style="color: #667568; font-size: 14px; line-height: 1.5;">
        This code will expire in {expiry_minutes} minutes.
      </p>
      <p style="color: #667568; font-size: 13px; line-height: 1.5;">
        If you didn't create an account, you can safely ignore this email.
      </p>
    </div>
    """

    text_content = (
        f"Your email verification code is: {otp}. "
        f"This code will expire in {expiry_minutes} minutes. "
        "If you didn't create an account, you can safely ignore this email."
    )

    return _delivery_status(
        get_email_service().send_email(
            to_address=email,
            subject="FarmMate AI — Verify Your Email",
            html_content=html_content,
            text_content=text_content,
        )
    )


def send_email_verified_notification(email: str) -> str:
    """Send a confirmation email when email is successfully verified."""
    html_content = """
    <div style="font-family: system-ui, sans-serif; max-width: 600px; margin: 0 auto;
                padding: 20px; background-color: #f0f4ed; border-radius: 8px;">
      <div style="text-align: center; margin-bottom: 30px;">
        <h1 style="color: #233d21; font-size: 24px; margin: 10px 0;">
          FarmMate AI
        </h1>
      </div>
      <p style="color: #17251a; font-size: 16px; line-height: 1.5;">
        Your email address has been verified. Your account is now active.
      </p>
      <p style="color: #667568; font-size: 14px; line-height: 1.5;">
        You can now sign in with your email or mobile number and password.
      </p>
    </div>
    """

    text_content = (
        "Your email address has been verified. Your account is now active. "
        "You can now sign in with your email or mobile number and password."
    )

    return _delivery_status(
        get_email_service().send_email(
            to_address=email,
            subject="FarmMate AI — Email Verified",
            html_content=html_content,
            text_content=text_content,
        )
    )


# ============================================================================
# REGISTRATION EMAIL VERIFICATION
# ============================================================================


class RegistrationResult:
    """Outcome of registration including non-fatal email delivery status."""

    def __init__(self, user: User, delivery_status: str):
        self.user = user
        self.delivery_status = delivery_status


def register_user_with_email_verification_result(
    repository: UserRepository,
    request,
) -> RegistrationResult:
    """Register a new user with email verification required.

    Creates the user account in an inactive, unverified state and
    generates an email verification OTP that is sent to the user's
    email address. The account cannot be used for authentication
    until the email is verified.

    User creation and challenge persistence are transactionally
    consistent: if the challenge cannot be created, the user is
    rolled back as well, leaving no partially-created account.

    Args:
        repository: UserRepository instance.
        request: RegisterRequest with full_name, mobile, email, password.

    Returns:
        The created User (inactive, unverified).

    Raises:
        EmailAlreadyExistsError: If email is already registered.
        MobileAlreadyExistsError: If mobile is already registered.
        EmailError: If email delivery fails (non-fatal; challenge
            still created so user can request resend).
    """
    normalized_email = str(request.email).strip().lower()
    normalized_mobile = request.mobile.strip()

    # Check whether email is already registered
    if repository.get_by_email(normalized_email):
        raise EmailAlreadyExistsError()

    # Check whether mobile is already registered
    if repository.get_by_mobile(normalized_mobile):
        raise MobileAlreadyExistsError()

    otp = generate_otp()
    try:
        # Create user in inactive, unverified state - flush only (no commit)
        # so the user and challenge are committed atomically below.
        user = User(
            full_name=request.full_name.strip(),
            mobile=normalized_mobile,
            email=normalized_email,
            password_hash=hash_password(request.password),
            is_active=False,
            is_email_verified=False,
        )
        repository.db.add(user)
        repository.db.flush()

        EmailVerificationChallengeRepository(
            repository.db
        ).create_challenge(str(user.id), otp, commit=False)

        # Commit user and challenge in a single transaction.
        repository.db.commit()
        repository.db.refresh(user)
    except IntegrityError:
        repository.db.rollback()
        # A concurrent registration may have inserted the same unique
        # email/mobile after the pre-check above. Map the race to the
        # same domain error as the sequential path instead of leaking
        # a raw database error (HTTP 500).
        if repository.get_by_email(normalized_email):
            raise EmailAlreadyExistsError() from None
        if repository.get_by_mobile(normalized_mobile):
            raise MobileAlreadyExistsError() from None
        raise
    except SQLAlchemyError:
        repository.db.rollback()
        raise

    # Send OTP email only after the transaction commits (non-fatal;
    # challenge remains even if delivery fails).
    delivery_status = DELIVERY_ACCEPTED
    try:
        delivery_status = send_email_verification_otp(user.email, otp)
    except EmailError as e:
        delivery_status = "failed"
        logger.error(
            "Email verification delivery failed for user %s: %s",
            user.id,
            str(e),
        )

    return RegistrationResult(user=user, delivery_status=delivery_status)


def register_user_with_email_verification(
    repository: UserRepository,
    request,
) -> User:
    """Backward-compatible wrapper that returns only the created user."""
    return register_user_with_email_verification_result(repository, request).user


def verify_email_otp_outcome(
    identifier: str,
    otp: str,
    db,
) -> OtpVerificationResult:
    """Verify an email OTP and report a stable failure code when rejected."""
    user_repo = UserRepository(db)
    user = user_repo.get_by_identifier(identifier)

    if user is None or user.is_suspended:
        return OtpVerificationResult(code=OTP_NOT_REQUESTED)

    # Already verified — nothing to do. Use the same generic code as an
    # unknown account so this response cannot enumerate verified accounts.
    if user.is_email_verified:
        return OtpVerificationResult(code=OTP_NOT_REQUESTED)

    challenge = EmailVerificationChallengeRepository(db).get_active_challenge(
        str(user.id)
    )
    if challenge is None:
        return OtpVerificationResult(code=OTP_NOT_REQUESTED)

    if challenge.is_expired():
        EmailVerificationChallengeRepository(db).consume_challenge(
            challenge.id
        )
        return OtpVerificationResult(code=OTP_EXPIRED)

    if not challenge.can_verify():
        EmailVerificationChallengeRepository(db).consume_challenge(
            challenge.id
        )
        return OtpVerificationResult(code=OTP_MAX_ATTEMPTS)

    # Reserve one attempt atomically before evaluating the OTP. The
    # conditional UPDATE caps the number of evaluated guesses even when
    # requests arrive concurrently.
    repository = EmailVerificationChallengeRepository(db)
    attempts = repository.increment_attempts(challenge.id)
    if attempts is None:
        repository.consume_challenge(challenge.id)
        return OtpVerificationResult(code=OTP_MAX_ATTEMPTS)

    if not verify_otp(otp, challenge.otp_hash):
        if attempts >= challenge.max_attempts:
            repository.consume_challenge(challenge.id)
            return OtpVerificationResult(code=OTP_MAX_ATTEMPTS)
        return OtpVerificationResult(code=OTP_INCORRECT)

    # Success: atomically consume the challenge. Only the request that
    # wins the conditional UPDATE may activate the account, so two
    # concurrent verifications cannot both succeed.
    if not EmailVerificationChallengeRepository(db).consume_challenge(
        challenge.id
    ):
        return OtpVerificationResult(code=OTP_EXPIRED)

    user.is_email_verified = True
    user.is_active = True
    user.email_verified_at = datetime.now(timezone.utc)
    db.commit()

    # Send confirmation email (non-fatal)
    try:
        send_email_verified_notification(user.email)
    except EmailError as e:
        logger.error(
            "Email verified notification failed for user %s: %s",
            user.id,
            str(e),
        )

    return OtpVerificationResult(
        data={
            "user_id": str(user.id),
            "email": user.email,
            "is_email_verified": True,
            "is_active": True,
            "access_token": create_access_token(str(user.id)),
            "token_type": "bearer",
        }
    )


def verify_email_otp(identifier: str, otp: str, db) -> dict | None:
    """Backward-compatible wrapper returning only verification payload."""
    return verify_email_otp_outcome(identifier, otp, db).data


def _generic_resend_response() -> dict:
    """Response that is identical for every identifier state.

    Returning account-specific cooldown or delivery outcomes here would let
    an unauthenticated caller probe which identifiers have accounts.
    """
    return {
        "status": "sent",
        "message": "If an account exists, a verification code will be sent.",
        "delivery_channel": "email",
        "delivery_status": _queued_delivery_status(),
    }


def _deliver_verification_otp_safely(
    user_id: str,
    email: str,
    otp: str,
) -> None:
    try:
        send_email_verification_otp(email, otp)
    except Exception as e:  # noqa: BLE001 - background task must not leak or crash
        # Log only the failure category: provider errors may contain the
        # recipient address, and OTPs must never be logged.
        logger.error(
            "Scheduled email verification delivery failed (%s).",
            type(e).__name__,
        )


def resend_email_otp(identifier: str, db, background_tasks=None) -> dict:
    """Resend an email verification OTP.

    Accepts the registered email or mobile number; the OTP is always
    delivered to the account's registered email address.

    The response is identical regardless of whether the account exists,
    is already verified, is cooling down, or delivery fails. Delivery is
    scheduled after the response when ``background_tasks`` is supplied so
    network latency cannot reveal whether the identifier exists.
    """
    user_repo = UserRepository(db)
    user = user_repo.get_by_identifier(identifier)

    if user is None or user.is_email_verified or user.is_suspended:
        return _generic_resend_response()

    existing_challenge = EmailVerificationChallengeRepository(
        db
    ).get_active_challenge(str(user.id))

    if existing_challenge and existing_challenge.can_resend() is False:
        return _generic_resend_response()

    otp = generate_otp()
    EmailVerificationChallengeRepository(db).create_challenge(
        str(user.id), otp
    )

    if background_tasks is not None:
        background_tasks.add_task(
            _deliver_verification_otp_safely,
            str(user.id),
            user.email,
            otp,
        )
    else:
        _deliver_verification_otp_safely(str(user.id), user.email, otp)

    return _generic_resend_response()
