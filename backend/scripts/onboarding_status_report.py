"""Read-only farmer-onboarding reconciliation report.

Usage (from ``backend/``)::

    python scripts/onboarding_status_report.py \
        --database-url "postgresql+psycopg://<user>:<password>@<host>:<port>/<db>"

    # machine readable
    python scripts/onboarding_status_report.py --database-url ... --json

This tool is strictly read-only:

* it issues SELECT statements only;
* it never commits, updates, inserts or deletes;
* it never deletes or recreates farmer profiles.

``farmers.onboarding_completed`` is the authoritative completion flag.
``profile_completion`` is progress information and is never treated as
proof of completion on its own. The existence of a farm is reported as
context only and is never used to infer onboarding completion.
"""

from __future__ import annotations

import argparse
import json
import os
from dataclasses import asdict, dataclass, field
from enum import StrEnum

from sqlalchemy import create_engine, func, select
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session

from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User


class OnboardingClass(StrEnum):
    COMPLETED = "completed"
    PENDING = "pending"
    INCONSISTENT = "inconsistent"
    UNKNOWN = "unknown"
    NO_PROFILE = "no_profile"


@dataclass(frozen=True)
class OnboardingRow:
    user_id: str
    email: str
    farmer_id: str | None
    onboarding_completed: bool | None
    profile_completion: int | None
    preferred_language: str | None
    experience_years: int | None
    farm_count: int
    classification: str
    backfill_candidate: bool
    reason: str


@dataclass
class OnboardingReport:
    rows: list[OnboardingRow] = field(default_factory=list)

    def count(self, classification: OnboardingClass) -> int:
        return sum(1 for row in self.rows if row.classification == classification)

    @property
    def summary(self) -> dict[str, int]:
        return {
            "total_users": len(self.rows),
            "completed": self.count(OnboardingClass.COMPLETED),
            "pending": self.count(OnboardingClass.PENDING),
            "inconsistent": self.count(OnboardingClass.INCONSISTENT),
            "unknown": self.count(OnboardingClass.UNKNOWN),
            "no_profile": self.count(OnboardingClass.NO_PROFILE),
            "backfill_candidates": sum(
                1 for row in self.rows if row.backfill_candidate
            ),
        }

    def to_dict(self) -> dict:
        return {
            "summary": self.summary,
            "rows": [asdict(row) for row in self.rows],
        }


def classify(
    farmer: Farmer | None,
    farm_count: int,
) -> tuple[OnboardingClass, bool, str]:
    """Classify one user's onboarding state.

    Returns ``(classification, backfill_candidate, reason)``. A
    ``backfill_candidate`` is a proposal only: applying it requires
    explicit approval.
    """

    if farmer is None:
        return (
            OnboardingClass.NO_PROFILE,
            False,
            "no farmer profile",
        )

    completion = farmer.profile_completion
    language = (farmer.preferred_language or "").strip()

    if farmer.onboarding_completed is True:
        if completion == 100 and language:
            return (
                OnboardingClass.COMPLETED,
                False,
                "onboarding_completed=true with profile_completion=100",
            )

        return (
            OnboardingClass.INCONSISTENT,
            False,
            "onboarding_completed=true but profile_completion is "
            f"{completion} or language is missing; review required",
        )

    if farmer.onboarding_completed is False:
        if completion >= 100:
            return (
                OnboardingClass.INCONSISTENT,
                False,
                "onboarding_completed=false but profile_completion="
                f"{completion}; review required",
            )

        if language and farmer.experience_years is not None:
            return (
                OnboardingClass.PENDING,
                True,
                "profile has language and experience but "
                "onboarding_completed=false; possible backfill - "
                "requires approval",
            )

        return (
            OnboardingClass.PENDING,
            False,
            "profile exists but onboarding information is incomplete",
        )

    return (
        OnboardingClass.UNKNOWN,
        False,
        "onboarding_completed is NULL (legacy row); review required",
    )


def build_report(db: Session) -> OnboardingReport:
    """Build the report using read-only queries."""

    pairs = db.execute(
        select(User, Farmer)
        .outerjoin(Farmer, Farmer.user_id == User.id)
        .order_by(User.created_at, User.id)
    ).all()

    farm_counts = dict(
        db.execute(
            select(Farm.farmer_id, func.count(Farm.id)).group_by(Farm.farmer_id)
        ).all()
    )

    rows: list[OnboardingRow] = []

    for user, farmer in pairs:
        farm_count = int(farm_counts.get(farmer.id, 0)) if farmer else 0
        classification, candidate, reason = classify(farmer, farm_count)

        rows.append(
            OnboardingRow(
                user_id=str(user.id),
                email=user.email,
                farmer_id=str(farmer.id) if farmer else None,
                onboarding_completed=(
                    farmer.onboarding_completed if farmer else None
                ),
                profile_completion=farmer.profile_completion if farmer else None,
                preferred_language=(
                    farmer.preferred_language if farmer else None
                ),
                experience_years=farmer.experience_years if farmer else None,
                farm_count=farm_count,
                classification=str(classification),
                backfill_candidate=candidate,
                reason=reason,
            )
        )

    return OnboardingReport(rows=rows)


def render_text(report: OnboardingReport) -> str:
    summary = report.summary
    lines = [
        "Farmer onboarding status report (read-only)",
        "-------------------------------------------",
        f"Users inspected        : {summary['total_users']}",
        f"Completed              : {summary['completed']}",
        f"Pending                : {summary['pending']}",
        f"Inconsistent           : {summary['inconsistent']}",
        f"Unknown (legacy)       : {summary['unknown']}",
        f"No farmer profile      : {summary['no_profile']}",
        f"Possible backfill      : {summary['backfill_candidates']}",
        "",
        "Rows:",
    ]

    for row in report.rows:
        lines.append(
            f"- {row.email} | class={row.classification} "
            f"| completed_flag={row.onboarding_completed} "
            f"| profile_completion={row.profile_completion} "
            f"| experience={row.experience_years} "
            f"| farms={row.farm_count} "
            f"| backfill_candidate={row.backfill_candidate}"
        )
        lines.append(f"    reason: {row.reason}")

    lines.extend(
        [
            "",
            "No database changes were made. Backfill candidates are",
            "proposals only and require separate approval.",
        ]
    )

    return "\n".join(lines)


def redact_url(url: str) -> str:
    try:
        return make_url(url).render_as_string(hide_password=True)
    except Exception:
        return "<unparseable database url>"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Read-only farmer onboarding reconciliation report. "
            "Never modifies the database."
        )
    )
    parser.add_argument(
        "--database-url",
        default=None,
        help=(
            "SQLAlchemy database URL. Defaults to the DATABASE_URL "
            "environment variable. The target is printed with the "
            "password redacted."
        ),
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Emit machine-readable JSON instead of text.",
    )

    args = parser.parse_args(argv)

    url = args.database_url or os.environ.get("DATABASE_URL", "")

    if not url.strip():
        print("No database URL supplied (--database-url or DATABASE_URL).")
        return 2

    print(f"Target: {redact_url(url)}")

    engine = create_engine(url)

    try:
        with Session(engine) as session:
            report = build_report(session)
            session.rollback()
    finally:
        engine.dispose()

    if args.json:
        print(json.dumps(report.to_dict(), indent=2))
    else:
        print(render_text(report))

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
