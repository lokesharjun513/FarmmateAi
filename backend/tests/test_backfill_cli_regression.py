"""
Subprocess-level CLI regression tests for the timezone backfill script.

Run the actual module entry point (`python -m scripts.backfill_farm_timezones`)
against a disposable PostgreSQL database, verifying the full command-line
contract: logging integrity, dry-run vs execute behavior, production
authorization guards, and schema revision validation.
"""

from __future__ import annotations

import os
import subprocess
import sys
import uuid

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

from tests.pg_test_support import (
    admin_test_url,
    connect_admin,
    url_with_db,
)

_BACKEND_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

HEAD_REVISION = "e2b3c4d5f6a7"

# Coordinates inside India -> resolves offline to Asia/Kolkata.
_INDIA_LAT, _INDIA_LNG = 14.9167, 79.9944


@pytest.fixture
def cli_db() -> str:
    """Disposable database at the expected Alembic head."""
    admin = connect_admin()
    admin.autocommit = True
    cur = admin.cursor()
    dbname = "btcli_itest_" + uuid.uuid4().hex[:8]
    cur.execute('CREATE DATABASE "{}"'.format(dbname))
    cur.close()
    admin.close()

    db_url = url_with_db(admin_test_url(), dbname)
    engine = create_engine(db_url)

    # Explicit minimal DDL (mirrors the app schema subset the backfill
    # touches). We do NOT use Base.metadata.create_all here: model
    # constraint strings are compiled against the import-time
    # DATABASE_URL (conftest forces SQLite), which would emit SQLite-only
    # DDL (e.g. GLOB) against PostgreSQL.
    with engine.begin() as conn:
        conn.execute(
            text(
                """
                CREATE TABLE users (
                    id UUID PRIMARY KEY,
                    full_name VARCHAR(255) NOT NULL,
                    mobile VARCHAR(20) NOT NULL,
                    email VARCHAR(255) NOT NULL,
                    password_hash VARCHAR(255) NOT NULL,
                    is_active BOOLEAN NOT NULL,
                    is_email_verified BOOLEAN,
                    email_verified_at TIMESTAMPTZ,
                    password_changed_at TIMESTAMPTZ,
                    is_suspended BOOLEAN NOT NULL DEFAULT false,
                    suspended_at TIMESTAMPTZ,
                    suspension_reason VARCHAR(255),
                    auth_revoked_at TIMESTAMPTZ,
                    deletion_pending_at TIMESTAMPTZ,
                    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
                    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
                );
                CREATE TABLE farmers (
                    id UUID PRIMARY KEY,
                    user_id UUID NOT NULL REFERENCES users(id),
                    preferred_language VARCHAR(20) NOT NULL,
                    experience_years INTEGER,
                    profile_completion INTEGER NOT NULL,
                    onboarding_completed BOOLEAN NOT NULL,
                    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
                    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
                );
                CREATE TABLE farms (
                    id UUID PRIMARY KEY,
                    farmer_id UUID NOT NULL REFERENCES farmers(id),
                    farm_name VARCHAR(100) NOT NULL,
                    state VARCHAR(100) NOT NULL,
                    district VARCHAR(100) NOT NULL,
                    mandal VARCHAR(100) NOT NULL,
                    village VARCHAR(100) NOT NULL,
                    latitude DOUBLE PRECISION,
                    longitude DOUBLE PRECISION,
                    pin_code VARCHAR(6),
                    client_request_id VARCHAR(100),
                    timezone VARCHAR(64),
                    land_area DOUBLE PRECISION NOT NULL,
                    land_unit VARCHAR(20) NOT NULL,
                    soil_type VARCHAR(50),
                    water_source VARCHAR(50),
                    water_availability VARCHAR(20),
                    irrigation_method VARCHAR(30),
                    is_primary BOOLEAN NOT NULL,
                    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
                    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
                );
                CREATE TABLE alembic_version (
                    version_num VARCHAR(32) NOT NULL PRIMARY KEY
                );
                INSERT INTO alembic_version (version_num) VALUES (:rev);
                """
            ),
            {"rev": HEAD_REVISION},
        )
    engine.dispose()

    yield db_url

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


def _seed_farms(db_url: str, cases: list[dict]) -> None:
    """Seed a user + farmer + farms (case: lat/lng/tz)."""
    engine = create_engine(db_url)
    session = Session(bind=engine)
    try:
        import app.database.models  # noqa: F401  (register all mappers)
        from app.modules.farmer.models import Farmer
        from app.modules.farm.models import Farm
        from app.modules.identity.models import User

        user_id = uuid.uuid4()
        user = User(
            id=user_id,
            full_name="CLI Test Farmer",
            mobile="90000000" + uuid.uuid4().hex[:2],
            email="cli{}@example.com".format(uuid.uuid4().hex[:8]),
            password_hash="hash",
            is_active=True,
        )
        session.add(user)
        session.flush()
        farmer = Farmer(
            id=uuid.uuid4(),
            user_id=user_id,
            preferred_language="English",
            profile_completion=0,
            onboarding_completed=False,
        )
        session.add(farmer)
        session.flush()
        for i, case in enumerate(cases):
            session.add(
                Farm(
                    id=uuid.uuid4(),
                    farmer_id=farmer.id,
                    farm_name=case.get("name", "Farm {}".format(i + 1)),
                    state="Andhra Pradesh",
                    district="Nellore",
                    mandal="Atmakur",
                    village="Test Village",
                    latitude=case.get("lat"),
                    longitude=case.get("lng"),
                    timezone=case.get("tz"),
                    land_area=2.0,
                    land_unit="Acres",
                    is_primary=True,
                )
            )
        session.commit()
    finally:
        session.close()
        engine.dispose()


def _farm_timezones(db_url: str) -> dict[str, str | None]:
    engine = create_engine(db_url)
    with engine.connect() as conn:
        rows = conn.execute(
            text(
                "SELECT farm_name, timezone FROM farms ORDER BY farm_name"
            )
        ).fetchall()
    engine.dispose()
    return {name: tz for name, tz in rows}


def _run_cli(db_url: str, *args: str, env_overrides: dict | None = None) -> subprocess.CompletedProcess:
    env = os.environ.copy()
    env.update(
        {
            "APP_ENV": "production",
            "DATABASE_URL": db_url,
            "JWT_SECRET_KEY": "pytest-only-jwt-secret-0123456789abcdef",
            "AI_API_URL": "https://ai.example.test/v1",
            "AI_API_KEY": "test-key",
            "AI_MODEL": "test-model",
            "EMAIL_PROVIDER": "disabled",
        }
    )
    if env_overrides:
        for key, value in env_overrides.items():
            if value is None:
                env.pop(key, None)
            else:
                env[key] = value
    return subprocess.run(
        [sys.executable, "-m", "scripts.backfill_farm_timezones", *args],
        cwd=_BACKEND_DIR,
        env=env,
        capture_output=True,
        text=True,
        timeout=180,
    )


# ----------------------------------------------------------------------
# Logging integrity
# ----------------------------------------------------------------------


def test_cli_dry_run_no_logging_errors(cli_db):
    """Dry-run emits no logging errors and prints the summary correctly."""
    _seed_farms(
        cli_db,
        [
            {"name": "Coords Farm", "lat": _INDIA_LAT, "lng": _INDIA_LNG},
            {"name": "NoCoords Farm", "lat": None, "lng": None},
            {"name": "AlreadySet Farm", "lat": _INDIA_LAT, "lng": _INDIA_LNG,
             "tz": "Asia/Kolkata"},
        ],
    )

    proc = _run_cli(cli_db, "--production", "--dry-run")
    out = proc.stdout + proc.stderr

    assert proc.returncode == 0, out
    # The regression that prompted this fix.
    assert "ValueError" not in out, out
    assert "Traceback" not in out
    assert "unsupported format character" not in out

    assert "DRY-RUN" in out
    assert "Backfill complete. total=3 resolved=1 skipped=2 failed=0" in out
    assert "no coordinates" in out

    # Dry-run persisted nothing: Coords Farm still has NULL timezone.
    tzs = _farm_timezones(cli_db)
    assert tzs["Coords Farm"] is None
    assert tzs["NoCoords Farm"] is None
    assert tzs["AlreadySet Farm"] == "Asia/Kolkata"


def test_cli_execute_resolves_and_is_idempotent(cli_db):
    """Execute resolves valid-coordinate farms; re-running changes nothing."""
    _seed_farms(
        cli_db,
        [
            {"name": "Coords Farm", "lat": _INDIA_LAT, "lng": _INDIA_LNG},
            {"name": "NoCoords Farm", "lat": None, "lng": None},
        ],
    )

    proc = _run_cli(cli_db, "--production", "--execute")
    out = proc.stdout + proc.stderr
    assert proc.returncode == 0, out
    assert "Traceback" not in out
    assert "EXECUTE" in out
    assert "Backfill complete. total=2 resolved=1 skipped=1 failed=0" in out

    tzs = _farm_timezones(cli_db)
    assert tzs["Coords Farm"] == "Asia/Kolkata"
    assert tzs["NoCoords Farm"] is None

    # Idempotent second run.
    proc2 = _run_cli(cli_db, "--production", "--execute")
    assert proc2.returncode == 0
    assert "total=2 resolved=0 skipped=2 failed=0" in proc2.stdout + proc2.stderr
    tzs2 = _farm_timezones(cli_db)
    assert tzs2["Coords Farm"] == "Asia/Kolkata"
    assert tzs2["NoCoords Farm"] is None


# ----------------------------------------------------------------------
# Safety guards (CLI level)
# ----------------------------------------------------------------------


def test_cli_production_requires_app_env(cli_db):
    """--production without APP_ENV=production is refused."""
    env = {"APP_ENV": None}
    proc = _run_cli(cli_db, "--production", "--dry-run", env_overrides=env)
    assert proc.returncode == 1
    assert "APP_ENV" in proc.stderr
    assert "Traceback" not in proc.stderr


def test_cli_rejects_supabase_host_without_production_auth():
    """Supabase host + no --production flag is refused before connecting."""
    supabase_url = (
        "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
        "pooler.supabase.com:5432/postgres"
    )
    proc = _run_cli(supabase_url, "--dry-run")
    assert proc.returncode == 1
    assert "Production Supabase host" in proc.stderr
    assert "Traceback" not in proc.stderr


def test_cli_revision_validation_rejects_wrong_head(cli_db):
    """A database not at the expected head is refused."""
    engine = create_engine(cli_db)
    with engine.begin() as conn:
        conn.execute(
            text("UPDATE alembic_version SET version_num = 'deadbeef'")
        )
    engine.dispose()

    proc = _run_cli(cli_db, "--production", "--dry-run")
    assert proc.returncode == 1
    assert "not at expected Alembic revision" in proc.stderr
    assert "Traceback" not in proc.stderr
