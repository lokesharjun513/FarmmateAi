"""Pricing evidence registry, quota and inference-scope privacy gates."""

from __future__ import annotations

import json
from dataclasses import replace
from datetime import date

import pytest
from pydantic import SecretStr
from sqlalchemy import select

from app.core.config import AIProviderConfig
from app.modules.ai_gateway import pricing_evidence as pe
from app.modules.ai_gateway.adapter import DiscoveredModel
from app.modules.ai_gateway.eligibility import classify_model, model_has_free_evidence
from app.modules.ai_gateway.errors import GatewayNoEligibleModelsError
from app.modules.ai_gateway.models import AIModel, AIProvider
from app.modules.ai_gateway.routing import Quota
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    chat_ok,
    make_config,
    make_gateway,
    make_session_factory,
    seed_model,
)

GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/openai"


@pytest.fixture
def session_factory():
    factory = make_session_factory()
    yield factory
    factory.engine.dispose()
    from pathlib import Path

    Path(factory.db_path).unlink(missing_ok=True)


def gemini_cfg(**over):
    cfg = AIProviderConfig(
        number=1,
        name="gemini",
        api_url=GEMINI_URL,
        api_key=SecretStr("synthetic-test-key-1234567890"),
        enabled=True,
        approved=True,
        free_tier_verified=True,
        max_concurrent=2,
        model_concurrent=1,
    )
    return replace(cfg, **over) if over else cfg


def _entry(model_id, verdict="free", **over):
    base = {
        "provider": "gemini",
        "model_id": model_id,
        "verdict": verdict,
        "free_input_price_usd_per_1m": "0",
        "free_output_price_usd_per_1m": "0",
        "source_url": "https://ai.google.dev/gemini-api/docs/pricing",
        "verified_on": "2026-12-30",
        "expires_on": "2027-03-30",
        "account_tier": "free_tier_only_project_no_billing",
    }
    base.update(over)
    return base


def _use_registry(monkeypatch, tmp_path, entries):
    path = tmp_path / "pricing_evidence.json"
    path.write_text(json.dumps({"entries": entries}), encoding="utf-8")
    monkeypatch.setattr(pe, "REGISTRY_PATH", path)
    pe._load_registry.cache_clear()
    monkeypatch.setattr(pe, "_load_registry", pe._load_registry, raising=False)
    return path


@pytest.fixture(autouse=True)
def _restore_registry_cache():
    yield
    pe._load_registry.cache_clear()


# -- shipped registry: exact matches against the live-discovered inventory --


def test_shipped_registry_exact_free_and_paid_matches():
    cfg = gemini_cfg()
    assert model_has_free_evidence(cfg, "models/gemini-3.5-flash-lite", None) is True
    assert model_has_free_evidence(cfg, "gemini-3.5-flash-lite", None) is True
    assert model_has_free_evidence(cfg, "models/gemini-helium", None) is True
    # Paid verdict vetoes even explicit free metadata and allowlist entries.
    paid_cfg = replace(cfg, free_models=("models/gemini-4-carbon",))
    assert model_has_free_evidence(paid_cfg, "models/gemini-4-carbon", True) is False
    # Similar-but-not-exact IDs never match.
    assert model_has_free_evidence(cfg, "models/gemini-3.5-flash-lite-preview", None) is False
    assert model_has_free_evidence(cfg, "models/gemini-3.5-flash", None) is False
    # Unknown inventory stays unknown (no entry, no metadata) -> fail closed.
    cls = classify_model(cfg, DiscoveredModel("models/gemini-3.7-flash"))
    assert cls.paid_or_unknown_cost is True
    assert cls.exclude_reason == "unverified_cost"
    assert cls.pricing_verdict is None


def test_classify_uses_registry_free_evidence_with_metadata():
    cfg = gemini_cfg()
    cls = classify_model(cfg, DiscoveredModel("models/gemini-3.8-flash"))
    assert cls.is_text_generation is True
    assert cls.paid_or_unknown_cost is False
    assert cls.pricing_verdict == "free"
    assert cls.pricing_source_url.startswith("https://ai.google.dev/")
    assert cls.pricing_expires_on == "2027-03-30"


def test_registry_free_still_requires_provider_free_tier_verification():
    cfg = gemini_cfg(free_tier_verified=False)
    cls = classify_model(cfg, DiscoveredModel("models/gemini-3.8-flash"))
    assert cls.paid_or_unknown_cost is True


# -- registry validity rules (temporary registries) --


def test_expired_evidence_grants_nothing(monkeypatch, tmp_path):
    _use_registry(monkeypatch, tmp_path, [_entry("models/x", expires_on="2020-01-01")])
    ev = pe.lookup_pricing_evidence("gemini", GEMINI_URL, "models/x")
    assert ev.verdict == "expired"
    assert model_has_free_evidence(gemini_cfg(), "models/x", None) is False


def test_conflicting_entries_veto(monkeypatch, tmp_path):
    _use_registry(
        monkeypatch,
        tmp_path,
        [_entry("models/x"), _entry("models/x", verdict="paid")],
    )
    ev = pe.lookup_pricing_evidence("gemini", GEMINI_URL, "models/x")
    assert ev.verdict == "conflict"
    assert model_has_free_evidence(gemini_cfg(), "models/x", True) is False


def test_incomplete_entry_is_ignored(monkeypatch, tmp_path):
    bad = _entry("models/x")
    del bad["source_url"]
    _use_registry(monkeypatch, tmp_path, [bad])
    assert pe.lookup_pricing_evidence("gemini", GEMINI_URL, "models/x") is None


def test_free_entry_requires_zero_prices(monkeypatch, tmp_path):
    _use_registry(
        monkeypatch,
        tmp_path,
        [_entry("models/x", free_input_price_usd_per_1m="0.25")],
    )
    assert pe.lookup_pricing_evidence("gemini", GEMINI_URL, "models/x") is None


def test_lookup_today_parameter_controls_expiry():
    ev = pe.lookup_pricing_evidence(
        "gemini", GEMINI_URL, "models/gemini-helium", today=date(2028, 1, 1)
    )
    assert ev.verdict == "expired"


# -- automatic matching on newly discovered inventory --


async def test_registry_matching_on_discovery_without_env_allowlist(session_factory):
    cfg = gemini_cfg(approved=False, free_tier_verified=True)
    adapter = FakeAdapter(
        "gemini",
        models=[
            DiscoveredModel("models/gemini-3.6-flash"),
            DiscoveredModel("models/gemini-4-neon"),
            DiscoveredModel("models/brand-new-model"),
        ],
    )
    gateway = make_gateway(
        [cfg], {"gemini": adapter}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    result = await gateway.discover()
    assert result["providers"]["gemini"]["status"] == "succeeded"
    with session_factory() as db:
        rows = {
            r.upstream_model_id: r for r in db.scalars(select(AIModel)).all()
        }
        assert rows["models/gemini-3.6-flash"].free_tier_verified is True
        assert rows["models/gemini-3.6-flash"].model_metadata["pricing_verdict"] == "free"
        assert rows["models/gemini-4-neon"].free_tier_verified is False
        assert rows["models/gemini-4-neon"].model_metadata["pricing_verdict"] == "paid"
        assert rows["models/brand-new-model"].free_tier_verified is False
        assert rows["models/brand-new-model"].model_metadata["pricing_verdict"] is None
        provider = db.scalar(select(AIProvider))
        assert provider.approved is False  # discovery grants nothing


async def test_provider_approval_credits_registry_evidence(session_factory):
    """Approval recompute must credit registry-free models whose /models
    metadata carried no pricing (the Gemini case), and veto paid ones."""
    from app.modules.ai_gateway import repository as repo

    cfg = gemini_cfg(approved=False, free_tier_verified=False)
    adapter = FakeAdapter(
        "gemini",
        models=[
            DiscoveredModel("models/gemini-3.8-flash"),
            DiscoveredModel("models/gemini-4-carbon", free_evidence=True),
        ],
    )
    gateway = make_gateway(
        [cfg], {"gemini": adapter}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    await gateway.discover()
    await gateway._run_db(
        lambda db: repo.set_provider_approved(
            db, "gemini", approved=True, free_tier_verified=True
        )
    )
    with session_factory() as db:
        rows = {r.upstream_model_id: r for r in db.scalars(select(AIModel)).all()}
        assert rows["models/gemini-3.8-flash"].free_tier_verified is True
        assert rows["models/gemini-4-carbon"].free_tier_verified is False


# -- quota: shared provider pool, exhaustion (owner-entered limits) --


def test_quota_shared_pool_exhaustion():
    cfg = replace(gemini_cfg(), rpm=2, tpm=100, rpd=3)
    quota = Quota(cfg)
    assert quota.remaining(10) > 0
    quota.reserve(10)
    quota.reserve(10)
    assert quota.remaining(10) == 0  # RPM exhausted for the shared pool
    # Unknown limits are treated as unset by design and documented as such:
    # the owner-entered values are the safety margin mechanism.
    open_quota = Quota(replace(gemini_cfg(), rpm=None, tpm=None, rpd=None))
    assert open_quota.remaining(10) == 1.0


# -- privacy boundary: synthetic_only never receives production traffic --


async def test_synthetic_only_provider_blocked_from_generate_but_not_invoke(session_factory):
    cfg = replace(
        gemini_cfg(inference_scope="synthetic_only"),
        free_models=("models/gemini-3.5-flash-lite",),
    )
    adapter = FakeAdapter("gemini")
    gateway = make_gateway(
        [cfg], {"gemini": adapter}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    seed_model(
        session_factory, cfg, ["models/gemini-3.5-flash-lite"],
        benchmarks={"models/gemini-3.5-flash-lite": {"en": True, "te": True, "hi": True}},
    )
    await gateway._run_db(gateway.initialize)
    # Even fully approved + benchmarked, production generate() must not route.
    with pytest.raises(GatewayNoEligibleModelsError):
        await gateway.generate(system_prompt="sys", user_prompt="How to irrigate paddy?")
    assert adapter.chat_calls == []
    # The synthetic benchmark path (invoke) remains available.
    result = await gateway.invoke(
        "gemini", "models/gemini-3.5-flash-lite",
        [{"role": "user", "content": "synthetic prompt"}], 100, None, 5.0,
    )
    assert result.text == chat_ok().text
    assert len(adapter.chat_calls) == 1


async def test_production_scope_provider_can_generate(session_factory):
    cfg = gemini_cfg()
    adapter = FakeAdapter("gemini", handler=lambda mid, msgs, kw: chat_ok("leaf nitrogen water soil paddy rice"))
    gateway = make_gateway(
        [cfg], {"gemini": adapter}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    seed_model(
        session_factory, cfg, ["models/gemini-3.5-flash-lite"],
        benchmarks={"models/gemini-3.5-flash-lite": {"en": True, "te": True, "hi": True}},
    )
    await gateway._run_db(gateway.initialize)
    out = await gateway.generate(system_prompt="sys", user_prompt="hello")
    assert out
    assert len(adapter.chat_calls) == 1


def test_invalid_inference_scope_rejected_at_config_parse():
    from app.core.config import _parse_numbered_providers

    env = {
        "AI_PROVIDER_1_NAME": "gemini",
        "AI_PROVIDER_1_URL": GEMINI_URL,
        "AI_PROVIDER_1_KEY": "synthetic-test-key-1234567890",
        "AI_PROVIDER_1_ENABLED": "true",
        "AI_PROVIDER_1_INFERENCE_SCOPE": "everything",
    }
    with pytest.raises(ValueError):
        _parse_numbered_providers(env)
    env["AI_PROVIDER_1_INFERENCE_SCOPE"] = "synthetic_only"
    providers, warnings = _parse_numbered_providers(env)
    assert warnings == ()
    assert providers[0].inference_scope == "synthetic_only"
