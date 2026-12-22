#!/usr/bin/env python3
"""
Safe, repeatable backfill of missing timezone values on existing farms.

Usage (from the backend/ directory):

    # Local/test mode (default): requires APP_ENV=test
    python -m scripts.backfill_farm_timezones [--dry-run | --execute]

    # Production mode: requires APP_ENV=production + explicit DATABASE_URL
    python -m scripts.backfill_farm_timezones --production --dry-run
    python -m scripts.backfill_farm_timezones --production --execute

Environment:
    APP_ENV must be 'test' for local mode, 'production' for production mode.
    DATABASE_URL must be explicitly exported for production mode.
    Always verify the database host before connecting.

Safety guarantees:
    - Idempotent: re-running produces the same result.
    - No silent fallback timezone.
    - No destructive operations.
    - Production access requires --production flag + APP_ENV=production
      + explicitly-exported DATABASE_URL + expected Alembic revision.
    - Production Supabase hosts are rejected unless ALL production
      authorization conditions are satisfied.
    - Production --dry-run opens the session transaction READ ONLY, so any
      accidental write fails at the server (nothing is ever persisted).
    - Production --execute commits in a single atomic transaction.
    - Only farms with timezone IS NULL are updated. Existing non-NULL
      timezones (valid or invalid) remain unchanged and are reported
      separately.
"""

from __future__ import annotations

import argparse
import logging
import os
import sys
from uuid import UUID

# Ensure the project root is on the path for imports.
_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _ROOT)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("backfill_farm_timezones")

# Expected Alembic revision for the connected database. This is the
# latest legitimate schema head (includes the service_role revocation
# migration on pincode_locations).
EXPECTED_ALEMBIC_REVISION = "e2b3c4d5f6a7"

# Supabase production hosts. Rejected unless ALL production authorization
# conditions (--production + APP_ENV=production + explicit DATABASE_URL) are met.
PRODUCTION_HOSTS = ("supabase.co", "supabase.com", "pooler.supabase")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _mask_db_url(db_url: str) -> str:
    """Return a host-only label for logging, never credentials or full URL."""
    if "@" in db_url:
        return db_url.split("@")[-1]
    return db_url


def _is_production_host(db_url: str | None) -> bool:
    """True when the URL resolves to a Supabase production host."""
    if not db_url:
        return False
    lowered = db_url.lower()
    return any(host in lowered for host in PRODUCTION_HOSTS)


# ---------------------------------------------------------------------------
# Environment verification
# ---------------------------------------------------------------------------


def _verify_environment(*, production: bool) -> None:
    """
    Verify the environment before connecting to any database.

    Local mode (--production absent):
        - APP_ENV should be 'test' (warns otherwise, but allows proceed).
        - Reject production Supabase hosts outright.

    Production mode (--production present):
        - APP_ENV must be exactly 'production' (checked in raw os.environ
          before Settings() can load .env values).
        - DATABASE_URL must be explicitly set in os.environ (not from .env).
        - Production Supabase hosts are permitted only when all of the
          above conditions are satisfied.
        - After connecting, the Alembic revision must match
          EXPECTED_ALEMBIC_REVISION (verified in main()).
    """
    # --- Raw environment checks (before Settings() loads .env values) ---
    if production:
        if os.environ.get("APP_ENV") != "production":
            logger.error(
                "APP_ENV=%r but --production requires APP_ENV='production'. "
                "Export APP_ENV=production and DATABASE_URL, then re-run.",
                os.environ.get("APP_ENV"),
            )
            sys.exit(1)

        if "DATABASE_URL" not in os.environ:
            logger.error(
                "DATABASE_URL is not explicitly set in the environment. "
                "Export DATABASE_URL and re-run with --production."
            )
            sys.exit(1)

        logger.info("Production mode authorized: APP_ENV=production confirmed.")

    # Refuse an explicitly-exported production Supabase URL before Settings()
    # is constructed: Settings loads .env and validates production config,
    # which would otherwise mask this clear, deliberate refusal.
    raw_db_url = os.environ.get("DATABASE_URL")
    if not production and _is_production_host(raw_db_url):
        logger.error(
            "Production Supabase host detected. "
            "This script must not connect to production unless --production "
            "with APP_ENV=production and explicit DATABASE_URL is used. "
            "Aborting."
        )
        sys.exit(1)

    from app.core.config import settings

    # DATABASE_URL may come from the environment (explicitly exported)
    # or from .env via settings. Check the raw environment first so the
    # value reflects what the operator actually set, not a stale .env.
    db_url = raw_db_url if raw_db_url else settings.DATABASE_URL
    env = settings.APP_ENV

    # Reject production Supabase hosts unless production is fully authorized.
    # In production mode with APP_ENV=production and explicit DATABASE_URL,
    # Supabase hosts are permitted (the operator has explicitly opted in).
    if production:
        pass  # Already authorized above; Supabase host is permitted.
    elif _is_production_host(db_url):
        logger.error(
            "Production Supabase host detected. "
            "This script must not connect to production unless --production "
            "with APP_ENV=production and explicit DATABASE_URL is used. "
            "Aborting."
        )
        sys.exit(1)

    if not production:
        # Local/test mode: warn if APP_ENV is not 'test'.
        if env != "test":
            logger.warning(
                "APP_ENV=%r (expected 'test'). "
                "Proceeding anyway — verify this is intentional.",
                env,
            )

    host_label = _mask_db_url(db_url)
    logger.info("Target database: %s", host_label)


def verify_alembic_revision(db_url: str, expected_revision: str) -> bool:
    """
    Check that the connected database is at the expected Alembic revision.
    Returns True if the revision matches, False otherwise.
    """
    from alembic.config import Config
    from alembic.runtime.migration import MigrationContext
    from sqlalchemy import create_engine

    engine = create_engine(db_url)
    try:
        with engine.connect() as conn:
            context = MigrationContext.configure(conn)
            current_rev = context.get_current_revision()
        if isinstance(current_rev, (tuple, list)):
            current_rev = current_rev[0] if current_rev else None
        return current_rev == expected_revision
    except Exception:
        logger.exception("Failed to verify Alembic revision.")
        return False
    finally:
        engine.dispose()


# ---------------------------------------------------------------------------
# Core backfill logic
# ---------------------------------------------------------------------------


def backfill_farm_timezones(*, dry_run: bool = True) -> dict:
    """
    Resolve and backfill missing timezone values for farms with
    timezone IS NULL.

    Returns a summary dict with resolved/skipped/failed counts.

    Only farms with timezone IS NULL are considered for updates.
    Farms with existing non-NULL timezones (valid or invalid) are
    left unchanged and reported separately.

    All database writes occur in a single transaction. When dry_run=True,
    the session transaction is opened READ ONLY, so no write can succeed
    (no changes persisted). When dry_run=False, the transaction is
    committed atomically.
    """
    # Import all models first so SQLAlchemy relationship resolution works.
    import app.database.models  # noqa: F401

    from app.core.timezone_utils import is_valid_timezone
    from app.database.session import SessionLocal
    from app.modules.farm.models import Farm
    from app.modules.locations.timezone_resolver import resolve_timezone

    db = SessionLocal()

    if dry_run:
        # Open the session's transaction explicitly in read-only mode so any
        # accidental write fails at the server instead of silently persisting.
        db.connection().exec_driver_sql("SET TRANSACTION READ ONLY")

    try:
        farms = db.query(Farm).all()
    except Exception:
        logger.exception("Failed to query farms table.")
        sys.exit(1)

    total = len(farms)
    logger.info("Scanning %d farm(s).", total)

    resolved: list[tuple[UUID, str]] = []
    skipped: list[tuple[UUID, str, str]] = []  # id, reason, detail
    failed: list[tuple[UUID, str]] = []

    for farm in farms:
        identifier = f"farm {farm.id} ({farm.farm_name})"

        # --- Only farms with timezone IS NULL are candidates for update ---
        if farm.timezone is not None:
            if is_valid_timezone(farm.timezone):
                skipped.append((farm.id, "already_set", farm.timezone))
                logger.info(
                    "  %-50s  -> skipped (already set to %s)",
                    f"{farm.farm_name} ({farm.village}, {farm.district})",
                    farm.timezone,
                )
            else:
                skipped.append(
                    (farm.id, "invalid_timezone", str(farm.timezone))
                )
                logger.warning(
                    "  %-50s  -> skipped (invalid persisted timezone %r; "
                    "left unchanged)",
                    f"{farm.farm_name} ({farm.village}, {farm.district})",
                    farm.timezone,
                )
            continue

        # timezone IS NULL — check coordinates.
        latitude = farm.latitude
        longitude = farm.longitude

        if latitude is None or longitude is None:
            skipped.append((farm.id, "no_coordinates", ""))
            logger.warning(
                "  %-50s  -> skipped (no coordinates — cannot resolve "
                "timezone)",
                f"{farm.farm_name} ({farm.village}, {farm.district})",
            )
            continue

        tz_id = resolve_timezone(latitude, longitude)

        if tz_id is None:
            failed.append((farm.id, f"unresolved ({latitude}, {longitude})"))
            logger.error(
                "  %-50s  -> failed (timezone could not be resolved from "
                "coordinates (%s, %s))",
                f"{farm.farm_name} ({farm.village}, {farm.district})",
                latitude,
                longitude,
            )
            continue

        # Resolve succeeded — never a hardcoded fallback.
        resolved.append((farm.id, tz_id))
        logger.info(
            "  %-50s  -> %s",
            f"{farm.farm_name} ({farm.village}, {farm.district})",
            tz_id,
        )

        if not dry_run:
            farm.timezone = tz_id
            db.add(farm)

    if not dry_run:
        try:
            db.commit()
        except Exception:
            logger.exception("Failed to commit timezone updates.")
            db.rollback()
            sys.exit(1)
    # Dry-run: the transaction was opened READ ONLY above; nothing was
    # written. It ends when the session/process exits — no commit or
    # rollback here (a rollback would expire the session's ORM state).

    return {
        "total": total,
        "resolved": len(resolved),
        "skipped": len(skipped),
        "failed": len(failed),
        "dry_run": dry_run,
        "resolved_farms": resolved,
        "skipped_reasons": {
            str(i): {"reason": r, "detail": d}
            for i, r, d in skipped
        },
        "failed_farms": {
            str(i): reason for i, reason in failed
        },
    }


# ---------------------------------------------------------------------------
# CLI entry point
# ---------------------------------------------------------------------------


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Backfill timezone values on existing farms.",
    )
    parser.add_argument(
        "--production",
        action="store_true",
        default=False,
        help="Authorize production access. Requires APP_ENV=production "
        "and DATABASE_URL explicitly set in the environment.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        default=True,
        help="Show what would change without writing to the database "
        "(default; read-only transaction — changes are rolled back).",
    )
    parser.add_argument(
        "--execute",
        dest="dry_run",
        action="store_false",
        help="Apply changes to the database.",
    )
    args = parser.parse_args()

    _verify_environment(production=args.production)

    # Import settings here to get DATABASE_URL after verification.
    from app.core.config import settings

    # Use raw os.environ DATABASE_URL if explicitly set, otherwise fall back
    # to settings.DATABASE_URL (which may come from .env).
    raw_db_url = os.environ.get("DATABASE_URL")
    db_url = raw_db_url if raw_db_url else settings.DATABASE_URL

    # Verify Alembic revision before connecting for actual work.
    if not verify_alembic_revision(db_url, EXPECTED_ALEMBIC_REVISION):
        logger.error(
            "Database is not at expected Alembic revision %s. "
            "Run migrations first, then re-run this script.",
            EXPECTED_ALEMBIC_REVISION,
        )
        sys.exit(1)

    mode = "DRY-RUN" if args.dry_run else "EXECUTE"
    scope = "PRODUCTION" if args.production else "LOCAL/TEST"
    logger.info("Starting backfill — scope: %s, mode: %s", scope, mode)

    result = backfill_farm_timezones(dry_run=args.dry_run)

    logger.info(
        "Backfill complete. total=%d resolved=%d skipped=%d failed=%d",
        result["total"],
        result["resolved"],
        result["skipped"],
        result["failed"],
    )

    if result["failed"]:
        logger.warning(
            "The following farms could not have their timezone resolved:\n%s",
            "\n".join(
                f"  {fid}: {reason}" for fid, reason in result["failed_farms"].items()
            ),
        )
        logger.info(
            "To fix, provide valid coordinates (latitude, longitude) and re-run.",
        )


if __name__ == "__main__":
    main()
