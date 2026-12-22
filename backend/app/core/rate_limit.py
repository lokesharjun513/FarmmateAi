"""Small in-process sliding-window rate limiter.

Scope and limitations
----------------------
The state lives in process memory, so with multiple workers each
worker enforces its own copy of the limit. That is deliberate defense
in depth for this deployment (the API runs as a single Render service)
and is documented in the security report. It requires no new
infrastructure and fails closed for a single process.
"""

from __future__ import annotations

import threading
import time
from collections import deque
from typing import Callable


class SlidingWindowRateLimiter:
    """Thread-safe sliding-window limiter keyed by an arbitrary string."""

    def __init__(
        self,
        max_events: int,
        window_seconds: float,
        *,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        if max_events <= 0:
            raise ValueError("max_events must be positive.")
        if window_seconds <= 0:
            raise ValueError("window_seconds must be positive.")
        self.max_events = max_events
        self.window_seconds = window_seconds
        self._clock = clock
        self._events: dict[str, deque[float]] = {}
        self._lock = threading.Lock()

    def _prune(self, cutoff: float) -> None:
        stale = [key for key, events in self._events.items() if not events or events[-1] <= cutoff]
        for key in stale:
            del self._events[key]

    def retry_after(self, key: str) -> float:
        """Seconds until another event is allowed (0 when allowed now)."""
        now = self._clock()
        with self._lock:
            events = self._events.get(key)
            if not events:
                return 0.0
            cutoff = now - self.window_seconds
            while events and events[0] <= cutoff:
                events.popleft()
            if len(events) < self.max_events:
                return 0.0
            return max(events[0] + self.window_seconds - now, 0.0)

    def hit(self, key: str) -> tuple[bool, float]:
        """Record an event. Returns (allowed, retry_after_seconds)."""
        now = self._clock()
        with self._lock:
            events = self._events.setdefault(key, deque())
            cutoff = now - self.window_seconds
            while events and events[0] <= cutoff:
                events.popleft()
            if len(events) >= self.max_events:
                return False, max(events[0] + self.window_seconds - now, 0.0)
            events.append(now)
            if len(self._events) > 10_000:
                self._prune(cutoff)
            return True, 0.0

    def reset(self, key: str) -> None:
        with self._lock:
            self._events.pop(key, None)

    def clear(self) -> None:
        with self._lock:
            self._events.clear()


# Registry used by tests to reset state between test cases.
_LIMITERS: list[SlidingWindowRateLimiter] = []


def create_limiter(
    max_events: int,
    window_seconds: float,
) -> SlidingWindowRateLimiter:
    limiter = SlidingWindowRateLimiter(max_events, window_seconds)
    _LIMITERS.append(limiter)
    return limiter


def reset_all_limiters() -> None:
    for limiter in _LIMITERS:
        limiter.clear()
