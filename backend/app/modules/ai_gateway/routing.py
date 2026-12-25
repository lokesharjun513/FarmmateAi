"""Adaptive routing primitives: smooth weighted round robin, circuit
breakers, the bounded concurrency gate, and per-model runtime stats.

All state is in-memory and scoped to this process (documented single
-worker limitation). Nothing here performs I/O.
"""

from __future__ import annotations

import asyncio
import time
from dataclasses import dataclass

from app.modules.ai_gateway.errors import (
    GatewayQueueFullError,
    GatewayQueueTimeoutError,
)


class SmoothWeightedRoundRobin:
    """nginx-style smooth WRR: deterministic, proportional, starvation-free."""

    def __init__(self) -> None:
        self._current: dict[str, float] = {}

    def pick(self, weights: dict[str, float]) -> str | None:
        candidates = {k: max(0.0, v) for k, v in weights.items() if v > 0}
        if not candidates:
            return None
        total = sum(candidates.values())
        best: str | None = None
        best_value = float("-inf")
        for key, weight in candidates.items():
            current = self._current.get(key, 0.0) + weight
            self._current[key] = current
            if current > best_value:
                best_value = current
                best = key
        assert best is not None
        self._current[best] -= total
        # Forget departed candidates so stale credit cannot accumulate.
        for key in list(self._current):
            if key not in candidates:
                del self._current[key]
        return best

    def reset(self) -> None:
        self._current.clear()


class CircuitBreaker:
    """CLOSED -> OPEN (after threshold consecutive failures) -> HALF_OPEN
    (single bounded probe after cooldown) -> CLOSED/OPEN."""

    CLOSED = "CLOSED"
    OPEN = "OPEN"
    HALF_OPEN = "HALF_OPEN"

    def __init__(
        self,
        *,
        failure_threshold: int = 3,
        cooldown_seconds: float = 60.0,
        max_cooldown_seconds: float = 1800.0,
        clock=time.monotonic,
    ) -> None:
        self.failure_threshold = max(1, failure_threshold)
        self.base_cooldown = cooldown_seconds
        self.max_cooldown = max_cooldown_seconds
        self._clock = clock
        self.state = self.CLOSED
        self.consecutive_failures = 0
        self.opened_at: float | None = None
        self.current_cooldown = cooldown_seconds
        self._probe_in_flight = False

    def allow_request(self) -> bool:
        if self.state == self.CLOSED:
            return True
        if self.state == self.OPEN:
            assert self.opened_at is not None
            if self._clock() - self.opened_at >= self.current_cooldown:
                self.state = self.HALF_OPEN
                self._probe_in_flight = True
                return True
            return False
        # HALF_OPEN: exactly one probe at a time.
        if self._probe_in_flight:
            return False
        self._probe_in_flight = True
        return True

    def ready(self):
        return self.state == self.CLOSED or (
            not self._probe_in_flight
            and self.opened_at is not None
            and self._clock() - self.opened_at >= self.current_cooldown
        )

    def cancel_probe(self):
        if self.state == self.HALF_OPEN:
            self.force_open(self.base_cooldown)

    def record_success(self) -> None:
        self.state = self.CLOSED
        self.consecutive_failures = 0
        self.current_cooldown = self.base_cooldown
        self._probe_in_flight = False
        self.opened_at = None

    def record_failure(self, *, cooldown_override: float | None = None) -> None:
        self._probe_in_flight = False
        self.consecutive_failures += 1
        was_half_open = self.state == self.HALF_OPEN
        if was_half_open or self.consecutive_failures >= self.failure_threshold:
            self.state = self.OPEN
            self.opened_at = self._clock()
            if cooldown_override is not None and cooldown_override > 0:
                self.current_cooldown = min(cooldown_override, self.max_cooldown)
            elif was_half_open:
                self.current_cooldown = min(
                    self.current_cooldown * 2, self.max_cooldown
                )
            else:
                self.current_cooldown = self.base_cooldown

    def force_open(self, cooldown_seconds: float) -> None:
        self.state = self.OPEN
        self.opened_at = self._clock()
        self.current_cooldown = max(cooldown_seconds, self.base_cooldown)
        self._probe_in_flight = False

    def reset(self) -> None:
        self.record_success()


@dataclass
class ModelStats:
    requests: int = 0
    successes: int = 0
    failures: int = 0
    inflight: int = 0
    ewma_success_rate: float = 1.0
    ewma_latency_ms: float | None = None
    consecutive_failures: int = 0
    returned_model: str | None = None
    last_success_at: float | None = None

    def record_success(
        self, latency_ms: float | None, returned_model: str | None, now: float
    ) -> None:
        self.requests += 1
        self.successes += 1
        self.consecutive_failures = 0
        self.ewma_success_rate = 0.8 * self.ewma_success_rate + 0.2 * 1.0
        if latency_ms is not None:
            self.ewma_latency_ms = (
                latency_ms
                if self.ewma_latency_ms is None
                else 0.8 * self.ewma_latency_ms + 0.2 * latency_ms
            )
        if returned_model:
            self.returned_model = returned_model
        self.last_success_at = now

    def record_failure(self) -> None:
        self.requests += 1
        self.failures += 1
        self.consecutive_failures += 1
        self.ewma_success_rate = 0.8 * self.ewma_success_rate

    def weight(self, *, base_weight: float, benchmark_confidence: float) -> float:
        """Adaptive weight: proven success and low latency earn traffic;
        size of the model inventory never multiplies quota assumptions."""
        if benchmark_confidence <= 0:
            return 0.0
        w = base_weight * benchmark_confidence
        w *= 0.25 + 0.75 * self.ewma_success_rate
        if self.ewma_latency_ms is not None:
            # ~2s -> ~1.0x, ~12s -> ~0.45x (bounded, never zeroes a model).
            latency_factor = 2000.0 / (2000.0 + max(0.0, self.ewma_latency_ms))
            w *= 0.4 + 0.6 * min(1.0, latency_factor * 2.0)
        if self.inflight >= 3:
            w *= 0.5
        return max(0.0, min(10.0, w))


class ConcurrencyGate:
    """Bounded async gate: max concurrent + max queued + queue timeout.

    Cancellation-safe: a cancelled waiter never consumes a slot.
    """

    def __init__(
        self,
        *,
        max_concurrent: int = 10,
        max_queue: int = 50,
        queue_timeout: float = 5.0,
    ) -> None:
        self.max_concurrent = max(1, max_concurrent)
        self.max_queue = max(0, max_queue)
        self.queue_timeout = queue_timeout
        self._semaphore = asyncio.Semaphore(self.max_concurrent)
        self.active = 0
        self._queued = 0
        self._provider_waiters = 0
        self.capacity_changed = asyncio.Event()

    @property
    def queued(self) -> int:
        return self._queued + self._provider_waiters

    def notify_capacity(self) -> None:
        self.capacity_changed.set()
        self.capacity_changed = asyncio.Event()

    async def wait_for_provider(self, changed: asyncio.Event, deadline: float) -> None:
        if self.queued >= self.max_queue:
            raise GatewayQueueFullError("AI gateway queue is full.")
        self._provider_waiters += 1
        try:
            async with asyncio.timeout_at(deadline):
                await changed.wait()
        except TimeoutError:
            raise GatewayQueueTimeoutError("AI gateway queue timeout.") from None
        finally:
            self._provider_waiters -= 1

    async def acquire(self, deadline_monotonic: float | None = None) -> None:
        if not self._semaphore.locked() and self._queued == 0:
            await self._semaphore.acquire()
            self.active += 1
            return
        if self.queued >= self.max_queue:
            raise GatewayQueueFullError("AI gateway queue is full.")
        wait = self.queue_timeout
        if deadline_monotonic is not None:
            wait = min(wait, max(0.0, deadline_monotonic - time.monotonic()))
        if wait <= 0:
            raise GatewayQueueTimeoutError("AI gateway queue timeout.")
        self._queued += 1
        try:
            async with asyncio.timeout(wait):
                await self._semaphore.acquire()
        except TimeoutError as exc:
            raise GatewayQueueTimeoutError("AI gateway queue timeout.") from exc
        finally:
            self._queued -= 1
        self.active += 1

    def release(self) -> None:
        if self.active > 0:
            self.active -= 1
        self._semaphore.release()


class Quota:
    """Shared across aliases and benchmarks. Reserve before yielding to HTTP."""

    def __init__(self, cfg):
        self.cfg = cfg
        self.minute = []
        self.day = -1
        self.daily = 0
        self.blocked_until = 0.0
        # input_only counts only request tokens against TPM/RPM, ignoring
        # output tokens (completed completions that never go upstream again).
        self.input_only = bool(getattr(cfg, "input_only", False))

    def remaining(self, tokens):
        now = time.time()
        if now < self.blocked_until:
            return 0
        if self.day != int(now // 86400):
            self.day, self.daily = int(now // 86400), 0
        self.minute = [r for r in self.minute if r[0] > now - 60]
        ratios = [1.0]
        for limit, used, need in (
            (self.cfg.rpm, len(self.minute), 1),
            (self.cfg.tpm, sum(r[1] for r in self.minute), tokens),
            (self.cfg.rpd, self.daily, 1),
        ):
            if limit:
                if used + need > limit:
                    return 0
                ratios.append((limit - used) / limit)
        return min(ratios)

    def reserve(self, tokens):
        self.daily += 1
        record = [time.time(), tokens]
        if self.cfg.tpm or self.cfg.rpm:
            self.minute.append(record)
        return record

    def record_usage(self, reservation, result):
        if result is None or not result.prompt_tokens:
            return
        # Replace the reserved estimate with actual prompt+output tokens when
        # the provider reports usage. For input-only providers we still count
        # only prompt tokens toward TPM/RPM limits.
        tokens = result.prompt_tokens
        if not self.input_only and result.completion_tokens:
            tokens += result.completion_tokens
        reservation[1] = tokens
