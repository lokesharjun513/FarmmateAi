"""Unit tests for the configurable email delivery services.

All external HTTP/SMTP interactions are mocked; nothing here ever
talks to Brevo, a mail server, or any other network endpoint.
"""

from unittest.mock import MagicMock

import httpx
import pytest
from pydantic import SecretStr

from app.core.config import settings
from app.core.email import (
    BREVO_API_URL,
    BrevoEmailService,
    DisabledEmailService,
    EmailError,
    SmtpEmailService,
    get_email_service,
)


# ============================================================
# Helpers
# ============================================================


class FakeResponse:
    def __init__(self, status_code=201, payload=None, bad_json=False):
        self.status_code = status_code
        self._payload = payload if payload is not None else {}
        self._bad_json = bad_json

    def raise_for_status(self):
        if self.status_code >= 400:
            request = httpx.Request("POST", BREVO_API_URL)
            raise httpx.HTTPStatusError(
                f"Server error '{self.status_code}'",
                request=request,
                response=self,
            )

    def json(self):
        if self._bad_json:
            raise ValueError("invalid json")
        return self._payload


class FakeClient:
    def __init__(self, response, post_error=None):
        self._response = response
        self._post_error = post_error
        self.last_kwargs = None
        self.last_url = None

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False

    def post(self, url, **kwargs):
        self.last_url = url
        self.last_kwargs = kwargs
        if self._post_error is not None:
            raise self._post_error
        return self._response


def install_brevo_config(monkeypatch, *, api_key="brevo-key-123", sender="no-reply@farmmate.ai"):
    monkeypatch.setattr(settings, "EMAIL_PROVIDER", "brevo")
    monkeypatch.setattr(settings, "BREVO_API_KEY", SecretStr(api_key) if api_key else None)
    monkeypatch.setattr(settings, "EMAIL_FROM", sender)
    monkeypatch.setattr(settings, "EMAIL_FROM_NAME", "FarmMate AI")
    monkeypatch.setattr(settings, "EMAIL_TIMEOUT_SECONDS", 10)


def install_fake_brevo_client(monkeypatch, response, post_error=None):
    client = FakeClient(response, post_error)
    monkeypatch.setattr(httpx, "Client", lambda timeout: client)
    return client


# ============================================================
# Brevo: successful acceptance
# ============================================================


def test_brevo_success_sends_expected_payload(monkeypatch):
    install_brevo_config(monkeypatch)
    client = install_fake_brevo_client(
        monkeypatch, FakeResponse(status_code=201, payload={"messageId": "msg-123"})
    )

    BrevoEmailService().send_email(
        to_address="farmer@example.com",
        subject="FarmMate AI — Your Password Reset Code",
        html_content="<b>123456</b>",
        text_content="123456",
    )

    assert client.last_url == BREVO_API_URL
    kwargs = client.last_kwargs
    assert kwargs["headers"]["api-key"] == "brevo-key-123"
    assert kwargs["headers"]["Content-Type"] == "application/json"
    assert kwargs["headers"]["Accept"] == "application/json"
    body = kwargs["json"]
    assert body["sender"] == {"email": "no-reply@farmmate.ai", "name": "FarmMate AI"}
    assert body["to"] == [{"email": "farmer@example.com"}]
    assert body["subject"] == "FarmMate AI — Your Password Reset Code"
    assert body["htmlContent"] == "<b>123456</b>"
    assert body["textContent"] == "123456"


def test_brevo_success_accepts_200_without_message_id(monkeypatch):
    install_brevo_config(monkeypatch)
    install_fake_brevo_client(monkeypatch, FakeResponse(status_code=200, payload={}))

    BrevoEmailService().send_email(
        to_address="farmer@example.com",
        subject="s",
        html_content="h",
        text_content="t",
    )  # must not raise


# ============================================================
# Brevo: HTTP error statuses (400/401/403/429/5xx)
# ============================================================


@pytest.mark.parametrize("status_code", [400, 401, 403, 404, 429, 500, 502, 503])
def test_brevo_http_error_statuses_raise_email_error(monkeypatch, status_code):
    install_brevo_config(monkeypatch)
    install_fake_brevo_client(monkeypatch, FakeResponse(status_code=status_code))

    with pytest.raises(EmailError):
        BrevoEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


# ============================================================
# Brevo: transport failures
# ============================================================


def test_brevo_request_timeout_raises_email_error(monkeypatch):
    install_brevo_config(monkeypatch)
    install_fake_brevo_client(monkeypatch, None, post_error=httpx.TimeoutException("timed out"))

    with pytest.raises(EmailError):
        BrevoEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


def test_brevo_connection_error_raises_email_error(monkeypatch):
    install_brevo_config(monkeypatch)
    install_fake_brevo_client(monkeypatch, None, post_error=httpx.ConnectError("refused"))

    with pytest.raises(EmailError):
        BrevoEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


def test_brevo_malformed_success_response_raises_email_error(monkeypatch):
    install_brevo_config(monkeypatch)
    install_fake_brevo_client(monkeypatch, FakeResponse(status_code=201, bad_json=True))

    with pytest.raises(EmailError):
        BrevoEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


# ============================================================
# Brevo: missing configuration
# ============================================================


def test_brevo_missing_api_key_raises_email_error(monkeypatch):
    install_brevo_config(monkeypatch, api_key=None)

    with pytest.raises(EmailError):
        BrevoEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


def test_brevo_missing_sender_raises_email_error(monkeypatch):
    install_brevo_config(monkeypatch, sender=None)

    with pytest.raises(EmailError):
        BrevoEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


# ============================================================
# SMTP (backward compatibility)
# ============================================================


def test_smtp_success_uses_smtp_lib(monkeypatch):
    monkeypatch.setattr(settings, "SMTP_ENABLED", True)
    monkeypatch.setattr(settings, "SMTP_HOST", "smtp.example.com")
    monkeypatch.setattr(settings, "SMTP_PORT", 587)
    monkeypatch.setattr(settings, "SMTP_USER", "user")
    monkeypatch.setattr(settings, "SMTP_PASS", "pass")
    monkeypatch.setattr(settings, "SMTP_FROM", "no-reply@farmmate.ai")

    fake_server = MagicMock()
    fake_server.__enter__.return_value = fake_server
    monkeypatch.setattr("app.core.email.smtplib.SMTP", MagicMock(return_value=fake_server))

    SmtpEmailService().send_email(
        to_address="farmer@example.com",
        subject="s",
        html_content="h",
        text_content="t",
    )

    fake_server.ehlo.assert_called()
    fake_server.starttls.assert_called_once()
    fake_server.login.assert_called_once_with("user", "pass")
    fake_server.send_message.assert_called_once()


def test_smtp_disabled_by_flag_sends_nothing(monkeypatch):
    monkeypatch.setattr(settings, "SMTP_ENABLED", False)
    started = []

    def fake_smtp(*args, **kwargs):
        started.append(True)
        raise AssertionError("must not connect")

    monkeypatch.setattr("app.core.email.smtplib.SMTP", fake_smtp)

    SmtpEmailService().send_email(
        to_address="farmer@example.com",
        subject="s",
        html_content="h",
        text_content="t",
    )
    assert started == []


def test_smtp_missing_config_raises_email_error(monkeypatch):
    monkeypatch.setattr(settings, "SMTP_ENABLED", True)
    monkeypatch.setattr(settings, "SMTP_HOST", None)

    with pytest.raises(EmailError):
        SmtpEmailService().send_email(
            to_address="farmer@example.com",
            subject="s",
            html_content="h",
            text_content="t",
        )


# ============================================================
# Disabled provider
# ============================================================


def test_disabled_provider_sends_nothing_and_does_not_raise():
    DisabledEmailService().send_email(
        to_address="farmer@example.com",
        subject="s",
        html_content="h",
        text_content="t",
    )  # must not raise


# ============================================================
# Provider selection
# ============================================================


def test_get_email_service_selects_provider(monkeypatch):
    monkeypatch.setattr(settings, "EMAIL_PROVIDER", "brevo")
    assert isinstance(get_email_service(), BrevoEmailService)

    monkeypatch.setattr(settings, "EMAIL_PROVIDER", "smtp")
    assert isinstance(get_email_service(), SmtpEmailService)

    monkeypatch.setattr(settings, "EMAIL_PROVIDER", "disabled")
    assert isinstance(get_email_service(), DisabledEmailService)
