"""Regression tests for the centralized migration safety guard.

All tests use pure functions, fakes or subprocess invocations that are
refused *before* a connection is opened. No persistent database is touched.
"""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pytest

from app.core.migration_safety import (
    ALLOW_NONLOCAL_ENV,
    CONFIRM_TARGET_ENV,
    MigrationSafetyError,
    assert_migration_allowed,
    format_plan,
    normalize_environment,
    parse_target,
    read_current_revision,
    verify_server_identity,
)

BACKEND = Path(__file__).resolve().parents[3]

SUPABASE_URL = (
    "postgresql+psycopg://user:sup3r-s3cret!@aws-1-ap-southeast-1."
    "pooler.supabase.com:5432/postgres"
)
LOCAL_DEV_URL = "postgresql+psycopg://dev:devpass@localhost:5432/farmmate"
DISPOSABLE_TEST_URL = (
    "postgresql+psycopg://postgres@127.0.0.1:59412/p51_sec_mig_test"
)
PERSISTENT_TEST_URL = "postgresql+psycopg://test:test@localhost:5432/test_db"


# ============================================================
# ACCEPTED TARGETS
# ============================================================


def test_local_development_target_is_accepted():
    target = assert_migration_allowed("development", LOCAL_DEV_URL, {})
    assert target.environment == "development"
    assert target.is_loopback
    assert target.display == "postgresql+psycopg://localhost:5432/farmmate"


def test_disposable_test_target_is_accepted():
    target = assert_migration_allowed("test", DISPOSABLE_TEST_URL, {})
    assert target.environment == "test"
    assert target.port == 59412


def test_authorized_production_configuration_is_validated():
    url = "postgresql+psycopg://app:prodpass@prod-db.example.com:5432/postgres"
    environ = {
        ALLOW_NONLOCAL_ENV: "1",
        CONFIRM_TARGET_ENV: "prod-db.example.com:5432/postgres",
    }

    target = assert_migration_allowed("production", url, environ)

    assert target.environment == "production"
    assert not target.is_local
    assert "prodpass" not in target.display
    assert target.display == "postgresql+psycopg://prod-db.example.com:5432/postgres"


def test_authorized_staging_configuration_is_validated():
    url = "postgresql+psycopg://app:stagepass@staging-db.example.com:5432/farmmate"
    environ = {
        ALLOW_NONLOCAL_ENV: "1",
        CONFIRM_TARGET_ENV: "staging-db.example.com:5432/farmmate",
    }

    target = assert_migration_allowed("staging", url, environ)

    assert target.environment == "staging"


# ============================================================
# REJECTED TARGETS
# ============================================================


@pytest.mark.parametrize("env", [None, "", "qa", "prod", "  "])
def test_missing_or_ambiguous_environment_is_rejected(env):
    with pytest.raises(MigrationSafetyError):
        assert_migration_allowed(env, LOCAL_DEV_URL, {})


def test_testing_alias_is_normalized():
    assert normalize_environment("testing") == "test"


def test_development_targeting_supabase_is_rejected():
    with pytest.raises(MigrationSafetyError, match="local database"):
        assert_migration_allowed("development", SUPABASE_URL, {})


def test_development_rejects_lookalike_host():
    """Structured host comparison - no hostname substring matching."""
    url = "postgresql+psycopg://u:p@localhost.evil.example.com:5432/db"
    with pytest.raises(MigrationSafetyError, match="local database"):
        assert_migration_allowed("development", url, {})


def test_test_configuration_targeting_persistent_postgres_is_rejected():
    with pytest.raises(MigrationSafetyError, match="persistent PostgreSQL"):
        assert_migration_allowed("test", PERSISTENT_TEST_URL, {})


def test_test_configuration_targeting_supabase_is_rejected():
    with pytest.raises(MigrationSafetyError, match="disposable local"):
        assert_migration_allowed("test", SUPABASE_URL, {})


def test_test_configuration_requires_disposable_database_name():
    url = "postgresql+psycopg://postgres@127.0.0.1:59412/farmmate"
    with pytest.raises(MigrationSafetyError, match="disposable"):
        assert_migration_allowed("test", url, {})


def test_production_without_authorization_is_rejected():
    with pytest.raises(MigrationSafetyError, match=ALLOW_NONLOCAL_ENV):
        assert_migration_allowed("production", SUPABASE_URL, {})


def test_production_without_target_confirmation_is_rejected():
    environ = {ALLOW_NONLOCAL_ENV: "1"}
    with pytest.raises(MigrationSafetyError, match=CONFIRM_TARGET_ENV):
        assert_migration_allowed("production", SUPABASE_URL, environ)


def test_mismatched_target_confirmation_is_rejected():
    environ = {
        ALLOW_NONLOCAL_ENV: "1",
        CONFIRM_TARGET_ENV: "other-host:5432/postgres",
    }
    with pytest.raises(MigrationSafetyError, match="confirmation mismatch"):
        assert_migration_allowed("production", SUPABASE_URL, environ)


def test_production_cannot_target_local_database():
    with pytest.raises(MigrationSafetyError, match="cannot target a local"):
        assert_migration_allowed("production", LOCAL_DEV_URL, {})


# ============================================================
# CREDENTIAL REDACTION
# ============================================================


def test_credentials_are_redacted_from_display_and_errors():
    target = parse_target(SUPABASE_URL, "production")
    assert "sup3r-s3cret" not in target.display
    assert "user" not in target.display

    for environ in ({}, {ALLOW_NONLOCAL_ENV: "1"}):
        with pytest.raises(MigrationSafetyError) as exc_info:
            assert_migration_allowed("production", SUPABASE_URL, environ)
        assert "sup3r-s3cret" not in str(exc_info.value)

    plan = format_plan(target, "f4a8b2c6d9e1", "e5f6a7b8c9d0")
    assert "sup3r-s3cret" not in plan
    assert "f4a8b2c6d9e1" in plan and "e5f6a7b8c9d0" in plan


# ============================================================
# SERVER IDENTITY (mocked connection)
# ============================================================


class _FakeResult:
    def __init__(self, row):
        self._row = row

    def one(self):
        return self._row

    def first(self):
        return self._row

    def scalar(self):
        return self._row[0] if self._row else None


class _FakeConnection:
    def __init__(self, rows):
        self._rows = list(rows)

    def execute(self, statement, params=None):
        return _FakeResult(self._rows.pop(0))


def test_server_identity_accepts_matching_target():
    target = parse_target(LOCAL_DEV_URL, "development")
    connection = _FakeConnection([("farmmate", 5432, "127.0.0.1")])
    verify_server_identity(connection, target)


def test_server_identity_rejects_wrong_database():
    target = parse_target(LOCAL_DEV_URL, "development")
    connection = _FakeConnection([("other_db", 5432, "127.0.0.1")])
    with pytest.raises(MigrationSafetyError, match="identity mismatch"):
        verify_server_identity(connection, target)


def test_server_identity_rejects_wrong_port():
    target = parse_target(LOCAL_DEV_URL, "development")
    connection = _FakeConnection([("farmmate", 5433, "127.0.0.1")])
    with pytest.raises(MigrationSafetyError, match="identity mismatch"):
        verify_server_identity(connection, target)


def test_server_identity_rejects_loopback_target_on_remote_server():
    target = parse_target(LOCAL_DEV_URL, "development")
    connection = _FakeConnection([("farmmate", 5432, "203.0.113.9")])
    with pytest.raises(MigrationSafetyError, match="identity mismatch"):
        verify_server_identity(connection, target)


def test_read_current_revision_handles_unversioned_database():
    target = parse_target(DISPOSABLE_TEST_URL, "test")
    connection = _FakeConnection([("alembic_version",), ("abc123",)])
    assert read_current_revision(connection, target) == "abc123"

    unversioned = _FakeConnection([(None,)])
    assert read_current_revision(unversioned, target) == "none"


# ============================================================
# ENTRY POINTS CANNOT BYPASS THE GUARD
# ============================================================


def _hostile_env() -> dict[str, str]:
    env = dict(os.environ)
    env.update(
        {
            "APP_ENV": "development",
            "DATABASE_URL": SUPABASE_URL,
        }
    )
    env.pop(ALLOW_NONLOCAL_ENV, None)
    env.pop(CONFIRM_TARGET_ENV, None)
    return env


def _assert_guard_refused(proc: subprocess.CompletedProcess) -> None:
    output = (proc.stdout or "") + (proc.stderr or "")
    assert proc.returncode == 2, output
    assert "[db-guard] REFUSED" in output
    assert "sup3r-s3cret" not in output
    assert "Traceback" not in output


def test_direct_alembic_execution_cannot_bypass_guard():
    proc = subprocess.run(
        [sys.executable, "-m", "alembic", "upgrade", "head"],
        cwd=BACKEND,
        env=_hostile_env(),
        capture_output=True,
        text=True,
        timeout=120,
    )
    _assert_guard_refused(proc)


def test_migration_script_cannot_bypass_guard():
    proc = subprocess.run(
        [sys.executable, "run_migrations.py"],
        cwd=BACKEND,
        env=_hostile_env(),
        capture_output=True,
        text=True,
        timeout=120,
    )
    _assert_guard_refused(proc)
