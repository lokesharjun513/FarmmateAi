#!/usr/bin/env python3
"""Owner-authorized one-off rotation of an unconfirmed admin TOTP secret.

No supported UI/API reset exists for an unconfirmed TOTP enrollment. This
operator command narrowly replaces only the encrypted enrollment secret for
one existing, active, unconfirmed Super Admin:

    cd backend
    APP_ENV=production python scripts/rotate_unconfirmed_totp_secret.py --production

Safety guarantees
-----------------
- Explicit production target confirmation (``--production``,
  ``APP_ENV=production``, typing ``PRODUCTION``, typing the live database
  name, exact administrator email and owner confirmation phrase).
- Refuses confirmed MFA accounts; only an unconfirmed enrollment can rotate.
- Generates a fresh 160-bit base32 TOTP secret with the application's
  ``mfa.generate_totp_secret`` and encrypts it with the application's
  AES-256-GCM ``mfa.encrypt_secret`` helper.
- One transaction changes only the target administrator's
  ``totp_secret_encrypted`` (and replay state), records an audit event, and
  leaves the password hash, roles, permissions, sessions, recovery codes,
  mobile user data and all other records unchanged.
- The new secret and stored ciphertext are never printed, logged or written
  to disk by this command.
"""

from __future__ import annotations

import argparse
import os
import re
import sys
import time
from urllib.parse import urlparse
from uuid import UUID

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _ROOT)

from sqlalchemy import func, select, text
from sqlalchemy.orm import Session

import app.database.models  # noqa: F401 - register all ORM mappers
from app.admin import audit, mfa
from app.admin.models import (
    AdminAuditLog,
    AdminPermission,
    AdminRecoveryCode,
    AdminRole,
    AdminRolePermission,
    AdminSession,
    AdminUser,
    AdminUserRole,
)
from app.admin.permissions import SUPER_ADMIN_ROLE_NAME, permissions_for_admin
from app.core.config import settings
from app.database.session import SessionLocal
from app.modules.identity.models import User

OWNER_CONFIRMATION_PHRASE = "ROTATE UNCONFIRMED TOTP SECRET"


class RotationError(RuntimeError):
    """Expected, safe-to-display operator rotation failure."""


# ============================================================
# TARGET / INPUT HELPERS
# ============================================================


def _redacted_target(database_url: str) -> str:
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


def _live_target(db: Session) -> tuple[str, str]:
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
        raise RotationError("No administrator exists with that email.")
    if expected_admin_id is not None and admin.id != expected_admin_id:
        raise RotationError("Administrator identity changed during rotation.")
    if admin.email != email:
        raise RotationError("Administrator email does not match.")
    if not admin.is_active:
        raise RotationError("Administrator is not active.")
    if SUPER_ADMIN_ROLE_NAME not in {role.name for role in admin.roles}:
        raise RotationError("Administrator does not hold the Super Admin role.")
    if admin.totp_confirmed_at is not None:
        raise RotationError(
            "Multi-factor authentication is already confirmed; refusing "
            "unconfirmed-enrollment rotation."
        )
    return admin


def _snapshot_admin(db: Session, admin: AdminUser) -> dict:
    """Capture non-secret state used for post-commit preservation checks."""
    permissions = sorted(permissions_for_admin(db, admin))
    return {
        "id": admin.id,
        "email": admin.email,
        "full_name": admin.full_name,
        "is_active": bool(admin.is_active),
        "role_ids": sorted(str(role.id) for role in admin.roles),
        "role_names": sorted(role.name for role in admin.roles),
        "permissions": permissions,
        "password_hash": admin.password_hash,
        "totp_secret_encrypted": admin.totp_secret_encrypted,
        "totp_confirmed_at": admin.totp_confirmed_at,
        "totp_last_used_step": admin.totp_last_used_step,
        "last_login_at": admin.last_login_at,
        "password_changed_at": admin.password_changed_at,
        "admin_count": _count(db, AdminUser),
        "role_count": _count(db, AdminRole),
        "permission_count": _count(db, AdminPermission),
        "role_permission_count": _count(db, AdminRolePermission),
        "role_assignment_count": _count(db, AdminUserRole),
        "session_count": _count(db, AdminSession),
        "recovery_code_count": _count(db, AdminRecoveryCode),
        "audit_count": _count(db, AdminAuditLog),
        "user_count": _count(db, User),
    }


# ============================================================
# TRANSACTIONAL ROTATION
# ============================================================


def rotate_unconfirmed_totp_secret(
    db: Session,
    *,
    email: str,
    expected_admin_id: UUID,
    admin_secret: str,
) -> dict:
    """Replace an unconfirmed admin's encrypted TOTP secret. Does not commit.

    Returns safe metadata only; the plaintext secret is never returned.
    """
    normalized_email = email.strip().lower()
    admin = _validate_target_admin(
        _lock_admin_by_email(db, normalized_email),
        email=normalized_email,
        expected_admin_id=expected_admin_id,
    )
    if not admin.totp_secret_encrypted:
        raise RotationError(
            "No unconfirmed TOTP secret exists for this administrator."
        )

    old_ciphertext = admin.totp_secret_encrypted
    new_secret = mfa.generate_totp_secret()
    new_ciphertext = mfa.encrypt_secret(new_secret, admin_secret)
    if not new_secret or not new_ciphertext:
        raise RotationError("Fresh TOTP secret generation failed.")
    if new_ciphertext == old_ciphertext:
        raise RotationError("Encrypted TOTP secret did not change.")

    # Only enrollment secret/replay state changes; confirmation stays NULL.
    admin.totp_secret_encrypted = new_ciphertext
    admin.totp_last_used_step = None

    audit.record_audit(
        db,
        action=audit.ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR,
        admin_user_id=admin.id,
        admin_email=admin.email,
        target_entity_type="admin_user",
        target_entity_id=str(admin.id),
        outcome=audit.OUTCOME_SUCCESS,
        changed_fields={
            "source": "operator_cli",
            "unconfirmed_secret_rotated": True,
            "previous_secret_invalidated": True,
        },
    )
    db.flush()

    if admin.totp_secret_encrypted != new_ciphertext:
        raise RotationError("Encrypted TOTP secret update did not apply.")
    if admin.totp_confirmed_at is not None:
        raise RotationError("TOTP confirmation state unexpectedly changed.")

    # Keep plaintext only long enough for post-commit verification; it is
    # never logged or returned.
    return {
        "admin_id": admin.id,
        "full_name": admin.full_name,
        "email": admin.email,
        "roles": sorted(role.name for role in admin.roles),
        "is_active": bool(admin.is_active),
        "new_secret": new_secret,
    }


def _verify_committed(
    *,
    email: str,
    admin_id: UUID,
    before: dict,
    new_secret: str,
    admin_secret: str,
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

            role_ids = sorted(str(role.id) for role in admin.roles)
            if role_ids != before["role_ids"]:
                problems.append("administrator role assignments changed")
            if sorted(role.name for role in admin.roles) != before["role_names"]:
                problems.append("administrator role names changed")
            if sorted(permissions_for_admin(db, admin)) != before["permissions"]:
                problems.append("administrator effective permissions changed")

            if admin.password_hash != before["password_hash"]:
                problems.append("administrator password hash changed")
            if admin.last_login_at != before["last_login_at"]:
                problems.append("last login timestamp changed")
            if admin.password_changed_at != before["password_changed_at"]:
                problems.append("password change timestamp changed")

            if admin.totp_confirmed_at is not None:
                problems.append("TOTP confirmation state is no longer unconfirmed")
            if admin.totp_last_used_step is not None:
                problems.append("TOTP replay state was not cleared")
            if admin.totp_secret_encrypted is None:
                problems.append("rotated TOTP secret is missing")
            else:
                if admin.totp_secret_encrypted == before["totp_secret_encrypted"]:
                    problems.append("stored TOTP secret did not change")
                try:
                    decrypted = mfa.decrypt_secret(
                        admin.totp_secret_encrypted, admin_secret
                    )
                    if decrypted != new_secret:
                        problems.append("stored TOTP secret does not decrypt to new secret")
                    now_ts = time.time()
                    test_code = mfa.totp_code(decrypted, at_time=now_ts)
                    if (
                        mfa.verify_totp(
                            decrypted,
                            test_code,
                            last_used_step=None,
                            at_time=now_ts,
                        )
                        is None
                    ):
                        problems.append("new TOTP secret failed a roundtrip check")
                except ValueError:
                    problems.append("new TOTP secret could not be decrypted")

            expected_counts = {
                "admin_count": before["admin_count"],
                "role_count": before["role_count"],
                "permission_count": before["permission_count"],
                "role_permission_count": before["role_permission_count"],
                "role_assignment_count": before["role_assignment_count"],
                "session_count": before["session_count"],
                "recovery_code_count": before["recovery_code_count"],
                "user_count": before["user_count"],
                "audit_count": before["audit_count"] + 1,
            }
            actual_counts = {
                "admin_count": _count(db, AdminUser),
                "role_count": _count(db, AdminRole),
                "permission_count": _count(db, AdminPermission),
                "role_permission_count": _count(db, AdminRolePermission),
                "role_assignment_count": _count(db, AdminUserRole),
                "session_count": _count(db, AdminSession),
                "recovery_code_count": _count(db, AdminRecoveryCode),
                "user_count": _count(db, User),
                "audit_count": _count(db, AdminAuditLog),
            }
            for key, expected in expected_counts.items():
                if actual_counts[key] != expected:
                    problems.append(f"unexpected {key} change")

            entry = db.scalar(
                select(AdminAuditLog)
                .where(
                    AdminAuditLog.action
                    == audit.ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR,
                    AdminAuditLog.target_entity_id == str(admin_id),
                )
                .order_by(AdminAuditLog.created_at.desc())
                .limit(1)
            )
            if entry is None:
                problems.append("enrollment rotation audit row missing")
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
                if details.get("source") != "operator_cli":
                    problems.append("audit source metadata mismatch")
                if details.get("unconfirmed_secret_rotated") is not True:
                    problems.append("audit rotation metadata mismatch")
                if details.get("previous_secret_invalidated") is not True:
                    problems.append("audit invalidation metadata mismatch")
    except Exception as exc:  # noqa: BLE001 - verification must stay sanitized
        problems.append(f"verification query failed ({type(exc).__name__})")
    return problems


# ============================================================
# INTERACTIVE FLOW
# ============================================================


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

    try:
        admin_secret = settings.admin_session_secret
    except RuntimeError:
        print("ADMIN_SESSION_SECRET is not configured for this command.")
        return 1

    print()
    print("FarmMate AI unconfirmed Super Admin TOTP secret rotation")
    print("Target database :", target)
    print("Application env :", settings.APP_ENV)
    print()
    if production:
        print(
            "This is a PRODUCTION database. Type PRODUCTION to continue, "
            "or anything else to abort."
        )
        if input("> ").strip() != "PRODUCTION":
            print("Aborted. Nothing was written.")
            return 1
    else:
        print(
            "Rotate an unconfirmed TOTP secret in this local/isolated database? "
            "Type yes to continue."
        )
        if input("> ").strip().lower() != "yes":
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
        admin = db.scalar(select(AdminUser).where(AdminUser.email == email))
        if admin is None:
            print(
                "No administrator exists with that email. Nothing was written."
            )
            return 1
        roles = sorted(role.name for role in admin.roles)
        if SUPER_ADMIN_ROLE_NAME not in roles:
            print(
                "The administrator is not a Super Admin. Nothing was written."
            )
            return 1
        if not admin.is_active:
            print("The administrator is not active. Nothing was written.")
            return 1
        if admin.totp_confirmed_at is not None:
            print(
                "Multi-factor authentication is already confirmed. "
                "This command only rotates an unconfirmed enrollment. "
                "Nothing was written."
            )
            return 1
        if not admin.totp_secret_encrypted:
            print(
                "No unconfirmed TOTP secret exists for this administrator. "
                "Nothing was written."
            )
            return 1
        admin_id = admin.id
        before = _snapshot_admin(db, admin)
        print()
        print("Administrator found:")
        print("  ID             :", admin.id)
        print("  Name           :", admin.full_name)
        print("  Email          :", _mask_email(admin.email))
        print("  Roles          :", ", ".join(roles))
        print("  Active         : yes")
        print("  TOTP confirmed : no")
        print("  TOTP secret    : present (unconfirmed, value hidden)")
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

    new_secret: str | None = None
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
                summary = rotate_unconfirmed_totp_secret(
                    db,
                    email=email,
                    expected_admin_id=admin_id,
                    admin_secret=admin_secret,
                )
                db.commit()
            except RotationError as exc:
                db.rollback()
                print(f"Rotation failed: {exc} Nothing was written.")
                return 1
            except Exception as exc:  # noqa: BLE001 - rollback any failure
                db.rollback()
                print(
                    f"Rotation failed ({type(exc).__name__}); transaction "
                    "rolled back. Nothing was written."
                )
                return 1
    except Exception as exc:  # noqa: BLE001 - sanitized transaction failure
        print(
            f"Database transaction failed ({type(exc).__name__}). "
            "Nothing was written."
        )
        return 1

    new_secret = summary.pop("new_secret")
    problems = _verify_committed(
        email=email,
        admin_id=admin_id,
        before=before,
        new_secret=new_secret,
        admin_secret=admin_secret,
    )
    del new_secret
    del admin_secret

    if problems:
        print(
            "TOTP secret rotation was committed, but post-commit verification "
            "reported problems:"
        )
        for problem in problems:
            print(" -", problem)
        return 2

    print()
    print("Unconfirmed Super Admin TOTP secret rotated successfully.")
    print("  Administrator ID            :", summary["admin_id"])
    print("  Name                        :", summary["full_name"])
    print("  Email                       :", _mask_email(summary["email"]))
    print("  Role                        :", ", ".join(summary["roles"]))
    print("  Active                      :", "yes" if summary["is_active"] else "no")
    print("  Previous secret invalidated : yes")
    print("  Fresh secret stored encrypted: yes (not displayed)")
    print("  TOTP confirmation state     : still unconfirmed")
    print(
        "  Audit action                :",
        audit.ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR,
    )
    print("  Password/roles/permissions  : preserved")
    print("  Mobile user data            : untouched")
    print()
    print("No TOTP secret or ciphertext was printed or stored by this command.")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Owner-authorized rotation of an unconfirmed Super Admin TOTP "
            "enrollment secret."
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
