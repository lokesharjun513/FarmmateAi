"""Deterministic tests for P5.2 database pool configuration."""

import pytest
from pydantic import ValidationError

from app.core.config import Settings
from app.database.session import build_engine_kwargs


def _settings(**overrides):
    values = {
        "_env_file": None,
        "APP_ENV": "testing",
        "DATABASE_URL": "sqlite:///:memory:",
    }
    values.update(overrides)
    return Settings(**values)


def test_pool_defaults_match_previous_sqlalchemy_defaults():
    settings = _settings()

    assert settings.DB_POOL_SIZE == 5
    assert settings.DB_MAX_OVERFLOW == 10
    assert settings.DB_POOL_TIMEOUT == 30
    assert settings.DB_POOL_RECYCLE == -1
    assert settings.DB_POOL_PRE_PING is True


def test_pool_settings_are_env_configurable():
    settings = _settings(
        DB_POOL_SIZE="8",
        DB_MAX_OVERFLOW="4",
        DB_POOL_TIMEOUT="15",
        DB_POOL_RECYCLE="1800",
        DB_POOL_PRE_PING="false",
    )

    assert settings.DB_POOL_SIZE == 8
    assert settings.DB_MAX_OVERFLOW == 4
    assert settings.DB_POOL_TIMEOUT == 15
    assert settings.DB_POOL_RECYCLE == 1800
    assert settings.DB_POOL_PRE_PING is False


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("DB_POOL_SIZE", 0),
        ("DB_POOL_SIZE", 101),
        ("DB_MAX_OVERFLOW", -1),
        ("DB_MAX_OVERFLOW", 201),
        ("DB_POOL_TIMEOUT", 0),
        ("DB_POOL_TIMEOUT", 301),
        ("DB_POOL_RECYCLE", -2),
        ("DB_POOL_RECYCLE", 86401),
        ("DB_POOL_PRE_PING", "not-a-bool"),
    ],
)
def test_invalid_pool_settings_are_rejected(field, value):
    with pytest.raises(ValidationError):
        _settings(**{field: value})


def test_engine_kwargs_apply_pool_settings_for_postgres():
    kwargs = build_engine_kwargs(
        "postgresql+psycopg://user:pass@localhost:5432/db",
        pool_size=8,
        max_overflow=4,
        pool_timeout=15,
        pool_recycle=1800,
        pool_pre_ping=False,
    )

    assert kwargs == {
        "echo": False,
        "hide_parameters": True,
        "pool_pre_ping": False,
        "pool_size": 8,
        "max_overflow": 4,
        "pool_timeout": 15,
        "pool_recycle": 1800,
    }


def test_engine_kwargs_keep_sqlite_pool_untouched():
    kwargs = build_engine_kwargs(
        "sqlite:///:memory:",
        pool_size=8,
        max_overflow=4,
        pool_timeout=15,
        pool_recycle=1800,
        pool_pre_ping=True,
    )

    assert kwargs == {
        "echo": False,
        "hide_parameters": True,
        "pool_pre_ping": True,
    }
    assert "pool_size" not in kwargs
    assert "max_overflow" not in kwargs


def test_engine_kwargs_default_to_settings_values():
    settings = _settings()

    kwargs = build_engine_kwargs(
        "postgresql+psycopg://user:pass@localhost:5432/db"
    )

    assert kwargs["pool_size"] == settings.DB_POOL_SIZE
    assert kwargs["max_overflow"] == settings.DB_MAX_OVERFLOW
    assert kwargs["pool_timeout"] == settings.DB_POOL_TIMEOUT
    assert kwargs["pool_recycle"] == settings.DB_POOL_RECYCLE
    assert kwargs["pool_pre_ping"] is settings.DB_POOL_PRE_PING
    assert kwargs["echo"] is False
    assert kwargs["hide_parameters"] is True
