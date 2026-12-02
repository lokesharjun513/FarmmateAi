"""Environment isolation guards for the local test environment.

These checks are the safety net for the APP_ENV=test separation:
the test environment must never be able to reach the production
Supabase host, and it must resolve to its own configuration.
"""

import pytest

from app.core.config import Settings

_REQUIRED = {
    "JWT_SECRET_KEY": "jwt-secret",
    "AI_API_URL": "https://ai.example.test/v1",
    "AI_API_KEY": "test-api-key",
    "AI_MODEL": "test-model",
    "SMTP_HOST": "localhost",
    "SMTP_PORT": "2525",
    "SMTP_USER": "test",
    "SMTP_PASS": "test",
    "SMTP_FROM": "test@localhost.local",
    "EMAIL_PROVIDER": "smtp",
}


def _settings(env: str, db_url: str, **overrides) -> Settings:
    merged = {**_REQUIRED, **overrides}
    return Settings(
        APP_ENV=env,
        DATABASE_URL=db_url,
        **merged,
    )


def test_test_env_rejects_production_database_url():
    production_db = (
        "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
        "pooler.supabase.com:5432/postgres"
    )

    with pytest.raises(ValueError, match="production Supabase host"):
        _settings("test", production_db)


def test_test_env_accepts_local_database_url():
    settings = _settings("test", "postgresql+psycopg://test:test@localhost:5432/test_db")

    assert settings.is_local_test
    assert not settings.is_production
    assert not settings.is_development


def test_production_env_allows_production_database_url():
    production_db = (
        "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
        "pooler.supabase.com:5432/postgres"
    )

    settings = _settings("production", production_db)

    assert settings.is_production
    assert not settings.is_local_test


def test_test_env_never_sends_email_even_when_brevo_configured():
    """APP_ENV=test must force EMAIL_PROVIDER=disabled even if brevo
    is accidentally configured."""
    settings = _settings(
        "test",
        "postgresql+psycopg://test:test@localhost:5432/test_db",
        EMAIL_PROVIDER="brevo",
        BREVO_API_KEY="should-not-matter",
        EMAIL_FROM="no-reply@localhost.local",
    )
    assert settings.EMAIL_PROVIDER == "disabled"


def test_testing_env_never_sends_email_even_when_brevo_configured():
    settings = _settings(
        "testing",
        "postgresql+psycopg://test:test@localhost:5432/test_db",
        EMAIL_PROVIDER="brevo",
        BREVO_API_KEY="should-not-matter",
        EMAIL_FROM="no-reply@localhost.local",
    )
    assert settings.EMAIL_PROVIDER == "disabled"


def test_production_brevo_requires_api_key_and_sender():
    production_db = (
        "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
        "pooler.supabase.com:5432/postgres"
    )

    with pytest.raises(ValueError, match="BREVO_API_KEY"):
        _settings(
            "production",
            production_db,
            EMAIL_PROVIDER="brevo",
        )

    with pytest.raises(ValueError, match="EMAIL_FROM"):
        _settings(
            "production",
            production_db,
            EMAIL_PROVIDER="brevo",
            BREVO_API_KEY="some-key",
        )


def test_production_brevo_accepts_complete_config():
    production_db = (
        "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
        "pooler.supabase.com:5432/postgres"
    )

    settings = _settings(
        "production",
        production_db,
        EMAIL_PROVIDER="brevo",
        BREVO_API_KEY="some-key",
        EMAIL_FROM="no-reply@farmmate.ai",
    )
    assert settings.EMAIL_PROVIDER == "brevo"
    assert settings.EMAIL_FROM == "no-reply@farmmate.ai"


def test_pytest_run_forces_disabled_email_provider():
    """The whole pytest session must resolve to a disabled email provider."""
    import os
    from app.core.config import settings

    # Ensure settings read the current environment from os.environ
    # and the override/force-disable logic in Settings._enforce_email_isolation
    # has been evaluated.
    assert os.environ.get("APP_ENV") == "testing"
    assert settings.APP_ENV == "testing"
    assert settings.EMAIL_PROVIDER == "disabled"
