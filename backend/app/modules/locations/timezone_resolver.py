"""
Coordinate-based IANA timezone resolution.

Offline resolution via timezonefinder (no external API calls). The
finder instance is module-level and reused; loading its data is lazy
on first query, so import cost stays low.

Authoritative resolver (INT-02): this is the SINGLE coordinate-based
resolver in the codebase. It consolidates:
  - main's implementation (lazy in-memory finder, validate_coordinates,
    bounds + exception handling, no silent fallback);
  - feature's resolve_timezone_certain convenience wrapper.
The feature branch's app/shared/timezone_resolver.py duplicate is NOT
retained; imports of app.shared.timezone_resolver must be updated to
app.modules.locations.timezone_resolver.
"""

from __future__ import annotations

import logging

from timezonefinder import TimezoneFinder

logger = logging.getLogger(__name__)

# ponytail: in_memory=True trades ~150 MB RSS for fast lookups; switch
# to TimezoneFinder() (on-disk lookups) if Render memory becomes tight.
_finder: TimezoneFinder | None = None


def _get_finder() -> TimezoneFinder:
    global _finder
    if _finder is None:
        _finder = TimezoneFinder(in_memory=True)
    return _finder


def validate_coordinates(latitude: float, longitude: float) -> bool:
    """True when coordinates are within valid geographic ranges."""
    return (
        -90.0 <= latitude <= 90.0
        and -180.0 <= longitude <= 180.0
    )


def resolve_timezone(latitude: float, longitude: float) -> str | None:
    """
    Resolve the IANA timezone identifier for a coordinate pair.

    Returns None for invalid coordinates or open-ocean coordinates with
    no land timezone polygon. Never falls back to UTC or IST silently.
    """
    if not validate_coordinates(latitude, longitude):
        logger.warning(
            "Invalid coordinates for timezone resolution: lat=%s lng=%s",
            latitude,
            longitude,
        )
        return None

    try:
        tz_id = _get_finder().timezone_at(lat=latitude, lng=longitude)
    except Exception:
        logger.exception(
            "timezonefinder lookup failed for lat=%s lng=%s",
            latitude,
            longitude,
        )
        return None

    return tz_id


def resolve_timezone_certain(
    latitude: float,
    longitude: float,
    fallback: str = "UTC",
) -> str:
    """
    Resolve IANA timezone with a guaranteed non-None return.

    Use when a timezone is required and you want an explicit fallback
    rather than propagating None. The default "UTC" fallback is ONLY
    safe when the caller labels it as unresolved/fallback time; it must
    never be silently presented as verified user-local time (see
    docs/architecture/INT_02_TIMEZONE_CONTRACT.md).

    Args:
        latitude: Latitude in decimal degrees.
        longitude: Longitude in decimal degrees.
        fallback: Timezone to return when resolution fails (default "UTC").

    Returns:
        IANA timezone string, never None.
    """
    tz = resolve_timezone(latitude, longitude)
    return tz if tz is not None else fallback
