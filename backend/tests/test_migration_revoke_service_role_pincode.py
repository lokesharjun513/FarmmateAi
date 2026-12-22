"""
Regression tests for migration b2c3d4e5f6a7
("revoke service_role privileges on pincode_locations").

Reproduces the production gap: with Supabase-like default privileges active,
any table created by migrations automatically carries ALL grants for anon /
authenticated / service_role. Prior security migrations revoked PUBLIC / anon
/ authenticated but NOT service_role — and service_role has BYPASSRLS, so RLS
cannot constrain it. This suite verifies:

  • the gap exists at f8a7b6c5d4e3 (service_role holds all 8 privileges)
  • the head migration revokes service_role while preserving postgres access,
    RLS, indexes, constraints and existing records
  • the migration is idempotent and its downgrade is a safe no-op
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


def _mask(url: str) -> str:
    """Host-only label for logs; never credentials."""
    if "@" in url:
        return url.split("@")[-1]
    return url


def _run_alembic(db_url: str, revision: str) -> None:
    """Run alembic to `revision` against db_url.

    alembic/env.py reads settings.DATABASE_URL (not the ini value), so we
    point the already-constructed settings singleton at the disposable DB.
    """
    import app.core.config as config_module

    original = config_module.settings.DATABASE_URL
    config_module.settings.DATABASE_URL = db_url
    try:
        cfg = Config(_ALEMBIC_INI)
        command.upgrade(cfg, revision)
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


def _has_effective(conn, role: str, priv: str) -> bool:
    with conn.cursor() as cur:
        cur.execute(
            "SELECT has_table_privilege(%s, 'public.pincode_locations', %s)",
            (role, priv),
        )
        return bool(cur.fetchone()[0])


@pytest.fixture(scope="session")
def mig_test_db() -> str:
    """Disposable database with Supabase-like roles (session-scoped)."""
    admin = connect_admin()
    admin.autocommit = True
    cur = admin.cursor()
    dbname = "mig_itest_" + uuid.uuid4().hex[:8]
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
    # Alembic engines may leave a session behind; terminate before dropping,
    # mirroring the zombie-session cleanup used elsewhere.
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
    """Per-test schema reset: Supabase-like default privileges BEFORE any
    migration creates tables, so migrations reproduce the production ACL gap."""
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


class TestRevokeServiceRole:
    """Ordered tests sharing one disposable database."""

    def test_f8a7_gap_reproduced(self, mig_db):
        """At f8a7b6c5d4e3, service_role still holds ALL 8 privileges."""
        _run_alembic(mig_db, "f8a7b6c5d4e3")

        conn = psycopg2.connect(mig_db)
        try:
            nonowner = _aclexplode_nonowner(conn, "pincode_locations")
            sr_privs = sorted(p for r, p in nonowner if r == "service_role")
            assert tuple(sr_privs) == tuple(sorted(_ALL_PRIVS)), (
                "expected the service_role gap at f8a7b6c5d4e3, got "
                f"{sr_privs}"
            )
            # anon / authenticated were already revoked by f8a7b6c5d4e3.
            anon = [p for r, p in nonowner if r == "anon"]
            authed = [p for r, p in nonowner if r == "authenticated"]
            assert anon == [] and authed == []
        finally:
            conn.close()

    def test_head_revokes_service_role(self, mig_db):
        """Head migration removes service_role while preserving everything else."""
        # Reproduce the gap state (table created, service_role still granted),
        # then seed records for the later preservation checks.
        _run_alembic(mig_db, "f8a7b6c5d4e3")

        # Seed records at the gap state for later preservation checks.
        conn = psycopg2.connect(mig_db)
        with conn.cursor() as cur:
            cur.execute(
                """
                INSERT INTO public.pincode_locations
                    (id, state_code, district_code, subdistrict_code,
                     village_code, state, district, mandal, village, pin_code,
                     source, imported_at)
                VALUES
                    (gen_random_uuid(), 31, 24, 1674, 1,
                     'Andhra Pradesh', 'Nellore', 'Atmakur', 'Vasili',
                     '524308', 'lgd', now()),
                    (gen_random_uuid(), 29, 1, 189, 1,
                     'Karnataka', 'Belagavi', 'Belagavi', 'Belagavi',
                     '590001', 'lgd', now())
                """
            )
        conn.commit()
        conn.close()

        _run_alembic(mig_db, "head")

        conn = psycopg2.connect(mig_db)
        try:
            # 1) Zero non-owner ACL entries on pincode_locations.
            nonowner = _aclexplode_nonowner(conn, "pincode_locations")
            assert nonowner == [], f"non-owner grants remain: {nonowner}"

            # 2) No effective privileges for any Supabase role.
            for role in ("anon", "authenticated", "service_role"):
                for priv in _ALL_PRIVS:
                    assert not _has_effective(conn, role, priv), (
                        f"{role} still has {priv}"
                    )

            # 3) Owner (postgres) retains access.
            assert _has_effective(conn, "postgres", "SELECT")
            assert _has_effective(conn, "postgres", "INSERT")

            # 4) RLS still enabled.
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT relrowsecurity FROM pg_class "
                    "WHERE relname = 'pincode_locations'"
                )
                assert cur.fetchone()[0] is True

                # 5) Indexes and constraints intact.
                cur.execute(
                    """
                    SELECT indexname FROM pg_indexes
                    WHERE tablename = 'pincode_locations'
                    ORDER BY 1
                    """
                )
                indexes = [r[0] for r in cur.fetchall()]
                for expected in (
                    "ix_pincode_locations_pin_code",
                    "ix_pincode_locations_state",
                    "ix_pincode_locations_district",
                    "ix_pincode_locations_village",
                    "uq_pincode_location_5key",
                    "pincode_locations_pkey",
                ):
                    assert expected in indexes, f"missing index {expected}"

                cur.execute(
                    """
                    SELECT conname FROM pg_constraint
                    WHERE conrelid = 'public.pincode_locations'::regclass
                    ORDER BY 1
                    """
                )
                constraints = [r[0] for r in cur.fetchall()]
                assert "ck_pincode_location_pin_code_strict" in constraints

                # 6) Existing records preserved.
                cur.execute(
                    "SELECT pin_code, state_code FROM public.pincode_locations "
                    "ORDER BY pin_code"
                )
                rows = cur.fetchall()
                assert rows == [("524308", 31), ("590001", 29)]
        finally:
            conn.close()

    def test_idempotent_rerun(self, mig_db):
        """Re-running `upgrade head` leaves the ACL unchanged (idempotent)."""
        _run_alembic(mig_db, "head")

        conn = psycopg2.connect(mig_db)
        try:
            assert _aclexplode_nonowner(conn, "pincode_locations") == []
        finally:
            conn.close()

    def test_downgrade_noop_then_upgrade_again(self, mig_db):
        """Downgrade of b2c3d4e5f6a7 is a no-op; re-upgrade is clean."""
        _run_alembic(mig_db, "b2c3d4e5f6a7")

        conn = psycopg2.connect(mig_db)
        try:
            nonowner = _aclexplode_nonowner(conn, "pincode_locations")
            assert nonowner == [], (
                "downgrade must not restore grants, found: "
                f"{nonowner}"
            )
        finally:
            conn.close()

        _run_alembic(mig_db, "head")

        conn = psycopg2.connect(mig_db)
        try:
            assert _aclexplode_nonowner(conn, "pincode_locations") == []
        finally:
            conn.close()
