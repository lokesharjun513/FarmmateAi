#!/usr/bin/env python3
"""Create the first (or an additional) FarmMate AI Super Admin.

Interactive by design - passwords are *never* accepted as command-line
arguments:

    cd backend
    python scripts/create_super_admin.py

On a Render shell:

    python scripts/create_super_admin.py --production

Safety guarantees
-----------------
- No default administrator is ever created automatically at startup.
- The target database (host + database name) is displayed and must be
  confirmed before any write; production targets require typing
  ``PRODUCTION``.
- Passwords are read with hidden input, confirmed, validated against a
  strong policy and hashed with bcrypt. They are never printed or
  logged.
- The administrator and the Super Admin role assignment are committed
  in one transaction; any failure rolls back completely.
- Duplicate administrator emails are rejected.
"""

from __future__ import annotations

import argparse
import getpass
import os
import re
import sys
from urllib.parse import urlparse

_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _ROOT)

from sqlalchemy import text
from sqlalchemy.exc import IntegrityError, OperationalError, ProgrammingError

from app.admin.permissions import SUPER_ADMIN_ROLE_NAME, ensure_rbac_seed
from app.admin.models import AdminUser, AdminUserRole
from app.admin.security import password_policy_errors
from app.database.session import SessionLocal
from app.modules.identity.security import hash_password

PRODUCTION_HOST_MARKERS = ("supabase.co", "supabase.com", "pooler.supabase", "render.com")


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


def _normalize_name(value: str) -> str:
    value = " ".join(value.strip().split())
    if len(value) < 3:
        raise ValueError("Full name must be at least 3 characters.")
    if len(value) > 100:
        raise ValueError("Full name must be at most 100 characters.")
    return value


def create_super_admin(
    db,
    *,
    full_name: str,
    email: str,
    password: str,
) -> AdminUser:
    """Create an administrator and assign the Super Admin role.

    Commits exactly once. Raises ValueError for policy violations and
    RuntimeError for duplicates.
    """
    normalized_email = _normalize_email(email)
    normalized_name = _normalize_name(full_name)
    violations = password_policy_errors(password)
    if violations:
        raise ValueError(" ".join(violations))

    existing = db.query(AdminUser).filter(AdminUser.email == normalized_email).first()
    if existing is not None:
        raise RuntimeError(
            "An administrator with this email already exists. Nothing was created."
        )

    try:
        role = ensure_rbac_seed(db)
        admin = AdminUser(
            full_name=normalized_name,
            email=normalized_email,
            password_hash=hash_password(password),
            is_active=True,
        )
        db.add(admin)
        db.flush()
        db.add(AdminUserRole(admin_user_id=admin.id, role_id=role.id))
        db.commit()
        db.refresh(admin)
        return admin
    except IntegrityError:
        db.rollback()
        raise RuntimeError(
            "An administrator with this email already exists. Nothing was created."
        ) from None
    except Exception:
        db.rollback()
        raise


def _live_target(db) -> tuple[str, str]:
    """Return (database, role) for the live connection.

    PostgreSQL is the real deployment target; SQLite support keeps the
    script testable in isolated test databases.
    """
    dialect = db.get_bind().dialect.name if db.get_bind() is not None else ""
    if dialect == "postgresql":
        row = db.execute(text("SELECT current_database(), current_user")).one()
        return str(row[0]), str(row[1])
    database = db.get_bind().url.database or "sqlite"
    return str(database), "sqlite"


def _confirm_target(*, target: str, production: bool) -> bool:
    print()
    print("Target database :", target)
    print("Application env :", os.environ.get("APP_ENV", "development"))
    print()
    if production:
        print(
            "This looks like a PRODUCTION database. Type PRODUCTION to continue "
            "or anything else to abort."
        )
        answer = input("> ").strip()
        return answer == "PRODUCTION"

    answer = input("Create a Super Admin in this database? Type 'yes' to continue: ")
    return answer.strip().lower() == "yes"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Interactively create a FarmMate AI Super Admin."
    )
    parser.add_argument(
        "--production",
        action="store_true",
        help="Acknowledge that the target may be a production database.",
    )
    args = parser.parse_args(argv)

    from app.core.config import settings

    database_url = settings.DATABASE_URL
    target = _redacted_target(database_url)
    remote = _looks_remote(database_url)
    production = settings.is_production or remote or args.production

    if production and not args.production:
        print(
            "The configured database is not local. Re-run with --production "
            "to acknowledge the risk."
        )
        return 1

    if production and os.environ.get("APP_ENV") != "production" and args.production:
        print(
            "Warning: --production was passed but APP_ENV is not 'production'.",
        )

    if not _confirm_target(target=target, production=production):
        print("Aborted. Nothing was written.")
        return 1

    try:
        with SessionLocal() as db:
            # Verify the live connection target before prompting for
            # secrets or writing anything.
            live_database, live_role = _live_target(db)
            print()
            print(f"Connected database: {live_database}")
            print(f"Connected role    : {live_role}")
            if production:
                typed = input(
                    f"Type the database name '{live_database}' to confirm: "
                ).strip()
                if typed != live_database:
                    print("Database name mismatch. Aborted. Nothing was written.")
                    return 1

            try:
                full_name = _normalize_name(
                    input("Administrator full name: ")
                )
                email = _normalize_email(input("Administrator email: "))
            except ValueError as exc:
                print(f"Invalid input: {exc}")
                return 1

            if db.query(AdminUser).filter(AdminUser.email == email).first():
                print(
                    "An administrator with this email already exists. "
                    "Nothing was created."
                )
                return 1

            password = getpass.getpass("Password (hidden): ")
            confirm = getpass.getpass("Confirm password (hidden): ")
            if password != confirm:
                print("Passwords do not match. Nothing was created.")
                return 1
            violations = password_policy_errors(password)
            if violations:
                print("Password rejected:")
                for violation in violations:
                    print(" -", violation)
                return 1

            admin = create_super_admin(
                db,
                full_name=full_name,
                email=email,
                password=password,
            )

            print()
            print("Super Admin created successfully.")
            print("  Name :", admin.full_name)
            print("  Email:", admin.email)
            print("  ID   :", admin.id)
            print("  Role :", SUPER_ADMIN_ROLE_NAME)
            print()
            print("Sign in at /admin/login. No password or hash was printed.")
            return 0

    except (OperationalError, ProgrammingError) as exc:
        print(
            "Database error. Verify DATABASE_URL and that Alembic migrations "
            "have been applied (alembic upgrade head)."
        )
        print("  Detail:", type(exc).__name__)
        return 1
    except KeyboardInterrupt:
        print("\nCancelled. Nothing was written.")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
