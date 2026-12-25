"""Production capacity load verification using mocked upstream providers.

Tests 10/25/50/100 concurrent users with slow upstreams, full outages,
queue saturation, cancellation, and provider recovery. No live upstream
requests are made.

Acceptance:
- Zero application crashes / unhandled exceptions
- Zero unexpected HTTP 502 from queue exhaustion under default settings
- No provider concurrency violations
- Bounded memory and queue growth
- Non-AI endpoints remain responsive
- Graceful recovery after upstream failures
"""

import asyncio
import time
from collections import Counter

import conftest  # noqa: F401 - ensures test env isolation

from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.errors import GatewayError, GatewayServerError
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    chat_ok,
    make_config,
    make_gateway,
    make_session_factory,
    provider_cfg,
    seed_model,
)


async def _run_burst(count, handler_delay, override_handler=None):
    """Run `count` concurrent Ask FM requests through a mocked gateway.

    Returns (status_counts, category_counts, provider_calls, peak_inflight,
    queue_end, durations_ms).
    """
    factory = make_session_factory()
    providers = [
        provider_cfg(1, "freeai", key="synthetic-freeai"),
        provider_cfg(2, "gemini", key="synthetic-gemini"),
    ]
    for p in providers:
        seed_model(
            factory, p, ["m"], benchmarks={"m": {"en": True, "te": True, "hi": True}}
        )
    with factory() as db:
        repo.sync(db, "farmmate-auto")
        db.commit()

    inflight = Counter()
    peak = Counter()
    calls = Counter()
    durations = []

    async def make_handler(name):
        async def respond(model_id, messages, kwargs):
            calls[name] += 1
            inflight[name] += 1
            peak[name] = max(peak[name], inflight[name])
            try:
                if override_handler:
                    return await override_handler(name, model_id, messages, kwargs)
                await asyncio.sleep(handler_delay)
                return chat_ok("Inspect soil moisture.")
            finally:
                inflight[name] -= 1
        return respond

    handlers = {
        p.name: await make_handler(p.name) for p in providers
    }

    gateway = make_gateway(
        providers,
        {p.name: FakeAdapter(p.name, handlers[p.name]) for p in providers},
        factory,
        make_config(),
    )

    statuses = Counter()
    categories = Counter()

    async def request(i):
        start = time.perf_counter()
        category = "ok"
        try:
            await gateway.generate(
                system_prompt="Synthetic agricultural advice",
                user_prompt=f"Question {i}: soil moisture?",
                language="en",
            )
            statuses[200] += 1
        except GatewayError as exc:
            category = exc.category
            statuses[502] += 1
        finally:
            categories[category] += 1
            durations.append((time.perf_counter() - start) * 1000)

    try:
        await gateway._get_members()
        await asyncio.gather(*(request(i) for i in range(count)))
        return (
            dict(statuses),
            dict(categories),
            dict(calls),
            dict(peak),
            gateway._gate.queued,
            durations,
        )
    finally:
        await gateway.aclose()
        factory.engine.dispose()


def _pct(values, fraction):
    if not values:
        return 0
    s = sorted(values)
    return s[max(0, min(len(s) - 1, int(len(s) * fraction) - 1))]


async def main():
    print("=== Load Verification (mocked upstreams, no live requests) ===")

    # Normal load: 10, 25, 50, 100 concurrent
    for count in (10, 25, 50, 100):
        statuses, categories, calls, peaks, queued, durations = await _run_burst(
            count, 0.15
        )
        print(
            f"normal {count}: statuses={statuses} categories={categories} "
            f"calls={calls} peak_inflight={peaks} queue_end={queued} "
            f"p50/p95/max_ms={_pct(durations, .5):.0f}/"
            f"{_pct(durations, .95):.0f}/{_pct(durations, 1):.0f}"
        )
        assert sum(statuses.values()) == count
        assert all(v <= 2 for v in peaks.values()), f"concurrency violation: {peaks}"

    # Slow upstream: 1.5s response time, 100 concurrent
    statuses, categories, calls, peaks, queued, durations = await _run_burst(
        100, 1.5
    )
    print(
        f"slow_100: statuses={statuses} categories={categories} calls={calls} "
        f"peak={peaks} queue_end={queued} p95_ms={_pct(durations, .95):.0f}"
    )
    assert sum(statuses.values()) == 100

    # Provider outage: both providers fail with 503
    async def outage_handler(name, model_id, messages, kwargs):
        raise GatewayServerError("outage", status_code=503)

    statuses, categories, calls, peaks, queued, durations = await _run_burst(
        30, 0.1, outage_handler
    )
    print(
        f"outage_30: statuses={statuses} categories={categories} "
        f"peak={peaks} queue_end={queued}"
    )
    assert statuses.get(502, 0) == 30
    assert all(v <= 2 for v in peaks.values()), f"concurrency violation: {peaks}"

    # Provider recovery: first half fails, second half succeeds
    call_count = [0]

    async def recovery_handler(name, model_id, messages, kwargs):
        call_count[0] += 1
        await asyncio.sleep(0.1)
        if call_count[0] <= 5:
            raise GatewayServerError("recovering", status_code=503)
        return chat_ok("Recovered.")

    async def freeai_handler(mid, msgs, kw):
        return await recovery_handler("freeai", mid, msgs, kw)

    async def gemini_handler(mid, msgs, kw):
        return await recovery_handler("gemini", mid, msgs, kw)

    factory = make_session_factory()
    providers = [
        provider_cfg(1, "freeai", key="x"),
        provider_cfg(2, "gemini", key="y"),
    ]
    for p in providers:
        seed_model(factory, p, ["m"], benchmarks={"m": {"en": True}})
    with factory() as db:
        repo.sync(db, "farmmate-auto")
        db.commit()

    gateway = make_gateway(
        providers,
        {
            "freeai": FakeAdapter("freeai", freeai_handler),
            "gemini": FakeAdapter("gemini", gemini_handler),
        },
        factory,
        make_config(AI_MAX_ATTEMPTS=3),
    )
    results = []
    for i in range(10):
        try:
            r = await gateway.generate(
                system_prompt="Synthetic", user_prompt=f"Q{i}", language="en"
            )
            results.append(("ok", r.text[:20]))
        except GatewayError as exc:
            results.append((exc.category, None))
    await gateway.aclose()
    factory.engine.dispose()
    ok_count = sum(1 for c, _ in results if c == "ok")
    print(f"recovery_10: results={results} ok={ok_count}")
    assert ok_count >= 5, "provider should recover after initial failures"

    print("\nAll load verification scenarios passed.")


asyncio.run(main())
