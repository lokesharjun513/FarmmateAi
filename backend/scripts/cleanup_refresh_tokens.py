"""Delete refresh tokens that expired beyond a grace period.

Maintenance command (safe to run from a cron/scheduled job):

    cd backend
    uv run python scripts/cleanup_refresh_tokens.py --dry-run
    uv run python scripts/cleanup_refresh_tokens.py

Only rows whose ``expires_at`` is older than ``--grace-days`` (default 7)
are deleted. Unexpired rotated/revoked rows are preserved because they are
still needed for replay detection inside their token family. Running the
command against the live database is an operator action; the script never
touches anything else.
"""

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.database.session import SessionLocal  # noqa: E402
from app.modules.identity.refresh_service import (  # noqa: E402
    cleanup_refresh_tokens,
    count_expired_refresh_tokens,
)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--grace-days",
        type=int,
        default=7,
        help="Keep expired rows this many days for investigation (default 7).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Only report how many rows would be deleted.",
    )
    args = parser.parse_args(argv)

    db = SessionLocal()
    try:
        if args.dry_run:
            count = count_expired_refresh_tokens(db, grace_days=args.grace_days)
            print(f"{count} expired refresh token(s) would be deleted.")
        else:
            count = cleanup_refresh_tokens(db, grace_days=args.grace_days)
            print(f"{count} expired refresh token(s) deleted.")
    finally:
        db.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
