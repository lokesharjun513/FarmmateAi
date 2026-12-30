#!/usr/bin/env python3
"""Owner-authorized narrow RBAC seed for the AI Gateway admin permissions.

Only inserts the two AI Gateway permission rows when missing and links them to
the existing Super Admin role. It never creates administrators, changes
passwords or sessions, alters existing permission rows/descriptions, or
touches farmer data. The whole change and its audit row are one transaction.

    cd backend
    APP_ENV=production python scripts/seed_ai_gateway_permissions.py --production
"""

from __future__ import annotations

import argparse
import os
import sys
from urllib.parse import urlparse
from uuid import UUID

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _ROOT)

from sqlalchemy import func, select, text
from sqlalchemy.orm import Session

import app.database.models  # noqa: F401 - register all ORM mappers
from app.admin import audit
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
from app.admin.permissions import PERMISSIONS, SUPER_ADMIN_ROLE_NAME
from app.core.config import settings
from app.database.session import SessionLocal
from app.modules.identity.models import User

TARGET_PERMISSION_CODES = ("ai_gateway.view", "ai_gateway.manage")
CONFIRMATION_PHRASE = "SEED AI GATEWAY PERMISSIONS"


class SeedError(RuntimeError):
    """Expected, safe-to-display operator seed failure."""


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


def _live_target(db: Session) -> tuple[str, str]:
    bind = db.get_bind()
    dialect = bind.dialect.name if bind is not None else ""
    if dialect == "postgresql":
        row = db.execute(text("SELECT current_database(), current_user")).one()
        return str(row[0]), str(row[1])
    return str(bind.url.database or "sqlite"), "sqlite"


def _count(db: Session, model) -> int:
    return int(db.scalar(select(func.count()).select_from(model)) or 0)


def _snapshot_counts(db: Session) -> dict[str, int]:
    return {
        "permissions": _count(db, AdminPermission),
        "roles": _count(db, AdminRole),
        "role_permissions": _count(db, AdminRolePermission),
        "admin_users": _count(db, AdminUser),
        "admin_user_roles": _count(db, AdminUserRole),
        "admin_sessions": _count(db, AdminSession),
        "admin_recovery_codes": _count(db, AdminRecoveryCode),
        "admin_audit_logs": _count(db, AdminAuditLog),
        "users": _count(db, User),
    }


def seed_ai_gateway_permissions(db: Session) -> dict:
    """Insert/link only missing AI Gateway permissions. Does not commit."""
    role_statement = select(AdminRole).where(
        AdminRole.name == SUPER_ADMIN_ROLE_NAME
    )
    bind = db.get_bind()
    if bind is not None and bind.dialect.name == "postgresql":
        role_statement = role_statement.with_for_update()
    role = db.scalar(role_statement)
    if role is None:
        raise SeedError("Super Admin role does not exist.")

    inserted_codes: list[str] = []
    linked_codes: list[str] = []
    existing_codes = set(
        db.scalars(
            select(AdminPermission.code).where(
                AdminPermission.code.in_(TARGET_PERMISSION_CODES)
            )
        ).all()
    )

    linked_permission_ids = set(
        db.scalars(
            select(AdminRolePermission.permission_id).where(
                AdminRolePermission.role_id == role.id
            )
        ).all()
    )

    for code in TARGET_PERMISSION_CODES:
        permission = db.scalar(
            select(AdminPermission).where(AdminPermission.code == code)
        )
        if permission is None:
            permission = AdminPermission(
                code=code,
                description=PERMISSIONS[code],
            )
            db.add(permission)
            db.flush()
            inserted_codes.append(code)
        elif code not in existing_codes:
            # Defensive; existing_codes is derived from the same lookup.
            raise SeedError(f"Permission lookup was inconsistent for {code}.")

        if permission.id not in linked_permission_ids:
            db.add(
                AdminRolePermission(
                    role_id=role.id,
                    permission_id=permission.id,
                )
            )
            db.flush()
            linked_permission_ids.add(permission.id)
            linked_codes.append(code)

    audit.record_audit(
        db,
        action=audit.ADMIN_RBAC_PERMISSIONS_SEEDED,
        target_entity_type="admin_role",
        target_entity_id=str(role.id),
        outcome=audit.OUTCOME_SUCCESS,
        changed_fields={
            "source": "operator_cli",
            "role": SUPER_ADMIN_ROLE_NAME,
            "inserted_permission_codes": inserted_codes,
            "linked_permission_codes": linked_codes,
        },
    )
    db.flush()

    return {
        "role_id": role.id,
        "inserted_codes": inserted_codes,
        "linked_codes": linked_codes,
    }


def _verify_committed(
    *,
    role_id: UUID,
    before: dict[str, int],
    inserted_codes: list[str],
    linked_codes: list[str],
) -> list[str]:
    problems: list[str] = []
    try:
        with SessionLocal() as db:
            counts = _snapshot_counts(db)
            expected_deltas = {
                "permissions": len(inserted_codes),
                "role_permissions": len(linked_codes),
                "admin_audit_logs": 1,
            }
            for key, expected in counts.items():
                delta = before[key] + expected_deltas.get(key, 0)
                if expected != delta:
                    problems.append(f"unexpected {key} count change")

            role = db.scalar(select(AdminRole).where(AdminRole.id == role_id))
            if role is None or role.name != SUPER_ADMIN_ROLE_NAME:
                problems.append("Super Admin role missing or renamed")

            for code in TARGET_PERMISSION_CODES:
                permission = db.scalar(
                    select(AdminPermission).where(AdminPermission.code == code)
                )
                if permission is None:
                    problems.append(f"permission {code} missing after commit")
                    continue
                if permission.description != PERMISSIONS[code]:
                    problems.append(f"permission {code} description mismatch")
                linked = db.scalar(
                    select(AdminRolePermission).where(
                        AdminRolePermission.role_id == role_id,
                        AdminRolePermission.permission_id == permission.id,
                    )
                )
                if linked is None:
                    problems.append(f"permission {code} not linked to Super Admin")

            entry = db.scalar(
                select(AdminAuditLog)
                .where(
                    AdminAuditLog.action == audit.ADMIN_RBAC_PERMISSIONS_SEEDED,
                    AdminAuditLog.target_entity_id == str(role_id),
                )
                .order_by(AdminAuditLog.created_at.desc())
                .limit(1)
            )
            if entry is None:
                problems.append("RBAC seed audit row missing")
            else:
                details = entry.changed_fields or {}
                if details.get("inserted_permission_codes") != inserted_codes:
                    problems.append("audit inserted codes mismatch")
                if details.get("linked_permission_codes") != linked_codes:
                    problems.append("audit linked codes mismatch")
    except Exception as exc:  # noqa: BLE001 - sanitized verification failure
        problems.append(f"verification query failed ({type(exc).__name__})")
    return problems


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
    print("FarmMate AI narrow AI Gateway RBAC seed")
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
            "Seed the two missing AI Gateway permissions in this local "
            "database? Type yes to continue."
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

    if (
        input(
            f"Type {CONFIRMATION_PHRASE} to confirm narrow RBAC seed: "
        ).strip()
        != CONFIRMATION_PHRASE
    ):
        print("Confirmation mismatch. Aborted. Nothing was written.")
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
            before = _snapshot_counts(db)
            try:
                summary = seed_ai_gateway_permissions(db)
                db.commit()
            except SeedError as exc:
                db.rollback()
                print(f"Seed failed: {exc} Nothing was written.")
                return 1
            except Exception as exc:  # noqa: BLE001 - rollback any failure
                db.rollback()
                print(
                    f"Seed failed ({type(exc).__name__}); transaction rolled "
                    "back. Nothing was written."
                )
                return 1
    except Exception as exc:  # noqa: BLE001 - sanitized transaction failure
        print(
            f"Database transaction failed ({type(exc).__name__}). "
            "Nothing was written."
        )
        return 1

    problems = _verify_committed(
        role_id=summary["role_id"],
        before=before,
        inserted_codes=summary["inserted_codes"],
        linked_codes=summary["linked_codes"],
    )
    if problems:
        print("RBAC seed committed, but post-commit verification reported:")
        for problem in problems:
            print(" -", problem)
        return 2

    print()
    print("AI Gateway RBAC seed committed successfully.")
    print("  Role ID                  :", summary["role_id"])
    print("  Inserted permission codes:", ", ".join(summary["inserted_codes"]) or "none")
    print("  Linked permission codes  :", ", ".join(summary["linked_codes"]) or "none")
    print("  Audit action             :", audit.ADMIN_RBAC_PERMISSIONS_SEEDED)
    print("  Administrators/sessions  : untouched")
    print("  Farmer data              : untouched")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Narrow AI Gateway RBAC permission seed for Super Admin."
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
