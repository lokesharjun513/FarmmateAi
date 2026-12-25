"""Eligibility classification + language detection (fail-closed gates)."""

import pytest
from pydantic import SecretStr

from app.core.config import AIProviderConfig
from app.modules.ai_gateway.adapter import DiscoveredModel
from app.modules.ai_gateway.eligibility import (
    classify_model,
    detect_language,
    provider_routing_eligible,
    response_matches_language,
)


def cfg(**over):
    base = {
        "number": 1,
        "name": "p1",
        "api_url": "https://p1.example/v1",
        "api_key": SecretStr("k"),
        "enabled": True,
        "approved": True,
        "free_tier_verified": True,
    }
    base.update(over)
    return AIProviderConfig(**base)


def model(upstream_id, **kw):
    return DiscoveredModel(upstream_id=upstream_id, **kw)


@pytest.mark.parametrize(
    "upstream_id",
    [
        "text-embedding-3-small",
        "whisper-1",
        "tts-1",
        "dall-e-3",
        "imagen-4",
        "sora-video",
        "musicgen-large",
        "text-moderation-latest",
    ],
)
def test_non_text_models_excluded(upstream_id):
    result = classify_model(cfg(), model(upstream_id), free_only=True)
    assert result.is_text_generation is False
    assert result.exclude_reason is not None


def test_coding_only_excluded_without_chat_evidence():
    result = classify_model(cfg(), model("codestral-latest"), free_only=True)
    assert result.exclude_reason == "coding_only"


def test_general_chat_model_is_candidate():
    result = classify_model(
        cfg(), model("some-chat-model", free_evidence=True), free_only=True
    )
    assert result.is_text_generation is True
    assert result.exclude_reason is None


def test_unknown_cost_fails_closed_in_free_only_mode():
    unapproved = cfg(free_tier_verified=False)
    result = classify_model(unapproved, model("mystery-model"), free_only=True)
    assert result.paid_or_unknown_cost is True
    assert result.exclude_reason == "unverified_cost"


def test_model_level_free_evidence_recorded_but_provider_gate_separate():
    unapproved = cfg(free_tier_verified=False)
    result = classify_model(
        unapproved, model("x:free", free_evidence=True), free_only=True
    )
    assert result.free_evidence is True
    assert result.paid_or_unknown_cost
    assert classify_model(cfg(), model("x:free")).paid_or_unknown_cost


def test_provider_gate_requires_approval_and_free_verification():
    assert provider_routing_eligible(cfg(), free_only=True) is True
    assert provider_routing_eligible(cfg(approved=False), free_only=True) is False
    assert (
        provider_routing_eligible(cfg(free_tier_verified=False), free_only=True)
        is False
    )
    assert (
        provider_routing_eligible(cfg(free_tier_verified=False), free_only=False)
        is True
    )
    assert provider_routing_eligible(cfg(enabled=False), free_only=True) is False


def test_paid_or_unknown_not_authorized_by_provider_flag():
    assert classify_model(cfg(), model("chat")).paid_or_unknown_cost
    assert classify_model(
        cfg(free_models=("chat",)), model("chat", free_evidence=False)
    ).paid_or_unknown_cost
    assert not classify_model(
        cfg(free_models=("chat",)), model("chat")
    ).paid_or_unknown_cost


def test_detect_language_scripts():
    assert detect_language("Hello farmer, your paddy is doing well.") == "en"
    assert detect_language("రైతు సోదరుడా, మీ వరి పంట బాగుంది.") == "te"
    assert detect_language("किसान भाई, आपकी धान की फसल अच्छी है।") == "hi"


def test_response_matches_language():
    assert response_matches_language("రైతు సోదరుడా, వరి పంట బాగుంది.", "te") is True
    assert response_matches_language("Hello farmer your paddy is fine.", "te") is False
    assert response_matches_language("किसान भाई आपकी धान अच्छी है।", "hi") is True
    assert response_matches_language("Hello farmer your paddy is fine.", "en") is True
    assert response_matches_language("", "en") is False
