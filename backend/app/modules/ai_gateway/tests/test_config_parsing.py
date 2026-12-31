"""Dynamic numbered-provider environment parsing (spec section 4)."""

import os

import pytest
from pydantic import ValidationError

from app.core.config import Settings, _parse_numbered_providers


@pytest.fixture(autouse=True)
def clean_ai_env(monkeypatch):
    for key in list(os.environ):
        if key.startswith("AI_PROVIDER_") or key in (
            "AI_API_URL",
            "AI_API_KEY",
            "AI_MODEL",
        ):
            monkeypatch.delenv(key, raising=False)
    yield


def make_settings(monkeypatch, env: dict, **kwargs):
    for key, value in env.items():
        monkeypatch.setenv(key, value)
    return Settings(
        _env_file=None,
        DATABASE_URL="sqlite://",
        JWT_SECRET_KEY="test-jwt-secret",
        APP_ENV="testing",
        **kwargs,
    )


def test_parses_two_providers_with_spec_names(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_1_NAME": "gemini",
            "AI_PROVIDER_1_URL": "https://generativelanguage.googleapis.com/v1beta/openai/",
            "AI_PROVIDER_1_KEY": "gemini-key",
            "AI_PROVIDER_1_ENABLED": "true",
            "AI_PROVIDER_2_NAME": "freeai",
            "AI_PROVIDER_2_URL": "https://www.freeai.com/api/v1",
            "AI_PROVIDER_2_KEY": "freeai-key",
            "AI_PROVIDER_2_ENABLED": "true",
            "AI_MODEL": "farmmate-auto",
        },
    )
    assert [p.name for p in settings.ai_providers] == ["gemini", "freeai"]
    assert settings.ai_gateway_engaged
    assert settings.AI_MODEL == "farmmate-auto"


def test_third_and_fourth_providers_without_code_changes(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_3_NAME": "another-provider",
            "AI_PROVIDER_3_URL": "https://three.example/v1",
            "AI_PROVIDER_3_KEY": "k3",
            "AI_PROVIDER_4_NAME": "fourth",
            "AI_PROVIDER_4_URL": "https://four.example/v1",
            "AI_PROVIDER_4_KEY": "k4",
        },
    )
    assert [p.name for p in settings.ai_providers] == ["another-provider", "fourth"]
    assert [p.number for p in settings.ai_providers] == [3, 4]


def test_non_contiguous_numbering(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_2_NAME": "two",
            "AI_PROVIDER_2_URL": "https://two.example/v1",
            "AI_PROVIDER_2_KEY": "k2",
            "AI_PROVIDER_9_NAME": "nine",
            "AI_PROVIDER_9_URL": "https://nine.example/v1",
            "AI_PROVIDER_9_KEY": "k9",
        },
    )
    assert [p.number for p in settings.ai_providers] == [2, 9]


def test_api_url_and_api_key_aliases_accepted(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_1_NAME": "alias",
            "AI_PROVIDER_1_API_URL": "https://alias.example/v1",
            "AI_PROVIDER_1_API_KEY": "alias-key",
        },
    )
    assert settings.ai_providers[0].api_url == "https://alias.example/v1"
    assert settings.ai_providers[0].api_key.get_secret_value() == "alias-key"


def test_conflicting_url_aliases_rejected(monkeypatch):
    with pytest.raises(ValidationError, match="conflict"):
        make_settings(
            monkeypatch,
            {
                "AI_PROVIDER_1_NAME": "conflict",
                "AI_PROVIDER_1_URL": "https://a.example/v1",
                "AI_PROVIDER_1_API_URL": "https://b.example/v1",
                "AI_PROVIDER_1_KEY": "k1",
            },
        )


def test_duplicate_provider_names_rejected(monkeypatch):
    with pytest.raises(ValidationError, match="duplicates"):
        make_settings(
            monkeypatch,
            {
                "AI_PROVIDER_1_NAME": "same",
                "AI_PROVIDER_1_URL": "https://a.example/v1",
                "AI_PROVIDER_1_KEY": "k1",
                "AI_PROVIDER_2_NAME": "same",
                "AI_PROVIDER_2_URL": "https://b.example/v1",
                "AI_PROVIDER_2_KEY": "k2",
            },
        )


def test_missing_key_excludes_provider_with_named_warning(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_1_NAME": "gemini",
            "AI_PROVIDER_1_URL": "https://generativelanguage.googleapis.com/v1beta/openai/",
            "AI_PROVIDER_1_KEY": "",
            "AI_PROVIDER_1_ENABLED": "true",
            "AI_PROVIDER_2_NAME": "freeai",
            "AI_PROVIDER_2_URL": "https://www.freeai.com/api/v1",
            "AI_PROVIDER_2_KEY": "freeai-key",
        },
    )
    assert [p.name for p in settings.ai_providers] == ["freeai"]
    assert len(settings.ai_provider_warnings) == 1
    assert "AI_PROVIDER_1_KEY" in settings.ai_provider_warnings[0]


def test_disabled_provider_needs_no_key(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_1_NAME": "off",
            "AI_PROVIDER_1_URL": "https://off.example/v1",
            "AI_PROVIDER_1_ENABLED": "false",
            "AI_PROVIDER_2_NAME": "on",
            "AI_PROVIDER_2_URL": "https://on.example/v1",
            "AI_PROVIDER_2_KEY": "k2",
        },
    )
    assert {p.name for p in settings.ai_providers} == {"off", "on"}
    assert settings.ai_provider_warnings == ()


def test_legacy_trio_fallback_when_no_numbered_providers(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_API_URL": "https://www.freeai.com/api/v1",
            "AI_API_KEY": "legacy-key",
            "AI_MODEL": "auto/coding:free",
        },
    )
    assert len(settings.ai_providers) == 1
    assert settings.ai_providers[0].name == "freeai"
    assert not settings.ai_providers[0].approved
    assert not settings.ai_providers[0].free_tier_verified


def test_provider_key_never_in_repr(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_PROVIDER_1_NAME": "secretp",
            "AI_PROVIDER_1_URL": "https://s.example/v1",
            "AI_PROVIDER_1_KEY": "super-secret-value",
        },
    )
    assert "super-secret-value" not in repr(settings)
    assert "super-secret-value" not in repr(settings.ai_providers[0])


def test_invalid_provider_url_rejected(monkeypatch):
    with pytest.raises(ValidationError, match="full http"):
        make_settings(
            monkeypatch,
            {
                "AI_PROVIDER_1_NAME": "bad",
                "AI_PROVIDER_1_URL": "not-a-url",
                "AI_PROVIDER_1_KEY": "k1",
            },
        )


def test_unknown_provider_field_rejected(monkeypatch):
    with pytest.raises(ValidationError, match="not a supported"):
        make_settings(
            monkeypatch,
            {
                "AI_PROVIDER_1_NAME": "x",
                "AI_PROVIDER_1_URL": "https://x.example/v1",
                "AI_PROVIDER_1_KEY": "k1",
                "AI_PROVIDER_1_BOGUS": "1",
            },
        )


def test_spec_gateway_defaults(monkeypatch):
    settings = make_settings(
        monkeypatch,
        {
            "AI_API_URL": "https://www.freeai.com/api/v1",
            "AI_API_KEY": "k",
            "AI_MODEL": "farmmate-auto",
        },
    )
    assert settings.AI_AUTO_DISCOVERY is True
    assert settings.AI_AUTO_BENCHMARK is False
    assert settings.AI_MODEL_REFRESH_HOURS == 6
    assert settings.AI_BENCHMARK_INTERVAL_HOURS == 24
    assert settings.AI_FREE_ONLY is True
    assert settings.AI_ROUTING_STRATEGY == "adaptive_round_robin"
    assert settings.AI_MAX_ATTEMPTS == 3
    assert settings.AI_CONNECT_TIMEOUT == 5
    assert settings.AI_ATTEMPT_TIMEOUT == 12
    assert settings.AI_MODEL_COOLDOWN == 60
    assert settings.AI_MAX_CONCURRENT_REQUESTS == 10
    assert settings.AI_MAX_QUEUE_SIZE == 50
    assert settings.AI_QUEUE_TIMEOUT == 5
    assert settings.AI_MAX_TOKENS == 2500


def test_invalid_routing_strategy_rejected(monkeypatch):
    with pytest.raises(ValidationError, match="AI_ROUTING_STRATEGY"):
        make_settings(
            monkeypatch,
            {
                "AI_API_URL": "https://a.example/v1",
                "AI_API_KEY": "k",
                "AI_MODEL": "m",
                "AI_ROUTING_STRATEGY": "random",
            },
        )


def test_connect_timeout_above_attempt_timeout_rejected(monkeypatch):
    with pytest.raises(ValidationError, match="AI_CONNECT_TIMEOUT"):
        make_settings(
            monkeypatch,
            {
                "AI_API_URL": "https://a.example/v1",
                "AI_API_KEY": "k",
                "AI_MODEL": "m",
                "AI_CONNECT_TIMEOUT": "20",
                "AI_ATTEMPT_TIMEOUT": "12",
            },
        )


def test_parse_numbered_providers_direct():
    providers, warnings = _parse_numbered_providers(
        {
            "AI_PROVIDER_5_NAME": "five",
            "AI_PROVIDER_5_URL": "https://five.example/v1/",
            "AI_PROVIDER_5_KEY": "k5",
        }
    )
    assert providers[0].api_url == "https://five.example/v1"
    assert warnings == ()
