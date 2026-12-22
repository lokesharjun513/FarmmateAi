import time

import httpx

from app.core.config import settings
from app.core.nominatim import (
    DEFAULT_NOMINATIM_BASE_URL,
    NominatimRateLimiter,
    get_nominatim_rate_limiter,
    nominatim_base_url,
    nominatim_get_json,
    nominatim_headers,
    nominatim_timeout,
)


class LocationProvider:
    """
    Reverse-geocodes latitude/longitude into a human-readable
    location name using OpenStreetMap Nominatim.

    Uses the shared Nominatim rate limiter, identifying User-Agent,
    bounded retries, and a small in-memory cache. Fails soft to
    "Current Location" when the upstream service is unavailable.
    """

    BASE_URL = f"{DEFAULT_NOMINATIM_BASE_URL}/reverse"

    def __init__(
        self,
        *,
        base_url: str | None = None,
        user_agent: str | None = None,
        rate_limiter: NominatimRateLimiter | None = None,
        cache_ttl_seconds: float | None = None,
    ) -> None:
        self._base_url = nominatim_base_url(base_url)
        self.BASE_URL = f"{self._base_url}/reverse"
        self._user_agent = (
            user_agent or settings.NOMINATIM_USER_AGENT
        ).strip()
        self._rate_limiter = rate_limiter or get_nominatim_rate_limiter()
        self._cache_ttl_seconds = (
            settings.NOMINATIM_CACHE_TTL_SECONDS
            if cache_ttl_seconds is None
            else cache_ttl_seconds
        )
        self._cache: dict[str, tuple[float, str]] = {}

    async def get_location_name(
        self,
        latitude: float,
        longitude: float,
    ) -> str:

        cache_key = f"{latitude:.5f},{longitude:.5f}"
        cached = self._read_cache(cache_key)
        if cached is not None:
            return cached

        params = {
            "lat": latitude,
            "lon": longitude,
            "format": "jsonv2",
            "zoom": 10,
            "addressdetails": 1,
        }

        try:
            async with httpx.AsyncClient(
                timeout=nominatim_timeout()
            ) as client:
                data = await nominatim_get_json(
                    client,
                    self.BASE_URL,
                    params=params,
                    headers=nominatim_headers(self._user_agent),
                    rate_limiter=self._rate_limiter,
                    max_retries=settings.NOMINATIM_MAX_RETRIES,
                )
        except httpx.HTTPError:
            return "Current Location"

        if not isinstance(data, dict):
            return "Current Location"

        address = data.get("address", {})
        if not isinstance(address, dict):
            address = {}

        # ------------------------------------------------------
        # Prefer the most useful agricultural/local location
        # ------------------------------------------------------

        village = (
            address.get("village")
            or address.get("town")
            or address.get("city")
            or address.get("municipality")
            or address.get("county")
        )

        district = (
            address.get("county")
            or address.get("state_district")
            or address.get("district")
        )

        state = address.get("state")

        # ------------------------------------------------------
        # Build readable location
        # ------------------------------------------------------

        parts: list[str] = []

        if village:
            parts.append(village)

        if district and district != village:
            parts.append(district)

        if state and state not in parts:
            parts.append(state)

        if parts:
            location = ", ".join(parts)
            self._write_cache(cache_key, location)
            return location

        # Nominatim may provide a display_name even when
        # address fields are incomplete.
        display_name = data.get("display_name")

        if display_name:
            location = str(display_name).split(",")[0].strip()
            if location:
                self._write_cache(cache_key, location)
                return location

        return "Current Location"

    def _read_cache(self, key: str) -> str | None:
        entry = self._cache.get(key)
        if entry is None:
            return None
        expires_at, value = entry
        if time.monotonic() > expires_at:
            self._cache.pop(key, None)
            return None
        return value

    def _write_cache(self, key: str, value: str) -> None:
        if len(self._cache) >= 512:
            self._cache.clear()
        self._cache[key] = (
            time.monotonic() + self._cache_ttl_seconds,
            value,
        )
