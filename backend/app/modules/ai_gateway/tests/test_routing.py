"""Smooth WRR fairness, circuit breaker transitions, gate bounds."""

import asyncio

import pytest

from app.modules.ai_gateway.errors import (
    GatewayQueueFullError,
    GatewayQueueTimeoutError,
)
from app.modules.ai_gateway.routing import (
    CircuitBreaker,
    ConcurrencyGate,
    ModelStats,
    SmoothWeightedRoundRobin,
)


def test_smooth_wrr_proportional_distribution():
    wrr = SmoothWeightedRoundRobin()
    counts = {"a": 0, "b": 0}
    for _ in range(100):
        counts[wrr.pick({"a": 3.0, "b": 1.0})] += 1
    assert counts == {"a": 75, "b": 25}


def test_smooth_wrr_no_starvation_equal_weights():
    wrr = SmoothWeightedRoundRobin()
    seen = [wrr.pick({"a": 1.0, "b": 1.0, "c": 1.0}) for _ in range(30)]
    assert {seen.count(k) for k in "abc"} <= {10}
    assert set(seen) == {"a", "b", "c"}


def test_smooth_wrr_empty_candidates():
    assert SmoothWeightedRoundRobin().pick({}) is None
    assert SmoothWeightedRoundRobin().pick({"a": 0.0}) is None


class FakeClock:
    def __init__(self):
        self.now = 1000.0

    def __call__(self):
        return self.now


def test_circuit_breaker_opens_after_threshold_and_half_open_probe():
    clock = FakeClock()
    breaker = CircuitBreaker(failure_threshold=3, cooldown_seconds=60, clock=clock)
    assert breaker.allow_request() is True
    breaker.record_failure()
    breaker.record_failure()
    assert breaker.state == CircuitBreaker.CLOSED
    breaker.record_failure()
    assert breaker.state == CircuitBreaker.OPEN
    assert breaker.allow_request() is False
    clock.now += 61
    assert breaker.allow_request() is True  # half-open probe
    assert breaker.allow_request() is False  # only one probe
    breaker.record_success()
    assert breaker.state == CircuitBreaker.CLOSED
    assert breaker.consecutive_failures == 0


def test_circuit_breaker_half_open_failure_reopens_with_backoff():
    clock = FakeClock()
    breaker = CircuitBreaker(failure_threshold=1, cooldown_seconds=10, clock=clock)
    breaker.record_failure()
    assert breaker.state == CircuitBreaker.OPEN
    clock.now += 11
    assert breaker.allow_request() is True
    breaker.record_failure()
    assert breaker.state == CircuitBreaker.OPEN
    assert breaker.current_cooldown >= 20


def test_circuit_breaker_retry_after_override():
    clock = FakeClock()
    breaker = CircuitBreaker(failure_threshold=1, cooldown_seconds=60, clock=clock)
    breaker.record_failure(cooldown_override=300)
    assert breaker.current_cooldown == 300


def test_model_stats_weight_drops_with_failures_and_latency():
    stats = ModelStats()
    good = stats.weight(base_weight=1.0, benchmark_confidence=1.0)
    for _ in range(10):
        stats.record_failure()
    bad = stats.weight(base_weight=1.0, benchmark_confidence=1.0)
    assert bad < good
    stats2 = ModelStats()
    stats2.record_success(15000.0, "m", 0.0)
    assert stats2.weight(base_weight=1.0, benchmark_confidence=1.0) < good
    assert ModelStats().weight(base_weight=1.0, benchmark_confidence=0.0) == 0.0


@pytest.mark.asyncio
async def test_gate_bounds_queue_and_recovers_slots():
    gate = ConcurrencyGate(max_concurrent=1, max_queue=1, queue_timeout=0.05)
    await gate.acquire()
    assert gate.active == 1
    queued = asyncio.create_task(gate.acquire())
    await asyncio.sleep(0.01)
    assert gate.queued == 1
    with pytest.raises(GatewayQueueFullError):
        await gate.acquire()
    with pytest.raises(GatewayQueueTimeoutError):
        await queued
    assert gate.queued == 0
    gate.release()
    assert gate.active == 0
    await gate.acquire()  # still functional after timeouts
    gate.release()


@pytest.mark.asyncio
async def test_gate_cancellation_does_not_leak_slots():
    gate = ConcurrencyGate(max_concurrent=1, max_queue=5, queue_timeout=5.0)
    await gate.acquire()
    waiter = asyncio.create_task(gate.acquire())
    await asyncio.sleep(0.01)
    waiter.cancel()
    with pytest.raises(asyncio.CancelledError):
        await waiter
    assert gate.queued == 0
    assert gate.active == 1
    gate.release()
    assert gate.active == 0
