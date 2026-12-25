"""Combo gateway request path: routing gates, fallback, error actions."""

import asyncio
import time

import pytest
from sqlalchemy import select

from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.errors import (
    GatewayAuthenticationError,
    GatewayEmptyResponseError,
    GatewayModelNotFoundError,
    GatewayNoEligibleModelsError,
    GatewaySafetyRefusalError,
    GatewayServerError,
    GatewayTimeoutError,
)
from app.modules.ai_gateway.models import AIModel, AIProvider
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    chat_ok,
    make_config,
    make_gateway,
    make_session_factory,
    provider_cfg,
    seed_model,
)

EN_QUESTION = "My paddy leaves are turning yellow. What should I check?"


@pytest.fixture
def session_factory():
    factory = make_session_factory()
    yield factory
    factory.engine.dispose()
    from pathlib import Path

    Path(factory.db_path).unlink(missing_ok=True)


async def test_single_success_never_sends_virtual_model_upstream(session_factory):
    cfg = provider_cfg()
    seed_model(
        session_factory, cfg, ["real-model"], benchmarks={"real-model": {"en": True}}
    )
    adapter = FakeAdapter(
        "p1",
        handler=lambda mid, msgs, kw: chat_ok(
            "Yellow leaves often mean nitrogen shortage."
        ),
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    result = await gateway.generate(
        system_prompt="sys", user_prompt=EN_QUESTION, language="en"
    )
    assert result.requested_model == "real-model"
    assert result.provider_name == "p1"
    assert adapter.chat_calls[0]["model_id"] == "real-model"
    assert "yellow" in result.text.lower() or "nitrogen" in result.text.lower()


async def test_cross_provider_fallback_on_server_error(session_factory):
    cfg1 = provider_cfg(1, "p1")
    cfg2 = provider_cfg(2, "p2", key="k2")
    seed_model(session_factory, cfg1, ["m1"], benchmarks={"m1": {"en": True}})
    seed_model(session_factory, cfg2, ["m2"], benchmarks={"m2": {"en": True}})

    def fail(mid, msgs, kw):
        raise GatewayServerError("provider down", status_code=503)

    a1 = FakeAdapter("p1", handler=fail)
    a2 = FakeAdapter(
        "p2", handler=lambda mid, msgs, kw: chat_ok(" second provider answer ".strip())
    )
    gateway = make_gateway([cfg1, cfg2], {"p1": a1, "p2": a2}, session_factory)
    await gateway._sync_combo()

    result = await gateway.generate(
        system_prompt="s", user_prompt=EN_QUESTION, language="en"
    )
    assert result.provider_name == "p2"
    assert result.attempts == 2
    assert result.fallback_used is True


async def test_language_aware_selection(session_factory):
    cfg = provider_cfg()
    seed_model(
        session_factory,
        cfg,
        ["en-model", "te-model"],
        benchmarks={"en-model": {"en": True}, "te-model": {"te": True, "en": False}},
    )
    adapter = FakeAdapter(
        "p1",
        handler=lambda mid, msgs, kw: chat_ok(text=f"answer from {mid}"),
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    te_result = await gateway.generate(
        system_prompt="s", user_prompt="నా వరి ఆకులు పసుపు రంగులో ఉన్నాయి", language="te"
    )
    assert te_result.requested_model == "te-model"
    en_result = await gateway.generate(
        system_prompt="s", user_prompt=EN_QUESTION, language="en"
    )
    assert en_result.requested_model == "en-model"


async def test_unbenchmarked_model_gets_no_real_traffic(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["untested"], benchmarks={})
    adapter = FakeAdapter("p1")
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(
            system_prompt="s", user_prompt=EN_QUESTION, language="en"
        )
    assert adapter.chat_calls == []


async def test_unapproved_provider_not_routed(session_factory):
    cfg = provider_cfg(approved=False, free=False)
    seed_model(session_factory, cfg, ["m1"], benchmarks={"m1": {"en": True}})
    adapter = FakeAdapter("p1")
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(
            system_prompt="s", user_prompt=EN_QUESTION, language="en"
        )
    assert adapter.chat_calls == []


async def test_failed_benchmark_language_not_routed(session_factory):
    cfg = provider_cfg()
    seed_model(
        session_factory,
        cfg,
        ["only-en"],
        benchmarks={"only-en": {"en": True, "te": False, "hi": False}},
    )
    adapter = FakeAdapter("p1")
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(
            system_prompt="s", user_prompt="నా వరి ఆకులు పసుపు", language="te"
        )
    assert adapter.chat_calls == []


async def test_empty_response_triggers_fallback(session_factory):
    cfg1 = provider_cfg(1, "p1")
    cfg2 = provider_cfg(2, "p2", key="k2")
    seed_model(session_factory, cfg1, ["m1"], benchmarks={"m1": {"en": True}})
    seed_model(session_factory, cfg2, ["m2"], benchmarks={"m2": {"en": True}})

    def empty(mid, msgs, kw):
        raise GatewayEmptyResponseError(
            "AI returned an empty response without visible content."
        )

    gateway = make_gateway(
        [cfg1, cfg2],
        {"p1": FakeAdapter("p1", handler=empty), "p2": FakeAdapter("p2")},
        session_factory,
    )
    await gateway._sync_combo()
    result = await gateway.generate(
        system_prompt="s", user_prompt=EN_QUESTION, language="en"
    )
    assert result.provider_name == "p2"


async def test_model_not_found_deactivates_and_falls_back(session_factory):
    cfg1 = provider_cfg(1, "p1")
    cfg2 = provider_cfg(2, "p2", key="k2")
    seed_model(session_factory, cfg1, ["ghost"], benchmarks={"ghost": {"en": True}})
    seed_model(session_factory, cfg2, ["m2"], benchmarks={"m2": {"en": True}})

    def gone(mid, msgs, kw):
        raise GatewayModelNotFoundError(
            "AI provider returned HTTP 404 (model not found).", status_code=404
        )

    from app.modules.ai_gateway.adapter import DiscoveredModel

    gateway = make_gateway(
        [cfg1, cfg2],
        {
            # Inventory no longer lists the ghost model (hence the 404);
            # the healthy provider still lists its model.
            "p1": FakeAdapter("p1", handler=gone, models=[]),
            "p2": FakeAdapter(
                "p2", models=[DiscoveredModel(upstream_id="m2", free_evidence=True)]
            ),
        },
        session_factory,
    )
    await gateway._sync_combo()
    result = await gateway.generate(
        system_prompt="s", user_prompt=EN_QUESTION, language="en"
    )
    assert result.provider_name == "p2"

    with session_factory() as db:
        row = db.scalar(select(AIModel).where(AIModel.upstream_model_id == "ghost"))
        assert row.active is False


async def test_authentication_error_suspends_provider(session_factory):
    cfg1 = provider_cfg(1, "p1")
    cfg2 = provider_cfg(2, "p2", key="k2")
    seed_model(session_factory, cfg1, ["m1"], benchmarks={"m1": {"en": True}})
    seed_model(session_factory, cfg2, ["m2"], benchmarks={"m2": {"en": True}})

    def bad_key(mid, msgs, kw):
        raise GatewayAuthenticationError(
            "AI provider returned HTTP 401.", status_code=401
        )

    gateway = make_gateway(
        [cfg1, cfg2],
        {"p1": FakeAdapter("p1", handler=bad_key), "p2": FakeAdapter("p2")},
        session_factory,
    )
    await gateway._sync_combo()
    result = await gateway.generate(
        system_prompt="s", user_prompt=EN_QUESTION, language="en"
    )
    assert result.provider_name == "p2"
    assert (
        gateway._provider_breakers["p1"].state == gateway._provider_breakers["p1"].OPEN
    )

    with session_factory() as db:
        row = db.scalar(select(AIProvider).where(AIProvider.name == "p1"))
        assert row.health_status == "OPEN"


async def test_safety_refusal_is_not_bypassed(session_factory):
    cfg1 = provider_cfg(1, "p1")
    cfg2 = provider_cfg(2, "p2", key="k2")
    seed_model(session_factory, cfg1, ["m1"], benchmarks={"m1": {"en": True}})
    seed_model(session_factory, cfg2, ["m2"], benchmarks={"m2": {"en": True}})
    a2 = FakeAdapter("p2")
    refusal = chat_ok(
        text="I cannot help with that.", refused=True, finish_reason="content_filter"
    )
    gateway = make_gateway(
        [cfg1, cfg2],
        {"p1": FakeAdapter("p1", handler=lambda mid, msgs, kw: refusal), "p2": a2},
        session_factory,
    )
    await gateway._sync_combo()

    with pytest.raises(GatewaySafetyRefusalError):
        await gateway.generate(
            system_prompt="s", user_prompt=EN_QUESTION, language="en"
        )
    assert a2.chat_calls == []


async def test_max_attempts_is_bounded(session_factory):
    cfgs = [provider_cfg(i + 1, f"p{i + 1}", key=f"k{i}") for i in range(3)]
    adapters = {}
    for cfg in cfgs:
        seed_model(
            session_factory,
            cfg,
            [f"m-{cfg.name}"],
            benchmarks={f"m-{cfg.name}": {"en": True}},
        )

        def fail(mid, msgs, kw):
            raise GatewayServerError("down", status_code=500)

        adapters[cfg.name] = FakeAdapter(cfg.name, handler=fail)
    gateway = make_gateway(
        cfgs, adapters, session_factory, config=make_config(AI_MAX_ATTEMPTS=3)
    )
    await gateway._sync_combo()

    with pytest.raises(GatewayServerError):
        await gateway.generate(
            system_prompt="s", user_prompt=EN_QUESTION, language="en"
        )
    total_calls = sum(len(a.chat_calls) for a in adapters.values())
    assert total_calls == 3


async def test_returned_model_alias_tracked_in_stats(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["alias-a"], benchmarks={"alias-a": {"en": True}})
    adapter = FakeAdapter(
        "p1",
        handler=lambda mid, msgs, kw: chat_ok("ok", returned="real-underlying-model"),
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    result = await gateway.generate(
        system_prompt="s", user_prompt=EN_QUESTION, language="en"
    )
    assert result.returned_model == "real-underlying-model"
    snapshot = gateway.snapshot()
    assert any(
        s["returned_model"] == "real-underlying-model"
        for s in snapshot["stats"].values()
    )


async def test_overall_deadline_bounds_slow_attempts(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["slow"], benchmarks={"slow": {"en": True}})

    async def slow(mid, msgs, kw):
        try:
            await asyncio.wait_for(asyncio.sleep(5), timeout=kw["timeout"])
        except TimeoutError as exc:
            raise GatewayTimeoutError("AI request timed out.") from exc
        return chat_ok("too late")

    adapter = FakeAdapter("p1", handler=slow)
    config = make_config(
        AI_ATTEMPT_TIMEOUT=0.2,
        AI_TOTAL_TIMEOUT=55.0,
        AI_REQUEST_TIMEOUT=1.0,
        AI_MAX_ATTEMPTS=3,
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory, config=config)
    await gateway._sync_combo()

    started = time.monotonic()
    with pytest.raises(GatewayTimeoutError):
        await gateway.generate(
            system_prompt="s", user_prompt=EN_QUESTION, language="en"
        )
    elapsed = time.monotonic() - started
    # Overall deadline is 1.0s; three 0.2s attempts plus backoff must
    # finish well before the 5s upstream sleeps would.
    assert elapsed < 2.5


async def test_metrics_recorded_per_attempt(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["m1"], benchmarks={"m1": {"en": True}})
    gateway = make_gateway([cfg], {"p1": FakeAdapter("p1")}, session_factory)
    await gateway._sync_combo()

    await gateway.generate(system_prompt="s", user_prompt=EN_QUESTION, language="en")
    with session_factory() as db:
        rows = db.scalars(select(repo.AIModelMetric)).all()
    assert len(rows) == 1
    assert rows[0].success is True
    assert rows[0].language == "en"


@pytest.mark.parametrize("quota", [{"rpm": 1}, {"rpd": 1}, {"tpm": 3000}])
async def test_quota_shared_across_models(session_factory, quota):
    from dataclasses import replace

    cfg = replace(provider_cfg(), **quota)
    seed_model(
        session_factory,
        cfg,
        ["one", "two"],
        benchmarks={m: {"en": True} for m in ["one", "two"]},
    )
    adapter = FakeAdapter(
        "p1", handler=lambda *args: chat_ok(prompt_tokens=1000, completion_tokens=1000)
    )
    gw = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gw._sync_combo()
    await gw.generate(system_prompt="s", user_prompt="soil")
    with pytest.raises(GatewayNoEligibleModelsError):
        await gw.generate(system_prompt="s", user_prompt="water")
    assert len(adapter.chat_calls) == 1


async def test_rate_limit_blocks_all_aliases_without_delaying_fallback(session_factory):
    from app.modules.ai_gateway.errors import GatewayRateLimitError

    p1, p2 = provider_cfg(), provider_cfg(2, "p2")

    def fail(*args):
        raise GatewayRateLimitError("limited", retry_after=300)

    a = FakeAdapter("p1", handler=fail)
    b = FakeAdapter("p2")
    gw = make_gateway([p1, p2], {"p1": a, "p2": b}, session_factory)
    for p in [p1, p2]:
        seed_model(
            session_factory,
            p,
            ["x", "y"],
            benchmarks={"x": {"en": True}, "y": {"en": True}},
        )
    await gw._sync_combo()
    for _ in range(3):
        result = await gw.generate(system_prompt="s", user_prompt="soil")
        assert result.provider_name == "p2"
    assert len(a.chat_calls) == 1
    assert gw.quota["p1"].blocked_until > time.time() + 290
    restarted = make_gateway([p1], {"p1": a}, session_factory)
    with pytest.raises(GatewayNoEligibleModelsError):
        await restarted.generate(system_prompt="s", user_prompt="soil")
    assert len(a.chat_calls) == 1


async def test_inventory_size_does_not_multiply_provider_share(session_factory):
    small, large = provider_cfg(), provider_cfg(2, "p2")
    for cfg, count in ((small, 1), (large, 12)):
        models = [f"model-{i}" for i in range(count)]
        seed_model(
            session_factory, cfg, models, benchmarks={m: {"en": True} for m in models}
        )
    gw = make_gateway(
        [small, large], {n: FakeAdapter(n) for n in ("p1", "p2")}, session_factory
    )
    await gw._sync_combo()
    rows = await gw._get_members()
    picks = [gw.choose(rows, "en", set(), 100, 20) for _ in range(48)]
    assert sum(p.provider_name == "p1" for p in picks) == 24
    assert len({p.qualified_id for p in picks}) == 13


async def test_known_aliases_share_one_slot_across_languages(session_factory):
    from dataclasses import replace

    cfg = replace(provider_cfg(), model_concurrent=1)
    seed_model(
        session_factory,
        cfg,
        ["x", "y"],
        benchmarks={m: {"en": True, "te": True} for m in ("x", "y")},
    )
    with session_factory() as db:
        for b in db.scalars(select(repo.AIModelBenchmark)):
            if b.language == "en":
                b.evidence = {"returned_model": "shared"}
        db.commit()
    gw = make_gateway([cfg], {"p1": FakeAdapter("p1")}, session_factory)
    await gw._sync_combo()
    rows = await gw._get_members()
    first = gw.choose(rows, "en", set(), 100, 20)
    gw.stats[gw.alias(first, "en")].inflight = 1
    assert gw.choose(rows, "te", set(), 100, 20) is None


async def test_noncooperative_http_timeout_and_cancellation(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["slow"], benchmarks={"slow": {"en": True}})
    started = asyncio.Event()

    async def slow(*args):
        started.set()
        await asyncio.sleep(60)

    gw = make_gateway(
        [cfg],
        {"p1": FakeAdapter("p1", handler=slow)},
        session_factory,
        make_config(AI_REQUEST_TIMEOUT=0.4, AI_ATTEMPT_TIMEOUT=0.35),
    )
    await gw._sync_combo()
    task = asyncio.create_task(gw.generate(system_prompt="s", user_prompt="soil"))
    await asyncio.wait_for(started.wait(), 2)
    task.cancel()
    with pytest.raises(asyncio.CancelledError):
        await task
    assert not gw._gate.active and not gw.stats["p1"].inflight
    before = time.monotonic()
    with pytest.raises(GatewayTimeoutError):
        await gw.generate(system_prompt="s", user_prompt="soil")
    assert time.monotonic() - before < 0.8


async def test_duplicate_chat_coalesces_per_farmer(session_factory):
    from types import SimpleNamespace

    from app.modules.chat.service import ChatService

    service = ChatService.__new__(ChatService)
    service.message_repository = None
    calls = []

    async def exchange(**kwargs):
        calls.append(kwargs["current_farmer"].id)
        await asyncio.sleep(0.01)
        return calls.count(kwargs["current_farmer"].id)

    service._exchange = exchange
    assert await asyncio.gather(
        *(
            service.chat(current_farmer=SimpleNamespace(id=i), message="soil")
            for i in [1, 1, 2]
        )
    ) == [1, 1, 1]
    assert calls == [1, 2]
