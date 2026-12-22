"""Timezone helpers for administration reporting.

The database stores UTC. The dashboard and date filters convert day
boundaries in the configured reporting timezone (Asia/Kolkata by
default) into UTC instants.
"""

from __future__ import annotations

from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo

from app.core.config import settings


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def as_utc(value: datetime) -> datetime:
    """Normalize a DB timestamp (naive on SQLite) to aware UTC."""
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def reporting_timezone() -> ZoneInfo:
    return ZoneInfo(settings.ADMIN_REPORTING_TIMEZONE)


def to_reporting(value: datetime) -> datetime:
    return as_utc(value).astimezone(reporting_timezone())


def format_reporting(value: datetime | None, fmt: str = "%Y-%m-%d %H:%M") -> str:
    if value is None:
        return "Not recorded"
    return to_reporting(value).strftime(fmt)


def format_reporting_date(value: datetime | None) -> str:
    return format_reporting(value, "%Y-%m-%d")


def local_day_start_utc(day: date) -> datetime:
    tz = reporting_timezone()
    local = datetime.combine(day, time.min, tzinfo=tz)
    return local.astimezone(timezone.utc)


def local_day_bounds(day: date) -> tuple[datetime, datetime]:
    """Return [start, end) UTC instants for one local calendar day."""
    start = local_day_start_utc(day)
    end = local_day_start_utc(day + timedelta(days=1))
    return start, end


def local_today() -> date:
    return utcnow().astimezone(reporting_timezone()).date()


def relative_days_ago_utc(days: int) -> datetime:
    """Start of the local day ``days`` days ago, as UTC."""
    return local_day_start_utc(local_today() - timedelta(days=days))
