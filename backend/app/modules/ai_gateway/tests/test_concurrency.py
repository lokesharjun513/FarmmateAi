"""Concurrency saturation with mocked upstreams (spec section 19).

Runs 10 / 50 / 100 concurrent logical requests against a fake adapter
and records accepted/queued/rejected/completed, observed max
concurrency, and duplicates. No real upstream calls.
"""

import asyncio
import time
from dataclasses import replace
from math import ceil
from statistics import mean

import pytest

from app.modules.ai_gateway.errors import (
    GatewayQueueFullError,
    GatewayQueueTimeoutError,
)
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    chat_ok,
    make_gateway,
    make_session_factory,
    provider_cfg,
    seed_model,
)

EN = "My paddy leaves are yellow. Why?"


@pytest.fixture
def session_factory():
    factory = make_session_factory()
    yield factory
    factory.engine.dispose()
    from pathlib import Path

    Path(factory.db_path).unlink(missing_ok=True)


async def _run_load(session_factory, total: int):
    cfg = replace(provider_cfg(), max_concurrent=10, model_concurrent=10)
    seed_model(session_factory, cfg, ["m1"], benchmarks={"m1": {"en": True}})

    state = {"inflight": 0, "max": 0, "calls": 0}

    async def handler(mid, msgs, kw):
        state["inflight"] += 1
        state["calls"] += 1
        state["max"] = max(state["max"], state["inflight"])
        try:
            await asyncio.sleep(0.05)
            return chat_ok(msgs[-1]["content"])
        finally:
            state["inflight"] -= 1

    adapter = FakeAdapter("p1", handler=handler)
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    latencies = []
    queued = 0

    async def one(i):
        nonlocal queued
        start = time.monotonic()
        if gateway._gate.active >= 10 and gateway._gate.queued < 50:
            queued += 1
        try:
            result = await gateway.generate(
                system_prompt="s", user_prompt=EN + str(i), language="en"
            )
            latencies.append(1000 * (time.monotonic() - start))
            assert result.text == EN + str(i)
            return ("completed", result)
        except GatewayQueueFullError:
            return ("rejected_full", None)
        except GatewayQueueTimeoutError:
            return ("rejected_timeout", None)

    started = time.perf_counter()
    outcomes = await asyncio.gather(*(one(i) for i in range(total)))
    elapsed = time.perf_counter() - started
    completed = [o for o in outcomes if o[0] == "completed"]
    stats = {
        "queued": queued,
        "accepted": len(completed),
        "average_ms": round(mean(latencies), 1),
        "p95_ms": round(sorted(latencies)[ceil(0.95 * len(latencies)) - 1], 1),
        "deadline_violations": sum(l > 30000 for l in latencies),
        "retries": sum(o[1].attempts - 1 for o in completed),
        "fallbacks": sum(o[1].fallback_used for o in completed),
        "total": total,
        "completed": len(completed),
        "rejected": total - len(completed),
        "max_concurrency": state["max"],
        "upstream_calls": state["calls"],
        "duplicate_texts": len(completed) - len({o[1].text for o in completed}),
        "elapsed": elapsed,
    }
    print(stats)
    assert not stats["duplicate_texts"] and not stats["deadline_violations"]
    return stats


async def test_load_10_all_complete_within_concurrency_cap(session_factory):
    stats = await _run_load(session_factory, 10)
    assert stats["completed"] == 10
    assert stats["rejected"] == 0
    assert stats["max_concurrency"] <= 10
    assert stats["upstream_calls"] == 10


async def test_load_50_all_complete_queue_drains(session_factory):
    stats = await _run_load(session_factory, 50)
    assert stats["completed"] == 50
    assert stats["rejected"] == 0
    assert stats["max_concurrency"] <= 10


async def test_load_100_rejects_beyond_bounded_queue(session_factory):
    stats = await _run_load(session_factory, 100)
    # 10 concurrent + 50 queued = 60 accepted; the rest rejected fast,
    # never queued unboundedly and never duplicated upstream calls.
    assert stats["completed"] == 60
    assert stats["rejected"] == 40
    assert stats["max_concurrency"] <= 10
    assert stats["upstream_calls"] == 60
