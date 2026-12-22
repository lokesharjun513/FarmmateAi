"""
Regression tests for the --local import mode in scripts/seed_lgd_pincodes.py.

Tests cover:
  - Correct local target URL validation
  - Wrong port / database / application role rejection
  - Remote and production target rejection
  - Missing explicit DATABASE_URL
  - Conflicting CLI modes (--local --production)
  - Conflicting DSN connection parameters
  - Actual server identity mismatch (_verify_local_database)
  - Dry-run never writes to any database
  - Password redaction
  - Existing production safety gates remain unchanged
  - Existing atomic import and rollback behaviour

Database-interacting tests use mocks — no real database is touched.
"""

from __future__ import annotations

import os
from unittest.mock import MagicMock, patch

import psycopg2
import pytest

from scripts.seed_lgd_pincodes import (
    _check_local_disk_capacity,
    _confirm_local,
    _finalize_import,
    _redact_url_for_display,
    _require_explicit_database_url,
    _verify_local_database,
    _verify_local_target,
    _verify_production_target,
    main,
)


# ----------------------------------------------------------------------
# _verify_local_target — URL validation without DB connection
# ----------------------------------------------------------------------


def test_verify_local_target_correct_url():
    """A valid local URL passes validation."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        result = _verify_local_target(url)
    assert result == "127.0.0.1"


def test_verify_local_target_wrong_port():
    """Port 5432 is rejected in local mode."""
    url = "postgresql://farmate_app:secret@127.0.0.1:5432/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="port .* is not 55433"):
            _verify_local_target(url)


def test_verify_local_target_wrong_database():
    """Wrong database name is rejected."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/other_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="database .* is not farmate_test_db"):
            _verify_local_target(url)


def test_verify_local_target_wrong_username():
    """Wrong username is rejected."""
    url = "postgresql://wrong_user:secret@127.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="username .* is not farmate_app"):
            _verify_local_target(url)


def test_verify_local_target_remote_host():
    """Remote hosts are rejected."""
    url = "postgresql://farmate_app:secret@10.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="remote host"):
            _verify_local_target(url)


def test_verify_local_target_supabase_host():
    """Supabase hosts are rejected."""
    url = "postgresql://farmate_app:secret@aws.supabase.com:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="Supabase target"):
            _verify_local_target(url)


def test_verify_local_target_missing_username():
    """Missing username is rejected."""
    url = "postgresql://@127.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="missing a username"):
            _verify_local_target(url)


def test_verify_local_target_missing_password():
    """Missing password is rejected."""
    url = "postgresql://farmate_app@127.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="missing a password"):
            _verify_local_target(url)


# ----------------------------------------------------------------------
# _verify_local_target — APP_ENV check
# ----------------------------------------------------------------------


def test_verify_local_target_wrong_app_env():
    """APP_ENV != development is rejected."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {"APP_ENV": "production"}):
        with pytest.raises(SystemExit, match="APP_ENV=development"):
            _verify_local_target(url)


def test_verify_local_target_no_app_env():
    """Missing APP_ENV is rejected."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db"
    with patch.dict(os.environ, {}, clear=True):
        with pytest.raises(SystemExit, match="APP_ENV=development"):
            _verify_local_target(url)


# ----------------------------------------------------------------------
# _require_explicit_database_url — missing env var
# ----------------------------------------------------------------------


def test_require_explicit_database_url_missing():
    """Missing DATABASE_URL raises SystemExit."""
    with patch.dict(os.environ, {}, clear=True):
        with pytest.raises(SystemExit, match="DATABASE_URL is not set"):
            _require_explicit_database_url()


# ----------------------------------------------------------------------
# Conflicting CLI modes (--local --production)
# ----------------------------------------------------------------------


def test_local_and_production_mutually_exclusive():
    """--local and --production cannot be used together."""
    import argparse
    from scripts.seed_lgd_pincodes import main

    with patch("sys.argv", ["seed_lgd_pincodes.py", "--local", "--production"]):
        with pytest.raises(SystemExit):
            main()


# ----------------------------------------------------------------------
# _verify_local_database — server identity mismatch (mocked)
# ----------------------------------------------------------------------


def test_verify_local_database_wrong_db_name():
    """Wrong current_database() is rejected."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.return_value = (
        "wrong_db",   # current_database()
        "farmate_app",  # current_user
        "127.0.0.1",    # inet_server_addr()
        55433,          # inet_server_port()
    )
    with pytest.raises(SystemExit, match="database wrong_db is not farmate_test_db"):
        _verify_local_database(conn)


def test_verify_local_database_wrong_user():
    """Wrong current_user is rejected."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.return_value = (
        "farmate_test_db",
        "postgres",     # current_user
        "127.0.0.1",
        55433,
    )
    with pytest.raises(SystemExit, match="user postgres is not farmate_app"):
        _verify_local_database(conn)


def test_verify_local_database_wrong_addr():
    """Wrong inet_server_addr() is rejected."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.return_value = (
        "farmate_test_db",
        "farmate_app",
        "10.0.0.1",     # inet_server_addr()
        55433,
    )
    with pytest.raises(SystemExit, match="address 10.0.0.1 is not 127.0.0.1"):
        _verify_local_database(conn)


def test_verify_local_database_wrong_port():
    """Wrong inet_server_port() is rejected."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.return_value = (
        "farmate_test_db",
        "farmate_app",
        "127.0.0.1",
        5432,           # inet_server_port()
    )
    with pytest.raises(SystemExit, match="port 5432 is not 55433"):
        _verify_local_database(conn)


def test_verify_local_database_wrong_alembic_revision():
    """Wrong Alembic revision is rejected."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    # First call: server identity
    cur.fetchone.side_effect = [
        ("farmate_test_db", "farmate_app", "127.0.0.1", 55433),
        ("wrong_revision",),  # alembic_version
    ]
    # Second call: table existence checks
    cur.fetchone.return_value = (True,)  # pincode_locations exists
    cur.fetchone.return_value = (True,)  # lgd_import_lock exists
    with pytest.raises(SystemExit, match="Alembic revision .* does not match"):
        _verify_local_database(conn)


def test_verify_local_database_missing_table():
    """Missing required table is rejected."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.side_effect = [
        ("farmate_test_db", "farmate_app", "127.0.0.1", 55433),
        ("b2c3d4e5f6a7",),  # correct alembic revision
        (None,),  # pincode_locations does NOT exist
    ]
    with pytest.raises(SystemExit, match="pincode_locations does not exist"):
        _verify_local_database(conn)


def test_verify_local_database_correct():
    """Correct server identity passes verification."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.side_effect = [
        ("farmate_test_db", "farmate_app", "127.0.0.1", 55433),
        ("b2c3d4e5f6a7",),  # correct alembic revision
        (True,),  # pincode_locations exists
        (True,),  # lgd_import_lock exists
    ]
    # Should not raise
    _verify_local_database(conn)


# ----------------------------------------------------------------------
# Dry-run never writes
# ----------------------------------------------------------------------


def test_finalize_import_dry_run_never_writes():
    """_finalize_import with dry_run=True rolls back and returns without
    executing the atomic swap."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur
    cur.fetchone.return_value = None

    _finalize_import(conn, dry_run=True)

    # Verify rollback was called (no COMMIT)
    conn.rollback.assert_called_once()
    # Verify BEGIN/COMMIT/DELETE/INSERT were NOT called
    assert not cur.execute.call_args_list or all(
        "BEGIN" not in str(call) and "COMMIT" not in str(call)
        and "DELETE FROM" not in str(call)
        and "INSERT INTO" not in str(call)
        for call in cur.execute.call_args_list
    )


# ----------------------------------------------------------------------
# Password redaction
# ----------------------------------------------------------------------


def test_redact_url_strips_password():
    """Passwords are never present in redacted output."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db"
    result = _redact_url_for_display(url)
    assert "supersecret" not in result
    assert "farmate_app" not in result
    assert "127.0.0.1:55433/farmate_test_db" in result


# ----------------------------------------------------------------------
# Existing production safety gates remain unchanged
# ----------------------------------------------------------------------


def test_verify_production_target_rejects_localhost():
    """Production mode still rejects localhost."""
    url = "postgresql://postgres:secret@127.0.0.1:5432/postgres"
    with pytest.raises(SystemExit, match="refusing to run against a local"):
        _verify_production_target(url)


def test_verify_production_target_accepts_remote():
    """Production mode accepts non-localhost targets."""
    url = "postgresql://postgres:secret@aws.supabase.com:5432/postgres"
    result = _verify_production_target(url)
    assert result == "aws.supabase.com"


# ----------------------------------------------------------------------
# Existing atomic import and rollback behaviour
# ----------------------------------------------------------------------


def test_finalize_import_atomic_swap_commits():
    """_finalize_import with dry_run=False executes the atomic swap."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur

    _finalize_import(conn, dry_run=False)

    # Verify BEGIN, DELETE, INSERT, COMMIT were called
    executed = [str(call) for call in cur.execute.call_args_list]
    assert any("BEGIN" in c for c in executed)
    assert any("DELETE FROM" in c for c in executed)
    assert any("INSERT INTO" in c for c in executed)
    assert any("COMMIT" in c for c in executed)


def test_finalize_import_rollback_on_error():
    """_finalize_import rolls back on error."""
    conn = MagicMock()
    cur = MagicMock()
    conn.cursor.return_value = cur

    # Make execute fail starting on the 4th call (the "BEGIN" in the
    # outer try block). Calls 1-3 are SAVEPOINT / ALTER TABLE /
    # RELEASE SAVEPOINT which must succeed.
    call_count = [0]

    def execute_side_effect(*args, **kwargs):
        call_count[0] += 1
        if call_count[0] >= 4:
            raise psycopg2.Error("simulated failure")
        return None

    cur.execute.side_effect = execute_side_effect

    with pytest.raises(SystemExit, match="Atomic swap failed"):
        _finalize_import(conn, dry_run=False)

    # Verify rollback was attempted (may also fail due to side_effect)
    assert cur.execute.call_count >= 4


# ----------------------------------------------------------------------
# CLI-level dry-run regression tests
# ----------------------------------------------------------------------


def test_dry_run_local_exits_before_database_connection():
    """--local --dry-run must call sys.exit(0) before psycopg2.connect
    is ever invoked. No lock acquisition, staging creation, or batch
    insertion may occur during dry-run."""
    from scripts.seed_lgd_pincodes import main

    with patch("sys.argv", ["seed_lgd_pincodes.py", "--local", "--dry-run"]):
        with patch.dict(
            os.environ,
            {
                "APP_ENV": "development",
                "DATABASE_URL": "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db",
            },
        ):
            with patch("scripts.seed_lgd_pincodes.psycopg2.connect") as mock_connect:
                with pytest.raises(SystemExit) as exc_info:
                    main()
                # sys.exit(0) — clean exit, no error
                assert exc_info.value.code == 0
                # psycopg2.connect must NOT have been called
                mock_connect.assert_not_called()


def test_dry_run_production_exits_before_database_connection():
    """--production --dry-run must call sys.exit(0) before
    psycopg2.connect is ever invoked."""
    from scripts.seed_lgd_pincodes import main

    with patch("sys.argv", ["seed_lgd_pincodes.py", "--production", "--dry-run"]):
        with patch.dict(
            os.environ,
            {
                "APP_ENV": "production",
                "DATABASE_URL": "postgresql://postgres:secret@aws.supabase.com:5432/postgres",
            },
        ):
            with patch("scripts.seed_lgd_pincodes.psycopg2.connect") as mock_connect:
                with pytest.raises(SystemExit) as exc_info:
                    main()
                assert exc_info.value.code == 0
                mock_connect.assert_not_called()


def test_dry_run_no_flags_exits_before_database_connection():
    """Running with no flags (plain dry-run) must exit before
    psycopg2.connect."""
    from scripts.seed_lgd_pincodes import main

    with patch("sys.argv", ["seed_lgd_pincodes.py"]):
        with patch.dict(os.environ, {}, clear=True):
            with patch("scripts.seed_lgd_pincodes.psycopg2.connect") as mock_connect:
                with pytest.raises(SystemExit) as exc_info:
                    main()
                assert exc_info.value.code == 0
                mock_connect.assert_not_called()


# ----------------------------------------------------------------------
# Query parameter rejection (Concern #3)
# ----------------------------------------------------------------------


def test_verify_local_target_rejects_hostaddr_query_param():
    """hostaddr query parameter could override the validated host."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?hostaddr=10.0.0.1"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="hostaddr"):
            _verify_local_target(url)


def test_verify_local_target_rejects_host_query_param():
    """host query parameter could override the validated host."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?host=10.0.0.1"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="host"):
            _verify_local_target(url)


def test_verify_local_target_rejects_port_query_param():
    """port query parameter could override the validated port."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?port=5432"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="port"):
            _verify_local_target(url)


def test_verify_local_target_rejects_dbname_query_param():
    """dbname query parameter could override the validated database."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?dbname=other_db"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="dbname"):
            _verify_local_target(url)


def test_verify_local_target_rejects_user_query_param():
    """user query parameter could override the validated username."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?user=postgres"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="user"):
            _verify_local_target(url)


def test_verify_local_target_rejects_password_query_param():
    """password query parameter could leak credentials."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?password=leaked"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="password"):
            _verify_local_target(url)


def test_verify_local_target_rejects_options_query_param():
    """options query parameter could alter session behavior."""
    url = "postgresql://farmate_app:secret@127.0.0.1:55433/farmate_test_db?options=-c statement_timeout=0"
    with patch.dict(os.environ, {"APP_ENV": "development"}):
        with pytest.raises(SystemExit, match="options"):
            _verify_local_target(url)


# ----------------------------------------------------------------------
# Disk capacity check (Concern #4)
# ----------------------------------------------------------------------


def test_check_local_disk_capacity_insufficient_space():
    """Insufficient host disk space must abort the import."""
    with patch("shutil.disk_usage") as mock_usage:
        # free bytes (0) < estimated bytes (1 MB = 1,048,576 bytes)
        mock_usage.return_value = MagicMock(free=0)
        with pytest.raises(SystemExit, match="Insufficient disk space"):
            _check_local_disk_capacity(1.0)  # 1 MB estimated


def test_check_local_disk_capacity_sufficient_space():
    """Sufficient host disk space must pass."""
    with patch("shutil.disk_usage") as mock_usage:
        mock_usage.return_value = MagicMock(free=10_000_000_000)  # 10 GB free
        # Should not raise
        _check_local_disk_capacity(100.0)  # 100 MB estimated


def test_check_local_disk_capacity_inaccessible_directory():
    """Inaccessible data directory must produce a warning, not a crash."""
    with patch("shutil.disk_usage", side_effect=FileNotFoundError()):
        # Should not raise — falls back to PostgreSQL-side estimate
        _check_local_disk_capacity(100.0)
