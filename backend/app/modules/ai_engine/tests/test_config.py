import pytest
from pydantic import ValidationError

from app.core.config import Settings

BASE_SETTINGS = {
    "DATABASE_URL": "sqlite://",
    "JWT_SECRET_KEY": "test-jwt-secret",
}


@pytest.mark.parametrize(
    "missing",
    [
        "AI_API_URL",
        "AI_API_KEY",
        "AI_MODEL",
    ],
)
def test_missing_ai_setting_fails(
    monkeypatch,
    missing,
):

    monkeypatch.delenv(
        missing,
        raising=False,
    )

    with pytest.raises(
        ValidationError,
    ) as exc_info:

        Settings(
            _env_file=None,
            **BASE_SETTINGS,
        )

    assert missing in str(exc_info.value)


def test_blank_ai_setting_fails():

    with pytest.raises(
        ValidationError,
    ):

        Settings(
            _env_file=None,
            DATABASE_URL="sqlite://",
            JWT_SECRET_KEY="test-jwt-secret",
            AI_API_URL="",
            AI_API_KEY="",
            AI_MODEL="",
        )


def test_api_key_is_not_exposed():

    settings = Settings(
        _env_file=None,
        DATABASE_URL="sqlite://",
        JWT_SECRET_KEY="test-jwt-secret",
        AI_API_URL="https://ai.example.test/v1",
        AI_API_KEY="super-secret-key",
        AI_MODEL="test-model",
    )

    assert "super-secret-key" not in repr(settings)
    assert "super-secret-key" not in str(settings.AI_API_KEY)


def test_ai_provider_settings_are_environment_driven():

    first = Settings(
        _env_file=None,
        DATABASE_URL="sqlite://",
        JWT_SECRET_KEY="test-jwt-secret",
        AI_API_URL="https://provider-a.example/v1",
        AI_API_KEY="key-a",
        AI_MODEL="model-a",
    )

    second = Settings(
        _env_file=None,
        DATABASE_URL="sqlite://",
        JWT_SECRET_KEY="test-jwt-secret",
        AI_API_URL="https://provider-b.example/v1",
        AI_API_KEY="key-b",
        AI_MODEL="model-b",
    )

    assert first.AI_API_URL != second.AI_API_URL
    assert first.AI_MODEL != second.AI_MODEL
    assert first.AI_API_KEY.get_secret_value() != second.AI_API_KEY.get_secret_value()


def test_total_ai_timeout_is_below_mobile_receive_timeout():

    settings = Settings(
        _env_file=None,
        DATABASE_URL="sqlite://",
        JWT_SECRET_KEY="test-jwt-secret",
        AI_API_URL="https://ai.example.test/v1",
        AI_API_KEY="key",
        AI_MODEL="model",
    )

    # The Flutter AI receive timeout is 75 seconds.
    assert settings.AI_TOTAL_TIMEOUT < 75
    assert settings.AI_TOTAL_TIMEOUT <= 70


def test_max_tokens_field_is_validated():

    with pytest.raises(
        ValidationError,
        match="AI_MAX_TOKENS_FIELD",
    ):

        Settings(
            _env_file=None,
            DATABASE_URL="sqlite://",
            JWT_SECRET_KEY="test-jwt-secret",
            AI_API_URL="https://ai.example.test/v1",
            AI_API_KEY="key",
            AI_MODEL="model",
            AI_MAX_TOKENS_FIELD="unsupported_field",
        )
