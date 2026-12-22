"""Shared OpenStreetMap Nominatim safeguards.

Implements the application-level part of the Nominatim usage policy:
a shared one-request-per-second limiter, identifying headers,
configurable base URL/timeouts, bounded retries, and attribution.
"""

from __future__ import annotations

import asyncio
import time
from weakref import WeakKeyDictionary

import httpx

from app.core.config import settings

NOMINATIM_SOURCE = "OpenStreetMap Nominatim"
NOMINATIM_ATTRIBUTION = "\u00a9 OpenStreetMap contributors"
DEFAULT_NOMINATIM_BASE_URL = "https://nominatim.openstreetmap.org"
DEFAULT_NOMINATIM_USER_AGENT = "FarmMateAI/1.0 (+farmmate.in)"

_RETRYABLE_STATUS_CODES = frozenset({429, 500, 502, 503, 504})
_MAX_RETRY_AFTER_SECONDS = 30.0


async def _default_sleep(seconds: float) -> None:
    await asyncio.sleep(seconds)


class NominatimRateLimiter:
    """Serialize outbound Nominatim requests with a minimum spacing."""

    def __init__(
        self,
        min_interval_seconds: float | None = None,
        *,
        clock=time.monotonic,
        sleep=None,
    ) -> None:
        self._min_interval_seconds = min_interval_seconds
        self._clock = clock
        self._sleep = sleep or _default_sleep
        self._last_request_at: float | None = None
        self._locks: WeakKeyDictionary = WeakKeyDictionary()

    @property
    def min_interval_seconds(self) -> float:
        if self._min_interval_seconds is not None:
            return self._min_interval_seconds
        return settings.NOMINATIM_MIN_INTERVAL_SECONDS

    def _lock_for_current_loop(self) -> asyncio.Lock:
        loop = asyncio.get_running_loop()
        lock = self._locks.get(loop)
        if lock is None:
            lock = asyncio.Lock()
            self._locks[loop] = lock
        return lock

    def reset(self) -> None:
        self._last_request_at = None

    async def wait(self) -> None:
        interval = self.min_interval_seconds
        if interval <= 0:
            return

        async with self._lock_for_current_loop():
            now = self._clock()
            previous = self._last_request_at
            if previous is not None:
                remaining = interval - (now - previous)
                if remaining > 0:
                    await self._sleep(remaining)
                    now = max(self._clock(), previous + interval)
            self._last_request_at = now


def nominatim_base_url(base_url: str | None = None) -> str:
    return (base_url or settings.NOMINATIM_BASE_URL).strip().rstrip("/")


def nominatim_headers(user_agent: str | None = None) -> dict[str, str]:
    return {
        "User-Agent": (user_agent or settings.NOMINATIM_USER_AGENT).strip(),
        "Accept": "application/json",
    }


def nominatim_timeout() -> float:
    return settings.NOMINATIM_TIMEOUT_SECONDS


def _retry_after_seconds(response) -> float | None:
    headers = getattr(response, "headers", None)
    if not headers:
        return None
    raw = headers.get("Retry-After")
    if raw is None:
        raw = headers.get("retry-after")
    if raw is None:
        return None
    try:
        seconds = float(raw)
    except (TypeError, ValueError):
        return None
    return max(0.0, min(seconds, _MAX_RETRY_AFTER_SECONDS))


async def nominatim_get_json(
    client,
    url: str,
    *,
    params: dict,
    headers: dict[str, str] | None = None,
    rate_limiter: NominatimRateLimiter | None = None,
    max_retries: int | None = None,
):
    """GET a Nominatim JSON endpoint with throttling and bounded retries."""

    limiter = rate_limiter or default_nominatim_rate_limiter
    retries = (
        settings.NOMINATIM_MAX_RETRIES if max_retries is None else max_retries
    )
    request_headers = headers or nominatim_headers()

    for attempt in range(retries + 1):
        await limiter.wait()
        response = await client.get(
            url,
            params=params,
            headers=request_headers,
        )
        status_code = getattr(response, "status_code", 200)

        if status_code in _RETRYABLE_STATUS_CODES and attempt < retries:
            delay = _retry_after_seconds(response)
            if delay is None:
                delay = settings.NOMINATIM_RETRY_BACKOFF_SECONDS * (2**attempt)
            if delay > 0:
                await _default_sleep(delay)
            continue

        response.raise_for_status()
        return response.json()

    raise httpx.HTTPError("Nominatim request failed after retries")


default_nominatim_rate_limiter = NominatimRateLimiter()


def get_nominatim_rate_limiter() -> NominatimRateLimiter:
    return default_nominatim_rate_limiter
