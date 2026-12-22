"""Regression tests for credential-safe database connection errors.

A psycopg error once echoed a full connection string into tool output.
These tests pin the sanitization behaviour: driver-style conninfo text is
redacted, Settings validation never echoes configured values, and
SQLAlchemy URL representations mask passwords.
"""

import pytest
from pydantic import ValidationError
from sqlalchemy.engine import make_url

from app.core.config import Settings
from app.core.logging import redact_sensitive_text

SECRET = "p8-regression-secret-password"
SAFE_SETTINGS = dict(
    JWT_SECRET_KEY="j" * 40,
    AI_API_URL="https://example.invalid/v1",
    AI_API_KEY="inert-key",
    AI_MODEL="mock-model",
)


class TestDriverErrorRedaction:
    def test_psycopg_url_conninfo_error_is_redacted(self):
        message = (
            'missing "=" after '
            f'"postgresql://farmate_app:{SECRET}@db.example.com:5432/farmate" '
            "in connection info string"
        )

        output = redact_sensitive_text(message)

        assert SECRET not in output
        assert "farmate_app" not in output
        assert "db.example.com:5432/farmate" in output

    def test_keyword_conninfo_password_is_redacted(self):
        message = (
            "connection failed: host=db.example.com user=app "
            f"password={SECRET} dbname=farmate"
        )

        output = redact_sensitive_text(message)

        assert SECRET not in output
        assert "[REDACTED]" in output


class TestSettingsValidation:
    def test_validation_error_never_echoes_database_credentials(self):
        with pytest.raises(ValidationError) as caught:
            Settings(
                APP_ENV="testing",
                DATABASE_URL=(
                    f"postgresql+psycopg://app:{SECRET}@db.example.com:5432/farmate"
                    "?host=override.example.com"
                ),
                **SAFE_SETTINGS,
            )

        assert SECRET not in str(caught.value)


class TestUrlRepresentation:
    def test_sqlalchemy_url_repr_masks_password(self):
        url = make_url(f"postgresql+psycopg://app:{SECRET}@db.example.com:5432/farmate")

        assert SECRET not in str(url)
        assert SECRET not in repr(url)
        assert url.password == SECRET
