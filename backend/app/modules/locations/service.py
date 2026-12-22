"""Location resolution services.

PIN code / village / coordinate lookups backed by OpenStreetMap
Nominatim (free, no API key). Results are cached in memory with a
short TTL and concurrent duplicate requests are coalesced.
"""

import asyncio
import inspect
import re
import time

import httpx

from app.core.config import settings
from app.core.nominatim import (
    DEFAULT_NOMINATIM_BASE_URL,
    DEFAULT_NOMINATIM_USER_AGENT,
    NOMINATIM_ATTRIBUTION,
    NOMINATIM_SOURCE,
    NominatimRateLimiter,
    get_nominatim_rate_limiter,
    nominatim_base_url,
    nominatim_get_json,
    nominatim_timeout,
)
from app.modules.locations.repository import PincodeRepository
from app.modules.locations.schemas import (
    LocationSearchResponse,
    PincodeLookupResponse,
    PincodeVillagesResponse,
    ReverseGeocodeResponse,
)

# ------------------------------------------------------------
# Nominatim usage policy:
# https://operations.osmfoundation.org/policies/nominatim/
# ------------------------------------------------------------

NOMINATIM_BASE_URL = DEFAULT_NOMINATIM_BASE_URL

# One request per second is the maximum Nominatim allows without
# an API key. The shared limiter enforces this across all backend
# consumers (locations and weather reverse geocoding).
NOMINATIM_USER_AGENT = DEFAULT_NOMINATIM_USER_AGENT

_PIN_PATTERN = re.compile(r"^[1-9][0-9]{5}$")

# Names Nominatim commonly reports for the mandal / subdistrict slot.
_MANDAL_KEYS = ("municipality", "county", "township", "city_district")


class LocationsService:
    def __init__(
        self,
        repository: PincodeRepository | None = None,
        *,
        rate_limiter: NominatimRateLimiter | None = None,
        cache_ttl_seconds: float | None = None,
        base_url: str | None = None,
        user_agent: str | None = None,
    ) -> None:
        self._cache: dict[str, tuple[float, object]] = {}
        self._cache_ttl_seconds = (
            settings.NOMINATIM_CACHE_TTL_SECONDS
            if cache_ttl_seconds is None
            else cache_ttl_seconds
        )
        self._in_flight: dict[str, asyncio.Future] = {}
        self._rate_limiter = rate_limiter or get_nominatim_rate_limiter()
        self._base_url = nominatim_base_url(base_url)
        self._user_agent = (
            user_agent or settings.NOMINATIM_USER_AGENT
        ).strip()
        self._repo = repository or PincodeRepository()

    async def _request_json(self, path: str, params: dict):
        async with httpx.AsyncClient(timeout=nominatim_timeout()) as client:
            return await nominatim_get_json(
                client,
                f"{self._base_url}{path}",
                params=params,
                headers={
                    "User-Agent": self._user_agent,
                    "Accept": "application/json",
                },
                rate_limiter=self._rate_limiter,
                max_retries=settings.NOMINATIM_MAX_RETRIES,
            )

    # ============================================================
    # PIN CODE LOOKUP
    # ============================================================

    async def pincode_lookup(self, pin_code: str) -> PincodeLookupResponse | None:
        pin_code = pin_code.strip()

        if not _PIN_PATTERN.match(pin_code):
            raise ValueError(
                "PIN code must be exactly six digits and not start with 0"
            )

        cached = self._read_cache(f"pincode:{pin_code}")
        if cached is not None:
            return cached

        # Step 1 — authoritative local index (LGD government data).
        local = self._repo.lookup_pin_code(pin_code)
        if local is not None:
            self._write_cache(f"pincode:{pin_code}", local)
            return local

        # Step 2 — OpenStreetMap Nominatim fallback.
        result = await self._dedupe(f"pincode:{pin_code}", self._fetch_pincode, pin_code)

        if result is None:
            return None

        self._write_cache(f"pincode:{pin_code}", result)
        return result

    async def pincode_villages(
        self, pin_code: str
    ) -> PincodeVillagesResponse:
        """Return every village sharing a PIN code.

        Prefers the authoritative LGD index. When the index is
        unavailable or has no rows for this PIN code, falls back to a
        single Nominatim result wrapped as a one-village list.
        """
        pin_code = pin_code.strip()

        if not _PIN_PATTERN.match(pin_code):
            raise ValueError(
                "PIN code must be exactly six digits and not start with 0"
            )

        cache_key = f"pincode:{pin_code}:villages"

        cached = self._read_cache(cache_key)
        if cached is not None:
            return cached

        # Step 1 — authoritative local index (LGD government data).
        local = self._repo.list_pin_code_villages(pin_code)

        if local:
            response = PincodeVillagesResponse(
                pin_code=pin_code,
                villages=local,
            )
            self._write_cache(cache_key, response)
            return response

        # Step 2 — OpenStreetMap Nominatim fallback (single best guess).
        single = await self._dedupe(
            f"pincode:{pin_code}", self._fetch_pincode, pin_code
        )

        response = PincodeVillagesResponse(
            pin_code=pin_code,
            villages=[single] if single is not None else [],
        )
        self._write_cache(cache_key, response)
        return response

    async def admin_match(
        self,
        *,
        state: str | None = None,
        district: str | None = None,
        mandal: str | None = None,
        village: str | None = None,
    ) -> list[PincodeLookupResponse]:
        """Return every LGD row matching the given administrative names.

        Used to align reverse-geocoded addresses with the authoritative
        LGD index — including villages that have several PIN codes.
        Empty when the index has no match or is unavailable.
        """
        cache_key = f"adminmatch:{state}|{district}|{mandal}|{village}"

        cached = self._read_cache(cache_key)
        if cached is not None:
            return cached

        results = await self._dedupe(
            cache_key,
            self._repo.find_villages,
            state=state,
            district=district,
            mandal=mandal,
            village=village,
        )

        results = results or []
        self._write_cache(cache_key, results)
        return results

    async def _fetch_pincode(self, pin_code: str) -> PincodeLookupResponse | None:
        params = {
            "q": f"{pin_code}",
            "countrycodes": "in",
            "format": "jsonv2",
            "addressdetails": 1,
            "limit": 1,
        }

        try:
            data = await self._request_json("/search", params)
        except httpx.HTTPError:
            # Do not cache transient network failures — let the next
            # request retry.
            raise

        if not isinstance(data, list) or not data:
            return None

        place = data[0]
        address = place.get("address") or {}

        state = address.get("state")
        district = (
            address.get("state_district")
            or address.get("county")
            or address.get("district")
        )

        # Nominatim town name is our village/place.
        village = (
            address.get("village")
            or address.get("town")
            or address.get("city")
            or address.get("hamlet")
            or address.get("suburb")
        )

        # Mandal / subdistrict: Nominatim exposes it as municipality,
        # county or township in various states.
        mandal = next((address.get(k) for k in _MANDAL_KEYS if address.get(k)), None)

        # A quick sanity guard: PIN search results for "524308" can
        # return a postcode that does not exactly match the query
        # when Nominatim resolves the area. Returning it is still
        # fine — the response is attributed to the geocoder.
        returned_postcode = address.get("postcode")

        lat = place.get("lat")
        lon = place.get("lon")

        geometry = None
        if lat is not None and lon is not None:
            try:
                geometry = {
                    "latitude": float(lat),
                    "longitude": float(lon),
                }
            except (TypeError, ValueError):
                geometry = None

        return PincodeLookupResponse(
            pin_code=returned_postcode or pin_code,
            state=state,
            district=district,
            mandal=mandal,
            village=village,
            location=geometry,
            source=NOMINATIM_SOURCE,
            attribution=NOMINATIM_ATTRIBUTION,
        )

    # ============================================================
    # REVERSE GEOCODING
    # ============================================================

    async def reverse_geocode(
        self, latitude: float, longitude: float
    ) -> ReverseGeocodeResponse:
        cache_key = f"reverse:{latitude:.6f},{longitude:.6f}"

        cached = self._read_cache(cache_key)
        if cached is not None:
            return cached

        result = await self._dedupe(
            cache_key, self._fetch_reverse, latitude, longitude
        )

        self._write_cache(cache_key, result)
        return result

    async def _fetch_reverse(
        self, latitude: float, longitude: float
    ) -> ReverseGeocodeResponse:
        params = {
            "lat": latitude,
            "lon": longitude,
            "format": "jsonv2",
            "zoom": 18,
            "addressdetails": 1,
            "accept-language": "en",
        }
        try:
            data = await self._request_json("/reverse", params)
        except httpx.HTTPError:
            raise

        address = data.get("address") or {}

        state = address.get("state")
        district = (
            address.get("state_district")
            or address.get("county")
            or address.get("district")
        )

        village = (
            address.get("village")
            or address.get("town")
            or address.get("city")
            or address.get("hamlet")
            or address.get("suburb")
        )

        mandal = next((address.get(k) for k in _MANDAL_KEYS if address.get(k)), None)

        postcode = address.get("postcode")
        if postcode and not _PIN_PATTERN.match(str(postcode)):
            postcode = None

        # Build a readable location name.
        parts: list[str] = [p for p in (village, district, state) if p]
        location_name = ", ".join(parts) or data.get("display_name") or "Current Location"

        return ReverseGeocodeResponse(
            latitude=latitude,
            longitude=longitude,
            state=state,
            district=district,
            mandal=mandal,
            village=village,
            pin_code=postcode,
            location_name=location_name,
            source=NOMINATIM_SOURCE,
            attribution=NOMINATIM_ATTRIBUTION,
        )

    # ============================================================
    # SEARCH (VILLAGE / SUBDIVISION)
    # ============================================================

    async def search(self, query: str, limit: int = 10) -> LocationSearchResponse:
        query = query.strip()

        if len(query) < 3:
            return LocationSearchResponse(query=query, total=0, results=[])

        cache_key = f"search:{query}"

        cached = self._read_cache(cache_key)
        if cached is not None:
            return cached

        result = await self._dedupe(cache_key, self._fetch_search, query, limit)

        self._write_cache(cache_key, result)
        return result

    async def _fetch_search(
        self, query: str, limit: int
    ) -> LocationSearchResponse:
        params = {
            "q": query,
            "countrycodes": "in",
            "format": "jsonv2",
            "addressdetails": 1,
            "limit": limit,
            "accept-language": "en",
        }
        try:
            data = await self._request_json("/search", params)
        except httpx.HTTPError:
            raise

        results: list[PincodeLookupResponse] = []

        for place in data if isinstance(data, list) else []:
            if not isinstance(place, dict):
                continue

            address = place.get("address") or {}

            returned_postcode = address.get("postcode")
            if returned_postcode and not _PIN_PATTERN.match(str(returned_postcode)):
                returned_postcode = None

            lat = place.get("lat")
            lon = place.get("lon")

            results.append(
                PincodeLookupResponse(
                    pin_code=returned_postcode
                    or address.get("postcode", "")
                    or "",
                    state=address.get("state"),
                    district=(
                        address.get("state_district")
                        or address.get("county")
                        or address.get("district")
                    ),
                    mandal=next(
                        (address.get(k) for k in _MANDAL_KEYS if address.get(k)),
                        None,
                    ),
                    village=(
                        address.get("village")
                        or address.get("town")
                        or address.get("city")
                        or address.get("hamlet")
                        or address.get("suburb")
                    ),
                    location=(
                        {
                            "latitude": float(lat),
                            "longitude": float(lon),
                        }
                        if lat is not None and lon is not None
                        else None
                    ),
                    source=NOMINATIM_SOURCE,
                    attribution=NOMINATIM_ATTRIBUTION,
                )
            )

        return LocationSearchResponse(query=query, results=results, total=len(results))

    # ============================================================
    # CACHE + DEDUP HELPERS
    # ============================================================

    def _read_cache(self, key: str):
        entry = self._cache.get(key)
        if entry is None:
            return None
        expires_at, value = entry
        if time.monotonic() > expires_at:
            self._cache.pop(key, None)
            return None
        return value

    def _write_cache(self, key: str, value: object) -> None:
        # Bound the cache: if it grows past the cap, evict wholesale
        # ponytail: switch to LRU if this map grows hot in practice.
        if len(self._cache) >= 512:
            self._cache.clear()
        self._cache[key] = (time.monotonic() + self._cache_ttl_seconds, value)

    async def _dedupe(self, key: str, func, *args, **kwargs):
        future = self._in_flight.get(key)
        if future is not None:
            return await future

        loop = asyncio.get_running_loop()
        future = loop.create_future()
        self._in_flight[key] = future

        try:
            result = func(*args, **kwargs)
            if inspect.isawaitable(result):
                result = await result
            future.set_result(result)
            return result
        except Exception as e:  # noqa: BLE001 - propagate to caller
            if not future.done():
                future.set_exception(e)
            raise
        finally:
            self._in_flight.pop(key, None)
