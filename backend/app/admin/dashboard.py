"""Database-driven dashboard statistics.

Definitions (Asia/Kolkata by default):

* Registered users        - every row in ``users``.
* Verified / unverified   - ``is_email_verified`` True / False. NULL is
  reported separately as legacy-unknown because pre-verification
  accounts are treated as verified by the login path.
* Enabled                 - ``is_active`` true and not suspended.
* Administratively disabled - ``is_suspended`` true (the explicit
  suspension mechanism; unverified inactive accounts are NOT counted).
* Inactive (lifecycle)    - ``is_active`` false and not suspended
  (typically accounts awaiting email verification).
* Onboarding completed    - a farmer profile with
  ``onboarding_completed`` true.
* New registrations       - ``created_at`` inside local-day boundaries
  converted to UTC.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date, timedelta

from sqlalchemy import and_, case, func, select
from sqlalchemy.orm import Session

from app.admin.timeutils import local_day_bounds, local_today, utcnow
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User


@dataclass
class TrendPoint:
    day: date
    count: int


@dataclass
class DashboardData:
    total_users: int = 0
    verified: int = 0
    unverified: int = 0
    legacy_unknown: int = 0
    enabled: int = 0
    suspended: int = 0
    inactive_lifecycle: int = 0
    new_today: int = 0
    new_7d: int = 0
    new_30d: int = 0
    onboarding_completed: int = 0
    onboarding_pending: int = 0
    no_farmer_profile: int = 0
    trend: list[TrendPoint] = field(default_factory=list)
    recent_users: list[User] = field(default_factory=list)
    refreshed_at: object = None


def _count(expression) -> int:
    return int(expression or 0)


def load_dashboard(db: Session, trend_days: int = 30) -> DashboardData:
    data = DashboardData()

    today = local_today()
    today_start, _ = local_day_bounds(today)
    start_7 = local_day_bounds(today - timedelta(days=6))[0]
    start_30 = local_day_bounds(today - timedelta(days=29))[0]

    aggregate = select(
        func.count(User.id),
        func.sum(case((User.is_email_verified.is_(True), 1), else_=0)),
        func.sum(case((User.is_email_verified.is_(False), 1), else_=0)),
        func.sum(case((User.is_email_verified.is_(None), 1), else_=0)),
        func.sum(
            case(
                (
                    and_(
                        User.is_active.is_(True),
                        User.is_suspended.is_(False),
                    ),
                    1,
                ),
                else_=0,
            )
        ),
        func.sum(case((User.is_suspended.is_(True), 1), else_=0)),
        func.sum(
            case(
                (
                    and_(
                        User.is_active.is_(False),
                        User.is_suspended.is_(False),
                    ),
                    1,
                ),
                else_=0,
            )
        ),
        func.sum(case((User.created_at >= today_start, 1), else_=0)),
        func.sum(case((User.created_at >= start_7, 1), else_=0)),
        func.sum(case((User.created_at >= start_30, 1), else_=0)),
        func.sum(case((Farmer.onboarding_completed.is_(True), 1), else_=0)),
        func.sum(
            case(
                (
                    and_(
                        Farmer.id.is_not(None),
                        Farmer.onboarding_completed.is_(False),
                    ),
                    1,
                ),
                else_=0,
            )
        ),
        func.sum(case((Farmer.id.is_(None), 1), else_=0)),
    ).select_from(User).outerjoin(Farmer, Farmer.user_id == User.id)

    row = db.execute(aggregate).one()

    (
        total,
        verified,
        unverified,
        legacy,
        enabled,
        suspended,
        inactive,
        today_count,
        week_count,
        month_count,
        onboarding_done,
        onboarding_pending,
        no_profile,
    ) = row

    data.total_users = _count(total)
    data.verified = _count(verified)
    data.unverified = _count(unverified)
    data.legacy_unknown = _count(legacy)
    data.enabled = _count(enabled)
    data.suspended = _count(suspended)
    data.inactive_lifecycle = _count(inactive)
    data.new_today = _count(today_count)
    data.new_7d = _count(week_count)
    data.new_30d = _count(month_count)
    data.onboarding_completed = _count(onboarding_done)
    data.onboarding_pending = _count(onboarding_pending)
    data.no_farmer_profile = _count(no_profile)

    # --- trend: one aggregate query for every day -----------------
    days = [today - timedelta(days=offset) for offset in range(trend_days - 1, -1, -1)]
    trend_columns = []
    for index, day in enumerate(days):
        start, end = local_day_bounds(day)
        trend_columns.append(
            func.sum(
                case(
                    (
                        and_(
                            User.created_at >= start,
                            User.created_at < end,
                        ),
                        1,
                    ),
                    else_=0,
                )
            ).label(f"day_{index}")
        )
    trend_row = db.execute(select(*trend_columns)).one()
    data.trend = [
        TrendPoint(day=day, count=int(trend_row[index] or 0))
        for index, day in enumerate(days)
    ]

    data.recent_users = list(
        db.scalars(
            select(User).order_by(User.created_at.desc()).limit(8)
        ).all()
    )

    data.refreshed_at = utcnow()
    return data
