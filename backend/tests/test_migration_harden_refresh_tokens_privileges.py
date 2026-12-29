"""
Regression tests for migration f2a3b4c5d6e7
("harden refresh_tokens and alembic_version API-role privileges").

Supabase default privileges grant ALL on tables created in ``public`` to
``anon``, ``authenticated`` and ``service_role``. ``refresh_tokens`` and
Alembic's ``alembic_version`` table were created after the earlier API-role
hardening sweep and therefore still carried those grants.

This suite verifies:

  * the gap exists at f1e2d3c4b5a6 (all three API roles hold all 8 privileges
    on both tables; RLS is disabled; no policies exist)
  * the head migration revokes every API-role privilege, enables RLS and adds
    explicit deny-all policies for anon/authenticated while preserving owner
    access, indexes, constraints and existing rows
  * the migration does not alter global default privileges, is idempotent,
    and its downgrade never restores grants
"""

from __future__ import annotations

import os
import uuid

import psycopg2
import pytest
from alembic import command
from alembic.config import Config

from tests.pg_test_support import (
    admin_test_url,
    connect_admin,
    url_with_db,
)

_BACKEND_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
_ALEMBIC_INI = os.path.join(_BACKEND_DIR, "alembic.ini")

_ALL_PRIVS = (
    "SELECT", "INSERT", "UPDATE", "DELETE",
    "TRUNCATE", "REFERENCES", "TRIGGER", "MAINTAIN",
)
_API_ROLES = ("anon", "authenticated", "service_role")
_TABLES = ("refresh_tokens", "alembic_version")
_PRE_REVISION = "f1e2d3c4b5a6"
_HEAD_REVISION = "f2a3b4c5d6e7"


def _run_alembic(db_url: str, revision: str) -> None:
    """Run alembic upgrade to `revision` against db_url."""
    import app.core.config as config_module

    original = config_module.settings.DATABASE_URL
    config_module.settings.DATABASE_URL = db_url
    try:
        cfg = Config(_ALEMBIC_INI)
        command.upgrade(cfg, revision)
    finally:
        config_module.settings.DATABASE_URL = original


def _downgrade_alembic(db_url: str, revision: str) -> None:
    """Run alembic downgrade to `revision` against db_url."""
    import app.core.config as config_module

    original = config_module.settings.DATABASE_URL
    config_module.settings.DATABASE_URL = db_url
    try:
        cfg = Config(_ALEMBIC_INI)
        command.downgrade(cfg, revision)
    finally:
        config_module.settings.DATABASE_URL = original


def _aclexplode_nonowner(conn, table: str) -> list[tuple[str | None, str]]:
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT r.rolname, a.privilege_type
            FROM aclexplode(
                (SELECT relacl FROM pg_class
                 WHERE oid = 'public.{}'::regclass)
            ) a
            LEFT JOIN pg_roles r ON r.oid = a.grantee
            WHERE a.grantee <>
                  (SELECT oid FROM pg_roles WHERE rolname = current_user)
            ORDER BY 1, 2
            """.format(table)
        )
        return cur.fetchall()


def _has_effective(conn, role: str, table: str, priv: str) -> bool:
    with conn.cursor() as cur:
        cur.execute(
            "SELECT has_table_privilege(%s, %s, %s)",
            (role, f"public.{table}", priv),
        )
        return bool(cur.fetchone()[0])


def _rls_enabled(conn, table: str) -> bool:
    with conn.cursor() as cur:
        cur.execute(
            "SELECT relrowsecurity FROM pg_class "
            "WHERE oid = %s::regclass",
            (f"public.{table}",),
        )
        return bool(cur.fetchone()[0])


def _policies(conn, table: str) -> list[tuple]:
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT policyname, roles::text, cmd, qual, with_check
            FROM pg_policies
            WHERE schemaname = 'public' AND tablename = %s
            ORDER BY 1
            """,
            (table,),
        )
        return cur.fetchall()


def _global_default_acl_rows(conn) -> list[tuple]:
    """Snapshot of postgres-owned default privileges in public."""
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT d.defaclobjtype, coalesce(r.rolname, 'PUBLIC'),
                   a.privilege_type
            FROM pg_default_acl d
            LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
            CROSS JOIN LATERAL aclexplode(d.defaclacl) a
            LEFT JOIN pg_roles r ON r.oid = a.grantee
            WHERE n.nspname = 'public'
              AND d.defaclrole = 'postgres'::regrole
              AND (r.rolname IS NULL
                   OR r.rolname IN ('anon', 'authenticated', 'service_role'))
            ORDER BY 1, 2, 3
            """
        )
        return cur.fetchall()


@pytest.fixture(scope="session")
def mig_test_db() -> str:
    """Disposable database with Supabase-like roles (session-scoped)."""
    admin = connect_admin()
    admin.autocommit = True
    cur = admin.cursor()
    dbname = "mig_rt_test_" + uuid.uuid4().hex[:8]
    cur.execute('CREATE DATABASE "{}"'.format(dbname))

    # Supabase-like roles; service_role carries BYPASSRLS exactly as in
    # production, so privilege revocation is the only effective control.
    for role, attrs in (
        ("anon", "NOLOGIN"),
        ("authenticated", "NOLOGIN"),
        ("service_role", "NOLOGIN BYPASSRLS"),
    ):
        try:
            cur.execute("CREATE ROLE {} {}".format(role, attrs))
        except psycopg2.errors.DuplicateObject:
            pass
    cur.close()
    admin.close()

    yield url_with_db(admin_test_url(), dbname)

    admin = connect_admin()
    admin.autocommit = True
    cur = admin.cursor()
    cur.execute(
        "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
        "WHERE datname = %s AND pid <> pg_backend_pid()",
        (dbname,),
    )
    cur.execute('DROP DATABASE IF EXISTS "{}"'.format(dbname))
    cur.close()
    admin.close()


@pytest.fixture
def mig_db(mig_test_db: str) -> str:
    """Per-test schema reset with Supabase-like default privileges."""
    conn = psycopg2.connect(mig_test_db)
    conn.autocommit = True
    cur = conn.cursor()
    cur.execute("DROP SCHEMA public CASCADE")
    cur.execute("CREATE SCHEMA public")
    cur.execute(
        "ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public "
        "GRANT ALL ON TABLES TO anon, authenticated, service_role"
    )
    cur.close()
    conn.close()
    return mig_test_db


def _seed_rows(conn) -> tuple[str, str]:
    """Seed one synthetic user + refresh token; returns (user_id, token_hash)."""
    user_id = str(uuid.uuid4())
    token_hash = "a" * 64
    with conn.cursor() as cur:
        cur.execute(
            """
            INSERT INTO public.users
                (id, full_name, mobile, email, password_hash, is_active)
            VALUES (%s::uuid, 'Migration Tester', '9000000001',
                    'migration@example.invalid', 'not-a-real-hash', true)
            """,
            (user_id,),
        )
        cur.execute(
            """
            INSERT INTO public.refresh_tokens
                (id, user_id, token_hash, family_id, expires_at)
            VALUES (gen_random_uuid(), %s::uuid, %s, gen_random_uuid(),
                    now() + interval '30 days')
            """,
            (user_id, token_hash),
        )
    conn.commit()
    return user_id, token_hash


class TestHardenRefreshTokensPrivileges:
    """Ordered tests sharing one disposable database."""

    def test_f1e2_gap_reproduced(self, mig_db):
        """At f1e2d3c4b5a6 all three API roles hold ALL 8 privileges."""
        _run_alembic(mig_db, _PRE_REVISION)

        conn = psycopg2.connect(mig_db)
        try:
            for table in _TABLES:
                nonowner = _aclexplode_nonowner(conn, table)
                for role in _API_ROLES:
                    privs = sorted(p for r, p in nonowner if r == role)
                    assert tuple(privs) == tuple(sorted(_ALL_PRIVS)), (
                        f"expected the {role} gap on {table} at "
                        f"{_PRE_REVISION}, got {privs}"
                    )
                    for priv in _ALL_PRIVS:
                        assert _has_effective(conn, role, table, priv)
                assert _rls_enabled(conn, table) is False
                assert _policies(conn, table) == []
        finally:
            conn.close()

    def test_head_hardens_while_preserving_owner_data(self, mig_db):
        """Head removes API grants, enables RLS, keeps owner access + rows."""
        _run_alembic(mig_db, _PRE_REVISION)

        conn = psycopg2.connect(mig_db)
        try:
            defaults_before = _global_default_acl_rows(conn)
            _user_id, token_hash = _seed_rows(conn)
        finally:
            conn.close()

        _run_alembic(mig_db, "head")

        conn = psycopg2.connect(mig_db)
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT version_num FROM public.alembic_version")
                assert cur.fetchone()[0] == _HEAD_REVISION

            for table in _TABLES:
                # 1) Zero non-owner ACL entries, and no effective API privs.
                nonowner = _aclexplode_nonowner(conn, table)
                assert nonowner == [], f"non-owner grants remain on {table}: {nonowner}"
                for role in _API_ROLES:
                    for priv in _ALL_PRIVS:
                        assert not _has_effective(conn, role, table, priv), (
                            f"{role} still has {priv} on {table}"
                        )

                # 2) Owner (postgres) retains access.
                for priv in _ALL_PRIVS:
                    assert _has_effective(conn, "postgres", table, priv)

                # 3) RLS enabled with explicit deny-all policies.
                assert _rls_enabled(conn, table) is True
                policies = _policies(conn, table)
                assert [p[0] for p in policies] == [
                    f"Deny all access on {table} from anon",
                    f"Deny all access on {table} from authenticated",
                ], policies
                assert [p[1] for p in policies] == ["{anon}", "{authenticated}"]
                for policy in policies:
                    assert policy[2] == "ALL"
                    assert policy[3] == "false"
                    assert policy[4] == "false"

            # 4) Indexes and constraints intact on refresh_tokens.
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT indexname FROM pg_indexes "
                    "WHERE schemaname = 'public' AND tablename = 'refresh_tokens'"
                )
                indexes = {r[0] for r in cur.fetchall()}
                assert {
                    "refresh_tokens_pkey",
                    "ix_refresh_tokens_token_hash",
                    "ix_refresh_tokens_user_id",
                    "ix_refresh_tokens_family_id",
                }.issubset(indexes)

                cur.execute(
                    "SELECT conname FROM pg_constraint "
                    "WHERE conrelid = 'public.refresh_tokens'::regclass"
                )
                constraints = {r[0] for r in cur.fetchall()}
                assert "refresh_tokens_user_id_fkey" in constraints
                assert "refresh_tokens_pkey" in constraints

                # 5) Existing records preserved.
                cur.execute("SELECT token_hash FROM public.refresh_tokens")
                assert cur.fetchall() == [(token_hash,)]

                # 6) Owner DML still works despite RLS (owner not forced).
                cur.execute(
                    "UPDATE public.refresh_tokens "
                    "SET revoked_at = now() WHERE token_hash = %s",
                    (token_hash,),
                )
                assert cur.rowcount == 1
                cur.execute(
                    "DELETE FROM public.refresh_tokens WHERE token_hash = %s",
                    (token_hash,),
                )
                assert cur.rowcount == 1
            conn.rollback()

            # 7) Global default privileges were not modified.
            assert _global_default_acl_rows(conn) == defaults_before
        finally:
            conn.close()

    def test_idempotent_rerun(self, mig_db):
        """Re-running upgrade to head leaves hardening in place."""
        _run_alembic(mig_db, "head")
        _run_alembic(mig_db, "head")

        conn = psycopg2.connect(mig_db)
        try:
            for table in _TABLES:
                assert _aclexplode_nonowner(conn, table) == []
                assert _rls_enabled(conn, table) is True
                assert len(_policies(conn, table)) == 2
        finally:
            conn.close()

    def test_downgrade_noop_then_upgrade_again(self, mig_db):
        """Downgrade of f2a3b4c5d6e7 is a no-op; re-upgrade stays clean."""
        _run_alembic(mig_db, "head")
        _downgrade_alembic(mig_db, _PRE_REVISION)

        conn = psycopg2.connect(mig_db)
        try:
            for table in _TABLES:
                assert _aclexplode_nonowner(conn, table) == [], (
                    f"downgrade must not restore grants on {table}"
                )
                assert _rls_enabled(conn, table) is True
                assert len(_policies(conn, table)) == 2
        finally:
            conn.close()

        _run_alembic(mig_db, "head")

        conn = psycopg2.connect(mig_db)
        try:
            for table in _TABLES:
                assert _aclexplode_nonowner(conn, table) == []
                assert _rls_enabled(conn, table) is True
                assert len(_policies(conn, table)) == 2
        finally:
            conn.close()
