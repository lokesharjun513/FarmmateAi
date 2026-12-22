"""
Targeted tests for scripts/backfill_farm_timezones.py.

Tests cover:
  • Production mode environment guards (--production requires
    APP_ENV=production + DATABASE_URL explicitly in os.environ).
  • Local mode rejects Supabase hosts; production mode permits them
    only with full authorization.
  • Backfill logic against a disposable PostgreSQL database.
  • Only farms with timezone IS NULL are updated.
  • Existing non-NULL timezones (valid or invalid) remain unchanged
    and are reported separately.
  • Idempotency: re-running produces the same result.
  • Invalid/missing coordinates are skipped and reported.
  • Dry-run does not persist changes; execute commits atomically.
  • Production dry-run uses an actual read-only transaction.
  • No hardcoded timezone fallback (Asia/Kolkata or otherwise).
"""

from __future__ import annotations

import importlib
import os
import sys
import uuid
from unittest.mock import patch

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

from app.database.base import Base
from tests.pg_test_support import admin_test_url, connect_admin, url_with_db

# ----------------------------------------------------------------------
# Minimal settings required for Settings() construction
# ----------------------------------------------------------------------

_REQUIRED_SETTINGS = {
    "JWT_SECRET_KEY": "test-jwt-secret",
    "AI_API_URL": "https://ai.example.test/v1",
    "AI_API_KEY": "test-api-key",
    "AI_MODEL": "test-model",
    "SMTP_HOST": "localhost",
    "SMTP_PORT": "2525",
    "SMTP_USER": "test",
    "SMTP_PASS": "test",
    "SMTP_FROM": "test@localhost.local",
    "EMAIL_PROVIDER": "smtp",
}

_TEST_DB_URL = "postgresql+psycopg://user:pass@localhost:5432/test_db"
_SUPABASE_DB_URL = (
    "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
    "pooler.supabase.com:5432/postgres"
)


def _reload_backfill_module():
    """Reload the backfill module so it picks up current os.environ."""
    import scripts.backfill_farm_timezones as bt
    importlib.reload(bt)
    return bt


# ======================================================================
# Production environment guard tests (unit, no DB connection)
# ======================================================================


def test_production_requires_app_env_production(monkeypatch):
    """--production requires APP_ENV=production in raw os.environ."""
    monkeypatch.delenv("APP_ENV", raising=False)
    monkeypatch.setenv("DATABASE_URL", _TEST_DB_URL)

    bt = _reload_backfill_module()

    with pytest.raises(SystemExit) as exc_info:
        bt._verify_environment(production=True)
    assert exc_info.value.code == 1


def test_production_requires_database_url(monkeypatch):
    """--production requires DATABASE_URL explicitly in os.environ."""
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.delenv("DATABASE_URL", raising=False)

    bt = _reload_backfill_module()

    with pytest.raises(SystemExit) as exc_info:
        bt._verify_environment(production=True)
    assert exc_info.value.code == 1


def test_production_accepts_complete_config(monkeypatch):
    """--production accepts when APP_ENV=production and DATABASE_URL are set."""
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.setenv("DATABASE_URL", _TEST_DB_URL)

    bt = _reload_backfill_module()

    bt._verify_environment(production=True)


def test_production_accepts_supabase_host_with_full_authorization(monkeypatch):
    """
    Contradiction 1: Supabase host is permitted when ALL production
    authorization conditions are satisfied.
    """
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.setenv("DATABASE_URL", _SUPABASE_DB_URL)

    bt = _reload_backfill_module()

    bt._verify_environment(production=True)


def test_local_mode_rejects_supabase_host(monkeypatch):
    """Local mode (no --production) rejects Supabase hosts in DATABASE_URL."""
    monkeypatch.setenv("APP_ENV", "test")
    monkeypatch.setenv("DATABASE_URL", _SUPABASE_DB_URL)

    bt = _reload_backfill_module()

    with pytest.raises(SystemExit) as exc_info:
        bt._verify_environment(production=False)
    assert exc_info.value.code == 1


def test_production_without_authorization_rejects_supabase(monkeypatch):
    """Production flag alone without APP_ENV=production still rejects Supabase."""
    monkeypatch.delenv("APP_ENV", raising=False)
    monkeypatch.setenv("DATABASE_URL", _SUPABASE_DB_URL)

    bt = _reload_backfill_module()

    with pytest.raises(SystemExit) as exc_info:
        bt._verify_environment(production=True)
    assert exc_info.value.code == 1


def test_local_mode_warns_when_app_env_not_test(monkeypatch, caplog):
    """Local mode warns but proceeds when APP_ENV is not 'test'."""
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("DATABASE_URL", _TEST_DB_URL)

    bt = _reload_backfill_module()

    with caplog.at_level("WARNING"):
        bt._verify_environment(production=False)

    assert "APP_ENV=" in caplog.text
    assert "expected 'test'" in caplog.text


# ======================================================================
# Integration tests against disposable PostgreSQL database
# ======================================================================


@pytest.fixture(scope="session")
def pg_test_db_url() -> str:
    """Create a disposable database; never use the persistent acceptance DB."""
    raw = os.environ.get("TEST_PG_URL", "").strip()
    if not raw:
        pytest.skip("TEST_PG_URL not set - skipping PostgreSQL integration tests")

    from sqlalchemy.engine import make_url

    parsed = make_url(raw)
    if (parsed.database or "") == "farmate_test_db":
        pytest.fail("TEST_PG_URL must not target the persistent farmate_test_db")

    dbname = "bf_itest_" + uuid.uuid4().hex[:8]
    admin = connect_admin()
    admin.autocommit = True
    try:
        with admin.cursor() as cur:
            cur.execute(f'CREATE DATABASE "{dbname}"')
    finally:
        admin.close()

    url = url_with_db(admin_test_url(), dbname)
    try:
        yield url
    finally:
        admin = connect_admin()
        admin.autocommit = True
        try:
            with admin.cursor() as cur:
                cur.execute(
                    "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                    "WHERE datname = %s AND pid <> pg_backend_pid()",
                    (dbname,),
                )
                cur.execute(f'DROP DATABASE IF EXISTS "{dbname}"')
        finally:
            admin.close()


@pytest.fixture
def disposable_schema(pg_test_db_url):
    """
    Create a unique disposable schema in a disposable PostgreSQL database.

    Yields (session, engine, schema_name, connection). The schema is
    dropped after the test, leaving no trace.
    """
    engine = create_engine(pg_test_db_url)
    connection = engine.connect()
    transaction = connection.begin()

    schema_name = f"test_bf_{uuid.uuid4().hex[:8]}"
    connection.execute(text(f'CREATE SCHEMA "{schema_name}"'))
    connection.execute(text(f'SET search_path TO "{schema_name}", public'))

    import app.database.models  # noqa: F401
    Base.metadata.create_all(bind=connection)

    session = Session(bind=connection)
    yield session, engine, schema_name, connection

    session.close()
    transaction.rollback()
    connection.execute(text(f'DROP SCHEMA IF EXISTS "{schema_name}" CASCADE'))
    connection.close()
    engine.dispose()


@pytest.fixture(scope="session")
def revision_db_url(pg_test_db_url):
    """Disposable DB with a deterministic Alembic revision row."""
    engine = create_engine(pg_test_db_url)
    with engine.begin() as conn:
        conn.execute(
            text(
                "CREATE TABLE alembic_version "
                "(version_num VARCHAR(32) NOT NULL)"
            )
        )
        conn.execute(
            text(
                "INSERT INTO alembic_version (version_num) "
                "VALUES ('c4d5e6f6a7b8')"
            )
        )
    engine.dispose()
    return pg_test_db_url


def _create_farmer(session, farmer_id=None):
    """Create User + Farmer and return the Farmer."""
    from app.modules.farmer.models import Farmer
    from app.modules.identity.models import User

    user_id = uuid.uuid4()
    user = User(
        id=user_id,
        full_name="Test Farmer",
        mobile=f"98765432{uuid.uuid4().hex[:2]}",
        email=f"farmer{uuid.uuid4().hex[:8]}@example.com",
        password_hash="hash",
        is_active=True,
    )
    session.add(user)
    session.flush()

    farmer = Farmer(
        id=farmer_id or uuid.uuid4(),
        user_id=user_id,
        preferred_language="English",
        profile_completion=0,
        onboarding_completed=False,
    )
    session.add(farmer)
    session.flush()
    return farmer


def _create_farm(session, farmer, farm_id, name, lat, lng, tz=None):
    """Create and return a Farm in the session."""
    from app.modules.farm.models import Farm

    farm = Farm(
        id=farm_id,
        farmer_id=farmer.id,
        farm_name=name,
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Atmakur",
        village="Test Village",
        latitude=lat,
        longitude=lng,
        timezone=tz,
        land_area=2.0,
        land_unit="Acres",
        is_primary=True,
    )
    session.add(farm)
    session.flush()
    return farm


def _patch_sessionlocal(session):
    """Patch app.database.session.SessionLocal to return the given session."""
    import app.database.session as session_module

    original = session_module.SessionLocal

    def factory():
        return session

    session_module.SessionLocal = factory
    return original


def test_backfill_updates_only_null_timezone_farms(disposable_schema):
    """
    Contradiction 2: Only farms with timezone IS NULL are updated.
    Existing non-NULL timezones (valid or invalid) remain unchanged
    and are reported separately.
    """
    session, _engine, _schema_name, _connection = disposable_schema

    # The latitude/longitude range checks exist only on the ORM model;
    # the migrated production schema never created them, so legacy rows
    # may hold out-of-range coordinates. Drop it here to exercise the
    # backfill's unresolved-coordinate failure path.
    _connection.execute(
        text("ALTER TABLE farms DROP CONSTRAINT IF EXISTS ck_farm_latitude_valid")
    )

    bt = _reload_backfill_module()
    original_sl = _patch_sessionlocal(session)

    try:
        farmer = _create_farmer(session)

        # Farm 1: NULL timezone, valid coordinates -> should be updated
        farm1 = _create_farm(
            session, farmer, uuid.uuid4(), "Farm One", 14.9167, 79.9944, tz=None
        )
        # Farm 2: valid non-NULL timezone -> skipped (already_set)
        farm2 = _create_farm(
            session, farmer, uuid.uuid4(), "Farm Two", 40.7128, -74.0060,
            tz="America/New_York",
        )
        # Farm 3: invalid non-NULL timezone -> skipped (invalid_timezone), UNCHANGED
        farm3 = _create_farm(
            session, farmer, uuid.uuid4(), "Farm Three", 14.9167, 79.9944,
            tz="Not/A/Timezone",
        )
        # Farm 4: NULL timezone, no coordinates -> skipped
        farm4 = _create_farm(
            session, farmer, uuid.uuid4(), "Farm Four", None, None, tz=None
        )
        # Farm 5: NULL timezone, invalid coordinates -> failed
        farm5 = _create_farm(
            session, farmer, uuid.uuid4(), "Farm Five", 90.1, 0.0, tz=None
        )

        session.commit()

        result = bt.backfill_farm_timezones(dry_run=False)

        # Verify counts
        assert result["total"] == 5
        assert result["resolved"] == 1  # only farm1
        assert result["skipped"] == 3  # farm2 (already_set), farm3 (invalid_timezone), farm4 (no_coordinates)
        assert result["failed"] == 1  # farm5 (invalid coords)

        # Verify farm1 was updated in DB
        from app.modules.farm.models import Farm
        updated_farm1 = session.get(Farm, farm1.id)
        assert updated_farm1.timezone == "Asia/Kolkata"

        # Verify farm2 unchanged (valid non-NULL)
        updated_farm2 = session.get(Farm, farm2.id)
        assert updated_farm2.timezone == "America/New_York"

        # Verify farm3 unchanged (invalid non-NULL - NOT overwritten!)
        updated_farm3 = session.get(Farm, farm3.id)
        assert updated_farm3.timezone == "Not/A/Timezone"

        # Verify farm3 reported as invalid_timezone
        assert str(farm3.id) in result["skipped_reasons"]
        assert result["skipped_reasons"][str(farm3.id)]["reason"] == "invalid_timezone"
        assert result["skipped_reasons"][str(farm3.id)]["detail"] == "Not/A/Timezone"

        # Verify farm4 unchanged (NULL)
        updated_farm4 = session.get(Farm, farm4.id)
        assert updated_farm4.timezone is None

        # Verify farm5 unchanged (NULL)
        updated_farm5 = session.get(Farm, farm5.id)
        assert updated_farm5.timezone is None
    finally:
        import app.database.session as session_module
        session_module.SessionLocal = original_sl


def test_backfill_is_idempotent(disposable_schema):
    """Re-running backfill produces the same result (no double-updates)."""
    session, _engine, _schema_name, _connection = disposable_schema

    bt = _reload_backfill_module()
    original_sl = _patch_sessionlocal(session)

    try:
        farmer = _create_farmer(session)

        farm = _create_farm(
            session, farmer, uuid.uuid4(), "Idempotent Farm", 14.9167, 79.9944,
            tz=None,
        )
        session.commit()

        # First run
        result1 = bt.backfill_farm_timezones(dry_run=False)
        assert result1["resolved"] == 1

        # Verify farm was updated
        from app.modules.farm.models import Farm
        updated = session.get(Farm, farm.id)
        assert updated.timezone == "Asia/Kolkata"

        # Second run — should skip (already_set)
        result2 = bt.backfill_farm_timezones(dry_run=False)
        assert result2["resolved"] == 0
        assert result2["skipped"] == 1
        assert result2["skipped_reasons"][str(farm.id)]["reason"] == "already_set"

        # Verify timezone unchanged
        updated2 = session.get(Farm, farm.id)
        assert updated2.timezone == "Asia/Kolkata"
    finally:
        import app.database.session as session_module
        session_module.SessionLocal = original_sl


def test_backfill_dry_run_read_only_transaction(disposable_schema):
    """
    Production dry-run uses an actual server-level read-only transaction:
    the script issues SET TRANSACTION READ ONLY, so any accidental write
    fails at the server instead of silently persisting.
    """
    session, _engine, _schema_name, _connection = disposable_schema

    bt = _reload_backfill_module()
    original_sl = _patch_sessionlocal(session)

    try:
        farmer = _create_farmer(session)

        farm = _create_farm(
            session, farmer, uuid.uuid4(), "Dry Run Farm", 14.9167, 79.9944,
            tz=None,
        )
        session.commit()

        # Spy on the SQL the session's connection executes, to prove the
        # script opens the dry-run transaction in read-only mode.
        conn = session.connection()
        real_exec = conn.exec_driver_sql
        executed_sql: list[str] = []

        def spied(sql, *args, **kwargs):
            executed_sql.append(str(sql))
            return real_exec(sql, *args, **kwargs)

        conn.exec_driver_sql = spied

        try:
            result = bt.backfill_farm_timezones(dry_run=True)
        finally:
            conn.exec_driver_sql = real_exec

        # Should report resolution but not persist
        assert result["resolved"] == 1
        assert result["dry_run"] is True

        # The dry-run session transaction was opened genuinely read-only.
        assert any("READ ONLY" in s for s in executed_sql), (
            f"expected SET TRANSACTION READ ONLY, executed: {executed_sql}"
        )

        # Verify farm unchanged in DB (read-only transaction)
        from app.modules.farm.models import Farm
        unchanged = session.get(Farm, farm.id)
        assert unchanged.timezone is None
    finally:
        import app.database.session as session_module
        session_module.SessionLocal = original_sl


def test_backfill_no_hardcoded_fallback(disposable_schema):
    """Unresolvable coordinates result in failure, not a hardcoded tz."""
    session, _engine, _schema_name, _connection = disposable_schema

    # See test_backfill_updates_only_null_timezone_farms: the range check
    # is ORM-only and absent from the migrated production schema.
    _connection.execute(
        text("ALTER TABLE farms DROP CONSTRAINT IF EXISTS ck_farm_latitude_valid")
    )

    bt = _reload_backfill_module()
    original_sl = _patch_sessionlocal(session)

    try:
        farmer = _create_farmer(session)

        # Invalid coordinates — timezonefinder returns None
        farm = _create_farm(
            session, farmer, uuid.uuid4(), "Ocean Farm", 90.1, 0.0, tz=None
        )
        session.commit()

        result = bt.backfill_farm_timezones(dry_run=False)

        assert result["failed"] == 1
        assert result["resolved"] == 0

        # Verify farm still has NULL timezone (no fallback applied)
        from app.modules.farm.models import Farm
        unchanged = session.get(Farm, farm.id)
        assert unchanged.timezone is None
    finally:
        import app.database.session as session_module
        session_module.SessionLocal = original_sl


def test_backfill_preserves_existing_farm_data(disposable_schema):
    """Backfill only updates the timezone column; all other fields preserved."""
    session, _engine, _schema_name, _connection = disposable_schema

    bt = _reload_backfill_module()
    original_sl = _patch_sessionlocal(session)

    try:
        farmer = _create_farmer(session)

        farm = _create_farm(
            session, farmer, uuid.uuid4(), "Preserve Farm", 14.9167, 79.9944,
            tz=None,
        )
        original_name = farm.farm_name
        original_state = farm.state
        original_district = farm.district
        original_land_area = farm.land_area
        original_lat = farm.latitude
        original_lng = farm.longitude

        session.commit()

        result = bt.backfill_farm_timezones(dry_run=False)
        assert result["resolved"] == 1

        # Verify only timezone changed
        from app.modules.farm.models import Farm
        updated = session.get(Farm, farm.id)
        assert updated.timezone == "Asia/Kolkata"
        assert updated.farm_name == original_name
        assert updated.state == original_state
        assert updated.district == original_district
        assert updated.land_area == original_land_area
        assert updated.latitude == original_lat
        assert updated.longitude == original_lng
    finally:
        import app.database.session as session_module
        session_module.SessionLocal = original_sl


# ======================================================================
# verify_alembic_revision tests
# ======================================================================


def test_verify_alembic_revision_matches_test_db(revision_db_url):
    """verify_alembic_revision returns True when DB revision matches expected."""
    bt = _reload_backfill_module()

    result = bt.verify_alembic_revision(revision_db_url, "c4d5e6f6a7b8")
    assert result is True


def test_verify_alembic_revision_rejects_wrong_revision(revision_db_url):
    """verify_alembic_revision returns False for a non-matching revision."""
    bt = _reload_backfill_module()

    result = bt.verify_alembic_revision(revision_db_url, "f8a7b6c5d4e3")
    assert result is False
