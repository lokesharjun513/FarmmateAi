#!/usr/bin/env python3
"""Owner-authorized operator password reset for an existing Super Admin.

Interactive by design. Passwords are only accepted through hidden terminal
input and are never accepted as command-line arguments:

    cd backend
    python scripts/reset_super_admin_password.py --production

For a production/remote database the command also requires
``APP_ENV=production`` for that command only.

Safety guarantees
-----------------
- Explicit production target confirmation: ``--production``,
  ``APP_ENV=production``, typing ``PRODUCTION`` and typing the live database
  name.
- The target must be an existing active Super Admin. The operator must
  re-type the exact administrator email and an owner confirmation phrase.
- The new password is read twice with hidden input and validated against the
  application's administrator password policy, then hashed with the existing
  application bcrypt helper. It is never printed, logged or stored.
- One transaction updates only the confirmed administrator's password hash
  and ``password_changed_at``, revokes existing administrator sessions through
  the supported repository helper, and appends an operator reset audit record.
- Administrator ID, email, name, role, activation status, TOTP configuration,
  audit history and mobile application user data are preserved.
"""

from __future__ import annotations

import argparse
import getpass
import hashlib
import os
import re
import sys
from urllib.parse import urlparse
from uuid import UUID

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _ROOT)

from sqlalchemy import func, select, text
from sqlalchemy.exc import OperationalError, ProgrammingError
from sqlalchemy.orm import Session

from app.admin import audit
from app.admin.models import (
    AdminAuditLog,
    AdminLoginAttempt,
    AdminRecoveryCode,
    AdminRole,
    AdminSession,
    AdminUser,
    AdminUserRole,
)
from app.admin.permissions import SUPER_ADMIN_ROLE_NAME
from app.admin.repositories import AdminSessionRepository
from app.admin.security import password_policy_errors
from app.admin.timeutils import as_utc, utcnow
from app.core.config import settings
from app.database.session import SessionLocal
from app.modules.identity.models import User
from app.modules.identity.security import hash_password, verify_password

OWNER_CONFIRMATION_PHRASE = "RESET SUPER ADMIN PASSWORD"


class ResetError(RuntimeError):
    """Expected, safe-to-display operator reset failure."""


# ============================================================
# TARGET / INPUT HELPERS
# ============================================================


def _redacted_target(database_url: str) -> str:
    """Host, port and database name only - never credentials."""
    parsed = urlparse(database_url)
    host = parsed.hostname or "unknown-host"
    if parsed.port:
        host = f"{host}:{parsed.port}"
    database = (parsed.path or "").lstrip("/") or "unknown-db"
    return f"{host}/{database}"


def _looks_remote(database_url: str) -> bool:
    host = (urlparse(database_url).hostname or "").lower()
    if host in ("", "localhost", "127.0.0.1", "::1"):
        return False
    return not host.startswith("127.")


def _normalize_email(value: str) -> str:
    value = value.strip().lower()
    if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", value):
        raise ValueError("Enter a valid email address.")
    if len(value) > 255:
        raise ValueError("Email address is too long.")
    return value


def _mask_email(email: str) -> str:
    if not email or "@" not in email:
        return "***"
    local, domain = email.split("@", 1)
    return (local[:2] + "***@" + domain) if local else ("***@" + domain)


def _fingerprint(value: str | None) -> str | None:
    if value is None:
        return None
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _live_target(db: Session) -> tuple[str, str]:
    """Return (database, role) for the live connection without credentials."""
    bind = db.get_bind()
    dialect = bind.dialect.name if bind is not None else ""
    if dialect == "postgresql":
        row = db.execute(text("SELECT current_database(), current_user")).one()
        return str(row[0]), str(row[1])
    return str(bind.url.database or "sqlite"), "sqlite"


def _count(db: Session, model) -> int:
    return int(db.scalar(select(func.count()).select_from(model)) or 0)


def _lock_admin_by_email(db: Session, email: str) -> AdminUser | None:
    statement = select(AdminUser).where(AdminUser.email == email)
    bind = db.get_bind()
    if bind is not None and bind.dialect.name == "postgresql":
        statement = statement.with_for_update()
    return db.scalar(statement)


def _validate_target_admin(
    admin: AdminUser | None,
    *,
    email: str,
    expected_admin_id: UUID | None = None,
) -> AdminUser:
    if admin is None:
        raise ResetError("No administrator exists with that email.")
    if expected_admin_id is not None and admin.id != expected_admin_id:
        raise ResetError("Administrator identity changed during the reset.")
    if admin.email != email:
        raise ResetError("Administrator email does not match.")
    if not admin.is_active:
        raise ResetError("Administrator is not active.")
    if SUPER_ADMIN_ROLE_NAME not in {role.name for role in admin.roles}:
        raise ResetError("Administrator does not hold the Super Admin role.")
    return admin


def _snapshot_admin(db: Session, admin: AdminUser) -> dict:
    """Capture non-secret state used for post-commit preservation checks."""
    roles = sorted(admin.roles, key=lambda role: str(role.id))
    active_session_ids = sorted(
        str(row)
        for row in db.scalars(
            select(AdminSession.id).where(
                AdminSession.admin_user_id == admin.id,
                AdminSession.revoked_at.is_(None),
            )
        ).all()
    )
    return {
        "id": admin.id,
        "email": admin.email,
        "full_name": admin.full_name,
        "is_active": bool(admin.is_active),
        "role_ids": [str(role.id) for role in roles],
        "role_names": [role.name for role in roles],
        "totp_secret_fingerprint": _fingerprint(admin.totp_secret_encrypted),
        "totp_confirmed_at": admin.totp_confirmed_at,
        "totp_last_used_step": admin.totp_last_used_step,
        "last_login_at": admin.last_login_at,
        "password_changed_before": admin.password_changed_at,
        "password_hash_fingerprint": _fingerprint(admin.password_hash),
        "active_session_ids": active_session_ids,
        "admin_count": _count(db, AdminUser),
        "role_count": _count(db, AdminRole),
        "role_assignment_count": _count(db, AdminUserRole),
        "session_count": _count(db, AdminSession),
        "recovery_code_count": _count(db, AdminRecoveryCode),
        "audit_count": _count(db, AdminAuditLog),
        "login_attempt_count": _count(db, AdminLoginAttempt),
        "user_count": _count(db, User),
    }


# ============================================================
# TRANSACTIONAL RESET
# ============================================================


def reset_super_admin_password(
    db: Session,
    *,
    email: str,
    expected_admin_id: UUID,
    new_password_hash: str,
) -> dict:
    """Apply the password reset inside the caller's transaction.

    Does not commit. Raises ResetError for any policy/target violation.
    """
    normalized_email = email.strip().lower()
    admin = _validate_target_admin(
        _lock_admin_by_email(db, normalized_email),
        email=normalized_email,
        expected_admin_id=expected_admin_id,
    )

    now = utcnow()
    totp_before = (
        admin.totp_secret_encrypted,
        admin.totp_confirmed_at,
        admin.totp_last_used_step,
    )

    # Only these two administrator columns change.
    admin.password_hash = new_password_hash
    admin.password_changed_at = now

    revoked = AdminSessionRepository(db).revoke_all_for_admin(
        admin.id, when=now
    )
    audit.record_audit(
        db,
        action=audit.ADMIN_PASSWORD_RESET_BY_OPERATOR,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="admin_user",
        target_entity_id=str(admin.id),
        outcome=audit.OUTCOME_SUCCESS,
        changed_fields={
            "source": "operator_cli",
            "password_changed": True,
            "sessions_revoked": int(revoked),
        },
    )

    db.flush()

    if admin.password_hash != new_password_hash:
        raise ResetError("Password hash update did not apply.")
    if (
        admin.totp_secret_encrypted,
        admin.totp_confirmed_at,
        admin.totp_last_used_step,
    ) != totp_before:
        raise ResetError("TOTP configuration unexpectedly changed.")

    return {
        "admin_id": admin.id,
        "email": admin.email,
        "full_name": admin.full_name,
        "roles": sorted(role.name for role in admin.roles),
        "is_active": bool(admin.is_active),
        "password_changed_at": now,
        "sessions_revoked": int(revoked),
    }


def _verify_committed(
    *,
    email: str,
    admin_id: UUID,
    before: dict,
    new_password: str,
    expected_changed_at,
    expected_sessions_revoked: int,
) -> list[str]:
    problems: list[str] = []
    try:
        with SessionLocal() as db:
            admin = db.scalar(
                select(AdminUser).where(AdminUser.id == admin_id)
            )
            if admin is None:
                return ["administrator record is missing after commit"]

            if admin.email != email or admin.email != before["email"]:
                problems.append("administrator email changed")
            if admin.full_name != before["full_name"]:
                problems.append("administrator name changed")
            if bool(admin.is_active) != before["is_active"]:
                problems.append("administrator activation status changed")

            roles = sorted(admin.roles, key=lambda role: str(role.id))
            if [str(role.id) for role in roles] != before["role_ids"]:
                problems.append("administrator role assignments changed")
            if [role.name for role in roles] != before["role_names"]:
                problems.append("administrator role names changed")

            if _fingerprint(admin.totp_secret_encrypted) != before[
                "totp_secret_fingerprint"
            ]:
                problems.append("TOTP secret changed")
            if admin.totp_confirmed_at != before["totp_confirmed_at"]:
                problems.append("TOTP confirmation state changed")
            if admin.totp_last_used_step != before["totp_last_used_step"]:
                problems.append("TOTP replay state changed")
            if admin.last_login_at != before["last_login_at"]:
                problems.append("last login timestamp changed")

            if admin.password_changed_at is None:
                problems.append("password change timestamp was not recorded")
            elif as_utc(admin.password_changed_at) != as_utc(
                expected_changed_at
            ):
                problems.append("password change timestamp does not match")
            elif (
                before["password_changed_before"] is not None
                and as_utc(admin.password_changed_at)
                <= as_utc(before["password_changed_before"])
            ):
                problems.append("password change timestamp did not advance")

            if _fingerprint(admin.password_hash) == before[
                "password_hash_fingerprint"
            ]:
                problems.append("stored password hash did not change")
            if not verify_password(new_password, admin.password_hash):
                problems.append("new password does not verify against stored hash")

            remaining_active = int(
                db.scalar(
                    select(func.count())
                    .select_from(AdminSession)
                    .where(
                        AdminSession.admin_user_id == admin_id,
                        AdminSession.revoked_at.is_(None),
                    )
                )
                or 0
            )
            if remaining_active != 0:
                problems.append("active administrator sessions remain")

            if _count(db, AdminUser) != before["admin_count"]:
                problems.append("administrator record count changed")
            if _count(db, AdminRole) != before["role_count"]:
                problems.append("role count changed")
            if _count(db, AdminUserRole) != before["role_assignment_count"]:
                problems.append("role assignment count changed")
            if _count(db, AdminSession) != before["session_count"]:
                problems.append("session row count changed")
            if _count(db, AdminRecoveryCode) != before["recovery_code_count"]:
                problems.append("recovery code rows changed")
            if _count(db, AdminLoginAttempt) != before["login_attempt_count"]:
                problems.append("login attempt rows changed")
            if _count(db, User) != before["user_count"]:
                problems.append("mobile user rows changed")
            if _count(db, AdminAuditLog) != before["audit_count"] + 1:
                problems.append("expected exactly one audit row was not appended")

            entry = db.scalar(
                select(AdminAuditLog)
                .where(
                    AdminAuditLog.action
                    == audit.ADMIN_PASSWORD_RESET_BY_OPERATOR,
                    AdminAuditLog.target_entity_id == str(admin_id),
                )
                .order_by(AdminAuditLog.created_at.desc())
                .limit(1)
            )
            if entry is None:
                problems.append("operator password reset audit row missing")
            else:
                if entry.admin_user_id != admin_id:
                    problems.append("audit administrator ID mismatch")
                if entry.admin_email != email:
                    problems.append("audit administrator email mismatch")
                if entry.target_entity_type != "admin_user":
                    problems.append("audit target type mismatch")
                if entry.outcome != audit.OUTCOME_SUCCESS:
                    problems.append("audit outcome is not SUCCESS")
                details = entry.changed_fields or {}
                if details.get("sessions_revoked") != expected_sessions_revoked:
                    problems.append("audit sessions revoked count mismatch")
                if details.get("source") != "operator_cli":
                    problems.append("audit source metadata mismatch")
    except Exception as exc:  # noqa: BLE001 - verification must stay sanitized
        problems.append(f"verification query failed ({type(exc).__name__})")
    return problems


# ============================================================
# INTERACTIVE FLOW
# ============================================================


def _prompt_new_password() -> str | None:
    first = getpass.getpass("New password (hidden): ")
    second = getpass.getpass("Confirm new password (hidden): ")
    if first != second:
        print("Passwords do not match. Aborted. Nothing was written.")
        return None
    violations = password_policy_errors(first)
    if violations:
        print("Password rejected:")
        for violation in violations:
            print(" -", violation)
        return None
    return first


def _run(args: argparse.Namespace) -> int:
    database_url = settings.DATABASE_URL
    target = _redacted_target(database_url)
    remote = _looks_remote(database_url)
    production = settings.is_production or remote or args.production

    if production and not args.production:
        print(
            "The configured database is not local. Re-run with --production "
            "to acknowledge the production target."
        )
        return 1
    if production and not settings.is_production:
        print(
            "Production target requires APP_ENV=production for this command "
            "(together with --production)."
        )
        return 1

    print()
    print("FarmMate AI Super Admin password reset")
    print("Target database :", target)
    print("Application env :", settings.APP_ENV)
    print()
    if production:
        print(
            "This is a PRODUCTION database. Type PRODUCTION to continue, "
            "or anything else to abort."
        )
        answer = input("> ").strip()
        if answer != "PRODUCTION":
            print("Aborted. Nothing was written.")
            return 1
    else:
        print(
            "Reset a Super Admin password in this local/isolated database? "
            "Type yes to continue."
        )
        answer = input("> ").strip()
        if answer.lower() != "yes":
            print("Aborted. Nothing was written.")
            return 1

    try:
        with SessionLocal() as db:
            live_database, live_role = _live_target(db)
    except Exception as exc:  # noqa: BLE001 - sanitized connection failure
        print(
            "Could not connect to the configured database:",
            type(exc).__name__,
        )
        return 1

    print()
    print("Connected database:", live_database)
    print("Connected role    :", live_role)
    if production:
        typed = input(
            f"Type the database name '{live_database}' to confirm: "
        ).strip()
        if typed != live_database:
            print("Database name mismatch. Aborted. Nothing was written.")
            return 1

    try:
        email = _normalize_email(input("Administrator email: "))
    except ValueError as exc:
        print(f"Invalid input: {exc}")
        return 1

    with SessionLocal() as db:
        admin = db.scalar(
            select(AdminUser).where(AdminUser.email == email)
        )
        if admin is None:
            print(
                "No administrator exists with that email. "
                "Nothing was written."
            )
            return 1
        roles = sorted(role.name for role in admin.roles)
        if SUPER_ADMIN_ROLE_NAME not in roles:
            print(
                "The administrator is not a Super Admin. "
                "Nothing was written."
            )
            return 1
        if not admin.is_active:
            print("The administrator is not active. Nothing was written.")
            return 1
        admin_id = admin.id
        before = _snapshot_admin(db, admin)
        active_sessions = len(before["active_session_ids"])
        print()
        print("Administrator found:")
        print("  ID             :", admin.id)
        print("  Name           :", admin.full_name)
        print("  Email          :", admin.email)
        print("  Roles          :", ", ".join(roles))
        print("  Active         : yes")
        print(
            "  TOTP confirmed :",
            "yes" if admin.totp_confirmed_at is not None else "no",
        )
        print("  Active sessions:", active_sessions)
        print()

    confirm_email = input(
        "Re-type the administrator email exactly to confirm: "
    ).strip()
    if confirm_email.lower() != email:
        print(
            "Administrator email confirmation mismatch. "
            "Aborted. Nothing was written."
        )
        return 1

    confirmed_owner = input(
        f"Type {OWNER_CONFIRMATION_PHRASE} to confirm owner authorization: "
    ).strip()
    if confirmed_owner != OWNER_CONFIRMATION_PHRASE:
        print("Owner confirmation mismatch. Aborted. Nothing was written.")
        return 1

    new_password = _prompt_new_password()
    if new_password is None:
        return 1

    try:
        new_password_hash = hash_password(new_password)
    except ValueError as exc:
        print(f"Password hashing failed: {exc}")
        return 1
    if not verify_password(new_password, new_password_hash):
        print("Password hashing verification failed. Aborted. Nothing was written.")
        return 1

    try:
        with SessionLocal() as db:
            live_database_now, _ = _live_target(db)
            if live_database_now != live_database:
                db.rollback()
                print(
                    "Database target changed before the write. "
                    "Aborted. Nothing was written."
                )
                return 1
            try:
                summary = reset_super_admin_password(
                    db,
                    email=email,
                    expected_admin_id=admin_id,
                    new_password_hash=new_password_hash,
                )
                db.commit()
            except ResetError as exc:
                db.rollback()
                print(f"Reset failed: {exc} Nothing was written.")
                return 1
            except Exception as exc:  # noqa: BLE001 - rollback any failure
                db.rollback()
                print(
                    f"Reset failed ({type(exc).__name__}); transaction "
                    "rolled back. Nothing was written."
                )
                return 1
    except (OperationalError, ProgrammingError) as exc:
        print(
            f"Database transaction failed ({type(exc).__name__}). "
            "Nothing was written."
        )
        return 1
    except Exception as exc:  # noqa: BLE001 - sanitized transaction failure
        print(
            f"Database transaction failed ({type(exc).__name__}). "
            "Nothing was written."
        )
        return 1

    problems = _verify_committed(
        email=email,
        admin_id=admin_id,
        before=before,
        new_password=new_password,
        expected_changed_at=summary["password_changed_at"],
        expected_sessions_revoked=summary["sessions_revoked"],
    )

    # Drop plaintext/hash references once verification has finished.
    del new_password
    del new_password_hash

    if problems:
        print(
            "Password reset was committed, but post-commit verification "
            "reported problems:"
        )
        for problem in problems:
            print(" -", problem)
        return 2

    print()
    print("Super Admin password reset committed successfully.")
    print("  Administrator ID   :", summary["admin_id"])
    print("  Name               :", summary["full_name"])
    print("  Email              :", _mask_email(summary["email"]))
    print("  Role               :", ", ".join(summary["roles"]))
    print("  Active             :", "yes" if summary["is_active"] else "no")
    print(
        "  Password changed at:",
        summary["password_changed_at"].isoformat(),
    )
    print("  Sessions revoked   :", summary["sessions_revoked"])
    print("  Audit action       :", audit.ADMIN_PASSWORD_RESET_BY_OPERATOR)
    print("  TOTP configuration preserved: yes")
    print("  Audit history preserved     : yes")
    print("  Mobile user data untouched  : yes")
    print()
    print("No password or password hash was printed or stored.")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Owner-authorized one-off password reset for an existing "
            "FarmMate AI Super Admin."
        )
    )
    parser.add_argument(
        "--production",
        action="store_true",
        help="Acknowledge that the target may be a production database.",
    )
    args = parser.parse_args(argv)
    try:
        return _run(args)
    except (KeyboardInterrupt, EOFError):
        print("\nAborted. Nothing was written.")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
