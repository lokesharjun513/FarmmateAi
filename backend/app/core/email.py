"""Configurable transactional email delivery.

Providers:
- brevo: HTTPS REST API (https://api.brevo.com/v3/smtp/email)
- smtp:  standard SMTP with TLS (backward compat)
- disabled: no external delivery (test environments)

Design notes:
- No automatic fallback between providers: a Brevo failure is a
  failure, never a silent SMTP attempt.
- No retries on ambiguous submission failures (could duplicate email).
- Bounded timeout via settings.EMAIL_TIMEOUT_SECONDS.
- Logs never contain OTPs, API keys, or full recipient addresses.
"""

import abc
import logging
import smtplib
from email.message import EmailMessage

import httpx

from ..core.config import settings

logger = logging.getLogger(__name__)

BREVO_API_URL = "https://api.brevo.com/v3/smtp/email"


class EmailError(Exception):
    """Raised when an email cannot be delivered by the active provider."""


DELIVERY_ACCEPTED = "accepted"
DELIVERY_DISABLED = "disabled"
DELIVERY_QUEUED = "queued"


class EmailService(abc.ABC):
    @abc.abstractmethod
    def send_email(self, to_address: str, subject: str, html_content: str, text_content: str) -> str:
        """Deliver an email.

        Returns "accepted" when the provider accepted the message or
        "disabled" when delivery is disabled. Raises EmailError on any
        failure.
        """


class SmtpEmailService(EmailService):
    def send_email(self, to_address: str, subject: str, html_content: str, text_content: str) -> str:
        if not settings.SMTP_ENABLED:
            logger.info("SMTP delivery is disabled (SMTP_ENABLED=false).")
            return DELIVERY_DISABLED

        host, port = settings.SMTP_HOST, settings.SMTP_PORT
        username, password = settings.SMTP_USER, settings.SMTP_PASS
        from_address = settings.SMTP_FROM

        if not all([host, port, username, password, from_address]):
            raise EmailError("Missing SMTP settings")

        msg = EmailMessage()
        msg["From"] = from_address
        msg["To"] = to_address
        msg["Subject"] = subject
        msg.set_content(text_content)
        msg.add_alternative(html_content, subtype="html")

        try:
            with smtplib.SMTP(host, port, timeout=settings.EMAIL_TIMEOUT_SECONDS) as server:
                server.ehlo()
                server.starttls()
                server.ehlo()
                server.login(username, password)
                server.send_message(msg)
            logger.info("Email submitted via SMTP (subject=%r)", subject)
            return DELIVERY_ACCEPTED
        except Exception as e:
            logger.error("SMTP submission failed (subject=%r): %s", subject, e)
            raise EmailError(f"SMTP error: {e}") from e


class BrevoEmailService(EmailService):
    def send_email(self, to_address: str, subject: str, html_content: str, text_content: str) -> str:
        if not settings.BREVO_API_KEY or not settings.BREVO_API_KEY.get_secret_value():
            raise EmailError("BREVO_API_KEY is not configured")
        if not settings.EMAIL_FROM:
            raise EmailError("EMAIL_FROM is not configured")

        try:
            with httpx.Client(timeout=settings.EMAIL_TIMEOUT_SECONDS) as client:
                response = client.post(
                    BREVO_API_URL,
                    headers={
                        "api-key": settings.BREVO_API_KEY.get_secret_value(),
                        "Content-Type": "application/json",
                        "Accept": "application/json",
                    },
                    json={
                        "sender": {"email": settings.EMAIL_FROM, "name": settings.EMAIL_FROM_NAME},
                        "to": [{"email": to_address}],
                        "subject": subject,
                        "htmlContent": html_content,
                        "textContent": text_content,
                    },
                )
        except httpx.TimeoutException as e:
            logger.error("Brevo request timed out (subject=%r)", subject)
            raise EmailError("Brevo request timed out") from e
        except httpx.HTTPError as e:
            logger.error("Brevo request failed (subject=%r): %s", subject, e)
            raise EmailError(f"Brevo request failed: {e}") from e

        if response.status_code >= 400:
            # 400 bad request, 401/403 auth/sender, 429 rate limit,
            # 5xx provider errors: none are safe to retry blindly.
            logger.error(
                "Brevo rejected submission (subject=%r) status=%s",
                subject,
                response.status_code,
            )
            raise EmailError(f"Brevo rejected submission (HTTP {response.status_code})")

        try:
            message_id = response.json().get("messageId")
        except ValueError:
            raise EmailError("Brevo returned an invalid response") from None

        logger.info("Email accepted by Brevo (subject=%r, messageId=%s)", subject, message_id)
        return DELIVERY_ACCEPTED


class DisabledEmailService(EmailService):
    def send_email(self, to_address: str, subject: str, html_content: str, text_content: str) -> str:
        logger.info("Email delivery disabled; skipping (subject=%r)", subject)
        return DELIVERY_DISABLED


def get_email_service() -> EmailService:
    if settings.EMAIL_PROVIDER == "brevo":
        return BrevoEmailService()
    if settings.EMAIL_PROVIDER == "smtp":
        return SmtpEmailService()
    return DisabledEmailService()
