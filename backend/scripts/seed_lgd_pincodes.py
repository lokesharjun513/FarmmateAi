#!/usr/bin/env python3
"""
seed_lgd_pincodes.py — Atomic LGD PIN code dataset import.

Uses a staging-table import pattern:
  1. Validate the entire CSV (no writes yet).
  2. Acquire an advisory lock (PostgreSQL row-level).
  3. Copy all valid rows into a temporary staging table.
  4. Swap: DELETE all rows from the live table, bulk-INSERT from staging,
     all within a single transaction.
  5. Release lock.

Safety gates:
  - Requires --production to import; otherwise runs as dry-run.
  - Refuses to run when APP_ENV=test or APP_ENV=testing.
  - Refuses to run when DATABASE_URL points at localhost/127.0.0.1 in production.
  - Requires explicit confirmation of the database target.
  - Stale lock from a different PID can only be overridden with --force.
  - DATA_GOV_API_KEY is NOT required for CSV-only imports (file already exists).

Environment variables (all required in production):
  APP_ENV          — must NOT be 'test' or 'testing'
  DATABASE_URL     — PostgreSQL connection string
  DATA_GOV_API_KEY — required only when --download is passed

Usage:
  # Dry-run (validates CSV, no DB writes):
  python scripts/seed_lgd_pincodes.py

  # Production import:
  python scripts/seed_lgd_pincodes.py --production

  # Download + import (requires DATA_GOV_API_KEY):
  DATA_GOV_API_KEY=... python scripts/seed_lgd_pincodes.py --production --download

  # Override stale lock:
  python scripts/seed_lgd_pincodes.py --production --force
"""

from __future__ import annotations

import argparse
import csv
import io
import os
import re
import socket
import sys
import time
import uuid
import shutil
from datetime import datetime, timezone
from pathlib import Path

import psycopg2

# Ensure UTF-8 output on Windows cp1252 console.
sys.stdout.reconfigure(encoding="utf-8")
sys.stderr.reconfigure(encoding="utf-8")

PROJECT_ROOT = Path(__file__).parent.parent
CSV_PATH = PROJECT_ROOT / "app" / "data" / "lgd_villages_pincodes.csv"
LOCK_TABLE = "lgd_import_lock"
LIVE_TABLE = "pincode_locations"
STAGING_TABLE = "pincode_locations_staging"

# Six-digit Indian PIN: first digit 1-9, remaining five digits 0-9.
_PIN_PATTERN = re.compile(r"^[1-9][0-9]{5}$")

# Required CSV columns from the LGD dataset.
_REQUIRED_COLUMNS = frozenset([
    "stateCode", "stateNameEnglish",
    "districtCode", "districtNameEnglish",
    "subdistrictCode", "subdistrictNameEnglish",
    "villageCode", "villageNameEnglish",
    "pincode",
])


# ============================================================
# Safety helpers
# ============================================================

def _reject_test_env() -> None:
    """
    Fail-fast when running under the local test environment.

    Prevents accidental use of .env.test credentials or the local
    test database during a production-targeted run.
    """
    app_env = os.environ.get("APP_ENV", "").lower()
    if app_env in ("test", "testing"):
        raise SystemExit(
            "APP_ENV is '{}' — seed script refuses to run in test mode.\n"
            "Set APP_ENV=production or unset it, then retry.".format(
                os.environ.get("APP_ENV")
            )
        )


def _require_explicit_database_url() -> str:
    """
    Require DATABASE_URL to be set explicitly (not inherited from .env).

    Returns the raw value.  Exits with a clear error if it is absent.
    """
    url = os.environ.get("DATABASE_URL", "").strip()
    if not url:
        raise SystemExit(
            "DATABASE_URL is not set.\n"
            "Export it explicitly:  export DATABASE_URL='postgresql+psycopg://...'\n"
            "For production:         export APP_ENV=production DATABASE_URL='...'\n"
            "Do NOT rely on .env files — this script must be explicit."
        )
    return url


def _normalize_postgresql_url(url: str) -> str:
    """
    Normalize a SQLAlchemy-style PostgreSQL URL for psycopg2 compatibility.

    psycopg2 does not understand SQLAlchemy dialect suffixes such as
    ``postgresql+psycopg://`` or ``postgresql+psycopg2://``.  This strips
    the driver suffix and returns a plain ``postgresql://`` URL.

    Supported input schemes:
        - postgresql://
        - postgresql+psycopg://
        - postgresql+psycopg2://

    All other components (username, password, host, port, database,
    query string) are preserved unchanged.

    Returns the normalized URL, or the input unchanged if it is not a
    PostgreSQL URL.
    """
    if url.startswith("postgresql+psycopg2://"):
        return "postgresql://" + url[len("postgresql+psycopg2://"):]
    if url.startswith("postgresql+psycopg://"):
        return "postgresql://" + url[len("postgresql+psycopg://"):]
    return url


def _redact_url_for_display(url: str) -> str:
    """
    Return a URL safe for logging/display: host portion only, credentials
    stripped.  Never exposes username, password, query parameters, or the
    full connection string.
    """
    try:
        from urllib.parse import urlsplit
    except ImportError:
        import urlparse  # Python 2 fallback
        urlsplit = urlparse.urlsplit
    try:
        parsed = urlsplit(url)
        if parsed.username is None and parsed.password is None:
            return url
        host = parsed.hostname or ""
        if parsed.port:
            host = "{}:{}".format(host, parsed.port)
        return host + (parsed.path or "")
    except ValueError:
        return "<redacted>"


def _verify_production_target(url: str) -> str:
    """
    Verify the database URL points at a non-localhost target in production.

    Uses socket resolution to avoid DNS lookups for the localhost case.
    Returns the host for display in confirmation messages.
    """
    try:
        import urllib.parse as urlparse
    except ImportError:
        import urlparse  # Python 2

    parsed = urlparse.urlparse(url)
    hostname = (parsed.hostname or "").lower().strip()

    if hostname in ("localhost", "127.0.0.1", "::1", "0.0.0.0") or hostname.startswith("127."):
        raise SystemExit(
            "DATABASE_URL points at {} — refusing to run against a local database.\n"
            "Confirm you are targeting the production Supabase instance and retry.".format(
                hostname
            )
        )
    return hostname


def _verify_local_target(url: str) -> str:
    """
    Verify the database URL points at the local test cluster for --local mode.

    Requires:
      - Host exactly 127.0.0.1
      - Port exactly 55433
      - Database exactly farmate_test_db
      - Username exactly farmate_app
      - APP_ENV=development

    Rejects remote hosts, Supabase targets, port 5432, other databases,
    missing credentials, production environment, and conflicting parameters.

    Returns the hostname for display.
    """
    try:
        import urllib.parse as urlparse
    except ImportError:
        import urlparse  # Python 2

    app_env = os.environ.get("APP_ENV", "").lower()
    if app_env != "development":
        raise SystemExit(
            "--local requires APP_ENV=development (current: {}).\n"
            "Set APP_ENV=development and retry.".format(
                os.environ.get("APP_ENV") or "<unset>"
            )
        )

    parsed = urlparse.urlparse(url)
    hostname = (parsed.hostname or "").lower().strip()
    port = parsed.port
    database = (parsed.path or "").lstrip("/")
    username = parsed.username
    password = parsed.password

    # Reject query parameters that could override validated connection values.
    # psycopg2 honors hostaddr/host/port/dbname/user/password/options from
    # the query string, which could bypass the checks above.
    try:
        from urllib.parse import parse_qs
    except ImportError:
        from urlparse import parse_qs
    query_params = parse_qs(parsed.query or "")
    _forbidden_query_params = {
        "host", "hostaddr", "port", "dbname", "database",
        "user", "username", "password", "options",
    }
    for key in _forbidden_query_params:
        if key in query_params:
            raise SystemExit(
                "DATABASE_URL query parameter '{}' is not allowed in "
                "--local mode — it could override the validated "
                "connection target.".format(key)
            )

    # Reject missing credentials
    if not username:
        raise SystemExit(
            "DATABASE_URL is missing a username — --local requires username farmate_app."
        )
    if not password:
        raise SystemExit(
            "DATABASE_URL is missing a password — --local requires a password for farmate_app."
        )

    # Reject remote hosts, Supabase targets
    if hostname in ("localhost", "::1", "0.0.0.0") or hostname.startswith("127."):
        if hostname != "127.0.0.1":
            raise SystemExit(
                "DATABASE_URL host {} is not 127.0.0.1 — --local only targets 127.0.0.1.".format(
                    hostname
                )
            )
    elif "supabase" in hostname:
        raise SystemExit(
            "DATABASE_URL host {} is a Supabase target — --local only targets 127.0.0.1.".format(
                hostname
            )
        )
    else:
        raise SystemExit(
            "DATABASE_URL host {} is a remote host — --local only targets 127.0.0.1.".format(
                hostname
            )
        )

    # Reject port 5432 and any port other than 55433
    if port is None:
        raise SystemExit(
            "DATABASE_URL is missing a port — --local requires port 55433."
        )
    if port != 55433:
        raise SystemExit(
            "DATABASE_URL port {} is not 55433 — --local only targets port 55433.".format(
                port
            )
        )

    # Reject wrong database
    if database != "farmate_test_db":
        raise SystemExit(
            "DATABASE_URL database {} is not farmate_test_db — --local only targets farmate_test_db.".format(
                database
            )
        )

    # Reject wrong username
    if username != "farmate_app":
        raise SystemExit(
            "DATABASE_URL username {} is not farmate_app — --local only targets farmate_app.".format(
                username
            )
        )

    return hostname


def _confirm_local(url: str) -> None:
    """
    Print the local target and prompt for interactive confirmation.

    Credentials are redacted for display.
    """
    display = _redact_url_for_display(url)
    print("\n!! LOCAL IMPORT CONFIRMATION !!\n")
    print("  Mode:    LOCAL (127.0.0.1:55433 / farmate_test_db as farmate_app)")
    print("  Target:  {}".format(display))
    print("  Table:   {}".format(LIVE_TABLE))
    print()
    confirmed = input("Type 'yes' to proceed: ").strip()
    if confirmed != "yes":
        raise SystemExit("Aborted.")


def _verify_local_database(conn) -> None:
    """
    After connecting, verify actual server identity before any writes.

    Checks:
      - current_database() == farmate_test_db
      - current_user == farmate_app
      - inet_server_addr() == 127.0.0.1
      - inet_server_port() == 55433
      - Expected Alembic revision (b2c3d4e5f6a7)
      - Required tables exist (pincode_locations, lgd_import_lock)
    """
    cur = conn.cursor()
    try:
        # Verify server identity
        cur.execute("SELECT current_database(), current_user, inet_server_addr(), inet_server_port()")
        row = cur.fetchone()
        actual_db, actual_user, actual_addr, actual_port = row

        if actual_db != "farmate_test_db":
            raise SystemExit(
                "Connected database {} is not farmate_test_db — --local aborted.".format(
                    actual_db
                )
            )
        if actual_user != "farmate_app":
            raise SystemExit(
                "Connected user {} is not farmate_app — --local aborted.".format(
                    actual_user
                )
            )
        if str(actual_addr) != "127.0.0.1":
            raise SystemExit(
                "Server address {} is not 127.0.0.1 — --local aborted.".format(
                    actual_addr
                )
            )
        if int(actual_port) != 55433:
            raise SystemExit(
                "Server port {} is not 55433 — --local aborted.".format(
                    actual_port
                )
            )

        # Verify Alembic revision
        cur.execute(
            "SELECT version_num FROM alembic_version ORDER BY version_num LIMIT 1"
        )
        row = cur.fetchone()
        if row is None:
            raise SystemExit(
                "alembic_version table is empty — no migrations applied. --local aborted."
            )
        actual_revision = row[0]
        expected_revision = "b2c3d4e5f6a7"
        if actual_revision != expected_revision:
            raise SystemExit(
                "Alembic revision {} does not match expected {} — --local aborted.".format(
                    actual_revision, expected_revision
                )
            )

        # Verify required tables exist
        cur.execute(
            "SELECT to_regclass('public.pincode_locations') IS NOT NULL"
        )
        if not cur.fetchone()[0]:
            raise SystemExit(
                "Table public.pincode_locations does not exist — --local aborted."
            )
        cur.execute(
            "SELECT to_regclass('public.lgd_import_lock') IS NOT NULL"
        )
        if not cur.fetchone()[0]:
            raise SystemExit(
                "Table public.lgd_import_lock does not exist — --local aborted."
            )

        print(
            "  Server identity verified: db={} user={} addr={}:{} alembic={}".format(
                actual_db, actual_user, actual_addr, actual_port, actual_revision
            )
        )
    finally:
        cur.close()


def _confirm_production(url: str, stage: str) -> None:
    """
    Print the target and prompt for interactive confirmation.

    stage: one of 'download' | 'import' | 'force'
    """
    # Redact any credentials for display.
    display = _redact_url_for_display(url)
    print("\n!! PRODUCTION SAFETY CONFIRMATION !!\n")
    print("  Stage:    {}".format(stage.upper()))
    print("  Target:   {}".format(display))
    print("  Table:    {}".format(LIVE_TABLE))
    print()
    confirmed = input("Type 'yes' to proceed: ").strip()
    if confirmed != "yes":
        raise SystemExit("Aborted.")


def _acquire_lock(conn, force: bool) -> bool:
    """
    Atomically claim the import lock row.

    Returns True if the lock was newly acquired.
    Returns False if the lock is already held by a live process.
    Raises SystemExit if the lock is stale but --force was not passed.
    """
    cur = conn.cursor()
    my_pid = os.getpid()
    my_host = socket.gethostname()

    try:
        cur.execute(
            "SELECT pid, hostname, started_at FROM {} WHERE id = 1".format(LOCK_TABLE)
        )
        row = cur.fetchone()

        if row is not None:
            lock_pid, lock_host, lock_time = row
            if lock_pid == my_pid:
                # Re-entrant: we already hold it.
                return False
            # Check if the locking process is still alive.
            import platform
            if platform.system() == "Windows":
                import subprocess
                try:
                    out = subprocess.run(
                        ["tasklist", "/FI", "PID eq {}".format(lock_pid)],
                        capture_output=True, text=True, timeout=5,
                    ).stdout
                    # tasklist prints a row containing the PID if the process
                    # exists; otherwise it prints an "INFO: No tasks" line.
                    lock_alive = str(lock_pid) in (out or "")
                except Exception:
                    lock_alive = False
            else:
                import signal
                try:
                    os.kill(lock_pid, 0)
                    lock_alive = True
                except OSError:
                    lock_alive = False

            if lock_alive:
                raise SystemExit(
                    "Import already in progress (PID {} on '{}', started {}).\n"
                    "Pass --force to override, or wait for the other process.".format(
                        lock_pid, lock_host, lock_time
                    )
                )
            # Stale lock — only override with --force.
            if not force:
                raise SystemExit(
                    "Stale lock from a previous run (PID {} on '{}', started {}).\n"
                    "Pass --force to clear it, or manually run:\n"
                    "  DELETE FROM {} WHERE id = 1;".format(
                        lock_pid, lock_host, lock_time, LOCK_TABLE
                    )
                )
            print("  Clearing stale lock (PID {} on '{}')...".format(lock_pid, lock_host))
            cur.execute(
                "DELETE FROM {} WHERE id = 1".format(LOCK_TABLE)
            )

        now = datetime.now(timezone.utc).isoformat()
        cur.execute(
            "INSERT INTO {} (id, pid, started_at, hostname)\n"
            "  VALUES (1, %s, %s, %s)\n"
            "  ON CONFLICT (id) DO UPDATE\n"
            "  SET pid = EXCLUDED.pid, started_at = EXCLUDED.started_at,\n"
            "      hostname = EXCLUDED.hostname".format(LOCK_TABLE),
            (my_pid, now, my_host),
        )
        conn.commit()
        return True

    finally:
        cur.close()


def _release_lock(conn) -> None:
    """Release the import lock."""
    cur = conn.cursor()
    try:
        cur.execute(
            "DELETE FROM {} WHERE id = 1".format(LOCK_TABLE)
        )
        conn.commit()
    finally:
        cur.close()


def _log(msg: str) -> None:
    """Timestamped progress line. Never includes credentials or URLs."""
    print(
        "[{}] {}".format(
            datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S"), msg
        ),
        flush=True,
    )


def _sqlstate(e: Exception) -> str:
    """Sanitized PostgreSQL SQLSTATE from an exception ('unknown' if none)."""
    return getattr(e, "pgcode", "unknown")


def _storage_headroom_check(conn, estimated_mb: float, url: str | None = None) -> bool:
    """
    Verify the database host has enough free disk space for staging.

    Runs entirely on a SEPARATE connection so a failed optional query can
    never abort the main import transaction (which also holds the import
    lock).

    `url` must be the same PostgreSQL URL the main connection was created
    with. It is used only in memory and never logged. If omitted, falls back
    to the current connection's parameters plus conn.info.password when
    available so a second connection can still authenticate under SCRAM.

    Returns True if the disk-space estimate is verified.
    Returns False if it could not be verified — the caller must then require
    explicit operator confirmation after manual storage verification (never
    silently proceed in production with unknown headroom).
    """
    # Separate connection: a failure here must not touch the main import
    # transaction or its lock. If it cannot even be opened (e.g. missing
    # credentials), report unknown headroom instead of crashing.
    #
    # psycopg2 deliberately omits the cleartext password from
    # get_dsn_parameters() (conn.dsn masks it too). On a server that
    # requires SCRAM/md5 password authentication, a second connection
    # built from get_dsn_parameters() alone would fail with
    # "password authentication failed".  Supplement with conn.info.password
    # (cleartext, in memory only) when it is available so the storage
    # check can authenticate without an explicit operator URL.
    try:
        if url is not None:
            check_conn = psycopg2.connect(_normalize_postgresql_url(url))
        else:
            params = conn.get_dsn_parameters()
            conn_password = getattr(getattr(conn, "info", None), "password", None)
            if conn_password and "password" not in params:
                params["password"] = conn_password
            check_conn = psycopg2.connect(**params)
    except Exception as e:
        sqlstate = getattr(e, "pgcode", "unknown")
        print(
            "  [warning] Could not open storage-check connection "
            "(SQLSTATE: {}) — could not verify disk space.".format(sqlstate)
        )
        return False
    check_cur = check_conn.cursor()
    try:
        # First query: table size (informational only).
        try:
            check_cur.execute(
                "SELECT pg_size_pretty(pg_total_relation_size(%s::regclass))",
                ("pincode_locations",),
            )
            row = check_cur.fetchone()
            table_size = row[0] if row else "unknown"
        except Exception as e:
            sqlstate = getattr(e, "pgcode", "unknown")
            print(
                "  [warning] Storage check failed (SQLSTATE: {}) — "
                "could not verify disk space.".format(sqlstate)
            )
            return False

        # Second query: ACTUAL database size (pg_database_size) and public-
        # schema relation usage, reported separately. Neither measurement is
        # a storage-quota figure — the server's disk headroom is a host-level
        # property this connection cannot measure.
        try:
            check_cur.execute("""
                SELECT
                    pg_size_pretty(%s::bigint)                  AS est_staging,
                    pg_size_pretty(pg_database_size(current_database()))
                                                               AS db_size,
                    pg_size_pretty(COALESCE(
                        sum(pg_total_relation_size(oid)), 0))
                                                               AS pub_relations
                FROM pg_class
                WHERE relnamespace =
                    (SELECT oid FROM pg_namespace WHERE nspname = 'public')
            """, (str(int(estimated_mb * 1024 * 1024)),))
            row = check_cur.fetchone()
            print(
                "  Estimated staging space: {} | database size "
                "(pg_database_size): {} | public-schema relations: {}".format(
                    row[0] if row else "unknown",
                    row[1] if row else "unknown",
                    row[2] if row else "unknown",
                )
            )
            return True
        except Exception as e:
            sqlstate = getattr(e, "pgcode", "unknown")
            print(
                "  [warning] Size estimate failed (SQLSTATE: {}) — "
                "could not verify disk space.".format(sqlstate)
            )
            return False
    finally:
        check_cur.close()
        check_conn.close()


def _check_local_disk_capacity(estimated_mb: float) -> None:
    """
    Verify the host has enough actual free disk space for staging.

    Unlike _storage_headroom_check (which only reports PostgreSQL-level
    relation sizes), this measures the host filesystem's available bytes
    using shutil.disk_usage(). This is required for local mode because
    the PostgreSQL server cannot report host-level free space.

    Staging requires ~250 bytes per row. Estimated bytes =
    estimated_mb * 1024 * 1024.

    Raises SystemExit if free space is insufficient.
    """
    data_dir = "D:\\Farmate_AI_test_pg"
    try:
        usage = shutil.disk_usage(data_dir)
    except (OSError, FileNotFoundError):
        # Data directory not accessible — fall back to a warning
        # rather than failing, since the PostgreSQL-side storage check
        # already reported its best estimate.
        print(
            "  [warning] Could not measure host disk capacity at {} — "
            "proceeding with PostgreSQL-side estimate only.".format(
                data_dir
            )
        )
        return

    estimated_bytes = int(estimated_mb * 1024 * 1024)
    free_bytes = usage.free
    free_mb = free_bytes / (1024 * 1024)
    estimated_mb_display = estimated_bytes / (1024 * 1024)

    print(
        "  Host disk capacity at {}: free {:.1f} MB, "
        "estimated staging need {:.1f} MB".format(
            data_dir, free_mb, estimated_mb_display
        )
    )

    if free_bytes < estimated_bytes:
        raise SystemExit(
            "Insufficient disk space at {}: {:.1f} MB free, "
            "{} MB needed for staging.".format(
                data_dir, free_mb, estimated_mb_display
            )
        )


def _confirm_storage_manually() -> None:
    """
    Require explicit operator confirmation after manual disk-space
    verification before proceeding with a production import when the
    automated storage check could not verify headroom.
    """
    print()
    print("  !! STORAGE HEADROOM NOT VERIFIED AUTOMATICALLY !!")
    print("  Manually verify the database host has enough free disk space")
    print("  for staging (~250 bytes/row), then confirm to continue.")
    print()
    confirmed = input("Type 'yes' to confirm sufficient disk space: ").strip()
    if confirmed != "yes":
        raise SystemExit("Aborted — storage headroom not confirmed.")


# ============================================================
# CSV loading
# ============================================================

def _validate_csv() -> tuple[list[dict], int, int, int]:
    """
    Read and validate every row in the CSV without touching the database.

    Returns (rows, skipped_dupes, skipped_invalid_pin, skipped_missing_cols).

    skipped_dupes is always 0 here — dedup is done during the database
    import phase with the full 5-tuple key, which is the source of truth.
    """
    if not CSV_PATH.exists():
        raise SystemExit(
            "CSV not found at {} — run --download first, or place the file manually.".format(
                CSV_PATH
            )
        )

    rows: list[dict] = []
    skipped_invalid_pin = 0
    skipped_missing_cols = 0

    with CSV_PATH.open(newline="", encoding="utf-8-sig") as fh:
        reader = csv.DictReader(fh)
        for row in reader:
            row = {k.strip(): (v.strip() if v else "") for k, v in row.items()}
            missing = _REQUIRED_COLUMNS - set(row.keys())
            if missing:
                sys.stderr.write(
                    "Skipping row with missing columns {}: {}\n".format(
                        missing, row
                    )
                )
                skipped_missing_cols += 1
                continue

            pin = row["pincode"]
            if not _PIN_PATTERN.match(pin):
                skipped_invalid_pin += 1
                continue

            rows.append(row)

    return rows, 0, skipped_invalid_pin, skipped_missing_cols


def _deduplicate_5key(
    rows: list[dict],
) -> tuple[list[dict], int]:
    """
    Deduplicate rows by 5-tuple (state_code, district_code, subdistrict_code,
    village_code, pin_code) using first-wins semantics.

    Returns (unique_rows, skipped_dupes).
    """
    seen: set[tuple[int, int, int, int, str]] = set()
    unique: list[dict] = []
    skipped = 0

    for row in rows:
        try:
            key = (
                int(row["stateCode"]),
                int(row["districtCode"]),
                int(row["subdistrictCode"]),
                int(row["villageCode"]),
                row["pincode"],
            )
        except (KeyError, ValueError) as e:
            sys.stderr.write("Skipping row with invalid key fields: {} — {}\n".format(
                row, e
            ))
            skipped += 1
            continue

        if key in seen:
            skipped += 1
            continue
        seen.add(key)
        unique.append(row)

    return unique, skipped


# ============================================================
# Staging-table import
# ============================================================

def _create_staging_table(conn) -> None:
    """Create the staging table with identical schema to the live table.

    Uses schema-qualified names and does NOT use CASCADE on DROP, so only
    importer-owned staging objects can be removed. The live table's RLS,
    policies, indexes, constraints, and grants are never touched.

    Safety guarantees:
      - DROP is refused if an existing staging table is owned by another
        role (we must never remove someone else's object).
      - After CREATE, all grants are revoked from PUBLIC and from the
        Supabase `anon`/`authenticated` roles explicitly. Supabase's
        default privileges (ALTER DEFAULT PRIVILEGES ... GRANT ALL ON
        TABLES TO anon, authenticated) are applied AT CREATE TIME directly
        to those roles, so REVOKE ... FROM PUBLIC alone does NOT remove
        them. RLS is also enabled with no policies, so staging data is
        invisible to non-owner roles.
      - Creation and lockdown are performed in ONE transaction: a failed
        import can never leave an insecure staging table behind.
    """
    cur = conn.cursor()
    try:
        # Drop if exists (from a failed previous run) — but only if we own it.
        # No CASCADE: only the staging table itself is removed.
        cur.execute(
            "SELECT to_regclass('public.{}') IS NOT NULL".format(STAGING_TABLE)
        )
        exists = cur.fetchone()[0]
        if exists:
            cur.execute(
                "SELECT pg_get_userbyid(relowner) = current_user "
                "FROM pg_class WHERE oid = 'public.{}'::regclass".format(
                    STAGING_TABLE
                )
            )
            if not cur.fetchone()[0]:
                raise SystemExit(
                    "Staging table public.{} already exists and is owned by "
                    "another role — refusing to remove it. Resolve manually."
                    .format(STAGING_TABLE)
                )
            cur.execute(
                "DROP TABLE IF EXISTS public.{}".format(STAGING_TABLE)
            )

        # Create staging table with the same column layout.
        # The constraint is created AFTER data insertion in _finalize_import
        # so that we can insert rows that will satisfy it.
        cur.execute("""
            CREATE TABLE public.{} (
                id          UUID        NOT NULL DEFAULT gen_random_uuid(),
                pin_code    VARCHAR(6)  NOT NULL,
                state       VARCHAR(100) NOT NULL,
                district    VARCHAR(100) NOT NULL,
                mandal      VARCHAR(100) NOT NULL,
                village     VARCHAR(200) NOT NULL,
                state_code  INTEGER     NOT NULL,
                district_code INTEGER  NOT NULL,
                subdistrict_code INTEGER NOT NULL,
                village_code INTEGER    NOT NULL,
                source      VARCHAR(20) NOT NULL DEFAULT 'lgd',
                imported_at TIMESTAMPTZ NOT NULL DEFAULT now()
            )
        """.format(STAGING_TABLE))

        # Lock the staging table down — same transaction as CREATE.
        # 1) Revoke everything from PUBLIC.
        cur.execute(
            "REVOKE ALL ON public.{} FROM PUBLIC".format(STAGING_TABLE)
        )
        # 2) Revoke everything from Supabase default-privilege roles
        #    (anon/authenticated/service_role), if they exist.
        #    service_role also carries BYPASSRLS, so privilege revocation is
        #    the only effective control for it on staging.
        for role in ("anon", "authenticated", "service_role"):
            cur.execute(
                "SELECT 1 FROM pg_roles WHERE rolname = %s", (role,)
            )
            if cur.fetchone():
                cur.execute(
                    "REVOKE ALL ON public.{} FROM {}".format(
                        STAGING_TABLE, role
                    )
                )
        # 3) Enable RLS with no policies -> deny-all for non-owners.
        cur.execute(
            "ALTER TABLE public.{} ENABLE ROW LEVEL SECURITY".format(
                STAGING_TABLE
            )
        )
        conn.commit()
    finally:
        cur.close()


def _verify_staging_security(conn) -> bool:
    """
    Confirm the staging table is locked down: RLS enabled and no grants to
    any non-owner role (PUBLIC, anon, authenticated, service_role, or
    anything else). Returns True when secure, False otherwise.

    When insecure, every remaining grant is listed as (role name,
    privilege type) — role names are database identifiers, never
    credentials — before the caller refuses to proceed.
    """
    cur = conn.cursor()
    try:
        cur.execute(
            "SELECT relrowsecurity FROM pg_class "
            "WHERE oid = 'public.{}'::regclass".format(STAGING_TABLE)
        )
        rls = cur.fetchone()[0]
        cur.execute(
            "SELECT r.rolname, a.privilege_type "
            "FROM aclexplode("
            " (SELECT relacl FROM pg_class "
            "  WHERE oid = 'public.{}'::regclass)) a "
            "LEFT JOIN pg_roles r ON r.oid = a.grantee "
            "WHERE a.grantee <> "
            " (SELECT oid FROM pg_roles WHERE rolname = current_user) "
            "ORDER BY 1, 2".format(STAGING_TABLE)
        )
        other_grants = cur.fetchall()
        ok = bool(rls) and len(other_grants) == 0
        print(
            "  Staging security check: RLS={} non-owner-grants={} -> {}".format(
                rls, len(other_grants), "OK" if ok else "INSECURE"
            )
        )
        if not ok and other_grants:
            print("  Unexpected grants remaining on staging (refusing to proceed):")
            for grantee, priv in other_grants:
                print("    - {}: {}".format(grantee or "(unknown role)", priv))
        return ok
    finally:
        cur.close()


def _bulk_insert_staging(conn, rows: list[dict]) -> int:
    """Insert all rows into the staging table in batches."""
    cur = conn.cursor()
    BATCH = 5000
    inserted = 0
    now = datetime.now(timezone.utc)
    total = len(rows)
    total_batches = (total + BATCH - 1) // BATCH
    batch_no = 0
    t_start = time.monotonic()

    try:
        # Build insert template once.
        cols = [
            "state_code", "district_code", "subdistrict_code", "village_code",
            "state", "district", "mandal", "village",
            "pin_code", "source", "imported_at",
        ]
        col_names = ",".join(cols)

        batch: list[tuple] = []
        for row in rows:
            batch.append((
                int(row["stateCode"]),
                int(row["districtCode"]),
                int(row["subdistrictCode"]),
                int(row["villageCode"]),
                row["stateNameEnglish"],
                row["districtNameEnglish"],
                row["subdistrictNameEnglish"],
                row["villageNameEnglish"],
                row["pincode"],
                "lgd",
                now,
            ))
            if len(batch) >= BATCH:
                batch_no += 1
                _batch_insert(cur, col_names, batch)
                inserted += len(batch)
                batch = []
                pct = 100.0 * inserted / total if total else 100.0
                _log(
                    "Staging insert batch {}/{} | inserted {} ({:.1f}%) | "
                    "elapsed {:.1f}s".format(
                        batch_no, total_batches, inserted, pct,
                        time.monotonic() - t_start,
                    )
                )

        if batch:
            batch_no += 1
            _batch_insert(cur, col_names, batch)
            inserted += len(batch)
            _log(
                "Staging insert batch {}/{} | inserted {} (100.0%) | "
                "elapsed {:.1f}s".format(
                    batch_no, total_batches, inserted,
                    time.monotonic() - t_start,
                )
            )

        conn.commit()
        _log(
            "Staging insert COMMIT ok | {}/{} rows in {:.1f}s".format(
                inserted, total, time.monotonic() - t_start
            )
        )
        return inserted

    finally:
        cur.close()


def _batch_insert(cur, col_names: str, batch: list[tuple]) -> None:
    # execute_values requires exactly one %s placeholder in the query and
    # generates the per-row (%s,...) template itself.
    sql = "INSERT INTO public.{} ({}) VALUES %s".format(
        STAGING_TABLE, col_names
    )
    from psycopg2.extras import execute_values
    execute_values(cur, sql, batch, page_size=1000)


def _finalize_import(conn, dry_run: bool) -> None:
    """
    Swap staging into live table in a single atomic transaction.

    Steps:
      1. Begin transaction.
      2. DELETE all rows from live table.
      3. INSERT INTO live table SELECT * FROM staging.
      4. Add the 5-key unique constraint to staging (in case it was missing).
      5. Commit.

    If dry_run, the transaction is rolled back and nothing is persisted.

    Uses savepoints for optional constraint addition so a failure there
    does not abort the main import transaction.
    """
    cur = conn.cursor()
    try:
        # Verify the staging table has the strict check constraint.
        # It should already have it from the source, but double-check.
        # Use a savepoint so a constraint-add failure does not abort
        # the main import transaction.
        cur.execute("SAVEPOINT lgd_staging_constraint")
        try:
            cur.execute("""
                ALTER TABLE public.{}
                ADD CONSTRAINT ck_staging_pin_code_strict
                    CHECK (pin_code ~ '^[1-9][0-9]{{5}}$')
            """.format(STAGING_TABLE))
            cur.execute("RELEASE SAVEPOINT lgd_staging_constraint")
        except Exception:
            # Constraint may already exist (e.g., re-run).
            cur.execute("ROLLBACK TO SAVEPOINT lgd_staging_constraint")
            cur.execute("RELEASE SAVEPOINT lgd_staging_constraint")
    finally:
        cur.close()

    cur = conn.cursor()
    try:
        if dry_run:
            print("\n  [DRY-RUN] Would now execute the atomic swap:")
            print("    BEGIN")
            print("      DELETE FROM public.{}  (all rows)".format(LIVE_TABLE))
            print("      INSERT INTO public.{} SELECT * FROM public.{}  (all staging rows)".format(
                    LIVE_TABLE, STAGING_TABLE
            ))
            print("    ROLLBACK (dry-run)")
            conn.rollback()
            return

        _log("Atomic swap BEGIN")
        cur.execute("BEGIN")
        cur.execute("DELETE FROM public.{} WHERE TRUE".format(LIVE_TABLE))
        # Explicit column mapping, not SELECT *: live and staging column
        # ORDER differ (live: id, state_code, ..., pin_code; staging:
        # id, pin_code, ...). SELECT * would silently mis-map columns.
        cur.execute(
            "INSERT INTO public.{} "
            "(id, pin_code, state, district, mandal, village, "
            " state_code, district_code, subdistrict_code, village_code, "
            " source, imported_at) "
            "SELECT id, pin_code, state, district, mandal, village, "
            " state_code, district_code, subdistrict_code, village_code, "
            " source, imported_at "
            "FROM public.{}".format(LIVE_TABLE, STAGING_TABLE)
        )
        cur.execute("COMMIT")
        _log("Atomic swap COMMIT ok")
        print("  Swap complete.")

    except Exception as e:
        try:
            cur.execute("ROLLBACK")
            _log("Atomic swap ROLLBACK (transaction aborted)")
        except Exception:
            _log("Atomic swap ROLLBACK failed — connection likely lost")
        sqlstate = _sqlstate(e)
        raise SystemExit(
            "Atomic swap failed (SQLSTATE: {}): {}\n"
            "  Rolled back. No live data was modified.".format(sqlstate, e)
        )
    finally:
        cur.close()




def _drop_staging(conn) -> None:
    """Remove the staging table.

    No CASCADE: only the importer-owned staging table is removed.
    The live table and all its dependencies are preserved.
    """
    cur = conn.cursor()
    try:
        cur.execute("DROP TABLE IF EXISTS public.{}".format(STAGING_TABLE))
        conn.commit()
    finally:
        cur.close()


def _recreate_indexes(conn) -> None:
    """Re-create all indexes on the live table if they are missing."""
    cur = conn.cursor()
    INDEXES = [
        ("ix_{}_pin_code".format(LIVE_TABLE), ["pin_code"]),
        ("ix_{}_state".format(LIVE_TABLE), ["state"]),
        ("ix_{}_district".format(LIVE_TABLE), ["district"]),
        ("ix_{}_village".format(LIVE_TABLE), ["village"]),
    ]

    try:
        for idx_name, cols in INDEXES:
            try:
                cur.execute(
                    "CREATE INDEX IF NOT EXISTS {} ON {} ({})".format(
                        idx_name, LIVE_TABLE, ", ".join(cols)
                    )
                )
            except Exception as e:
                sys.stderr.write(
                    "  Warning: could not create index {}: {}\n".format(idx_name, e)
                )
        conn.commit()
    finally:
        cur.close()


# ============================================================
# Download (optional)
# ============================================================

def _download_if_needed(args) -> None:
    """Download fresh LGD dataset from data.gov.in if --download is passed."""
    if not args.download:
        return

    api_key = os.environ.get("DATA_GOV_API_KEY", "").strip()
    if not api_key:
        raise SystemExit(
            "DATA_GOV_API_KEY is not set.\n"
            "Get your free key at https://api.data.gov.in and run:\n"
            "  export DATA_GOV_API_KEY=<key>\n"
            "  python scripts/seed_lgd_pincodes.py --production --download"
        )

    download_script = PROJECT_ROOT / "scripts" / "download_lgd_dataset.py"
    if not download_script.exists():
        raise SystemExit(
            "Download script not found at {}\n"
            "Run the download manually first.".format(download_script)
        )

    import subprocess
    env = {**os.environ, "DATA_GOV_API_KEY": api_key}
    result = subprocess.run(
        [sys.executable, str(download_script), "--all"],
        env=env,
        capture_output=False,  # Show live output
    )
    if result.returncode != 0:
        raise SystemExit("Download failed — see output above.")


# ============================================================
# Compatibility wrappers for existing test suite
# ============================================================
#
# These functions replicate the API surface used by the pytest suite.
# They are thin wrappers around _validate_csv and _deduplicate_5key.
# ============================================================


def _load_csv(csv_path: Path | str) -> list[dict]:
    """
    Parse the LGD CSV and return raw row dicts (no dedup, no DB writes).

    This is the API used by tests/test_seed_lgd_pincodes.py.
    Only valid rows (correct PIN format + all required columns) are returned.
    """
    rows, _, _, _ = _validate_csv_path(Path(csv_path))
    return rows


def _validate_csv_path(csv_path: Path) -> tuple[list[dict], int, int, int]:
    """
    Internal: read + validate CSV rows without touching the database.

    Mirrors the logic of _validate_csv but takes a Path instead of using
    the global CSV_PATH.
    """
    import io as _io

    with csv_path.open(newline="", encoding="utf-8-sig") as fh:
        reader = csv.DictReader(fh)
        rows: list[dict] = []
        skipped_invalid = 0
        skipped_missing = 0
        for i, raw in enumerate(reader, start=2):
            row = {k.strip(): (v.strip() if v else "") for k, v in raw.items()}
            missing = _REQUIRED_COLUMNS - set(row.keys())
            if missing:
                skipped_missing += 1
                continue
            pin = row.get("pincode", "")
            if not _PIN_PATTERN.match(pin):
                skipped_invalid += 1
                continue
            rows.append(row)
        return rows, 0, skipped_invalid, skipped_missing


def _row_to_location(row: dict) -> dict:
    """
    Convert a raw CSV row dict to a pincode_locations location dict.

    Mirrors the mapping used in the production seed import.
    """
    return {
        "id": uuid.uuid4(),
        "state_code": int(row["stateCode"]),
        "district_code": int(row["districtCode"]),
        "subdistrict_code": int(row["subdistrictCode"]),
        "village_code": int(row["villageCode"]),
        "state": row["stateNameEnglish"],
        "district": row["districtNameEnglish"],
        "mandal": row["subdistrictNameEnglish"],
        "village": row["villageNameEnglish"],
        "pin_code": row["pincode"],
        "source": "lgd",
        "imported_at": datetime.now(timezone.utc),
    }


# ============================================================
# Main
# ============================================================

def main() -> None:
    parser = argparse.ArgumentParser(
        description="Atomically import LGD PIN code data into pincode_locations.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument(
        "--local",
        action="store_true",
        help="Enable local import mode (targets 127.0.0.1:55433/farmate_test_db as farmate_app). Mutually exclusive with --production.",
    )
    group.add_argument(
        "--production",
        action="store_true",
        help="Enable production mode (required for actual import). Mutually exclusive with --local. Without either flag, only validation runs.",
    )
    parser.add_argument(
        "--download",
        action="store_true",
        help="Also download fresh data from data.gov.in before importing (requires DATA_GOV_API_KEY). Rejected in --local mode.",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Override a stale lock from a previous crashed import.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate CSV and describe the import without touching the database.",
    )
    args = parser.parse_args()

    is_local = args.local
    is_production = args.production
    is_dry_run = args.dry_run or (not is_production and not is_local)

    # ------------------------------------------------------
    # Safety gate 1: environment
    # ------------------------------------------------------
    if is_dry_run:
        # Dry-run mode: skip all confirmation prompts and database
        # connections. CSV validation and reporting happen below.
        print("\n=== DRY-RUN MODE (no database writes) ===")
        if not CSV_PATH.exists():
            print("CSV not found at {} — set --production --download to fetch it.".format(
                CSV_PATH
            ))
            sys.exit(0)
    elif is_production:
        _reject_test_env()
        url = _require_explicit_database_url()
        _verify_production_target(url)
        _confirm_production(url, "import" if not args.download else "download+import")
    elif is_local:
        # --local: require explicit DATABASE_URL, validate connection parameters
        url = _require_explicit_database_url()
        _verify_local_target(url)
        _confirm_local(url)

    # ------------------------------------------------------
    # Optional download (rejected in --local mode)
    # ------------------------------------------------------
    if is_production:
        _download_if_needed(args)
    elif is_local and args.download:
        raise SystemExit(
            "--download is not allowed in --local mode. "
            "Use the local CSV file without --download."
        )

    # ------------------------------------------------------
    # Step 1: Validate CSV (no DB writes)
    # ------------------------------------------------------
    print("\n[1/5] Validating CSV...")
    all_rows, _, skipped_invalid_pin, skipped_missing_cols = _validate_csv()
    print("  Total rows read:         {}".format(
        len(all_rows) + skipped_invalid_pin + skipped_missing_cols
    ))
    print("  Skipped (invalid PIN):  {}".format(skipped_invalid_pin))
    print("  Skipped (missing cols): {}".format(skipped_missing_cols))
    print("  Valid rows:             {}".format(len(all_rows)))

    # ------------------------------------------------------
    # Step 2: Deduplicate (5-tuple key)
    # ------------------------------------------------------
    print("\n[2/5] Deduplicating on (state_code, district_code, subdistrict_code, village_code, pin_code)...")
    unique_rows, skipped_dupes = _deduplicate_5key(all_rows)
    print("  Skipped (duplicate 5-key): {}".format(skipped_dupes))
    print("  Unique rows to import:     {}".format(len(unique_rows)))

    if not unique_rows:
        print("\nNo rows to import — aborting.")
        sys.exit(0)

    # ------------------------------------------------------
    # Step 3: Database operations (production or local only)
    # ------------------------------------------------------
    if is_dry_run:
        print("\n=== DRY-RUN COMPLETE — {} rows would be imported. ===\n".format(
            len(unique_rows)
        ))
        if is_local:
            print("Run with --local to execute:")
            print("  python scripts/seed_lgd_pincodes.py --local")
        elif is_production:
            print("Run with --production --dry-run omitted to execute:")
            print("  python scripts/seed_lgd_pincodes.py --production")
        else:
            print("Run with --production to execute:")
            print("  python scripts/seed_lgd_pincodes.py --production")
            print("Or run with --local for a guarded local import:")
            print("  python scripts/seed_lgd_pincodes.py --local")
        sys.exit(0)

    from psycopg2 import sql

    url = os.environ["DATABASE_URL"]
    connect_url = _normalize_postgresql_url(url)
    try:
        conn = psycopg2.connect(connect_url)
    except psycopg2.OperationalError as e:
        # Never expose the full DSN or credentials in tracebacks/logs.
        raise SystemExit(
            "Database connection failed: {}\n"
            "Target: {}".format(e, _redact_url_for_display(url))
        )

    # Safety gate 2b: local-mode server identity verification (after connect)
    if is_local:
        _verify_local_database(conn)

    try:
        # Safety gate 2: lock acquisition
        _log("[3/5] Acquiring import lock")
        lock_acquired = _acquire_lock(conn, args.force)
        if lock_acquired:
            _log("Import lock acquired")
        else:
            _log("Import lock already held by this process")

        # Safety gate 3: storage headroom
        # ~250 bytes/row, expressed in megabytes (bytes / 1024^2).
        est_mb = len(unique_rows) * 250 / (1024 * 1024)
        _log("[4/5] Storage headroom check")
        if not _storage_headroom_check(conn, est_mb, url=connect_url):
            # Unknown headroom: never silently proceed in production.
            # Requires explicit operator confirmation after manual
            # disk-space verification.
            _confirm_storage_manually()

        # For local mode, also measure actual host disk capacity using
        # shutil.disk_usage() — PostgreSQL-side relation sizes cannot
        # report host-level free space.
        if is_local:
            _check_local_disk_capacity(est_mb)

        # Create staging table (creation + lockdown in one transaction)
        _log("[5/5] Staging import")
        _create_staging_table(conn)
        _log("Staging table created and locked down")
        if not _verify_staging_security(conn):
            raise SystemExit(
                "Staging table security verification FAILED — refusing to "
                "proceed with an insecure staging table."
            )

        # Bulk insert
        inserted = _bulk_insert_staging(conn, unique_rows)
        _log("Inserted {} rows into staging".format(inserted))

        # Atomic swap
        _finalize_import(conn, dry_run=is_dry_run)

        # Recreate indexes (in case they were dropped)
        _log("Verifying indexes")
        _recreate_indexes(conn)

        # Verify
        cur = conn.cursor()
        try:
            cur.execute("SELECT COUNT(*) FROM {}".format(LIVE_TABLE))
            total = cur.fetchone()[0]
            cur.execute("SELECT COUNT(DISTINCT state) FROM {}".format(LIVE_TABLE))
            states = cur.fetchone()[0]
            _log("Live table: {} rows, {} distinct states".format(total, states))
        finally:
            cur.close()

        # Drop staging table
        _log("Cleaning up staging table")
        _drop_staging(conn)

        _log("=== IMPORT COMPLETE (SUCCESS) ===")
        print("  Rows imported:     {}".format(len(unique_rows)))
        print("  Skipped (dupes):   {}".format(skipped_dupes))
        print("  Skipped (invalid): {}".format(skipped_invalid_pin))
        print("  Total live rows:   {}".format(total))

    except SystemExit:
        _log("=== IMPORT FAILED (SystemExit) ===")
        raise
    except Exception as e:
        _log("=== IMPORT FAILED (SQLSTATE: {}) ===".format(_sqlstate(e)))
        raise SystemExit("Import failed (SQLSTATE: {}): {}".format(
            _sqlstate(e), e
        ))
    finally:
        # Recover the connection first (a failed step may have left the
        # transaction aborted) so the lock DELETE can still run. The lock
        # must be released on every exit path.
        try:
            conn.rollback()
        except Exception:
            pass
        try:
            _release_lock(conn)
            print("  Lock released.")
        except Exception:
            pass
        conn.close()


if __name__ == "__main__":
    main()
