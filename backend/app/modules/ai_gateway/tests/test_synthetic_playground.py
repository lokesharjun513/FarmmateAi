"""Synthetic Playground execution context (mocked providers, no live calls)."""

from __future__ import annotations

from dataclasses import replace

import pytest
from sqlalchemy import select

from app.modules.ai_gateway.errors import (
    GatewayNoEligibleModelsError,
    GatewayRateLimitError,
    GatewayServerError,
    GatewayTimeoutError,
)
from app.modules.ai_gateway.models import AIModel, AIModelMetric
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    chat_ok,
    make_gateway,
    make_session_factory,
    provider_cfg,
    seed_model,
)


@pytest.fixture
def session_factory():
    factory = make_session_factory()
    yield factory
    factory.engine.dispose()
    from pathlib import Path

    Path(factory.db_path).unlink(missing_ok=True)


async def test_synthetic_runs_unbenchmarked_but_production_still_requires_benchmark(
    session_factory,
):
    cfg = provider_cfg()  # approved + free verified, no benchmarks seeded
    seed_model(session_factory, cfg, ["untested"], benchmarks={})
    adapter = FakeAdapter("p1", handler=lambda mid, msgs, kw: chat_ok(f"answer {mid}"))
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway._sync_combo()

    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(system_prompt="s", user_prompt="soil question?", language="en")
    assert adapter.chat_calls == []

    attempts: list[dict] = []
    result = await gateway.generate(
        system_prompt="s",
        user_prompt="soil question?",
        language="en",
        synthetic=True,
        history=[{"role": "user", "content": "soil question?"}],
        attempt_history=attempts,
    )
    assert result.text == "answer untested"
    assert result.provider_name == "p1"
    assert len(adapter.chat_calls) == 1
    assert adapter.chat_calls[0]["messages"][0]["role"] == "system"
    assert adapter.chat_calls[0]["messages"][-1] == {
        "role": "user",
        "content": "soil question?",
    }
    assert len(attempts) == 1
    assert attempts[0]["qualified_id"] == "p1::untested"
    assert attempts[0]["error_category"] is None
    assert result.attempt_history == tuple(attempts)
    with session_factory() as db:
        sources = [m.source for m in db.scalars(select(AIModelMetric)).all()]
        assert sources == ["playground"]


async def test_synthetic_only_provider_blocked_in_production_allowed_in_playground(
    session_factory,
):
    cfg = replace(provider_cfg(name="gemini"), inference_scope="synthetic_only")
    cfg = replace(cfg, api_url="https://generativelanguage.googleapis.com/v1beta/openai")
    seed_model(session_factory, cfg, ["models/gemini-x"], benchmarks={"models/gemini-x": {"en": True}})
    adapter = FakeAdapter("gemini")
    gateway = make_gateway([cfg], {"gemini": adapter}, session_factory)
    await gateway._sync_combo()

    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(system_prompt="s", user_prompt="soil?", language="en")
    assert adapter.chat_calls == []

    result = await gateway.generate(
        system_prompt="s",
        user_prompt="soil?",
        language="en",
        synthetic=True,
        only_qualified_id="gemini::models/gemini-x",
    )
    assert result.provider_name == "gemini"
    assert len(adapter.chat_calls) == 1


async def test_synthetic_manual_selection_and_fallback_history(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["bad", "good"], benchmarks={})

    behaviours: list[str] = []

    def handler(mid, msgs, kw):
        if behaviours.pop(0) == "fail":
            raise GatewayServerError("down", status_code=503)
        return chat_ok(f"ok {mid}", returned=f"actual-{mid}")

    adapter = FakeAdapter("p1", handler=handler)
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)

    # Manual selection restricts attempts to that model only.
    behaviours.append("fail")
    attempts: list[dict] = []
    with pytest.raises(GatewayServerError):
        await gateway.generate(
            system_prompt="s", user_prompt="soil?", language="en",
            synthetic=True, only_qualified_id="p1::bad", attempt_history=attempts,
        )
    assert [c["model_id"] for c in adapter.chat_calls] == ["bad"]
    assert attempts[0]["error_category"] == "server"

    # Automatic routing: first attempt fails, fallback succeeds and the
    # history identifies the final successful attempt (order-independent).
    behaviours.extend(["fail", "ok"])
    adapter.chat_calls.clear()
    attempts.clear()
    result = await gateway.generate(
        system_prompt="s", user_prompt="soil?", language="en",
        synthetic=True, attempt_history=attempts,
    )
    assert result.fallback_used is True
    assert [a["error_category"] for a in attempts] == ["server", None]
    assert result.requested_model == attempts[-1]["requested_model"]
    assert result.returned_model == attempts[-1]["returned_model"] == f"actual-{result.requested_model}"


def _two_providers(session_factory, behaviours):
    """p1 always follows behaviours[0], p2 succeeds; returns gateway+adapters."""
    cfg1 = provider_cfg(1, "p1")
    cfg2 = provider_cfg(2, "p2")

    def make_handler(fail):
        def handler(mid, msgs, kw):
            if fail == "rate_limit":
                raise GatewayRateLimitError("limited", status_code=429, retry_after=1)
            if fail == "timeout":
                raise GatewayTimeoutError("slow")
            if fail == "server":
                raise GatewayServerError("down", status_code=503)
            return chat_ok(f"ok {mid}", returned=f"actual-{mid}")

        return handler

    seed_model(session_factory, cfg1, ["m1"], benchmarks={})
    seed_model(session_factory, cfg2, ["m2"], benchmarks={})
    adapters = {
        "p1": FakeAdapter("p1", handler=make_handler(behaviours[0])),
        "p2": FakeAdapter("p2", handler=make_handler(behaviours[1])),
    }
    return make_gateway([cfg1, cfg2], adapters, session_factory), adapters


@pytest.mark.parametrize(
    "first_failure,category",
    [("rate_limit", "rate_limit"), ("timeout", "timeout")],
)
async def test_synthetic_cross_provider_fallback(session_factory, first_failure, category):
    gateway, _adapters = _two_providers(session_factory, [first_failure, "ok"])
    attempts: list[dict] = []
    result = await gateway.generate(
        system_prompt="s", user_prompt="soil?", language="en",
        synthetic=True, attempt_history=attempts,
    )
    assert result.provider_name == "p2"
    assert result.requested_model == "m2"
    assert result.returned_model == "actual-m2"
    assert result.fallback_used is True
    assert [a["provider_name"] for a in attempts] == ["p1", "p2"]
    assert attempts[0]["error_category"] == category
    assert attempts[1]["error_category"] is None
    assert attempts[1]["returned_model"] == "actual-m2"


async def test_synthetic_all_providers_fail_gracefully(session_factory):
    gateway, adapters = _two_providers(session_factory, ["server", "server"])
    attempts: list[dict] = []
    with pytest.raises(GatewayServerError):
        await gateway.generate(
            system_prompt="s", user_prompt="soil?", language="en",
            synthetic=True, attempt_history=attempts,
        )
    assert {a["provider_name"] for a in attempts} == {"p1", "p2"}
    assert all(a["error_category"] == "server" for a in attempts)
    assert len(adapters["p1"].chat_calls) == 1
    assert len(adapters["p2"].chat_calls) == 1


async def test_synthetic_paid_model_never_executed(session_factory):
    cfg = provider_cfg()
    seed_model(session_factory, cfg, ["paid-one"], benchmarks={"paid-one": {"en": True}})
    with session_factory() as db:
        row = db.scalar(select(AIModel).where(AIModel.upstream_model_id == "paid-one"))
        row.free_tier_verified = False
        row.paid_or_unknown_cost = True
        db.commit()
    adapter = FakeAdapter("p1")
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(
            system_prompt="s", user_prompt="soil?", language="en",
            synthetic=True, only_qualified_id="p1::paid-one",
        )
    assert adapter.chat_calls == []
