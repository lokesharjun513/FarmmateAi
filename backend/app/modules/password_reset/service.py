# Password Reset Service

"""Service layer for password reset operations.

Handles the business logic for the password reset flow including:
- OTP generation and validation
- Challenge management
- SMTP email sending (decoupled from HTTP layer)
- Rate limiting and cooldown enforcement
- Reset authorization management
- Password policy validation

The service is designed to be called from API endpoints and does not
directly handle HTTP requests. It raises specific exceptions that the
API layer translates into appropriate HTTP responses.

Key design principles:
- Never store plaintext OTPs; always hash before persistence
- Use atomic database operations to prevent race conditions
- Rate limit per user account; IP-level rate limiting is handled
  by the API layer/middleware
- Never reveal whether an account exists through error messages
- Email delivery failures are caught and reported as generic errors
- Password policy validation uses the existing hashing utility's
  built-in checks where possible
"""

import logging
import uuid
from datetime import datetime, timedelta, timezone

import jwt
from sqlalchemy import or_, update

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
from ...modules.identity.jwt import create_access_token
from ...modules.identity.models import User
from ...modules.identity.security import hash_password
from ...modules.password_reset.models import (
    generate_otp,
    verify_otp,
)
from ...modules.password_reset.repository import PasswordResetChallengeRepository
from ...shared.auth_error_codes import (
    OTP_EXPIRED,
    OTP_INCORRECT,
    OTP_MAX_ATTEMPTS,
    OTP_NOT_REQUESTED,
    OtpVerificationResult,
)

logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# OTP and Challenge Management
# ---------------------------------------------------------------------------


def _delivery_status(result: object) -> str:
    return result if result in (DELIVERY_ACCEPTED, DELIVERY_DISABLED) else DELIVERY_ACCEPTED


def _queued_delivery_status() -> str:
    """Report handoff status without claiming provider acceptance.

    Unauthenticated reset responses are returned before the background
    delivery task contacts the provider. ``queued`` is identical for all
    identifiers and never claims the provider accepted the message.
    """
    service = get_email_service()
    if isinstance(service, DisabledEmailService):
        return DELIVERY_DISABLED
    if isinstance(service, SmtpEmailService) and not settings.SMTP_ENABLED:
        return DELIVERY_DISABLED
    return DELIVERY_QUEUED


def send_password_reset_otp(email: str, otp: str) -> str:
    """Send a password reset OTP email to the specified address."""
    expiry_minutes = settings.OTP_EXPIRE_MINUTES
    html_content = f"""
    <div style="font-family: system-ui, sans-serif; max-width: 600px; margin: 0 auto;
                padding: 20px; background-color: #fff7f6; border-radius: 8px;">
      <div style="text-align: center; margin-bottom: 30px;">
        <h1 style="color: #174d3a; font-size: 24px; margin: 10px 0;">
          FarmMate AI
        </h1>
      </div>
      <p style="color: #202720; font-size: 16px; line-height: 1.5;">
        Your password reset code is:
      </p>
      <div style="text-align: center; margin: 25px 0;">
        <span style="font-size: 32px; font-weight: bold; color: #174d3a;">
          {otp}
        </span>
      </div>
      <p style="color: #637064; font-size: 14px; line-height: 1.5;">
        This code will expire in {expiry_minutes} minutes.
      </p>
      <p style="color: #637064; font-size: 13px; line-height: 1.5;">
        If you didn't request a password reset, you can safely ignore this email.
      </p>
    </div>
    """

    text_content = (
        f"Your password reset code is: {otp}."
        f" This code will expire in {expiry_minutes} minutes."
        " If you didn't request a password reset, you can safely ignore this email."
    )

    return _delivery_status(
        get_email_service().send_email(
            to_address=email,
            subject="FarmMate AI — Your Password Reset Code",
            html_content=html_content,
            text_content=text_content,
        )
    )


def send_password_changed_notification(email: str, changed_at: datetime | None = None) -> str:
    """Send a password change confirmation email."""
    if changed_at is None:
        changed_at = datetime.now(timezone.utc)
    formatted_time = changed_at.strftime("%B %d, %Y at %I:%M %p UTC")

    html_content = f"""
    <div style="font-family: system-ui, sans-serif; padding: 20px;">
      <p>Your password has been successfully changed on {formatted_time}.</p>
    </div>
    """
    text_content = f"Your password has been successfully changed on {formatted_time}."

    return _delivery_status(
        get_email_service().send_email(
            to_address=email,
            subject="FarmMate AI — Your Password Has Been Changed",
            html_content=html_content,
            text_content=text_content,
        )
    )


# ---------------------------------------------------------------------------
# OTP and Challenge Management
# ---------------------------------------------------------------------------

def _generic_forgot_response() -> dict:
    """Identifier-independent response used by unauthenticated reset requests.

    Account-specific fields (cooldown state, per-email delivery failure, etc.)
    would let an attacker enumerate registered identifiers.
    """
    return {
        "status": "sent",
        "detail": "If an account with these details exists, a reset code will be sent to its registered email address.",
        "delivery_channel": "email",
        "delivery_status": _queued_delivery_status(),
    }


def _deliver_password_reset_otp_safely(
    user_id: str,
    email: str,
    otp: str,
) -> None:
    try:
        # Always deliver to the account's registered email, even when the
        # caller supplied a mobile number as the identifier.
        send_password_reset_otp(email, otp)
    except Exception as e:  # noqa: BLE001 - background task must not leak or crash
        # Log only the failure category: provider errors may contain the
        # recipient address, and OTPs must never be logged.
        logger.error(
            "Scheduled password reset email delivery failed (%s).",
            type(e).__name__,
        )


def forgot_password(identifier: str, db, background_tasks=None) -> dict:
    """Initiate a password reset flow.

    Accepts either a registered email or a registered mobile number.
    Resolves to the account's registered email internally and sends
    the OTP there. The response is identical for known, unknown,
    inactive, cooling-down and delivery-failed cases; cooldowns remain
    enforced server-side. Delivery is scheduled after the response when
    ``background_tasks`` is supplied so network latency cannot reveal
    whether the identifier exists.
    """
    normalized = identifier.strip().lower()

    from ...modules.identity.repository import UserRepository
    user_repo = UserRepository(db)

    # Reuse the shared identifier lookup (email or mobile).
    user = user_repo.get_by_identifier(normalized)

    if user is None or not user.is_active or user.is_suspended:
        return _generic_forgot_response()

    existing_challenge = PasswordResetChallengeRepository(db).get_active_challenge(str(user.id))

    if existing_challenge and existing_challenge.can_resend() is False:
        return _generic_forgot_response()

    otp = generate_otp()
    PasswordResetChallengeRepository(db).create_challenge(str(user.id), otp)
    if background_tasks is not None:
        background_tasks.add_task(
            _deliver_password_reset_otp_safely,
            str(user.id),
            user.email,
            otp,
        )
    else:
        _deliver_password_reset_otp_safely(str(user.id), user.email, otp)

    return _generic_forgot_response()


def resend_reset_otp(identifier: str, db, background_tasks=None) -> dict:
    """Resend a password reset OTP to an email or mobile identifier."""
    return forgot_password(identifier, db, background_tasks=background_tasks)


def verify_reset_otp_outcome(identifier: str, otp: str, db) -> OtpVerificationResult:
    """Verify a reset OTP and report a stable failure code when rejected."""
    from ...modules.identity.repository import UserRepository
    user_repo = UserRepository(db)
    user = user_repo.get_by_identifier(identifier)

    if user is None or user.is_suspended:
        return OtpVerificationResult(code=OTP_NOT_REQUESTED)

    challenge = PasswordResetChallengeRepository(db).get_active_challenge(str(user.id))
    if challenge is None:
        return OtpVerificationResult(code=OTP_NOT_REQUESTED)

    if challenge.is_expired():
        PasswordResetChallengeRepository(db).consume_challenge(challenge.id)
        return OtpVerificationResult(code=OTP_EXPIRED)

    if not challenge.can_verify():
        PasswordResetChallengeRepository(db).consume_challenge(challenge.id)
        return OtpVerificationResult(code=OTP_MAX_ATTEMPTS)

    # Reserve one attempt atomically before evaluating the OTP. The
    # conditional UPDATE caps the number of evaluated guesses even when
    # requests arrive concurrently.
    repository = PasswordResetChallengeRepository(db)
    attempts = repository.increment_attempts(challenge.id)
    if attempts is None:
        repository.consume_challenge(challenge.id)
        return OtpVerificationResult(code=OTP_MAX_ATTEMPTS)

    if not verify_otp(otp, challenge.otp_hash):
        if attempts >= challenge.max_attempts:
            repository.consume_challenge(challenge.id)
            return OtpVerificationResult(code=OTP_MAX_ATTEMPTS)
        return OtpVerificationResult(code=OTP_INCORRECT)

    # Only the request that atomically consumes the challenge may issue
    # a reset authorization; concurrent duplicate verifications lose.
    user_id = str(user.id)
    if not PasswordResetChallengeRepository(db).consume_challenge(challenge.id):
        return OtpVerificationResult(code=OTP_EXPIRED)
    reset_token = _issue_reset_authorization(user_id)

    return OtpVerificationResult(
        data={
            "reset_authorization": reset_token,
            "expires_at": (
                datetime.now(timezone.utc) + timedelta(minutes=10)
            ).isoformat(),
        }
    )


def verify_reset_otp(identifier: str, otp: str, db) -> dict | None:
    """Backward-compatible wrapper returning only verification payload."""
    return verify_reset_otp_outcome(identifier, otp, db).data


def _issue_reset_authorization(user_id: str) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": user_id,
        "iat": now,
        "iat_ts": now.timestamp(),
        "jti": str(uuid.uuid4()),
        "exp": now + timedelta(minutes=10),
        "type": "password_reset",
    }
    return create_access_token(user_id, payload=payload)


def reset_password(reset_token: str, new_password: str, db) -> dict:
    """Reset a user's password."""
    try:
        payload = jwt.decode(
            reset_token,
            key=settings.JWT_SECRET_KEY,
            algorithms=[settings.JWT_ALGORITHM],
            options={"require": ["exp"]},
        )
    except jwt.InvalidTokenError as e:
        raise ValueError("Invalid reset authorization token.") from e

    if payload.get("type") != "password_reset":
        raise ValueError("Invalid reset authorization token.")

    user_id = payload.get("sub")
    if not user_id:
        raise ValueError("Invalid reset authorization token.")

    try:
        user_uuid = uuid.UUID(str(user_id))
    except (TypeError, ValueError, AttributeError):
        raise ValueError("Invalid reset authorization token.") from None

    if not isinstance(new_password, str) or len(new_password) < 8:
        raise ValueError("Password must be at least 8 characters.")

    issued_at = payload.get("iat_ts", payload.get("iat"))
    if issued_at is None:
        raise ValueError("Invalid reset authorization token.")
    try:
        token_issued_at = datetime.fromtimestamp(float(issued_at), tz=timezone.utc)
    except (TypeError, ValueError, OverflowError, OSError):
        raise ValueError("Invalid reset authorization token.") from None

    from ...modules.identity.repository import UserRepository

    hashed_password = hash_password(new_password)
    changed_at = datetime.now(timezone.utc)

    # Single-use enforcement: only reset if the password has not already
    # been changed at or after this authorization was issued. The
    # conditional UPDATE is atomic, so concurrent replays cannot both win.
    result = db.execute(
        update(User)
        .where(
            User.id == user_uuid,
            User.is_suspended.is_(False),
            or_(
                User.password_changed_at.is_(None),
                User.password_changed_at < token_issued_at,
            ),
        )
        .values(
            password_hash=hashed_password,
            password_changed_at=changed_at,
        )
        .returning(User.id)
    )
    updated_user_id = result.scalar_one_or_none()
    if updated_user_id is None:
        db.rollback()
        raise ValueError("Invalid or expired reset authorization.")
    db.commit()

    PasswordResetChallengeRepository(db).revoke_challenges_for_user(
        str(updated_user_id)
    )

    user = UserRepository(db).get_by_id(updated_user_id)
    if user is not None:
        import threading
        threading.Thread(
            target=send_password_changed_notification,
            args=(user.email, changed_at),
        ).start()

    return {"status": "success", "detail": "Password has been changed."}
