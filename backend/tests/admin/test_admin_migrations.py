"""PostgreSQL migration validation for the admin schema.

Requires TEST_PG_URL pointing at a disposable local PostgreSQL cluster
(never the persistent acceptance database). The database created here is
unique, migrated, inspected, downgraded, re-upgraded and dropped.
"""

from __future__ import annotations

import os
import secrets
import subprocess
import sys
from pathlib import Path

import pytest
from sqlalchemy import create_engine, inspect, text

from tests.pg_test_support import (
    admin_test_url,
    connect_admin,
    url_with_db,
)

BACKEND_DIR = Path(__file__).resolve().parents[2]
NAME = "farmate_admin_test_" + secrets.token_hex(6)


def _require_pg():
    if not os.environ.get("TEST_PG_URL", "").strip():
        pytest.skip("TEST_PG_URL not set - skipping PostgreSQL migration tests")


def _alembic(database_url: str, *args: str) -> subprocess.CompletedProcess:
    env = dict(os.environ)
    env["APP_ENV"] = "testing"
    env["DATABASE_URL"] = database_url
    return subprocess.run(
        [sys.executable, "-m", "alembic", *args],
        cwd=str(BACKEND_DIR),
        env=env,
        capture_output=True,
        text=True,
        timeout=300,
        check=False,
    )


@pytest.fixture(scope="module")
def disposable_database():
    _require_pg()
    base = admin_test_url()
    connection = connect_admin()
    connection.autocommit = True
    database_url = url_with_db(base, NAME)

    with connection.cursor() as cursor:
        cursor.execute(f'CREATE DATABASE "{NAME}" TEMPLATE template0')

    try:
        yield database_url
    finally:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE datname = %s AND pid <> pg_backend_pid()",
                (NAME,),
            )
            cursor.execute(f'DROP DATABASE IF EXISTS "{NAME}"')
        connection.close()


def test_upgrade_downgrade_upgrade(disposable_database):
    upgrade = _alembic(disposable_database, "upgrade", "head")
    assert upgrade.returncode == 0, upgrade.stderr[-3000:]

    engine = create_engine(disposable_database)
    inspector = inspect(engine)

    tables = set(inspector.get_table_names())
    for table in (
        "admin_users",
        "admin_roles",
        "admin_permissions",
        "admin_user_roles",
        "admin_role_permissions",
        "admin_sessions",
        "admin_audit_logs",
        "admin_login_attempts",
    ):
        assert table in tables

    user_columns = {column["name"] for column in inspector.get_columns("users")}
    assert {"is_suspended", "suspended_at", "suspension_reason", "auth_revoked_at"} <= user_columns

    farm_columns = {column["name"] for column in inspector.get_columns("farms")}
    assert "client_request_id" in farm_columns
    farm_indexes = {index["name"] for index in inspector.get_indexes("farms")}
    assert "uq_farms_farmer_client_request" in farm_indexes

    crop_columns = {
        column["name"] for column in inspector.get_columns("crop_seasons")
    }
    assert "client_request_id" in crop_columns
    crop_indexes = {
        index["name"] for index in inspector.get_indexes("crop_seasons")
    }
    assert "uq_crop_seasons_farm_client_request" in crop_indexes

    # Insert farmer data, then prove downgrade preserves it.
    with engine.begin() as connection:
        connection.execute(
            text(
                "INSERT INTO users (id, full_name, mobile, email, password_hash, "
                "is_active, is_suspended, created_at, updated_at) VALUES "
                "(:id, 'Migration Farmer', '9876599999', 'migration@example.com', "
                "'hash', false, false, now(), now())"
            ),
            {"id": "11111111-1111-1111-1111-111111111111"},
        )

    # RLS must be enabled on every admin table.
    with engine.connect() as connection:
        rls = dict(
            connection.execute(
                text(
                    "SELECT relname, relrowsecurity FROM pg_class "
                    "WHERE relname = ANY(:names)"
                ),
                {"names": [table for table in tables if table.startswith("admin_")]},
            ).all()
        )
    assert rls and all(rls.values())

    # Downgrade past both ADM.1 revisions (deletion guard + admin schema).
    downgrade = _alembic(disposable_database, "downgrade", "b2c3d4e5f6a7")
    assert downgrade.returncode == 0, downgrade.stderr[-3000:]

    inspector = inspect(engine)
    tables_after = set(inspector.get_table_names())
    assert "admin_users" not in tables_after
    columns_after = {column["name"] for column in inspector.get_columns("users")}
    assert "is_suspended" not in columns_after
    assert "deletion_pending_at" not in columns_after

    farm_columns_after = {
        column["name"] for column in inspector.get_columns("farms")
    }
    assert "client_request_id" not in farm_columns_after

    crop_columns_after = {
        column["name"] for column in inspector.get_columns("crop_seasons")
    }
    assert "client_request_id" not in crop_columns_after

    with engine.connect() as connection:
        remaining = connection.execute(
            text("SELECT email FROM users WHERE email = 'migration@example.com'")
        ).scalar_one()
    assert remaining == "migration@example.com"

    reupgrade = _alembic(disposable_database, "upgrade", "head")
    assert reupgrade.returncode == 0, reupgrade.stderr[-3000:]
    engine.dispose()


def test_admin_tables_are_rls_protected_from_supabase_roles():
    """Run the real migration in a database where anon/authenticated exist.

    Supabase creates these roles before migrations run, so this reproduces
    the production path instead of merely inspecting an empty cluster.
    """
    _require_pg()
    name = "farmate_admin_rls_test_" + secrets.token_hex(6)
    base = admin_test_url()
    connection = connect_admin()
    connection.autocommit = True
    with connection.cursor() as cursor:
        cursor.execute(f'CREATE DATABASE "{name}" TEMPLATE template0')

    database_url = url_with_db(base, name)
    engine = create_engine(database_url)
    try:
        with engine.begin() as conn:
            conn.execute(
                text(
                    "DO $$ BEGIN "
                    "IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') "
                    "THEN CREATE ROLE anon NOLOGIN; END IF; "
                    "IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') "
                    "THEN CREATE ROLE authenticated NOLOGIN; END IF; "
                    "END $$;"
                )
            )

        upgrade = _alembic(database_url, "upgrade", "head")
        assert upgrade.returncode == 0, upgrade.stderr[-3000:]

        admin_tables = [
            "admin_users",
            "admin_roles",
            "admin_permissions",
            "admin_user_roles",
            "admin_role_permissions",
            "admin_sessions",
            "admin_audit_logs",
            "admin_login_attempts",
        ]
        with engine.connect() as conn:
            for table in admin_tables:
                rls = conn.execute(
                    text(
                        "SELECT relrowsecurity FROM pg_class WHERE relname = :table"
                    ),
                    {"table": table},
                ).scalar_one()
                assert rls is True, table

                for role in ("anon", "authenticated"):
                    for privilege in ("SELECT", "INSERT", "UPDATE", "DELETE"):
                        allowed = conn.execute(
                            text(
                                "SELECT has_table_privilege(:role, :table, :privilege)"
                            ),
                            {
                                "role": role,
                                "table": table,
                                "privilege": privilege,
                            },
                        ).scalar_one()
                        assert allowed is False, (role, table, privilege)

                deny_policies = conn.execute(
                    text(
                        "SELECT count(*) FROM pg_policies "
                        "WHERE tablename = :table "
                        "AND policyname LIKE 'Deny all access%'"
                    ),
                    {"table": table},
                ).scalar_one()
                assert deny_policies == 2, table

            # The owning application role keeps access.
            owner_access = conn.execute(
                text("SELECT has_table_privilege(current_user, 'admin_users', 'SELECT')")
            ).scalar_one()
            assert owner_access is True
    finally:
        engine.dispose()
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE datname = %s AND pid <> pg_backend_pid()",
                (name,),
            )
            cursor.execute(f'DROP DATABASE IF EXISTS "{name}"')
        connection.close()
