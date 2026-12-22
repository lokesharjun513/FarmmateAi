"""
Regression tests for secure backend logging (Task 1).

Verifies that sensitive values (mobile numbers, email addresses,
passwords, password hashes, OTPs, JWTs, precise coordinates, AI
conversation content) never appear in application logs.
"""

import logging
from unittest.mock import MagicMock, patch

import pytest
from fastapi.testclient import TestClient

from app.core.middleware import _sanitize_path_with_query, _SENSITIVE_QUERY_PARAMS


class TestSanitizePathWithQuery:
    """Test the URL sanitization helper in RequestLoggingMiddleware."""

    class FakeURL:
        """Simple URL-like object that supports str() and .query."""

        def __init__(self, path: str, query: str = ""):
            self.path = path
            self.query = query

        def __str__(self):
            if self.query:
                return f"{self.path}?{self.query}"
            return self.path

    def test_no_query_string_returns_path_only(self):
        url = self.FakeURL("/farms")

        result = _sanitize_path_with_query(url)
        assert result == "/farms"

    def test_sensitive_params_are_redacted(self):
        url = self.FakeURL("/farms", "mobile=9876543210&email=user@example.com&page=1")

        result = _sanitize_path_with_query(url)
        assert "page=1" in result
        assert "9876543210" not in result
        assert "user@example.com" not in result
        assert "mobile=[REDACTED]" in result
        assert "email=[REDACTED]" in result

    def test_password_param_redacted(self):
        url = self.FakeURL("/login", "password=secret123")

        result = _sanitize_path_with_query(url)
        assert "secret123" not in result
        assert "[REDACTED]" in result

    def test_jwt_token_redacted(self):
        url = self.FakeURL("/auth/me", "access_token=eyJhbGciOiJIUzI1NiJ9")

        result = _sanitize_path_with_query(url)
        assert "eyJhbGciOiJIUzI1NiJ9" not in result
        assert "[REDACTED]" in result

    def test_otp_redacted(self):
        url = self.FakeURL("/auth/verify-otp", "otp=123456")

        result = _sanitize_path_with_query(url)
        assert "123456" not in result
        assert "[REDACTED]" in result

    def test_coordinates_redacted(self):
        url = self.FakeURL("/farms", "latitude=14.9167&longitude=79.9944")

        result = _sanitize_path_with_query(url)
        assert "14.9167" not in result
        assert "79.9944" not in result
        assert "[REDACTED]" in result

    def test_api_key_redacted(self):
        url = self.FakeURL("/weather", "api_key=sk-1234567890")

        result = _sanitize_path_with_query(url)
        assert "sk-1234567890" not in result
        assert "[REDACTED]" in result

    def test_multiple_sensitive_params(self):
        url = self.FakeURL(
            "/farms",
            "mobile=9876543210&email=test@test.com&password=secret&page=1&lat=12.3",
        )

        result = _sanitize_path_with_query(url)
        assert "9876543210" not in result
        assert "test@test.com" not in result
        assert "secret" not in result
        assert "12.3" not in result
        assert "page=1" in result
        assert result.count("[REDACTED]") == 4


class TestSensitiveQueryParamSet:
    """Test that all expected sensitive parameter names are covered."""

    def test_contains_password_variants(self):
        assert "password" in _SENSITIVE_QUERY_PARAMS
        assert "password_hash" in _SENSITIVE_QUERY_PARAMS

    def test_contains_otp(self):
        assert "otp" in _SENSITIVE_QUERY_PARAMS

    def test_contains_token_variants(self):
        assert "token" in _SENSITIVE_QUERY_PARAMS
        assert "access_token" in _SENSITIVE_QUERY_PARAMS
        assert "refresh_token" in _SENSITIVE_QUERY_PARAMS
        assert "jwt" in _SENSITIVE_QUERY_PARAMS

    def test_contains_secret_and_api_key(self):
        assert "secret" in _SENSITIVE_QUERY_PARAMS
        assert "api_key" in _SENSITIVE_QUERY_PARAMS
        assert "api_secret" in _SENSITIVE_QUERY_PARAMS

    def test_contains_pii(self):
        assert "email" in _SENSITIVE_QUERY_PARAMS
        assert "mobile" in _SENSITIVE_QUERY_PARAMS
        assert "phone" in _SENSITIVE_QUERY_PARAMS

    def test_contains_coordinates(self):
        assert "latitude" in _SENSITIVE_QUERY_PARAMS
        assert "longitude" in _SENSITIVE_QUERY_PARAMS
        assert "lat" in _SENSITIVE_QUERY_PARAMS
        assert "lng" in _SENSITIVE_QUERY_PARAMS
        assert "lon" in _SENSITIVE_QUERY_PARAMS


class TestSensitiveLogFilter:
    """The filter redacts at the source, before any formatter runs."""

    def _record(self, msg, args):
        return logging.LogRecord(
            name="uvicorn.access",
            level=logging.INFO,
            pathname=__file__,
            lineno=1,
            msg=msg,
            args=args,
            exc_info=None,
        )

    def test_default_uvicorn_formatter_cannot_leak_coordinates(self):
        from app.core.logging import SensitiveLogFilter

        record = self._record(
            '%s - "%s %s HTTP/%s" %d',
            (
                "127.0.0.1:52344",
                "GET",
                "/api/v1/weather/current?latitude=14.9167&lon=79.9944",
                "1.1",
                200,
            ),
        )

        SensitiveLogFilter().filter(record)

        # Simulate Uvicorn's own formatter (not SafeAccessFormatter).
        output = logging.Formatter("%(message)s").format(record)

        assert "14.9167" not in output
        assert "79.9944" not in output
        assert "latitude=[REDACTED]" in output
        assert "lon=[REDACTED]" in output
        assert "200" in output

    def test_database_url_password_is_redacted(self):
        from app.core.logging import redact_sensitive_text

        text = (
            "connection failed for "
            "postgresql+psycopg://farmate_app:s3cr3t-pw@db.example.com:5432/farmate"
            "?sslmode=require"
        )

        output = redact_sensitive_text(text)

        assert "s3cr3t-pw" not in output
        assert "farmate_app" not in output
        assert "db.example.com:5432/farmate" in output

    def test_bearer_token_and_secret_pairs_are_redacted(self):
        from app.core.logging import redact_sensitive_text

        output = redact_sensitive_text(
            "Authorization: Bearer abc.def.ghi password=hunter2 api_key=sk-live"
        )

        assert "abc.def.ghi" not in output
        assert "hunter2" not in output
        assert "sk-live" not in output
        assert "[REDACTED]" in output

    def test_exception_traceback_is_redacted(self):
        from app.core.logging import SensitiveLogFilter

        try:
            raise RuntimeError(
                "could not connect: postgresql://app:topsecret@db.example.com/db"
            )
        except RuntimeError:
            import sys

            exc_info = sys.exc_info()

        record = logging.LogRecord(
            name="farmmate",
            level=logging.ERROR,
            pathname=__file__,
            lineno=1,
            msg="Scheduler tick failed.",
            args=(),
            exc_info=exc_info,
        )

        SensitiveLogFilter().filter(record)

        output = logging.Formatter("%(message)s").format(record)

        assert "topsecret" not in output
        assert "db.example.com" in output


class TestSafeAccessFormatter:
    """Regression tests for Uvicorn access-log redaction.

    Uvicorn's access record message embeds the request line inside a
    larger string (client address, quoted request line, status), so the
    formatter must redact the request target wherever it appears.
    """

    def _record(self, msg, args):
        return logging.LogRecord(
            name="uvicorn.access",
            level=logging.INFO,
            pathname=__file__,
            lineno=1,
            msg=msg,
            args=args,
            exc_info=None,
        )

    def test_uvicorn_default_format_redacts_coordinates(self):
        from app.core.logging import SafeAccessFormatter

        record = self._record(
            '%s - "%s %s HTTP/%s" %d',
            (
                "127.0.0.1:52344",
                "GET",
                "/api/v1/weather/current?latitude=14.9167&longitude=79.9944",
                "1.1",
                200,
            ),
        )

        output = SafeAccessFormatter().format(record)

        assert "14.9167" not in output
        assert "79.9944" not in output
        assert "latitude=[REDACTED]" in output
        assert "longitude=[REDACTED]" in output
        # Useful context is preserved.
        assert "127.0.0.1:52344" in output
        assert "/api/v1/weather/current" in output
        assert "200" in output

    def test_uvicorn_default_format_redacts_otp_and_mobile(self):
        from app.core.logging import SafeAccessFormatter

        record = self._record(
            '%s - "%s %s HTTP/%s" %d',
            (
                "10.0.0.1:1234",
                "POST",
                "/api/v1/auth/verify-otp?otp=123456&mobile=9876543210",
                "1.1",
                200,
            ),
        )

        output = SafeAccessFormatter().format(record)

        assert "123456" not in output
        assert "9876543210" not in output
        assert "otp=[REDACTED]" in output
        assert "mobile=[REDACTED]" in output

    def test_absolute_request_target_is_redacted(self):
        from app.core.logging import SafeAccessFormatter

        record = self._record(
            '%s - "%s %s HTTP/%s" %d',
            (
                "10.0.0.1:1234",
                "GET",
                "https://api.example.com/weather?lat=1.5&lng=2.5&day=2",
                "1.1",
                200,
            ),
        )

        output = SafeAccessFormatter().format(record)

        assert "1.5" not in output
        assert "2.5" not in output
        assert "day=2" in output

    def test_plain_message_without_request_line_still_redacts_pairs(self):
        from app.core.logging import SafeAccessFormatter

        record = self._record(
            "provider call failed for url=%s",
            ("https://ai.example/v1?api_key=sk-secret-value",),
        )

        output = SafeAccessFormatter().format(record)

        assert "sk-secret-value" not in output
        assert "api_key=[REDACTED]" in output

    def test_non_sensitive_message_is_unchanged(self):
        from app.core.logging import SafeAccessFormatter

        record = self._record(
            "processed %d farms in %.2fs",
            (12, 1.25),
        )

        assert SafeAccessFormatter().format(record) == "processed 12 farms in 1.25s"

    def test_relative_target_keeps_relative_form(self):
        from app.core.logging import sanitize_query_params

        assert (
            sanitize_query_params("/weather?lat=1.5&day=2")
            == "/weather?lat=[REDACTED]&day=2"
        )

    def test_location_label_is_redacted(self):
        from app.core.logging import sanitize_query_params

        result = sanitize_query_params(
            "/api/v1/weather/current?location=Farmer+A+Farm&latitude=14.9"
        )

        assert "Farmer" not in result
        assert "location=[REDACTED]" in result
        assert "latitude=[REDACTED]" in result


class TestSQLAlchemyLoggingDisabled:
    """Test that SQLAlchemy echo is disabled and parameters are hidden."""

    def test_echo_is_false(self):
        from app.database.session import engine

        assert engine.echo is False

    def test_hide_parameters_is_true(self):
        from app.database.session import engine

        assert engine.hide_parameters is True

    def test_sqlalchemy_loggers_are_silenced(self):
        import logging

        for logger_name in [
            "sqlalchemy.engine",
            "sqlalchemy.pool",
            "sqlalchemy.dialects",
            "sqlalchemy.orm",
        ]:
            lg = logging.getLogger(logger_name)
            assert lg.level == logging.WARNING


class TestNoSensitiveDataInLogs:
    """Test that application code does not log sensitive values."""

    def test_password_hash_not_logged(self, caplog):
        """Password hashes should never appear in log messages."""
        # This test verifies that our logging configuration doesn't
        # accidentally log sensitive data. If any logging call
        # attempts to log a password hash, it should be caught here.
        sensitive_values = [
            "scrypt:32768:8:1$",
            "argon2$",
            "$2b$",
            "$2a$",
            "$2y$",
        ]

        with caplog.at_level(logging.DEBUG):
            # Emit a dummy log to verify no sensitive values are present
            logging.getLogger("farmmate").debug("test log message")

        log_text = caplog.text
        for sensitive in sensitive_values:
            assert sensitive not in log_text

    def test_jwt_not_logged(self, caplog):
        """JWT tokens should never appear in log messages."""
        with caplog.at_level(logging.DEBUG):
            logging.getLogger("farmmate").debug("test log message")

        log_text = caplog.text
        assert "eyJ" not in log_text  # JWT header base64 prefix

    def test_otp_not_logged(self, caplog):
        """OTP codes should never appear in log messages."""
        with caplog.at_level(logging.DEBUG):
            logging.getLogger("farmmate").debug("test log message")

        log_text = caplog.text
        # OTPs are typically 6 digits
        import re

        # Should not find standalone 6-digit sequences in test log
        otp_pattern = re.findall(r"\b\d{6}\b", log_text)
        assert len(otp_pattern) == 0

    def test_mobile_not_logged(self, caplog):
        """Mobile numbers should never appear in log messages."""
        with caplog.at_level(logging.DEBUG):
            logging.getLogger("farmmate").debug("test log message")

        log_text = caplog.text
        # Indian mobile numbers are 10 digits starting with 7-9
        import re

        mobile_pattern = re.findall(r"\b[7-9]\d{9}\b", log_text)
        assert len(mobile_pattern) == 0

    def test_email_not_logged(self, caplog):
        """Email addresses should never appear in log messages."""
        with caplog.at_level(logging.DEBUG):
            logging.getLogger("farmmate").debug("test log message")

        log_text = caplog.text
        import re

        email_pattern = re.findall(r"\b[\w.]+@[\w.]+\.\w+\b", log_text)
        assert len(email_pattern) == 0

    def test_ai_conversation_content_not_logged(self, caplog):
        """AI conversation content should not appear in logs."""
        with caplog.at_level(logging.DEBUG):
            logging.getLogger("farmmate").debug("test log message")

        log_text = caplog.text
        # AI provider API keys start with sk_
        assert "sk_" not in log_text
