"""Environment isolation guards for the local test environment.

These checks are the safety net for the APP_ENV=test separation:
the test environment must never be able to reach the production
Supabase host, and it must resolve to its own configuration.
"""

import pytest

from app.core.config import Settings

_REQUIRED = {
    "JWT_SECRET_KEY": "pytest-only-jwt-secret-0123456789abcdef",
    "AI_API_URL": "https://ai.example.test/v1",
    "AI_API_KEY": "test-api-key",
    "AI_MODEL": "test-model",
    "SMTP_HOST": "localhost",
    "SMTP_PORT": "2525",
    "SMTP_USER": "test",
    "SMTP_PASS": "test",
    "SMTP_FROM": "test@localhost.local",
    "EMAIL_PROVIDER": "smtp",
    "NOMINATIM_BASE_URL": "https://nominatim.example.test",
    "NOMINATIM_USER_AGENT": "FarmMateAI-tests (https://farmmate.ai)",
    "NOMINATIM_MIN_INTERVAL_SECONDS": "1.0",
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
        "pooler.supabase.com:5432/postgres?sslmode=require"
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
        "pooler.supabase.com:5432/postgres?sslmode=require"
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


def test_production_brevo_requires_api_key_and_sender(monkeypatch):
    # These assertions must be hermetic: the developer .env carries real
    # Brevo values, and pydantic-settings would otherwise fill them in and
    # mask the production validation this test is guarding.
    monkeypatch.delenv("BREVO_API_KEY", raising=False)
    monkeypatch.delenv("EMAIL_FROM", raising=False)

    production_db = (
        "postgresql+psycopg://user:pass@aws-1-ap-southeast-1."
        "pooler.supabase.com:5432/postgres?sslmode=require"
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
        "pooler.supabase.com:5432/postgres?sslmode=require"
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


class TestRemoteDatabaseRejection:
    """Regression tests: APP_ENV=test/testing refuses remote DB URLs."""

    def test_supabase_pooler_rejected(self):
        """The original guard for pooler.supabase.com still works."""
        with pytest.raises(ValueError, match="production Supabase host"):
            _settings(
                "test",
                "postgresql+psycopg://user:pass@pooler.supabase.com:6543/db",
            )

    def test_arbitrary_remote_postgres_rejected(self):
        """Any remote postgresql:// host is rejected in test mode."""
        remote_urls = [
            "postgresql://user:pass@db.example.com:5432/db",
            "postgres://user:pass@neon.tech/db",
            "postgresql+psycopg://user:pass@aws.amazon.rds.com:5432/db",
        ]
        for url in remote_urls:
            with pytest.raises(ValueError, match="remote database"):
                _settings("test", url)

    def test_remote_database_rejected_in_testing_env(self):
        """The same remote-host guard applies to APP_ENV=testing."""
        for url in (
            "postgresql://user:pass@db.example.com:5432/db",
            "postgres://user:pass@neon.tech/db",
        ):
            with pytest.raises(ValueError, match="remote database"):
                _settings("testing", url)

    def test_localhost_postgres_allowed(self):
        """Local postgresql://localhost is allowed in test mode."""
        settings = _settings(
            "test",
            "postgresql://user:pass@localhost:5432/testdb",
        )
        assert settings.DATABASE_URL == "postgresql://user:pass@localhost:5432/testdb"

    def test_loopback_postgres_allowed(self):
        """Local postgresql://127.0.0.1 is allowed in test mode."""
        settings = _settings(
            "test",
            "postgresql+psycopg://user:pass@127.0.0.1:5432/testdb",
        )
        assert settings.is_local_test

    def test_sqlite_memory_allowed(self):
        """sqlite:///:memory: is always allowed in test mode."""
        settings = _settings("test", "sqlite:///:memory:")
        assert settings.DATABASE_URL == "sqlite:///:memory:"
