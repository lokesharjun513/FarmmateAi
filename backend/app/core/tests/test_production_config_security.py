"""Regression tests for production configuration fail-safes.

Covers the security requirements added in P5.1: strong JWT secret,
HTTPS AI provider, encrypted remote database connections, safe CORS
origins and credential-free validation errors.
"""

import pytest
from pydantic import ValidationError

from app.core.config import Settings


BASE_VALUES = {
    "_env_file": None,
    "APP_ENV": "production",
    "DATABASE_URL": "postgresql://u:p@localhost:5432/db",
    "JWT_SECRET_KEY": "pytest-production-jwt-secret-0123456789abcdef",
    "AI_API_URL": "https://ai.example/v1",
    "AI_API_KEY": "key",
    "AI_MODEL": "model",
    "NOMINATIM_BASE_URL": "https://nominatim.example",
    "NOMINATIM_USER_AGENT": "FarmMateAI/1.0 (+https://farmmate.in)",
    "NOMINATIM_MIN_INTERVAL_SECONDS": 1.0,
    "EMAIL_PROVIDER": "disabled",
}


def _settings(**overrides) -> Settings:
    values = dict(BASE_VALUES)
    values.update(overrides)
    return Settings(**values)


def test_production_rejects_short_jwt_secret():
    with pytest.raises(ValidationError, match="JWT_SECRET_KEY"):
        _settings(JWT_SECRET_KEY="short-secret")


def test_production_rejects_placeholder_jwt_secret():
    with pytest.raises(ValidationError, match="JWT_SECRET_KEY"):
        _settings(JWT_SECRET_KEY="replace-with-a-secure-secret")


def test_production_accepts_strong_jwt_secret():
    settings = _settings()
    assert settings.APP_ENV == "production"


def test_production_requires_https_ai_url():
    with pytest.raises(ValidationError, match="AI_API_URL"):
        _settings(AI_API_URL="http://ai.example/v1")


def test_production_requires_sslmode_for_remote_database():
    with pytest.raises(ValidationError, match="sslmode"):
        _settings(DATABASE_URL="postgresql://u:p@db.example.com:5432/db")


def test_production_accepts_remote_database_with_sslmode():
    settings = _settings(
        DATABASE_URL="postgresql://u:p@db.example.com:5432/db?sslmode=require"
    )
    assert settings.APP_ENV == "production"


def test_production_allows_local_database_without_sslmode():
    settings = _settings()
    assert settings.APP_ENV == "production"


@pytest.mark.parametrize("mode", ["test", "testing", "production"])
def test_loopback_lookalike_is_not_local(mode):
    with pytest.raises(ValidationError, match="remote database|sslmode"):
        _settings(APP_ENV=mode, DATABASE_URL="postgresql://127.example.invalid/db")


@pytest.mark.parametrize(
    "origins",
    ["*", "https://app.example, *", " https://app.example ,* "],
)
def test_allowed_origins_reject_wildcard(origins):
    with pytest.raises(ValidationError, match="ALLOWED_ORIGINS"):
        _settings(ALLOWED_ORIGINS=origins)


def test_allowed_origins_are_trimmed():
    settings = _settings(
        ALLOWED_ORIGINS=" https://a.example , , https://b.example "
    )
    assert settings.allowed_origins_list == [
        "https://a.example",
        "https://b.example",
    ]


def test_test_mode_database_rejection_does_not_leak_credentials():
    with pytest.raises(ValidationError) as exc_info:
        Settings(
            _env_file=None,
            APP_ENV="testing",
            DATABASE_URL="postgresql://user:supersecret@remote.example.com/db",
            JWT_SECRET_KEY="x" * 40,
            AI_API_URL="https://ai.example/v1",
            AI_API_KEY="key",
            AI_MODEL="model",
        )

    message = str(exc_info.value)
    assert "remote.example.com" in message
    assert "supersecret" not in message
    assert "user:" not in message
