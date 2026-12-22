"""Service layer for administrator authentication and user administration.

Routes never mutate models directly: every sensitive operation goes
through these functions, which enforce permissions upstream (via
dependencies), validate state transitions, write the audit record in the
same transaction, and commit exactly once.
"""

from __future__ import annotations

import logging
import secrets
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from uuid import UUID

from fastapi import BackgroundTasks
from sqlalchemy import delete, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.admin import audit, mfa
from app.admin.models import AdminSession, AdminUser
from app.admin.repositories import (
    AdminLoginAttemptRepository,
    AdminRecoveryCodeRepository,
    AdminSessionRepository,
    AdminUserRepository,
    UserQueryRepository,
)
from app.admin.security import (
    hash_identifier,
    hash_session_token,
    new_session_token,
    sanitize_reason,
)
from app.admin.timeutils import as_utc, utcnow
from app.core.config import settings
from app.core.db_locks import (
    acquire_deletion_lock,
    acquire_login_attempt_lock,
)
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
)
from app.modules.identity.email_verification_repository import (
    EmailVerificationChallengeRepository,
)
from app.modules.identity.email_verification_service import (
    resend_email_otp,
)
from app.modules.identity.models import User
from app.modules.identity.security import hash_password, verify_password as _verify
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_outbox import (
    NotificationOutbox,
    OutboxStatus,
)
from app.modules.password_reset.models import (
    PasswordResetChallenge,
    generate_otp as generate_reset_otp,
    hash_otp as hash_reset_otp,
)
from app.modules.password_reset.repository import (
    PasswordResetChallengeRepository,
)
from app.modules.password_reset.service import (
    forgot_password,
    send_password_reset_otp,
)
from app.modules.scheduler.models import (
    ExecutionStatus,
    ScheduledJob,
    ScheduledJobExecution,
)

logger = logging.getLogger(__name__)

# A valid bcrypt hash of an unguessable value. Used to keep unknown-email
# and known-email login timings comparable.
_DUMMY_PASSWORD_HASH = (
    "$2b$12$6ckfpD.B93AVW0Zm3nL5L.7LAu.RYHH0PpKnCOGLvZVLYdGdHRlW2"
)

SESSION_TOUCH_INTERVAL = timedelta(seconds=60)
STALE_SESSION_RETENTION = timedelta(days=30)


# ============================================================
# OUTCOMES
# ============================================================


@dataclass
class LoginOutcome:
    success: bool
    admin: AdminUser | None = None
    raw_token: str | None = None
    expires_at: datetime | None = None
    rate_limited: bool = False
    mfa_required: bool = False
    message: str = "Invalid email or password."


@dataclass
class ServiceResult:
    ok: bool
    message: str
    user: User | None = None
    delivery_status: str | None = None
    details: dict = field(default_factory=dict)


class ServiceError(Exception):
    """Expected business failure with a friendly message."""

    def __init__(self, message: str, *, code: str = "invalid"):
        super().__init__(message)
        self.message = message
        self.code = code


# ============================================================
# ADMIN AUTHENTICATION
# ============================================================


def _ip_hash(ip: str | None) -> str | None:
    return hash_identifier(ip) if ip else None


# Bounds repeated ADMIN_LOGIN_RATE_LIMITED audit rows: one row per
# identifier per rate-limit window (per process).
_last_rate_limit_audit: dict[str, datetime] = {}


def authenticate_admin(
    db: Session,
    *,
    email: str,
    password: str,
    ip: str | None,
    user_agent: str | None,
    request_id: str | None,
) -> LoginOutcome:
    """Verify credentials, enforce rate limits and create a session."""
    normalized_email = email.strip().lower()
    email_hash = hash_identifier(normalized_email)
    ip_hash = _ip_hash(ip)
    now = utcnow()

    # Serialize the count/verify/record sequence per email so concurrent
    # requests cannot exceed the attempt limit (PostgreSQL only).
    acquire_login_attempt_lock(db, normalized_email)

    attempts = AdminLoginAttemptRepository(db)
    window_start = now - timedelta(seconds=settings.ADMIN_LOGIN_WINDOW_SECONDS)

    # Separate buckets: one identifier cannot lock out every account
    # behind a shared IP, and one IP cannot lock out an identifier that
    # is being targeted from elsewhere.
    email_failures = attempts.count_failures_since(
        since=window_start, email_hash=email_hash, ip_hash=None
    )
    ip_failures = (
        attempts.count_failures_since(
            since=window_start, email_hash=None, ip_hash=ip_hash
        )
        if ip_hash
        else 0
    )

    if max(email_failures, ip_failures) >= settings.ADMIN_LOGIN_MAX_ATTEMPTS:
        last_audit = _last_rate_limit_audit.get(email_hash)
        if last_audit is None or now - last_audit >= timedelta(
            seconds=settings.ADMIN_LOGIN_WINDOW_SECONDS
        ):
            _last_rate_limit_audit[email_hash] = now
            if len(_last_rate_limit_audit) > 5000:
                cutoff = now - timedelta(
                    seconds=settings.ADMIN_LOGIN_WINDOW_SECONDS
                )
                for key in [
                    key for key, seen in _last_rate_limit_audit.items()
                    if seen < cutoff
                ]:
                    del _last_rate_limit_audit[key]
            audit.record_audit(
                db,
                action=audit.ADMIN_LOGIN_RATE_LIMITED,
                outcome=audit.OUTCOME_FAILURE,
                request_id=request_id,
                changed_fields={"identifier_hash": email_hash[:16]},
            )
            db.commit()
        return LoginOutcome(
            success=False,
            rate_limited=True,
            message="Too many sign-in attempts. Please wait and try again.",
        )

    admins = AdminUserRepository(db)
    admin = admins.get_by_email(normalized_email)

    # Always perform one bcrypt comparison so response timing does not
    # reveal whether the account exists.
    password_ok = _verify(
        password,
        admin.password_hash if admin is not None else _DUMMY_PASSWORD_HASH,
    )

    if admin is None or not password_ok or not admin.is_active:
        attempts.record(
            email_hash=email_hash, ip_hash=ip_hash, succeeded=False
        )
        attempts.prune(now - timedelta(days=1))
        audit.record_audit(
            db,
            action=audit.ADMIN_LOGIN_FAILED,
            outcome=audit.OUTCOME_FAILURE,
            request_id=request_id,
            changed_fields={"identifier_hash": email_hash[:16]},
            admin_user_id=admin.id if admin is not None else None,
        )
        db.commit()
        return LoginOutcome(success=False)

    # Password accepted. When MFA is enrolled, no session is created
    # until the second factor is verified.
    if admin.totp_confirmed_at is not None:
        audit.record_audit(
            db,
            action=audit.ADMIN_MFA_CHALLENGE_ISSUED,
            admin_user_id=admin.id,
            admin_email=admin.email,
            request_id=request_id,
        )
        db.commit()
        return LoginOutcome(
            success=False,
            admin=admin,
            mfa_required=True,
            message="Enter your authentication code.",
        )

    return _issue_admin_session(
        db,
        admin,
        email_hash=email_hash,
        ip_hash=ip_hash,
        user_agent=user_agent,
        request_id=request_id,
        now=now,
    )


def _issue_admin_session(
    db: Session,
    admin: AdminUser,
    *,
    email_hash: str,
    ip_hash: str | None,
    user_agent: str | None,
    request_id: str | None,
    now: datetime,
) -> LoginOutcome:
    """Create a fresh session after all authentication factors passed.

    Rotates to a brand-new token (no fixation), clears the failure
    counter and records the login in the same transaction.
    """
    raw_token = new_session_token()
    expires_at = now + timedelta(minutes=settings.ADMIN_SESSION_TTL_MINUTES)
    session_row = AdminSession(
        admin_user_id=admin.id,
        token_hash=hash_session_token(raw_token),
        created_at=now,
        last_seen_at=now,
        expires_at=expires_at,
        ip_hash=ip_hash,
        user_agent=(user_agent or "")[:255] or None,
    )
    AdminSessionRepository(db).add(session_row)
    admin.last_login_at = now
    attempts = AdminLoginAttemptRepository(db)
    attempts.clear_for_email(email_hash)
    attempts.prune(now - timedelta(days=1))
    AdminSessionRepository(db).delete_stale(now - STALE_SESSION_RETENTION)
    audit.record_audit(
        db,
        action=audit.ADMIN_LOGIN_SUCCEEDED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        request_id=request_id,
    )
    db.commit()

    return LoginOutcome(
        success=True,
        admin=admin,
        raw_token=raw_token,
        expires_at=expires_at,
        message="Signed in.",
    )


def complete_mfa_login(
    db: Session,
    *,
    admin_id: UUID,
    code: str,
    ip: str | None,
    user_agent: str | None,
    request_id: str | None,
) -> LoginOutcome:
    """Verify the second factor and only then create the session."""
    admin = AdminUserRepository(db).get_by_id(admin_id)
    if admin is None or not admin.is_active:
        return LoginOutcome(success=False)

    now = utcnow()
    normalized_email = admin.email.strip().lower()
    mfa_key = f"mfa:{normalized_email}"
    email_hash = hash_identifier(mfa_key)
    ip_hash = _ip_hash(ip)

    acquire_login_attempt_lock(db, mfa_key)

    attempts = AdminLoginAttemptRepository(db)
    window_start = now - timedelta(seconds=settings.ADMIN_LOGIN_WINDOW_SECONDS)
    failures = attempts.count_failures_since(
        since=window_start, email_hash=email_hash, ip_hash=None
    )
    if failures >= settings.ADMIN_LOGIN_MAX_ATTEMPTS:
        audit.record_audit(
            db,
            action=audit.ADMIN_MFA_RATE_LIMITED,
            admin_user_id=admin.id,
            admin_email=admin.email,
            outcome=audit.OUTCOME_FAILURE,
            request_id=request_id,
        )
        db.commit()
        return LoginOutcome(
            success=False,
            rate_limited=True,
            message="Too many verification attempts. Please wait and try again.",
        )

    matched_step: int | None = None
    used_recovery = False

    if admin.totp_secret_encrypted and admin.totp_confirmed_at is not None:
        try:
            secret = mfa.decrypt_secret(
                admin.totp_secret_encrypted,
                settings.admin_session_secret,
            )
        except ValueError:
            secret = None
        if secret:
            matched_step = mfa.verify_totp(
                secret,
                code,
                last_used_step=admin.totp_last_used_step,
            )

    if matched_step is None:
        code_hash = mfa.hash_recovery_code(
            code, settings.admin_session_secret
        )
        if AdminRecoveryCodeRepository(db).consume(
            admin.id, code_hash, ip_hash=ip_hash
        ):
            used_recovery = True

    if matched_step is None and not used_recovery:
        attempts.record(
            email_hash=email_hash, ip_hash=ip_hash, succeeded=False
        )
        attempts.prune(now - timedelta(days=1))
        audit.record_audit(
            db,
            action=audit.ADMIN_MFA_CHALLENGE_FAILED,
            admin_user_id=admin.id,
            admin_email=admin.email,
            outcome=audit.OUTCOME_FAILURE,
            request_id=request_id,
        )
        db.commit()
        return LoginOutcome(success=False, message="Invalid authentication code.")

    if matched_step is not None:
        # Persist the step so the same (or an older) code is rejected next
        # time, even inside the clock-skew window.
        admin.totp_last_used_step = matched_step

    audit.record_audit(
        db,
        action=(
            audit.ADMIN_MFA_RECOVERY_USED
            if used_recovery
            else audit.ADMIN_MFA_CHALLENGE_SUCCEEDED
        ),
        admin_user_id=admin.id,
        admin_email=admin.email,
        request_id=request_id,
    )

    # Clear both the password-stage and MFA-stage failure counters.
    attempts.clear_for_email(hash_identifier(normalized_email))

    return _issue_admin_session(
        db,
        admin,
        email_hash=email_hash,
        ip_hash=ip_hash,
        user_agent=user_agent,
        request_id=request_id,
        now=now,
    )


# ============================================================
# MFA ENROLLMENT / MANAGEMENT
# ============================================================


def _decrypt_admin_totp_secret(admin: AdminUser) -> str:
    if not admin.totp_secret_encrypted:
        raise ServiceError("Multi-factor authentication is not set up.")
    try:
        return mfa.decrypt_secret(
            admin.totp_secret_encrypted,
            settings.admin_session_secret,
        )
    except ValueError as exc:
        raise ServiceError(
            "Stored authentication secret is unreadable. Contact another "
            "administrator to reset it."
        ) from exc


def begin_mfa_enrollment(db: Session, admin: AdminUser) -> dict:
    """Return enrollment material, generating a secret on first view."""
    if admin.totp_confirmed_at is not None:
        return {"enabled": True, "secret": None, "uri": None}

    secret: str | None = None
    if admin.totp_secret_encrypted:
        try:
            secret = mfa.decrypt_secret(
                admin.totp_secret_encrypted,
                settings.admin_session_secret,
            )
        except ValueError:
            secret = None

    if secret is None:
        secret = mfa.generate_totp_secret()
        admin.totp_secret_encrypted = mfa.encrypt_secret(
            secret, settings.admin_session_secret
        )
        admin.totp_last_used_step = None
        db.commit()

    return {
        "enabled": False,
        "secret": secret,
        "uri": mfa.provisioning_uri(
            secret,
            account=admin.email,
            issuer=settings.ADMIN_MFA_ISSUER,
        ),
    }


def confirm_mfa_enrollment(
    db: Session,
    admin: AdminUser,
    *,
    code: str,
    request_id: str | None,
) -> list[str]:
    """Confirm enrollment with a code and return one-time recovery codes."""
    if admin.totp_confirmed_at is not None:
        raise ServiceError("Multi-factor authentication is already enabled.")

    secret = _decrypt_admin_totp_secret(admin)
    step = mfa.verify_totp(
        secret, code, last_used_step=admin.totp_last_used_step
    )
    if step is None:
        raise ServiceError("Invalid authentication code.")

    admin.totp_confirmed_at = utcnow()
    # Do not mark the enrollment code as used: the administrator may
    # legitimately sign in with the same still-valid code right after
    # enrolling. Login-time replay protection starts with the first
    # authenticated challenge.

    codes = mfa.generate_recovery_codes()
    AdminRecoveryCodeRepository(db).replace_all(
        admin.id,
        [
            mfa.hash_recovery_code(code_value, settings.admin_session_secret)
            for code_value in codes
        ],
    )

    audit.record_audit(
        db,
        action=audit.ADMIN_MFA_ENABLED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        request_id=request_id,
    )
    db.commit()
    return codes


def _verify_mfa_management_request(
    admin: AdminUser,
    *,
    password: str,
    code: str,
) -> None:
    if not _verify(password, admin.password_hash):
        raise ServiceError("Password is incorrect.")
    if admin.totp_confirmed_at is None:
        raise ServiceError("Multi-factor authentication is not enabled.")
    secret = _decrypt_admin_totp_secret(admin)
    step = mfa.verify_totp(
        secret, code, last_used_step=admin.totp_last_used_step
    )
    if step is None:
        raise ServiceError("Invalid authentication code.")
    admin.totp_last_used_step = step


def disable_mfa(
    db: Session,
    admin: AdminUser,
    *,
    password: str,
    code: str,
    request_id: str | None,
) -> None:
    _verify_mfa_management_request(admin, password=password, code=code)

    admin.totp_secret_encrypted = None
    admin.totp_confirmed_at = None
    admin.totp_last_used_step = None
    AdminRecoveryCodeRepository(db).replace_all(admin.id, [])

    audit.record_audit(
        db,
        action=audit.ADMIN_MFA_DISABLED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        request_id=request_id,
    )
    db.commit()


def regenerate_recovery_codes(
    db: Session,
    admin: AdminUser,
    *,
    password: str,
    code: str,
    request_id: str | None,
) -> list[str]:
    _verify_mfa_management_request(admin, password=password, code=code)

    codes = mfa.generate_recovery_codes()
    AdminRecoveryCodeRepository(db).replace_all(
        admin.id,
        [
            mfa.hash_recovery_code(code_value, settings.admin_session_secret)
            for code_value in codes
        ],
    )
    audit.record_audit(
        db,
        action=audit.ADMIN_MFA_RECOVERY_REGENERATED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        request_id=request_id,
    )
    db.commit()
    return codes


def resolve_admin_session(
    db: Session, raw_token: str
) -> tuple[AdminSession, AdminUser] | None:
    """Load and validate a session; revoke it when no longer usable."""
    sessions = AdminSessionRepository(db)
    session_row = sessions.get_by_token_hash(hash_session_token(raw_token))
    if session_row is None:
        return None

    now = utcnow()

    if session_row.revoked_at is not None:
        return None

    if as_utc(session_row.expires_at) <= now:
        sessions.revoke(session_row, now)
        db.commit()
        return None

    idle_deadline = as_utc(session_row.last_seen_at) + timedelta(
        minutes=settings.ADMIN_SESSION_IDLE_MINUTES
    )
    if idle_deadline <= now:
        sessions.revoke(session_row, now)
        db.commit()
        return None

    admin = db.get(AdminUser, session_row.admin_user_id)
    if admin is None or not admin.is_active:
        sessions.revoke(session_row, now)
        db.commit()
        return None

    if admin.password_changed_at is not None and as_utc(
        session_row.created_at
    ) < as_utc(admin.password_changed_at):
        sessions.revoke(session_row, now)
        db.commit()
        return None

    # Throttle the write: idle tracking stays accurate to the stored
    # value while avoiding an UPDATE on every static/HTML request.
    if now - as_utc(session_row.last_seen_at) >= SESSION_TOUCH_INTERVAL:
        session_row.last_seen_at = now
        db.commit()

    return session_row, admin


def logout_admin(db: Session, session_row: AdminSession, request_id: str | None) -> None:
    AdminSessionRepository(db).revoke(session_row, utcnow())
    audit.record_audit(
        db,
        action=audit.ADMIN_LOGOUT,
        admin_user_id=session_row.admin_user_id,
        admin_email=session_row.admin_user.email
        if session_row.admin_user is not None
        else None,
        request_id=request_id,
    )
    db.commit()


def change_admin_password(
    db: Session,
    *,
    admin: AdminUser,
    current_password: str,
    new_password: str,
    request_id: str | None,
) -> None:
    """Change an administrator password and revoke every session.

    Not exposed in the Version 1 UI, but the invalidation contract is
    implemented and tested so future admin management inherits it.
    """
    if not _verify(current_password, admin.password_hash):
        raise ServiceError("Current password is incorrect.")
    admin.password_hash = hash_password(new_password)
    admin.password_changed_at = utcnow()
    AdminSessionRepository(db).revoke_all_for_admin(admin.id)
    audit.record_audit(
        db,
        action="admin.password_changed",
        admin_user_id=admin.id,
        admin_email=admin.email,
        request_id=request_id,
    )
    db.commit()


# ============================================================
# USER ADMINISTRATION
# ============================================================


def _get_user_or_404(db: Session, user_id: UUID) -> User:
    user = UserQueryRepository(db).get_user(user_id)
    if user is None:
        raise ServiceError("User not found.", code="not_found")
    return user


def _revoke_challenges(db: Session, user_id: UUID) -> None:
    EmailVerificationChallengeRepository(db).revoke_challenges_for_user(
        str(user_id)
    )
    PasswordResetChallengeRepository(db).revoke_challenges_for_user(
        str(user_id)
    )


def create_user(
    db: Session,
    *,
    admin: AdminUser,
    full_name: str,
    email: str,
    mobile: str,
    send_setup_email: bool,
    request_id: str | None,
) -> ServiceResult:
    """Create a farmer account through the existing lifecycle rules.

    The account starts inactive and unverified, exactly like mobile
    registration. No password is chosen by the administrator: an
    unguessable random password is hashed and discarded, and the user
    receives a single-use password-setup code through the existing
    password-reset challenge mechanism. The administrator can never
    retrieve or set a usable password.
    """
    normalized_email = email.strip().lower()
    normalized_mobile = mobile.strip()

    if db.scalar(select(User).where(User.email == normalized_email)):
        raise ServiceError("A user with this email already exists.")
    if db.scalar(select(User).where(User.mobile == normalized_mobile)):
        raise ServiceError("A user with this mobile number already exists.")

    user = User(
        full_name=full_name.strip(),
        mobile=normalized_mobile,
        email=normalized_email,
        # Random, never revealed, immediately discarded.
        password_hash=hash_password(secrets.token_urlsafe(48)),
        is_active=False,
        is_email_verified=False,
        is_suspended=False,
    )
    db.add(user)
    db.flush()

    setup_otp: str | None = None
    if send_setup_email:
        setup_otp = generate_reset_otp()
        db.add(
            PasswordResetChallenge(
                user_id=str(user.id),
                otp_hash=hash_reset_otp(setup_otp),
                resend_cooldown_until=utcnow() + timedelta(seconds=60),
            )
        )

    audit.record_audit(
        db,
        action=audit.USER_CREATED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="user",
        target_entity_id=str(user.id),
        request_id=request_id,
        changed_fields={
            "fields": ["full_name", "email", "mobile"],
            "password_setup_email_requested": send_setup_email,
            "credential_known_to_admin": False,
        },
    )
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise ServiceError("A user with these identifiers already exists.")

    delivery_status: str | None = None
    if send_setup_email and setup_otp is not None:
        delivery_status = _deliver_email(
            db,
            admin=admin,
            user=user,
            otp=setup_otp,
            channel="password_setup",
            request_id=request_id,
            sender=send_password_reset_otp,
        )

    return ServiceResult(
        ok=True,
        message=(
            "User created. A password-setup email was requested; email "
            "verification is still required before sign-in."
        ),
        user=user,
        delivery_status=delivery_status,
    )


def _deliver_email(
    db: Session,
    *,
    admin: AdminUser,
    user: User,
    otp: str,
    channel: str,
    request_id: str | None,
    sender,
) -> str:
    """Send one transactional email and audit the *reported* outcome.

    The OTP is passed to the provider only; it is never logged or audited.
    """
    try:
        status = sender(user.email, otp)
    except Exception as exc:  # noqa: BLE001 - provider errors may contain PII
        logger.error(
            "Admin-initiated %s email failed (%s).",
            channel,
            type(exc).__name__,
        )
        status = "failed"
        outcome = audit.OUTCOME_FAILURE
    else:
        outcome = audit.OUTCOME_SUCCESS

    audit.record_audit(
        db,
        action=audit.USER_EMAIL_DELIVERY,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="user",
        target_entity_id=str(user.id),
        outcome=outcome,
        request_id=request_id,
        changed_fields={
            "channel": channel,
            "delivery_status": status,
            "note": "provider status is not inbox delivery",
        },
    )
    db.commit()
    return status


def update_user(
    db: Session,
    *,
    admin: AdminUser,
    user_id: UUID,
    full_name: str,
    email: str,
    mobile: str,
    request_id: str | None,
) -> ServiceResult:
    repository = UserQueryRepository(db)
    user = repository.lock_user(user_id)
    if user is None:
        raise ServiceError("User not found.", code="not_found")

    normalized_email = email.strip().lower()
    normalized_mobile = mobile.strip()
    changed: list[str] = []
    flags: dict = {"changed_fields": changed}

    if normalized_email != user.email:
        duplicate = db.scalar(
            select(User).where(
                User.email == normalized_email, User.id != user.id
            )
        )
        if duplicate:
            raise ServiceError("Another user already uses this email.")
        changed.append("email")

    if normalized_mobile != user.mobile:
        duplicate = db.scalar(
            select(User).where(
                User.mobile == normalized_mobile, User.id != user.id
            )
        )
        if duplicate:
            raise ServiceError("Another user already uses this mobile number.")
        changed.append("mobile")

    if full_name.strip() != user.full_name:
        changed.append("full_name")

    email_changed = "email" in changed

    try:
        user.full_name = full_name.strip()
        user.mobile = normalized_mobile
        if email_changed:
            user.email = normalized_email
            # A new address is unverified until the owner proves it.
            user.is_email_verified = False
            user.email_verified_at = None
            user.is_active = False
            # Existing JWTs must stop working immediately.
            user.auth_revoked_at = utcnow()
            # Old verification/reset codes target the previous address.
            _revoke_challenges(db, user.id)
            flags["email_verification_reset"] = True
            flags["sessions_revoked"] = True

        audit.record_audit(
            db,
            action=audit.USER_UPDATED,
            admin_user_id=admin.id,
            admin_email=admin.email,
            target_entity_type="user",
            target_entity_id=str(user.id),
            request_id=request_id,
            changed_fields=flags,
        )
        db.commit()
    except IntegrityError:
        db.rollback()
        raise ServiceError("Email or mobile number already in use.")

    return ServiceResult(
        ok=True,
        message=(
            "User updated. The new email must be verified and existing "
            "sessions were revoked."
            if email_changed
            else "User updated."
        ),
        user=user,
        details=flags,
    )


def suspend_user(
    db: Session,
    *,
    admin: AdminUser,
    user_id: UUID,
    reason: str,
    request_id: str | None,
) -> ServiceResult:
    reason = sanitize_reason(reason) or "Administrative suspension"
    user = UserQueryRepository(db).lock_user(user_id)
    if user is None:
        raise ServiceError("User not found.", code="not_found")

    if user.is_suspended:
        return ServiceResult(
            ok=True, message="Account is already suspended.", user=user
        )

    now = utcnow()
    user.is_suspended = True
    user.suspended_at = now
    user.suspension_reason = reason
    # Revoke every existing JWT immediately.
    user.auth_revoked_at = now

    # Invalidate pending verification/reset codes so they cannot be
    # used to re-activate the account.
    _revoke_challenges(db, user.id)

    # Stop push delivery: remove device tokens and cancel queued
    # notifications. Notification history is preserved.
    farmer = db.scalar(select(Farmer).where(Farmer.user_id == user.id))
    if farmer is not None:
        db.execute(
            delete(DeviceToken).where(DeviceToken.farmer_id == farmer.id)
        )
        db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.farmer_id == farmer.id,
                NotificationOutbox.status.in_(
                    [
                        OutboxStatus.PENDING.value,
                        OutboxStatus.RETRY_PENDING.value,
                    ]
                ),
            )
            .values(status=OutboxStatus.CANCELLED.value)
        )

    audit.record_audit(
        db,
        action=audit.USER_SUSPENDED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="user",
        target_entity_id=str(user.id),
        reason=reason,
        request_id=request_id,
        changed_fields={
            "sessions_revoked": True,
            "device_tokens_removed": farmer is not None,
            "challenges_revoked": True,
        },
    )
    db.commit()
    return ServiceResult(
        ok=True,
        message=(
            "Account suspended. Existing sessions were revoked and push "
            "devices were removed."
        ),
        user=user,
    )


def enable_user(
    db: Session,
    *,
    admin: AdminUser,
    user_id: UUID,
    reason: str,
    request_id: str | None,
) -> ServiceResult:
    reason = sanitize_reason(reason) or "Administrative reinstatement"
    user = UserQueryRepository(db).lock_user(user_id)
    if user is None:
        raise ServiceError("User not found.", code="not_found")

    if not user.is_suspended:
        return ServiceResult(ok=True, message="Account is not suspended.", user=user)

    user.is_suspended = False
    user.suspended_at = None
    user.suspension_reason = None
    # auth_revoked_at intentionally remains set: previously issued
    # tokens stay invalid and the user must sign in again. Email
    # verification state is untouched.

    audit.record_audit(
        db,
        action=audit.USER_ENABLED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="user",
        target_entity_id=str(user.id),
        reason=reason,
        request_id=request_id,
        changed_fields={"suspension_lifted": True},
    )
    db.commit()
    return ServiceResult(
        ok=True,
        message="Suspension lifted. The user must sign in again.",
        user=user,
    )


def revoke_user_sessions(
    db: Session,
    *,
    admin: AdminUser,
    user_id: UUID,
    request_id: str | None,
) -> ServiceResult:
    user = UserQueryRepository(db).lock_user(user_id)
    if user is None:
        raise ServiceError("User not found.", code="not_found")

    user.auth_revoked_at = utcnow()
    audit.record_audit(
        db,
        action=audit.USER_SESSIONS_REVOKED,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="user",
        target_entity_id=str(user.id),
        request_id=request_id,
        changed_fields={"auth_revoked": True},
    )
    db.commit()
    return ServiceResult(
        ok=True,
        message="All existing authentication tokens for this user are now invalid.",
        user=user,
    )


def _identity_action_audit(
    db: Session,
    *,
    action: str,
    admin: AdminUser,
    user: User,
    phase: str,
    outcome: str = audit.OUTCOME_SUCCESS,
    reason: str | None = None,
    request_id: str | None,
    metadata: dict | None = None,
) -> None:
    """Write one phase of a multi-transaction identity action.

    The underlying identity services commit independently, so the audit
    records ``requested`` before the call and ``completed``/``failed``
    afterwards instead of pretending everything is one transaction.
    """
    changed_fields = {"phase": phase}
    if metadata:
        changed_fields.update(metadata)
    audit.record_audit(
        db,
        action=action,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="user",
        target_entity_id=str(user.id),
        outcome=outcome,
        reason=reason,
        request_id=request_id,
        changed_fields=changed_fields,
    )


def initiate_password_recovery(
    db: Session,
    *,
    admin: AdminUser,
    user_id: UUID,
    background_tasks: BackgroundTasks | None,
    request_id: str | None,
) -> ServiceResult:
    user = _get_user_or_404(db, user_id)

    if user.is_suspended or not user.is_active:
        _identity_action_audit(
            db,
            action=audit.USER_PASSWORD_RECOVERY,
            admin=admin,
            user=user,
            phase="failed",
            outcome=audit.OUTCOME_FAILURE,
            reason="account_not_eligible",
            request_id=request_id,
        )
        db.commit()
        return ServiceResult(
            ok=False,
            message=(
                "No email was sent: the account is inactive or suspended. "
                "Recovery cannot bypass the account lifecycle."
            ),
            user=user,
        )

    # Durable intent before the independently-committing identity service.
    _identity_action_audit(
        db,
        action=audit.USER_PASSWORD_RECOVERY,
        admin=admin,
        user=user,
        phase="requested",
        request_id=request_id,
    )
    db.commit()

    try:
        result = forgot_password(
            user.email, db, background_tasks=background_tasks
        )
    except Exception:
        db.rollback()
        _identity_action_audit(
            db,
            action=audit.USER_PASSWORD_RECOVERY,
            admin=admin,
            user=user,
            phase="failed",
            outcome=audit.OUTCOME_FAILURE,
            reason="identity_service_error",
            request_id=request_id,
        )
        db.commit()
        raise

    _identity_action_audit(
        db,
        action=audit.USER_PASSWORD_RECOVERY,
        admin=admin,
        user=user,
        phase="completed",
        request_id=request_id,
        metadata={
            "delivery_channel": result.get("delivery_channel"),
            "delivery_status": result.get("delivery_status"),
            "delivery_confirmed": False,
            "note": "queued != provider acceptance",
        },
    )
    db.commit()
    return ServiceResult(
        ok=True,
        message=(
            "Password recovery email queued. Delivery is not confirmed "
            "until the provider accepts it."
        ),
        user=user,
        delivery_status=result.get("delivery_status"),
    )


def resend_verification_email(
    db: Session,
    *,
    admin: AdminUser,
    user_id: UUID,
    background_tasks: BackgroundTasks | None,
    request_id: str | None,
) -> ServiceResult:
    user = _get_user_or_404(db, user_id)

    def _failed(reason: str, message: str) -> ServiceResult:
        _identity_action_audit(
            db,
            action=audit.USER_VERIFICATION_RESENT,
            admin=admin,
            user=user,
            phase="failed",
            outcome=audit.OUTCOME_FAILURE,
            reason=reason,
            request_id=request_id,
        )
        db.commit()
        return ServiceResult(ok=False, message=message, user=user)

    if user.is_email_verified is True:
        return _failed(
            "already_verified", "This email address is already verified."
        )

    if user.is_suspended:
        return _failed(
            "account_suspended", "No email was sent: the account is suspended."
        )

    challenge = EmailVerificationChallengeRepository(
        db
    ).get_active_challenge(str(user.id))
    if challenge is not None and not challenge.can_resend():
        return ServiceResult(
            ok=False,
            message="Verification resend is cooling down. Try again later.",
            user=user,
        )

    _identity_action_audit(
        db,
        action=audit.USER_VERIFICATION_RESENT,
        admin=admin,
        user=user,
        phase="requested",
        request_id=request_id,
    )
    db.commit()

    try:
        resend_email_otp(
            user.email, db, background_tasks=background_tasks
        )
    except Exception:
        db.rollback()
        _identity_action_audit(
            db,
            action=audit.USER_VERIFICATION_RESENT,
            admin=admin,
            user=user,
            phase="failed",
            outcome=audit.OUTCOME_FAILURE,
            reason="identity_service_error",
            request_id=request_id,
        )
        db.commit()
        raise

    _identity_action_audit(
        db,
        action=audit.USER_VERIFICATION_RESENT,
        admin=admin,
        user=user,
        phase="completed",
        request_id=request_id,
        metadata={
            "delivery_status": "queued",
            "delivery_confirmed": False,
            "note": "queued != provider acceptance",
        },
    )
    db.commit()
    return ServiceResult(
        ok=True,
        message=(
            "Verification email queued. Delivery is not confirmed until "
            "the provider accepts it."
        ),
        user=user,
        delivery_status="queued",
    )


# ============================================================
# DELETION
# ============================================================


def deletion_blockers(db: Session, user: User) -> list[str]:
    """Return human-readable reasons permanent deletion is unsafe now."""
    blockers: list[str] = []
    farmer = db.scalar(select(Farmer).where(Farmer.user_id == user.id))
    if farmer is None:
        return blockers

    now = utcnow()
    running = db.scalar(
        select(ScheduledJobExecution.id)
        .join(ScheduledJob, ScheduledJob.id == ScheduledJobExecution.job_id)
        .join(Farm, Farm.id == ScheduledJob.farm_id)
        .where(
            Farm.farmer_id == farmer.id,
            ScheduledJobExecution.status == ExecutionStatus.RUNNING.value,
        )
        .limit(1)
    )
    if running is not None:
        blockers.append(
            "A scheduled job is currently running for this account. "
            "Wait for it to finish and retry."
        )

    processing = db.scalar(
        select(NotificationOutbox.id)
        .where(
            NotificationOutbox.farmer_id == farmer.id,
            NotificationOutbox.status == OutboxStatus.PROCESSING.value,
            NotificationOutbox.lease_expires_at.is_not(None),
            NotificationOutbox.lease_expires_at > now,
        )
        .limit(1)
    )
    if processing is not None:
        blockers.append(
            "A notification is being delivered right now. Wait for the "
            "delivery lease to expire and retry."
        )

    return blockers


def _clear_deletion_marker(db: Session, user_id: UUID) -> None:
    """Best-effort removal of the pending-deletion marker after a failure."""
    try:
        db.execute(
            update(User)
            .where(User.id == user_id)
            .values(deletion_pending_at=None)
        )
        db.commit()
    except Exception:  # noqa: BLE001 - never mask the original failure
        db.rollback()
        logger.error(
            "Could not clear the deletion marker for a user; "
            "background work stays paused for that account until cleared."
        )


def delete_user(
    db: Session,
    *,
    admin: AdminUser,
    session_row: AdminSession,
    user_id: UUID,
    reason: str,
    confirmation: str,
    password: str,
    request_id: str | None,
) -> ServiceResult:
    """Permanently delete a farmer account and all owned records.

    Coordination protocol:

    1. Re-authenticate, validate the typed confirmation and check blockers.
    2. Commit ``users.deletion_pending_at`` so scheduler/outbox claim
       queries stop selecting work for this account.
    3. Take the exclusive claim-coordination advisory lock; this waits
       for in-flight claims to finish and blocks new ones.
    4. Re-check running work, then delete everything and write the audit
       row in one transaction.

    On any failure the transaction rolls back and the marker is cleared.
    """
    reason = sanitize_reason(reason) or "Administrative deletion"
    repository = UserQueryRepository(db)
    user = repository.lock_user(user_id)
    if user is None:
        raise ServiceError("User not found.", code="not_found")

    if not _verify(password, admin.password_hash):
        audit.record_audit(
            db,
            action=audit.ADMIN_REAUTH_FAILED,
            admin_user_id=admin.id,
            admin_email=admin.email,
            target_entity_type="user",
            target_entity_id=str(user.id),
            outcome=audit.OUTCOME_FAILURE,
            request_id=request_id,
        )
        db.commit()
        raise ServiceError("Administrator password is incorrect.")

    if confirmation.strip().lower() != user.email.lower():
        raise ServiceError(
            "Type the user's email address exactly to confirm deletion."
        )

    if user.deletion_pending_at is not None:
        raise ServiceError(
            "A deletion is already in progress for this account."
        )

    blockers = deletion_blockers(db, user)
    if blockers:
        raise ServiceError(" ".join(blockers))

    session_row.reauthenticated_at = utcnow()

    # Phase 1: publish the deletion marker so no new background work can
    # be claimed or generated for the account.
    user.deletion_pending_at = utcnow()
    db.commit()

    try:
        # Phase 2: serialize against in-flight claim transactions.
        acquire_deletion_lock(db)

        user = repository.lock_user(user_id)
        if user is None:
            raise ServiceError("User not found.", code="not_found")

        blockers = deletion_blockers(db, user)
        if blockers:
            raise ServiceError(" ".join(blockers))

        counts = repository.dependency_counts(user)
        farmer = repository.get_farmer(user.id)
        farm_ids = repository.farm_ids_for_farmer(farmer.id) if farmer else []

        job_ids = []
        if farm_ids:
            job_ids = list(
                db.scalars(
                    select(ScheduledJob.id).where(
                        ScheduledJob.farm_id.in_(farm_ids)
                    )
                ).all()
            )

        if job_ids:
            db.execute(
                delete(ScheduledJobExecution).where(
                    ScheduledJobExecution.job_id.in_(job_ids)
                )
            )
            db.execute(
                delete(ScheduledJob).where(ScheduledJob.id.in_(job_ids))
            )

        if farmer is not None:
            db.execute(
                delete(NotificationOutbox).where(
                    NotificationOutbox.farmer_id == farmer.id
                )
            )

        db.execute(
            delete(PasswordResetChallenge).where(
                PasswordResetChallenge.user_id == str(user.id)
            )
        )
        db.execute(
            delete(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user.id
            )
        )

        audit.record_audit(
            db,
            action=audit.USER_DELETED,
            admin_user_id=admin.id,
            admin_email=admin.email,
            target_entity_type="user",
            target_entity_id=str(user.id),
            reason=reason,
            request_id=request_id,
            changed_fields={"deleted_records": counts},
        )

        db.delete(user)
        db.commit()
    except Exception:
        db.rollback()
        _clear_deletion_marker(db, user_id)
        raise

    return ServiceResult(
        ok=True,
        message="User account permanently deleted.",
        details=counts,
    )
