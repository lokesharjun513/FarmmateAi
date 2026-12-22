"""
Tests for app.core.timezone_utils.

All time-dependent tests use a fixed reference instant (via monkeypatched
utc_now) so they do not depend on the wall-clock time at which they run.
"""

from datetime import UTC, date, datetime
from zoneinfo import ZoneInfo

import pytest

import app.core.timezone_utils as timezone_utils
from app.core.timezone_utils import (
    FARM_LOCAL_DAILY_HOUR,
    NaiveDatetimeError,
    TimezoneResolutionError,
    farm_now,
    farm_today,
    is_valid_timezone,
    local_now,
    local_today,
    local_to_utc,
    next_local_occurrence,
    require_timezone,
    resolve_farm_timezone_or_none,
    to_local_date,
    to_local_datetime,
    to_utc_datetime,
    utc_now,
)
from app.modules.farm.models import Farm


# ======================================================================
# FIXTURES
# ======================================================================

# Reference instant: 2026-12-07 04:30 UTC
# India:  2026-12-07 10:00 IST (UTC+5:30)
# NYC:    2026-12-06 23:30 EST (UTC-5)


@pytest.fixture
def ref_utc() -> datetime:
    return datetime(2026, 12, 7, 4, 30, tzinfo=UTC)


@pytest.fixture
def frozen_clock(monkeypatch):
    """Freeze utc_now() at the reference instant for the whole module."""
    ref = datetime(2026, 12, 7, 4, 30, tzinfo=UTC)
    monkeypatch.setattr(timezone_utils, "utc_now", lambda: ref)
    return ref


def _farm(**overrides) -> Farm:
    defaults = dict(
        farmer_id="fake-id",
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Test Village",
        land_area=2.0,
        land_unit="Acres",
        latitude=14.9167,
        longitude=79.9944,
        timezone="Asia/Kolkata",
    )
    defaults.update(overrides)
    return Farm(**defaults)


# ======================================================================
# UTC NOW
# ======================================================================


def test_utc_now_returns_aware_utc():
    result = utc_now()
    assert result.tzinfo == UTC


# ======================================================================
# LOCAL NOW / LOCAL TODAY (frozen clock)
# ======================================================================


def test_local_now_kolkata(frozen_clock):
    result = local_now("Asia/Kolkata")
    # 04:30 UTC + 5:30 = 10:00 IST
    assert result.hour == 10
    assert result.minute == 0
    assert result.tzinfo.key == "Asia/Kolkata"


def test_local_now_nyc(frozen_clock):
    result = local_now("America/New_York")
    # 04:30 UTC - 5 = 23:30 previous day EST
    assert result.hour == 23
    assert result.minute == 30
    assert result.day == 6
    assert result.tzinfo.key == "America/New_York"


def test_local_today_kolkata(frozen_clock):
    assert local_today("Asia/Kolkata") == date(2026, 12, 7)


def test_local_today_nyc_is_previous_day(frozen_clock):
    # 23:30 EST on Dec 6 → calendar date Dec 6
    assert local_today("America/New_York") == date(2026, 12, 6)


# ======================================================================
# FARM HELPERS
# ======================================================================


def test_farm_now_in_farm_timezone(frozen_clock):
    result = farm_now(_farm())
    assert result is not None
    assert result.hour == 10  # 04:30 UTC = 10:00 IST
    assert result.tzinfo.key == "Asia/Kolkata"


def test_farm_now_returns_none_for_no_timezone(frozen_clock):
    farm = _farm(latitude=None, longitude=None, timezone=None)
    assert farm_now(farm) is None


def test_farm_now_returns_none_for_invalid_tz(frozen_clock):
    farm = _farm(latitude=None, longitude=None, timezone="Not/A/Timezone")
    assert farm_now(farm) is None


def test_farm_today_kolkata(frozen_clock):
    assert farm_today(_farm()) == date(2026, 12, 7)


def test_farm_today_returns_none_when_unresolved(frozen_clock):
    farm = _farm(latitude=None, longitude=None, timezone=None)
    assert farm_today(farm) is None


# ======================================================================
# CONVERSIONS
# ======================================================================


def test_to_local_datetime(ref_utc):
    kolkata = to_local_datetime(ref_utc, "Asia/Kolkata")
    assert kolkata.hour == 10
    assert kolkata.minute == 0
    assert kolkata.tzinfo.key == "Asia/Kolkata"


def test_to_utc_datetime(ref_utc):
    kolkata_dt = datetime(2026, 12, 7, 10, 0, tzinfo=ZoneInfo("Asia/Kolkata"))
    result = to_utc_datetime(kolkata_dt, "Asia/Kolkata")
    assert result == ref_utc
    assert result.utcoffset() == UTC.utcoffset(None)


def test_to_utc_datetime_rejects_naive():
    with pytest.raises(NaiveDatetimeError):
        to_utc_datetime(datetime(2026, 12, 7, 10, 0), "Asia/Kolkata")


def test_to_local_date_from_instant(ref_utc):
    assert to_local_date(ref_utc, "Asia/Kolkata") == date(2026, 12, 7)


def test_to_local_date_crosses_day_backwards(ref_utc):
    # 04:30 UTC = 23:30 EST on Dec 6 → NYC date is the previous day
    assert to_local_date(ref_utc, "America/New_York") == date(2026, 12, 6)


def test_to_local_date_rejects_naive_datetime():
    with pytest.raises(NaiveDatetimeError):
        to_local_date(datetime(2026, 12, 7, 10, 0), "Asia/Kolkata")


def test_to_local_date_passes_date_through():
    d = date(2026, 12, 7)
    assert to_local_date(d, "Asia/Kolkata") == d


# ======================================================================
# VALIDATION
# ======================================================================


@pytest.mark.parametrize(
    ("tz_id", "expected"),
    [
        ("Asia/Kolkata", True),
        ("America/New_York", True),
        ("Asia/Dubai", True),
        ("Europe/London", True),
        ("UTC", True),
        ("", False),
        (None, False),
        ("Not/A/Timezone", False),
        ("Asia/Invalid", False),
        ("Kolkata", False),  # IANA requires region/slash
        ("IST", False),
        ("EST", True),  # loadable fixed-offset alias
        ("GMT+5:30", False),
    ],
)
def test_is_valid_timezone(tz_id, expected):
    assert is_valid_timezone(tz_id) is expected


def test_require_timezone_valid():
    result = require_timezone("Asia/Kolkata")
    assert isinstance(result, ZoneInfo)
    assert result.key == "Asia/Kolkata"


def test_require_timezone_invalid():
    with pytest.raises(TimezoneResolutionError):
        require_timezone("Not/A/Timezone")


def test_require_timezone_none():
    with pytest.raises(TimezoneResolutionError):
        require_timezone(None)


# ======================================================================
# LOCAL TO UTC (DST-safe)
# ======================================================================


def test_local_to_utc_simple():
    result = local_to_utc(datetime(2026, 12, 7, 10, 0), "Asia/Kolkata")
    assert result.utcoffset() == UTC.utcoffset(None)
    assert result == datetime(2026, 12, 7, 4, 30, tzinfo=UTC)


def test_local_to_utc_normalizes_aware_input():
    aware = datetime(2026, 12, 7, 10, 0, tzinfo=ZoneInfo("Asia/Kolkata"))
    result = local_to_utc(aware, "Asia/Kolkata")
    assert result == datetime(2026, 12, 7, 4, 30, tzinfo=UTC)


def test_local_to_utc_round_trip():
    utc_instant = datetime(2026, 12, 7, 4, 30, tzinfo=UTC)
    local = utc_instant.astimezone(ZoneInfo("Asia/Kolkata"))
    assert local_to_utc(local, "Asia/Kolkata") == utc_instant


def test_local_to_utc_spring_forward_nonexistent():
    # Europe/Berlin spring-forward 2026-03-29: 02:00 → 03:00.
    # 02:30 does not exist; policy shifts it to the post-gap wall clock,
    # i.e. the same read one offset further ahead (CEST, UTC+2).
    result = local_to_utc(datetime(2026, 3, 29, 2, 30), "Europe/Berlin")
    assert result == datetime(2026, 3, 29, 0, 30, tzinfo=UTC)


def test_local_to_utc_fall_back_ambiguous():
    # Europe/Berlin fall-back 2026-10-25: 03:00 CEST → 02:00 CET.
    # 02:30 occurs twice: earlier as CEST (+2), later as CET (+1).
    earlier = local_to_utc(datetime(2026, 10, 25, 2, 30), "Europe/Berlin")
    later = local_to_utc(datetime(2026, 10, 25, 2, 30), "Europe/Berlin", prefer_later=True)
    assert earlier == datetime(2026, 10, 25, 0, 30, tzinfo=UTC)
    assert later == datetime(2026, 10, 25, 1, 30, tzinfo=UTC)


# ======================================================================
# NEXT LOCAL OCCURRENCE
# ======================================================================


def test_next_local_occurrence_tomorrow_when_past(frozen_clock):
    # 04:30 UTC = 10:00 IST; 06:00 IST already passed → tomorrow 06:00 IST
    result = next_local_occurrence(
        timezone_id="Asia/Kolkata", hour=FARM_LOCAL_DAILY_HOUR
    )
    expected = datetime(2026, 12, 8, 6, 0, tzinfo=ZoneInfo("Asia/Kolkata")).astimezone(UTC)
    assert result == expected


def test_next_local_occurrence_today_when_future():
    # 23:00 UTC Dec 6 = 04:30 IST Dec 7; 06:00 IST still ahead → today
    now = datetime(2026, 12, 6, 23, 0, tzinfo=UTC)
    result = next_local_occurrence(
        timezone_id="Asia/Kolkata", hour=FARM_LOCAL_DAILY_HOUR, now=now
    )
    expected = datetime(2026, 12, 7, 6, 0, tzinfo=ZoneInfo("Asia/Kolkata")).astimezone(UTC)
    assert result == expected


def test_next_local_occurrence_includes_minute(frozen_clock):
    result = next_local_occurrence(
        timezone_id="Asia/Kolkata", hour=6, minute=15
    )
    expected = datetime(2026, 12, 8, 6, 15, tzinfo=ZoneInfo("Asia/Kolkata")).astimezone(UTC)
    assert result == expected


def test_next_local_occurrence_rejects_naive_now():
    with pytest.raises(NaiveDatetimeError):
        next_local_occurrence(
            timezone_id="Asia/Kolkata", hour=6, now=datetime(2026, 12, 7, 4, 30)
        )


# ======================================================================
# FARM TIMEZONE RESOLUTION (missing-timezone policy)
# ======================================================================


def test_resolve_farm_timezone_or_none_uses_persisted():
    assert resolve_farm_timezone_or_none(_farm()) == "Asia/Kolkata"


def test_resolve_farm_timezone_or_none_resolves_from_coordinates():
    farm = _farm(timezone=None)
    assert resolve_farm_timezone_or_none(farm) == "Asia/Kolkata"


def test_resolve_farm_timezone_or_none_no_timezone_no_coords(caplog):
    import logging

    farm = _farm(latitude=None, longitude=None, timezone=None)
    with caplog.at_level(logging.ERROR):
        result = resolve_farm_timezone_or_none(farm)

    assert result is None
    assert "no timezone and no coordinates" in caplog.text


def test_resolve_farm_timezone_or_none_invalid_tz_no_coords(caplog):
    import logging

    farm = _farm(latitude=None, longitude=None, timezone="Not/A/Timezone")
    with caplog.at_level(logging.ERROR):
        result = resolve_farm_timezone_or_none(farm)

    assert result is None
    assert "invalid persisted timezone" in caplog.text


# ======================================================================
# FIXED-INSTANT REGRESSION (Phase 03 verification requirement)
# ======================================================================


def test_fixed_instant_kolkata_vs_nyc():
    """
    UTC instant 2026-12-06T20:00:00Z:
      Asia/Kolkata      → 2026-12-07 01:30 IST (next day)
      America/New_York  → 2026-12-06 15:00 EST (same day)
    """
    instant = datetime(2026, 12, 6, 20, 0, tzinfo=UTC)

    kolkata = to_local_datetime(instant, "Asia/Kolkata")
    assert (kolkata.year, kolkata.month, kolkata.day) == (2026, 12, 7)
    assert (kolkata.hour, kolkata.minute) == (1, 30)

    nyc = to_local_datetime(instant, "America/New_York")
    assert (nyc.year, nyc.month, nyc.day) == (2026, 12, 6)
    assert (nyc.hour, nyc.minute) == (15, 0)


def test_fixed_calendar_date_india_farm():
    """India farm's calendar date is Dec 7 even though UTC says Dec 6."""
    instant = datetime(2026, 12, 6, 20, 0, tzinfo=UTC)
    assert to_local_date(instant, "Asia/Kolkata") == date(2026, 12, 7)
