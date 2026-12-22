"""
INT-02: tests for resolve_timezone_certain (ported from feature branch's
app/shared/timezone_resolver.py, consolidated into the authoritative
app.modules.locations.timezone_resolver).
"""

from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

import pytest

from app.modules.locations.timezone_resolver import (
    resolve_timezone,
    resolve_timezone_certain,
)


@pytest.mark.parametrize(
    "lat, lng, expected_tz",
    [
        (14.9167, 79.9944, "Asia/Kolkata"),
        (40.7128, -74.0060, "America/New_York"),
        (35.6895, 139.6917, "Asia/Tokyo"),
        (51.5074, 0.1278, "Europe/London"),
        (34.0522, -118.2437, "America/Los_Angeles"),
        (25.2048, 55.2708, "Asia/Dubai"),
        (-33.8688, 151.2093, "Australia/Sydney"),
        (27.7172, 85.3240, "Asia/Kathmandu"),
    ],
)
def test_resolve_timezone_certain_known_locations(lat, lng, expected_tz):
    assert resolve_timezone_certain(lat, lng) == expected_tz


def test_resolve_timezone_certain_kathmandu_offset_plus_0545():
    # Kathmandu is the only populated zone at UTC+05:45 — resolve a known
    # city coordinate (27.7172, 85.3240) and assert the +05:45 offset.
    tz = resolve_timezone_certain(27.7172, 85.3240)
    assert tz == "Asia/Kathmandu"
    assert tz is not None

    ktm = datetime(2026, 6, 1, 12, 0, tzinfo=ZoneInfo("Asia/Kathmandu"))
    assert ktm.utcoffset() == timedelta(hours=5, minutes=45)


def test_resolve_timezone_certain_invalid_coordinates_returns_fallback():
    # Invalid coordinates must never raise; explicit fallback returned.
    assert resolve_timezone_certain(90.1, 0.0) == "UTC"
    assert resolve_timezone_certain(0.0, 180.1) == "UTC"


def test_resolve_timezone_certain_custom_fallback():
    assert resolve_timezone_certain(90.1, 0.0, fallback="Etc/GMT+5") == "Etc/GMT+5"


def test_resolve_timezone_certain_matches_resolve_timezone():
    # The certain wrapper must agree with the plain resolver.
    assert resolve_timezone_certain(40.7128, -74.0060) == resolve_timezone(40.7128, -74.0060)
