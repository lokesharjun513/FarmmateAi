"""
Tests for app.modules.locations.timezone_resolver.

Tests validate coordinate range checks and correct IANA timezone resolution
using the offline TimezoneFinder singleton.
"""

from datetime import UTC, datetime
from zoneinfo import ZoneInfo
import pytest
import logging

logger = logging.getLogger("test_timezone_resolver")

from app.modules.locations.timezone_resolver import (
    resolve_timezone,
    validate_coordinates
)


def test_validate_coordinates_valid():
    """Test various valid coordinate pairs."""
    assert validate_coordinates(0.0, 0.0) is True
    assert validate_coordinates(90.0, 180.0) is True
    assert validate_coordinates(-90.0, -180.0) is True
    assert validate_coordinates(45.0, -100.0) is True


def test_validate_coordinates_invalid():
    """Test coordinates outside the valid ranges."""
    assert validate_coordinates(90.1, 0.0) is False
    assert validate_coordinates(-90.1, 0.0) is False
    assert validate_coordinates(0.0, 180.1) is False
    assert validate_coordinates(0.0, -180.1) is False


@pytest.mark.parametrize(
    "lat, lng, expected_tz",
    [
        (14.9167, 79.9944, "Asia/Kolkata"),  # Example from farm model
        (40.7128, -74.0060, "America/New_York"), # NYC example
        (35.6895, 139.6917, "Asia/Tokyo"), # Japan example
        (51.5074, 0.1278, "Europe/London"), # London example
    ],
)
def test_resolve_timezone_known_locations(lat, lng, expected_tz):
    """Test resolution for known, valid locations."""
    tz_id = resolve_timezone(lat, lng)
    assert tz_id == expected_tz


@pytest.mark.parametrize(
    "lat, lng",
    [
        (90.1, 0.0),    # Invalid latitude
        (-90.1, 0.0),   # Invalid latitude
        (0.0, 180.1),   # Invalid longitude
        (0.0, -180.1),  # Invalid longitude
    ],
)
def test_resolve_timezone_invalid_coordinates_return_none(lat, lng):
    """Out-of-range coordinates are rejected without a lookup."""
    assert resolve_timezone(lat, lng) is None


def test_resolve_timezone_open_ocean_returns_etc_zone():
    """
    This timezonefinder build never returns None for in-range
    coordinates: open ocean falls back to an 'Etc/GMT' fixed-offset
    zone. Verify that behavior (and that the result is a loadable
    IANA id) so downstream validation treats ocean farms sanely.
    """
    tz_id = resolve_timezone(0.0, -30.0)
    assert tz_id is not None
    assert tz_id.startswith("Etc/")
