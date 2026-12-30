"""Regression tests for confirmed gateway reliability and observability defects."""

from __future__ import annotations

import asyncio
import json

import httpx
import pytest
from pydantic import SecretStr
from sqlalchemy import select

from app.core.config import AIProviderConfig, _parse_numbered_providers
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.adapter import (
    OpenAICompatibleAdapter,
    error_for_status,
)
from app.modules.ai_gateway.errors import (
    GatewayAuthenticationError,
    GatewayModelRetiredError,
    GatewayRateLimitError,
)
from app.modules.ai_gateway.service import ComboGateway
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    make_config,
    make_session_factory,
    provider_cfg,
)


def _adapter(handler):
    cfg = AIProviderConfig(
        number=1,
        name="p1",
        api_url="https://p1.example/v1",
        api_key=SecretStr("secret-p1-key"),
    )
    return OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(handler))


def test_http_410_is_classified_as_retired_model():
    err = error_for_status(410)
    assert isinstance(err, GatewayModelRetiredError)
    assert "410" in str(err)


def test_rate_limited_body_with_safety_word_keeps_rate_limit_category():
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            429,
            headers={"Retry-After": "7"},
            json={"error": {"message": "safety moderation rate limit exceeded"}},
        )

    adapter = _adapter(handler)
    with pytest.raises(GatewayRateLimitError) as exc:
        asyncio.run(
            adapter.chat(model_id="m1", messages=[{"role": "user", "content": "hi"}])
        )
    assert exc.value.retry_after == 7


def test_null_prompt_feedback_does_not_break_valid_completion():
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "id": "chat-1",
                "model": "m1",
                "promptFeedback": None,
                "choices": [
                    {"message": {"content": "Safe farming guidance."}, "finish_reason": "stop"}
                ],
                "usage": {"prompt_tokens": 5, "completion_tokens": 4},
            },
        )

    adapter = _adapter(handler)
    result = asyncio.run(
        adapter.chat(model_id="m1", messages=[{"role": "user", "content": "hi"}])
    )
    assert result.text == "Safe farming guidance."


def test_provider_token_field_none_is_accepted():
    providers, warnings = _parse_numbered_providers(
        {
            "AI_PROVIDER_1_NAME": "p1",
            "AI_PROVIDER_1_URL": "https://p1.example/v1",
            "AI_PROVIDER_1_KEY": "key",
            "AI_PROVIDER_1_TOKEN_FIELD": "none",
        }
    )
    assert not warnings
    assert providers[0].token_field == "none"


def test_reset_provider_circuit_clears_all_in_process_blocks():
    factory = make_session_factory()
    cfg = provider_cfg(name="p1")
    adapter = FakeAdapter("p1")
    gateway = ComboGateway([cfg], adapters={"p1": adapter}, session_factory=factory, config=make_config())
    gateway._provider_breakers["p1"].force_open(60)
    gateway.models["p1::m1"].force_open(60)
    gateway.quota["p1"].blocked_until = 9999999999.0
    gateway.suspended.add("p1")
    gateway.removed.add("p1::m1")
    gateway.restored.add("p1::m1")

    gateway.reset_provider_circuit("p1")

    snap = gateway.snapshot()
    assert snap["providers"]["p1"]["circuit"] == "CLOSED"
    assert snap["providers"]["p1"]["blocked_until"] == 0.0
    assert gateway.suspended == set()
    assert gateway.removed == set()
    assert gateway.restored == set()


def test_blocked_discovery_records_explanatory_reason_without_network():
    from dataclasses import replace

    factory = make_session_factory()
    cfg = replace(
        provider_cfg(name="p1", approved=False, free=False), discovery_enabled=False
    )
    adapter = FakeAdapter(
        "p1", models=[], list_error=AssertionError("network must not be called")
    )
    gateway = ComboGateway([cfg], adapters={"p1": adapter}, session_factory=factory, config=make_config())
    report = asyncio.run(gateway.discover(force=True))
    assert report["providers"]["p1"] == {"status": "blocked"}

    with factory() as db:
        row = db.scalar(select(repo.AIProvider).where(repo.AIProvider.name == "p1"))
        assert row.discovery_status == "PENDING"
        assert row.last_error_code == "discovery_disabled"
        assert (
            row.provider_metadata["blocked_reason"]
            == "provider_disabled_or_url_mismatch"
        )


def test_reapproval_does_not_mark_free_without_free_evidence():
    factory = make_session_factory()
    cfg = provider_cfg(name="p1", approved=False, free=False)
    with factory() as db:
        p = repo.upsert_provider(db, cfg)
        m = repo.AIModel(
            provider_id=p.id,
            upstream_model_id="m1",
            qualified_id="p1::m1",
            first_seen_at=repo.utcnow(),
            model_metadata={"free_evidence": None, "owner_verified": True},
            free_tier_verified=False,
            paid_or_unknown_cost=True,
        )
        db.add(m)
        db.commit()
        assert repo.set_provider_approved(
            db, "p1", approved=True, free_tier_verified=True
        )
        db.expire_all()
        row = db.scalar(select(repo.AIModel).where(repo.AIModel.qualified_id == "p1::m1"))
        assert row.free_tier_verified is False


def test_connectivity_probe_is_read_only_and_sanitized():
    factory = make_session_factory()
    cfg = provider_cfg(name="p1")
    adapter = FakeAdapter("p1")
    gateway = ComboGateway([cfg], adapters={"p1": adapter}, session_factory=factory, config=make_config())
    assert asyncio.run(gateway.check_connectivity("p1")) == {
        "status": "reachable",
        "error_category": None,
    }
    assert adapter.chat_calls == []

    adapter.list_error = GatewayAuthenticationError("AI provider returned HTTP 401.")
    result = asyncio.run(gateway.check_connectivity("p1"))
    assert result["status"] == "unreachable"
    assert result["error_category"] == "authentication"
    assert "secret" not in json.dumps(result)
