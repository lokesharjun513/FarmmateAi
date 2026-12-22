"""
Centralized timezone utilities.

All absolute timestamps are timezone-aware UTC instants. Agricultural
calendar dates remain date-only values interpreted in the farm's
geographical timezone.

Never use the device timezone, server timezone, or a hardcoded IST/UTC
default for agricultural operations. A farm's timezone is resolved
server-side from its coordinates (see app.modules.locations.timezone_resolver).
"""

from __future__ import annotations

import logging
from datetime import UTC, date, datetime, time
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from app.modules.farm.models import Farm

logger = logging.getLogger(__name__)

# Largest IANA identifier length allowed by the farm model column.
TIMEZONE_ID_MAX_LENGTH = 64

# Farm-local daily execution hour used by the daily advisory scheduler
# (Phase 06). Declared here so Phase 05's dispatcher and tests can
# reference one constant instead of hardcoding 6 in several places.
FARM_LOCAL_DAILY_HOUR = 6


class TimezoneResolutionError(RuntimeError):
    """A timezone could not be resolved from a farm's coordinates."""


class NaiveDatetimeError(ValueError):
    """A naive datetime was supplied where an aware datetime is required."""


# ============================================================
# CORE ACCESSORS
# ============================================================


def utc_now() -> datetime:
    """Current aware UTC instant."""
    return datetime.now(UTC)


def local_now(timezone_id: str) -> datetime:
    """Current aware datetime in the given IANA timezone."""
    return utc_now().astimezone(ZoneInfo(timezone_id))


def local_today(timezone_id: str) -> date:
    """Current calendar date in the given IANA timezone."""
    return local_now(timezone_id).date()


# ============================================================
# FARM HELPERS
# ============================================================


def farm_now(farm: Farm) -> datetime | None:
    """Current aware datetime at the farm, or None if unresolved."""
    tz_id = _resolve_farm_timezone_id(farm)
    if tz_id is None:
        return None
    return local_now(tz_id)


def farm_today(farm: Farm) -> date | None:
    """Current calendar date at the farm, or None if unresolved."""
    now = farm_now(farm)
    return None if now is None else now.date()


# ============================================================
# CONVERSIONS
# ============================================================


def to_local_datetime(instant: datetime, timezone_id: str) -> datetime:
    """Convert an aware UTC instant to an aware datetime in timezone_id."""
    _require_aware(instant, "instant")
    return instant.astimezone(ZoneInfo(timezone_id))


def to_utc_datetime(local_dt: datetime, timezone_id: str) -> datetime:
    """
    Convert an aware local datetime in timezone_id to an aware UTC datetime.

    Rejects naive datetimes: the caller must state the local wall-clock's
    timezone via the timezone_id argument. Ambiguous/nonexistent local
    times follow the fold policy in local_to_utc.
    """
    _require_aware(local_dt, "local_dt")
    return local_to_utc(local_dt, timezone_id)


def to_local_date(instant: date | datetime, timezone_id: str) -> date:
    """Calendar date of an aware instant in the given timezone."""
    if isinstance(instant, datetime):
        if instant.tzinfo is None:
            raise NaiveDatetimeError(
                "Naive datetime supplied to to_local_date; supply an aware instant.",
            )
        return instant.astimezone(ZoneInfo(timezone_id)).date()
    return instant


# ============================================================
# VALIDATION
# ============================================================


def is_valid_timezone(timezone_id: str | None) -> bool:
    """True when timezone_id is a loadable IANA identifier."""
    if not timezone_id:
        return False
    try:
        ZoneInfo(timezone_id)
    except (ZoneInfoNotFoundError, ValueError, KeyError):
        return False
    return True


def require_timezone(timezone_id: str | None) -> ZoneInfo:
    """Load a validated ZoneInfo or raise TimezoneResolutionError."""
    if not is_valid_timezone(timezone_id):
        raise TimezoneResolutionError(
            f"Invalid or missing IANA timezone identifier: {timezone_id!r}",
        )
    return ZoneInfo(timezone_id)  # type: ignore[arg-type]


# ============================================================
# LOCAL <-> UTC CONVERSION (DST-safe)
# ============================================================


def local_to_utc(
    local_dt: datetime,
    timezone_id: str,
    *,
    prefer_later: bool = False,
) -> datetime:
    """
    Convert a naive local wall-clock in timezone_id to an aware UTC datetime.

    DST policies (deterministic, documented in the foundation report):
    - Ambiguous local time (clock repeated, e.g. 01:30 on fall-back day):
      the EARLIER occurrence (fold=0) by default; pass prefer_later=True
      for the later one (fold=1).
    - Nonexistent local time (clock skipped, e.g. 02:30 on spring-forward
      day): shifted forward to the instant the clocks jumped to, i.e. the
      same wall-clock read one offset further ahead.
    """
    tz = require_timezone(timezone_id)

    if local_dt.tzinfo is not None:
        # Already aware: just normalize the instant to UTC (never add
        # an offset twice).
        return local_dt.astimezone(ZoneInfo("UTC"))

    if prefer_later:
        candidate = local_dt.replace(tzinfo=tz, fold=1)
    else:
        candidate = local_dt.replace(tzinfo=tz, fold=0)

    # Nonexistent times: zoneinfo maps fold=0 to the offset in effect
    # before the transition, so the result lands *before* the gap.
    # Detect that and shift forward to the post-gap wall clock.
    #
    # Note: the roundtrip must go through UTC. astimezone(tz) on a
    # datetime that already carries tzinfo=tz is a no-op (CPython
    # returns self unchanged), which would mask every gap.
    if candidate.astimezone(ZoneInfo("UTC")).astimezone(tz).replace(tzinfo=None) != local_dt:
        candidate = local_dt.replace(tzinfo=tz, fold=1)

    return candidate.astimezone(ZoneInfo("UTC"))


def next_local_occurrence(
    *,
    timezone_id: str,
    hour: int,
    minute: int = 0,
    now: datetime | None = None,
) -> datetime:
    """
    Next occurrence of a recurring farm-local wall-clock time as UTC.

    If the time already passed today (farm-local), returns tomorrow's
    occurrence. DST-safe: ambiguous and nonexistent times follow the
    local_to_utc fold policy, so recurring jobs never drift an hour
    after DST transitions.

    Accepts an aware `now` for testability; defaults to the real clock.
    """
    if now is None:
        now = utc_now()
    _require_aware(now, "now")

    tz = require_timezone(timezone_id)
    local = now.astimezone(tz)
    today = local.date()

    candidate_local = datetime.combine(today, time(hour=hour, minute=minute))
    candidate_utc = local_to_utc(candidate_local, timezone_id)

    if candidate_utc <= now:
        tomorrow_local = datetime.combine(
            date.fromordinal(today.toordinal() + 1),
            time(hour=hour, minute=minute),
        )
        candidate_utc = local_to_utc(tomorrow_local, timezone_id)

    return candidate_utc


# ============================================================
# MISSING-TIMEZONE POLICY (explicit, never silent)
# ============================================================


def resolve_farm_timezone_or_none(farm: Farm) -> str | None:
    """
    Best-effort farm timezone id, or None with an actionable log line.

    Resolution order:
    1. Persisted farm.timezone (validated).
    2. Timezonefinder lookup from farm coordinates.

    Never silently falls back to UTC, IST, the device or the server
    timezone. Returns None so future scheduled jobs can skip the farm
    and backfill scripts can target it.
    """
    if farm is None:
        return None

    # getattr: callers may pass partial farm-like objects (e.g. test
    # SimpleNamespace fixtures) without the timezone attribute.
    timezone = getattr(farm, "timezone", None) or None

    if timezone and is_valid_timezone(timezone):
        return timezone

    if timezone and not is_valid_timezone(timezone):
        logger.error(
            "Farm %s has invalid persisted timezone %r; attempting coordinate resolution.",
            farm.id,
            timezone,
        )

    latitude, longitude = farm.latitude, farm.longitude
    if latitude is None or longitude is None:
        logger.error(
            "Farm %s has no timezone and no coordinates; farm-local date/time unavailable. "
            "Backfill required (backend/scripts/backfill_farm_timezones.py).",
            farm.id,
        )
        return None

    from app.modules.locations.timezone_resolver import resolve_timezone

    tz_id = resolve_timezone(latitude, longitude)
    if tz_id is None:
        logger.error(
            "Farm %s timezone could not be resolved from coordinates (%s, %s).",
            farm.id,
            latitude,
            longitude,
        )
        return None

    return tz_id


def _resolve_farm_timezone_id(farm: Farm) -> str | None:
    return resolve_farm_timezone_or_none(farm)


# ============================================================
# INTERNALS
# ============================================================


def _require_aware(value: datetime, name: str) -> datetime:
    if value.tzinfo is None:
        raise NaiveDatetimeError(
            f"Naive datetime supplied for {name}; supply a timezone-aware datetime.",
        )
    return value
