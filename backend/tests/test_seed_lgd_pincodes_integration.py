"""
Integration tests for scripts/seed_lgd_pincodes.py against a real,
disposable local PostgreSQL database (not SQLite).

These tests exercise the real transaction lifecycle of the LGD importer:

  1. Failed storage-check SQL followed by successful transaction recovery
  2. Successful staging creation after optional-check recovery
  3. Import lock ownership preserved during recovery
  4. Concurrent import rejected
  5. Failed import preserves existing target records
  6. Successful atomic import
  7. Safe cleanup of importer-owned staging tables
  8. RLS and grants preserved
  9. Credential-safe error handling
 10. Repeated import is idempotent

Connection: requires TEST_PG_URL to point at a disposable PostgreSQL
superuser URL (never hardcoded credentials). All tests run in a disposable
database created/owned by this test session (created and dropped
automatically).
"""

from __future__ import annotations

import os
import secrets
import subprocess
import sys
import uuid

import psycopg2
import pytest
from psycopg2 import sql
from sqlalchemy.engine import make_url

from scripts.seed_lgd_pincodes import (
    LOCK_TABLE,
    STAGING_TABLE,
    _acquire_lock,
    _bulk_insert_staging,
    _create_staging_table,
    _drop_staging,
    _finalize_import,
    _redact_url_for_display,
    _release_lock,
    _storage_headroom_check,
    _verify_staging_security,
)
from tests.pg_test_support import (
    admin_test_url,
    connect_admin,
    url_with_credentials,
    url_with_db,
)

LIVE_TABLE = "pincode_locations"
STAGING_Q = "public.{}".format(STAGING_TABLE)
LIVE_Q = "public.{}".format(LIVE_TABLE)
LOCK_Q = "public.{}".format(LOCK_TABLE)


# ----------------------------------------------------------------------
# Session-scoped disposable database
# ----------------------------------------------------------------------

@pytest.fixture(scope="session")
def pg_test_db() -> str:
    admin = connect_admin()
    admin.autocommit = True
    cur = admin.cursor()
    dbname = "lgd_itest_" + uuid.uuid4().hex[:8]
    cur.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(dbname)))

    # Cluster-wide roles used to mimic Supabase default grants (anon /
    # authenticated / service_role) and to test foreign-ownership refusal.
    # service_role is created with BYPASSRLS exactly as Supabase does, so
    # privilege revocation is the only effective control on staging.
    for role, attrs in (
        ("anon", "NOLOGIN"),
        ("authenticated", "NOLOGIN"),
        ("service_role", "NOLOGIN BYPASSRLS"),
        ("itest_alice", "LOGIN"),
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
    cur.execute(sql.SQL("DROP DATABASE IF EXISTS {}").format(sql.Identifier(dbname)))
    cur.close()
    admin.close()


@pytest.fixture(scope="session")
def pg_url(pg_test_db: str) -> str:
    """The disposable test database URL (includes credentials)."""
    return pg_test_db


# ----------------------------------------------------------------------
# Per-test schema fixture
# ----------------------------------------------------------------------

_LOCK_DDL = """
    CREATE TABLE public.lgd_import_lock (
        id         INTEGER PRIMARY KEY,
        pid        INTEGER NOT NULL,
        started_at TIMESTAMPTZ NOT NULL,
        hostname   TEXT NOT NULL
    )
"""

# Mirrors the real model (app/modules/locations/models.py) column ORDER:
# id, state_code, ..., pin_code — deliberately different from staging's
# order, so the swap relies on explicit column mapping, not SELECT *.
_LIVE_DDL = """
    CREATE TABLE public.pincode_locations (
        id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
        state_code INTEGER NOT NULL,
        district_code INTEGER NOT NULL,
        subdistrict_code INTEGER NOT NULL,
        village_code INTEGER NOT NULL,
        state VARCHAR(100) NOT NULL,
        district VARCHAR(100) NOT NULL,
        mandal VARCHAR(100) NOT NULL,
        village VARCHAR(200) NOT NULL,
        pin_code VARCHAR(6) NOT NULL,
        source VARCHAR(20) NOT NULL DEFAULT 'lgd',
        imported_at TIMESTAMPTZ NOT NULL DEFAULT now(),
        CONSTRAINT uq_pincode_location_5key UNIQUE
            (state_code, district_code, subdistrict_code, village_code, pin_code),
        CONSTRAINT ck_live_pin_code_strict
            CHECK (pin_code ~ '^[1-9][0-9]{5}$')
    )
"""

_LIVE_GRANT = (
    "GRANT SELECT, INSERT, UPDATE, DELETE ON public.pincode_locations "
    "TO anon, authenticated"
)

_SAMPLE_ROWS = [
    # (pin, state, district, mandal, village, s_code, d_code, sd_code, v_code)
    ("524308", "Andhra Pradesh", "Nellore", "Atmakur", "Vasili", 31, 24, 1674, 1),
    ("524201", "Andhra Pradesh", "Nellore", "Atmakur", "Kavali", 31, 24, 1674, 2),
    ("590001", "Karnataka", "Belagavi", "Belagavi", "Belagavi", 29, 1, 189, 1),
]


@pytest.fixture
def pg(pg_test_db: str) -> psycopg2.extensions.connection:
    """Fresh empty schema per test in the disposable DB.

    Configures Supabase-like default privileges: any table created by the
    current role in schema public automatically receives SELECT/INSERT/
    UPDATE/DELETE/TRUNCATE grants for `anon` and `authenticated` (this is
    exactly what Supabase applies at CREATE TIME).
    """
    conn = psycopg2.connect(pg_test_db)
    conn.autocommit = True
    cur = conn.cursor()
    cur.execute("DROP SCHEMA public CASCADE")
    cur.execute("CREATE SCHEMA public")
    cur.execute(
        "ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public "
        "GRANT ALL ON TABLES "
        "TO anon, authenticated, service_role"
    )
    cur.execute(_LOCK_DDL)
    cur.execute(_LIVE_DDL)
    cur.execute(_LIVE_GRANT)
    conn.autocommit = False
    cur.close()
    yield conn
    conn.close()


def _seed_live(conn, rows: list[tuple] | None = None) -> int:
    cur = conn.cursor()
    for r in (rows or _SAMPLE_ROWS):
        cur.execute(
            "INSERT INTO public.pincode_locations "
            "(pin_code, state, district, mandal, village, state_code, "
            " district_code, subdistrict_code, village_code) "
            "VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)",
            r,
        )
    conn.commit()
    cur.close()
    return len(rows or _SAMPLE_ROWS)


def _rows_to_bulk(rows: list[tuple]) -> list[dict]:
    """Convert sample tuples to the dict shape _bulk_insert_staging expects."""
    out = []
    for r in rows:
        out.append({
            "stateCode": str(r[5]),
            "districtCode": str(r[6]),
            "subdistrictCode": str(r[7]),
            "villageCode": str(r[8]),
            "stateNameEnglish": r[1],
            "districtNameEnglish": r[2],
            "subdistrictNameEnglish": r[3],
            "villageNameEnglish": r[4],
            "pincode": r[0],
        })
    return out


def _count(conn, table: str) -> int:
    cur = conn.cursor()
    cur.execute("SELECT COUNT(*) FROM {}".format(table))
    n = cur.fetchone()[0]
    cur.close()
    return n


def _staging_exists(conn) -> bool:
    cur = conn.cursor()
    cur.execute("SELECT to_regclass('{}') IS NOT NULL".format(STAGING_Q))
    ok = cur.fetchone()[0]
    cur.close()
    return ok


# ----------------------------------------------------------------------
# 1. Failed storage-check SQL followed by successful transaction recovery
# ----------------------------------------------------------------------

def test_failed_storage_check_recovers_main_transaction(pg, pg_url):
    """Mirrors the production failure: storage check fails, but the main
    transaction must remain usable (staging creation must succeed)."""
    _acquire_lock(pg, False)

    # Force the storage check's first query to fail: the live table is
    # missing, so 'pincode_locations'::regclass raises 42P01.
    cur = pg.cursor()
    cur.execute("DROP TABLE public.pincode_locations")
    pg.commit()
    cur.close()

    verified = _storage_headroom_check(pg, 1.0, url=pg_url)
    assert verified is False

    # The main connection/transaction must have survived.
    cur = pg.cursor()
    cur.execute("SELECT 1")
    assert cur.fetchone()[0] == 1
    cur.close()

    # Staging creation must now succeed on the same connection.
    _create_staging_table(pg)
    assert _staging_exists(pg)


# ----------------------------------------------------------------------
# 2. Successful staging creation after optional-check recovery
# ----------------------------------------------------------------------

def test_staging_creation_after_optional_check_recovery(pg, pg_url):
    _acquire_lock(pg, False)
    cur = pg.cursor()
    cur.execute("DROP TABLE public.pincode_locations")
    pg.commit()
    cur.close()

    assert _storage_headroom_check(pg, 1.0, url=pg_url) is False

    _create_staging_table(pg)
    assert _staging_exists(pg)

    # Re-creating staging (a failed earlier run) is also safe.
    _create_staging_table(pg)
    assert _staging_exists(pg)


# ----------------------------------------------------------------------
# 3. Import lock ownership preserved during recovery
# ----------------------------------------------------------------------

def test_import_lock_ownership_preserved_during_recovery(pg, pg_url):
    assert _acquire_lock(pg, False) is True
    my_pid = os.getpid()

    cur = pg.cursor()
    cur.execute("DROP TABLE public.pincode_locations")
    pg.commit()
    cur.close()

    assert _storage_headroom_check(pg, 1.0, url=pg_url) is False

    cur = pg.cursor()
    cur.execute("SELECT pid FROM {} WHERE id = 1".format(LOCK_Q))
    assert cur.fetchone()[0] == my_pid
    cur.close()

    _release_lock(pg)
    assert _count(pg, LOCK_Q) == 0


# ----------------------------------------------------------------------
# 4. Concurrent import rejected
# ----------------------------------------------------------------------

def test_concurrent_import_rejected(pg):
    # Spawn a real, live process to simulate another active importer.
    dummy = subprocess.Popen(
        [sys.executable, "-c", "import time; time.sleep(30)"]
    )
    try:
        cur = pg.cursor()
        cur.execute(
            "INSERT INTO {} (id, pid, started_at, hostname) "
            "VALUES (1, %s, now(), 'dummy')".format(LOCK_Q),
            (dummy.pid,),
        )
        pg.commit()
        cur.close()

        with pytest.raises(SystemExit, match="Import already in progress"):
            _acquire_lock(pg, False)
    finally:
        dummy.kill()
        dummy.wait()
        cur = pg.cursor()
        cur.execute("DELETE FROM {} WHERE id = 1".format(LOCK_Q))
        pg.commit()
        cur.close()


# ----------------------------------------------------------------------
# 5. Failed import preserves existing target records
# ----------------------------------------------------------------------

def test_failed_import_preserves_existing_target_records(pg):
    _seed_live(pg)  # 3 existing production records
    _acquire_lock(pg, False)
    _create_staging_table(pg)

    _bulk_insert_staging(pg, _rows_to_bulk(_SAMPLE_ROWS))

    # Inject a bad PIN into staging so the final swap violates the live
    # table's strict CHECK at INSERT time.
    cur = pg.cursor()
    cur.execute(
        "INSERT INTO {} (pin_code, state, district, mandal, village, "
        " state_code, district_code, subdistrict_code, village_code, source) "
        "VALUES ('12345','X','Y','Z','W',1,2,3,4,'lgd')".format(STAGING_Q)
    )
    pg.commit()
    cur.close()

    with pytest.raises(SystemExit, match="Atomic swap failed"):
        _finalize_import(pg, dry_run=False)

    # Live records untouched, no partial import.
    assert _count(pg, LIVE_Q) == 3
    cur = pg.cursor()
    cur.execute(
        "SELECT pin_code FROM {} ORDER BY pin_code".format(LIVE_Q)
    )
    assert [r[0] for r in cur.fetchall()] == ["524201", "524308", "590001"]
    cur.close()


# ----------------------------------------------------------------------
# 6. Successful atomic import
# ----------------------------------------------------------------------

def test_successful_atomic_import(pg, pg_url):
    assert _acquire_lock(pg, False) is True
    assert _storage_headroom_check(pg, 1.0, url=pg_url) is True

    _create_staging_table(pg)
    inserted = _bulk_insert_staging(pg, _rows_to_bulk(_SAMPLE_ROWS))
    assert inserted == 3

    _finalize_import(pg, dry_run=False)

    assert _count(pg, LIVE_Q) == 3
    # Staging cleaned up afterwards.
    _drop_staging(pg)
    assert not _staging_exists(pg)

    _release_lock(pg)
    assert _count(pg, LOCK_Q) == 0


# ----------------------------------------------------------------------
# 7. Safe cleanup of importer-owned staging tables
# ----------------------------------------------------------------------

def test_safe_cleanup_of_importer_owned_staging(pg):
    _acquire_lock(pg, False)
    _create_staging_table(pg)

    # Re-running the importer must tolerate and replace its own staging.
    _create_staging_table(pg)
    assert _staging_exists(pg)

    # A staging table owned by a DIFFERENT role must never be removed.
    cur = pg.cursor()
    try:
        cur.execute("GRANT CREATE ON SCHEMA public TO itest_alice")
        pg.commit()
        cur.execute("DROP TABLE IF EXISTS public.pincode_locations_staging")
        pg.commit()
        cur.execute("SET ROLE itest_alice")
        cur.execute(
            "CREATE TABLE public.pincode_locations_staging (id int)"
        )
        cur.execute("RESET ROLE")
        pg.commit()
    except psycopg2.Error:
        pytest.skip("cannot create foreign-owned staging table (no privileges)")
    finally:
        cur.close()

    with pytest.raises(SystemExit, match="owned by another role"):
        _create_staging_table(pg)

    # Still there, untouched.
    assert _staging_exists(pg)


# ----------------------------------------------------------------------
# 8. RLS and grants preserved
# ----------------------------------------------------------------------

def test_rls_and_grants_preserved(pg):
    _create_staging_table(pg)

    cur = pg.cursor()

    # Staging: RLS enabled and no grants left (anon/authenticated/
    # service_role cannot see staging data).
    cur.execute(
        "SELECT relrowsecurity FROM pg_class WHERE oid = '{}'::regclass"
        .format(STAGING_Q)
    )
    assert cur.fetchone()[0] is True

    # No non-owner grantee may exist (the owner's implicit self-grant is
    # the only ACL entry).
    cur.execute(
        "SELECT count(*) FROM aclexplode("
        " (SELECT relacl FROM pg_class WHERE oid = '{}'::regclass)) "
        "WHERE grantee <> "
        " (SELECT oid FROM pg_roles WHERE rolname = current_user)"
        .format(STAGING_Q)
    )
    assert cur.fetchone()[0] == 0

    for role in _APP_ROLES + ("public",):
        cur.execute(
            "SELECT has_table_privilege(%s, %s, 'SELECT')",
            (role, STAGING_Q),
        )
        assert cur.fetchone()[0] is False, "{} can still SELECT staging".format(role)

    # Live table: RLS state and grants untouched by staging lifecycle.
    cur.execute(
        "SELECT has_table_privilege('anon', '{}', 'SELECT, INSERT')"
        .format(LIVE_Q)
    )
    assert cur.fetchone()[0] is True

    cur.execute(
        "SELECT count(*) FROM aclexplode("
        " (SELECT relacl FROM pg_class WHERE oid = '{}'::regclass))"
        .format(LIVE_Q)
    )
    assert cur.fetchone()[0] >= 1

    cur.close()
    _drop_staging(pg)


# ----------------------------------------------------------------------
# 9. Credential-safe error handling
# ----------------------------------------------------------------------

def test_credential_safe_error_handling(pg):
    secret = "supersecret-password"
    url = "postgresql://dbuser:{}@localhost:5432/postgres".format(secret)
    redacted = _redact_url_for_display(url)
    assert secret not in redacted
    assert "dbuser" not in redacted

    # An import failure must surface SQLSTATE but never connection secrets.
    _seed_live(pg)
    _acquire_lock(pg, False)
    _create_staging_table(pg)
    _bulk_insert_staging(pg, _rows_to_bulk(_SAMPLE_ROWS))

    cur = pg.cursor()
    cur.execute(
        "INSERT INTO {} (pin_code, state, district, mandal, village, "
        " state_code, district_code, subdistrict_code, village_code, source) "
        "VALUES ('12345','X','Y','Z','W',1,2,3,4,'lgd')".format(STAGING_Q)
    )
    pg.commit()
    cur.close()

    with pytest.raises(SystemExit) as excinfo:
        _finalize_import(pg, dry_run=False)
    msg = str(excinfo.value)
    assert "SQLSTATE" in msg
    assert secret not in msg
    assert "dbuser" not in msg


# ----------------------------------------------------------------------
# 10. Repeated import is idempotent
# ----------------------------------------------------------------------

def test_repeated_import_idempotent(pg, pg_url):
    rows = _rows_to_bulk(_SAMPLE_ROWS)

    for _ in range(2):
        _acquire_lock(pg, False)
        assert _storage_headroom_check(pg, 1.0, url=pg_url) is True
        _create_staging_table(pg)
        _bulk_insert_staging(pg, rows)
        _finalize_import(pg, dry_run=False)
        _drop_staging(pg)
        _release_lock(pg)

        assert _count(pg, LIVE_Q) == 3
        assert not _staging_exists(pg)
        assert _count(pg, LOCK_Q) == 0

    # No leftover staging/lock state across runs.
    cur = pg.cursor()
    cur.execute(
        "SELECT count(*) FROM (SELECT DISTINCT state_code, district_code, "
        " subdistrict_code, village_code, pin_code FROM {} ) d".format(LIVE_Q)
    )
    assert cur.fetchone()[0] == 3
    cur.close()


# ----------------------------------------------------------------------
# 11. Storage-check connection authentication (credential handling)
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 12. Supabase default privileges cannot leak into staging
# ----------------------------------------------------------------------

_APP_ROLES = ("anon", "authenticated", "service_role")
_ALL_PRIVS = ("SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE",
              "REFERENCES", "TRIGGER", "MAINTAIN")


def test_staging_fully_revokes_default_privileges(pg):
    """Reproduces Supabase: default privileges grant anon/authenticated/
    service_role ALL (including MAINTAIN) on newly created tables. Staging
    must revoke every one of them for every role."""
    cur = pg.cursor()

    # Proof the reproduction is real: a raw table created under the same
    # default privileges DOES receive the full 8-privilege ACL for all
    # three roles (the exact production failure).
    cur.execute("CREATE TABLE public.probe_tbl (id int)")
    pg.commit()
    for role in _APP_ROLES:
        for priv in _ALL_PRIVS:
            cur.execute(
                "SELECT has_table_privilege(%s, 'public.probe_tbl', %s)",
                (role, priv),
            )
            assert cur.fetchone()[0] is True, \
                "probe missing {}/{}".format(role, priv)
    cur.execute("DROP TABLE public.probe_tbl")
    pg.commit()

    # Staging: every one of those privileges must be revoked.
    _create_staging_table(pg)
    for role in _APP_ROLES + ("public",):
        for priv in _ALL_PRIVS:
            cur.execute(
                "SELECT has_table_privilege(%s, %s, %s)",
                (role, STAGING_Q, priv),
            )
            assert cur.fetchone()[0] is False, \
                "{} still has {} on staging".format(role, priv)

    # Staging is ALWAYS created with security in the SAME transaction — a
    # later statement cannot undo it.
    cur.execute(
        "SELECT relrowsecurity FROM pg_class WHERE oid = %s::regclass",
        (STAGING_Q,),
    )
    assert cur.fetchone()[0] is True
    cur.close()


def test_service_role_bypass_rls_has_no_effective_staging_privileges(pg):
    """service_role's BYPASSRLS is confirmed, yet it must have zero
    effective privileges on staging — revocation is the sole control."""
    cur = pg.cursor()
    cur.execute("SELECT rolbypassrls FROM pg_roles WHERE rolname = 'service_role'")
    assert cur.fetchone()[0] is True, "fixture: service_role must have BYPASSRLS"

    _create_staging_table(pg)
    for priv in _ALL_PRIVS:
        cur.execute(
            "SELECT has_table_privilege('service_role', %s, %s)",
            (STAGING_Q, priv),
        )
        assert cur.fetchone()[0] is False, \
            "service_role still has {} on staging".format(priv)
    cur.close()


def test_postgres_owner_retains_access(pg):
    """Ownership is preserved: the postgres owner can still insert/select
    on staging (its implicit owner grant is the only ACL entry)."""
    _create_staging_table(pg)
    cur = pg.cursor()
    cur.execute(
        "INSERT INTO {} (pin_code, state, district, mandal, village, "
        " state_code, district_code, subdistrict_code, village_code, source) "
        "VALUES ('524308','Andhra Pradesh','Nellore','Atmakur','Vasili',"
        " 31,24,1674,1,'lgd')".format(STAGING_Q)
    )
    pg.commit()
    cur.execute("SELECT COUNT(*) FROM {}".format(STAGING_Q))
    assert cur.fetchone()[0] == 1
    cur.close()


def test_verify_staging_security_reports_residual_grants(pg, capsys):
    """If unexpected grants remain, _verify_staging_security must list
    sanitized role names and privilege types and return False."""
    _create_staging_table(pg)
    cur = pg.cursor()
    cur.execute(
        "GRANT SELECT, INSERT ON {} TO anon".format(STAGING_Q)
    )
    pg.commit()
    cur.close()

    assert _verify_staging_security(pg) is False
    out = capsys.readouterr().out
    assert "anon" in out
    assert "SELECT" in out
    assert "INSECURE" in out


def test_failed_import_leaves_staging_secure(pg):
    """A failed import (bad row at swap) must leave the staging table in
    place but fully locked down — never insecure."""
    _acquire_lock(pg, False)
    _create_staging_table(pg)
    _bulk_insert_staging(pg, _rows_to_bulk(_SAMPLE_ROWS))

    cur = pg.cursor()
    cur.execute(
        "INSERT INTO {} (pin_code, state, district, mandal, village, "
        " state_code, district_code, subdistrict_code, village_code, source) "
        "VALUES ('12345','X','Y','Z','W',1,2,3,4,'lgd')".format(STAGING_Q)
    )
    pg.commit()
    cur.close()

    with pytest.raises(SystemExit, match="Atomic swap failed"):
        _finalize_import(pg, dry_run=False)

    # Leftover staging: locked down for every application role.
    cur = pg.cursor()
    cur.execute(
        "SELECT relrowsecurity FROM pg_class WHERE oid = %s::regclass",
        (STAGING_Q,),
    )
    assert cur.fetchone()[0] is True
    cur.execute("SELECT count(*) FROM {}".format(STAGING_Q))
    assert cur.fetchone()[0] == 4
    for role in _APP_ROLES + ("public",):
        for priv in _ALL_PRIVS:
            cur.execute(
                "SELECT has_table_privilege(%s, %s, %s)",
                (role, STAGING_Q, priv),
            )
            assert cur.fetchone()[0] is False
    cur.close()


def test_retry_after_failure_succeeds(pg, pg_url):
    """After a failed import leaves a secure staging table behind, a retry
    drops and replaces it, then completes the import."""
    # First attempt fails.
    _acquire_lock(pg, False)
    _create_staging_table(pg)
    _bulk_insert_staging(pg, _rows_to_bulk(_SAMPLE_ROWS))
    cur = pg.cursor()
    cur.execute(
        "INSERT INTO {} (pin_code, state, district, mandal, village, "
        " state_code, district_code, subdistrict_code, village_code, source) "
        "VALUES ('12345','X','Y','Z','W',1,2,3,4,'lgd')".format(STAGING_Q)
    )
    pg.commit()
    cur.close()
    with pytest.raises(SystemExit, match="Atomic swap failed"):
        _finalize_import(pg, dry_run=False)
    _release_lock(pg)

    # Retry: full lifecycle succeeds.
    _acquire_lock(pg, False)
    assert _storage_headroom_check(pg, 1.0, url=pg_url) is True
    _create_staging_table(pg)
    _bulk_insert_staging(pg, _rows_to_bulk(_SAMPLE_ROWS))
    _finalize_import(pg, dry_run=False)
    _drop_staging(pg)
    _release_lock(pg)

    assert _count(pg, LIVE_Q) == 3
    assert not _staging_exists(pg)
    assert _count(pg, LOCK_Q) == 0


def test_storage_check_credential_handling(pg, pg_url):
    """psycopg2 exposes connection password in conn.info.password, so the
    separate storage-check connection can authenticate without an explicit
    URL when conn.info.password is available."""
    params = pg.get_dsn_parameters()
    assert "password" not in params
    assert "password=xxx" in pg.dsn or "password=" not in pg.dsn
    assert getattr(getattr(pg, "info", None), "password", None)

    # conn.info.password IS available, so the connection can authenticate
    # without an explicit URL.
    assert _storage_headroom_check(pg, 1.0) is True

    # With the explicit operator-supplied URL it verifies successfully.
    assert _storage_headroom_check(pg, 1.0, url=pg_url) is True


@pytest.fixture
def scram_role(pg, pg_test_db):
    """A disposable LOGIN role with a runtime-generated special-character
    password on the SCRAM-enforcing test cluster."""
    role = "lgd_scram_" + uuid.uuid4().hex[:10]
    password = "Pw" + secrets.token_urlsafe(18) + "/@:%#?&+=!~"
    dbname = make_url(pg_test_db).database

    admin = connect_admin()
    admin.autocommit = True
    cur = admin.cursor()
    try:
        cur.execute(
            sql.SQL("CREATE ROLE {} LOGIN PASSWORD %s").format(
                sql.Identifier(role)
            ),
            (password,),
        )
        cur.execute(
            sql.SQL("GRANT CONNECT ON DATABASE {} TO {}").format(
                sql.Identifier(dbname), sql.Identifier(role)
            )
        )
    finally:
        cur.close()
        admin.close()

    role_conn = psycopg2.connect(pg_test_db)
    role_conn.autocommit = True
    cur = role_conn.cursor()
    try:
        cur.execute(
            sql.SQL("GRANT USAGE ON SCHEMA public TO {}").format(
                sql.Identifier(role)
            )
        )
    finally:
        cur.close()
        role_conn.close()

    try:
        yield role, password
    finally:
        role_conn = psycopg2.connect(pg_test_db)
        role_conn.autocommit = True
        cur = role_conn.cursor()
        try:
            cur.execute(
                sql.SQL("DROP OWNED BY {}").format(sql.Identifier(role))
            )
        finally:
            cur.close()
            role_conn.close()

        admin = connect_admin()
        admin.autocommit = True
        cur = admin.cursor()
        try:
            cur.execute(
                sql.SQL("REVOKE ALL ON DATABASE {} FROM {}").format(
                    sql.Identifier(dbname), sql.Identifier(role)
                )
            )
            cur.execute(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE usename = %s AND pid <> pg_backend_pid()",
                (role,),
            )
            cur.execute(
                sql.SQL("DROP ROLE IF EXISTS {}").format(sql.Identifier(role))
            )
        finally:
            cur.close()
            admin.close()


def _isolate_password_env(monkeypatch, tmp_path) -> None:
    """Remove all sources of implicit libpq password lookup."""
    for name in ("PGPASSWORD", "PGPASSFILE", "PGSERVICE", "PGSERVICEFILE"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv(
        "PGPASSFILE", str(tmp_path / "no-such-pgpass.conf")
    )


def _assert_main_transaction_usable(pg) -> None:
    cur = pg.cursor()
    try:
        cur.execute("SELECT 1")
        assert cur.fetchone()[0] == 1
    finally:
        cur.close()


def test_scram_explicit_and_conn_password_authentication(
    pg, pg_test_db, scram_role, capsys
):
    """Correct SCRAM credentials work both via explicit URL and via the
    main connection's conn.info.password fallback."""
    role, password = scram_role
    role_url = url_with_credentials(pg_test_db, role, password)

    # Explicit operator URL (plain and SQLAlchemy-style driver suffix).
    assert _storage_headroom_check(pg, 1.0, url=role_url) is True
    assert (
        _storage_headroom_check(
            pg,
            1.0,
            url=role_url.replace(
                "postgresql://", "postgresql+psycopg://", 1
            ),
        )
        is True
    )

    conn = psycopg2.connect(role_url)
    try:
        params = conn.get_dsn_parameters()
        assert "password" not in params
        assert "password=xxx" in conn.dsn
        assert conn.info.password == password
        assert _storage_headroom_check(conn, 1.0) is True
    finally:
        conn.close()

    out = capsys.readouterr().out
    assert "Could not open storage-check connection" not in out
    assert password not in out
    assert role not in out


def test_scram_wrong_password_rejected_without_transaction_damage(
    pg, pg_test_db, scram_role, capsys
):
    role, password = scram_role
    wrong_password = "Wrong-" + secrets.token_urlsafe(16)
    wrong_url = url_with_credentials(pg_test_db, role, wrong_password)

    assert _storage_headroom_check(pg, 1.0, url=wrong_url) is False

    out = capsys.readouterr().out
    assert "SQLSTATE" in out
    assert wrong_password not in out
    assert password not in out
    assert role not in out
    _assert_main_transaction_usable(pg)


def test_scram_missing_password_rejected_without_env_fallback(
    pg, pg_test_db, scram_role, monkeypatch, tmp_path, capsys
):
    role, password = scram_role
    _isolate_password_env(monkeypatch, tmp_path)
    no_password_url = url_with_credentials(pg_test_db, role, None)

    # Genuine server-side rejection: no live password source is available.
    with pytest.raises(psycopg2.OperationalError) as excinfo:
        psycopg2.connect(no_password_url)
    error_text = str(excinfo.value)
    assert "password" in error_text.lower()
    assert password not in error_text

    assert _storage_headroom_check(pg, 1.0, url=no_password_url) is False

    out = capsys.readouterr().out
    assert "SQLSTATE" in out
    assert "Could not open storage-check connection" in out
    assert password not in out
    assert role not in out
    _assert_main_transaction_usable(pg)


def test_scram_special_character_password_and_redaction(
    pg, pg_test_db, scram_role
):
    role, password = scram_role
    assert any(ch in password for ch in "/@:%#?&+=!~")
    role_url = url_with_credentials(pg_test_db, role, password)
    dbname = make_url(pg_test_db).database

    assert _storage_headroom_check(pg, 1.0, url=role_url) is True
    assert (
        _storage_headroom_check(
            pg, 1.0, url=url_with_db(role_url, dbname)
        )
        is True
    )

    redacted = _redact_url_for_display(role_url)
    assert password not in redacted
    assert role not in redacted
    assert "://" not in redacted
    assert "@" not in redacted
