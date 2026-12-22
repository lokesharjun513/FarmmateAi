"""Stable, client-facing authentication error codes.

These codes let clients present specific recovery guidance without parsing
human-readable messages. The accompanying HTTP detail strings remain
unchanged for backward compatibility.
"""

from dataclasses import dataclass
from typing import Any

OTP_INCORRECT = "otp_incorrect"
OTP_EXPIRED = "otp_expired"
OTP_NOT_REQUESTED = "otp_not_requested"
OTP_MAX_ATTEMPTS = "otp_max_attempts"
RESEND_COOLDOWN = "resend_cooldown"

RESET_AUTHORIZATION_INVALID = "reset_authorization_invalid"

EMAIL_ALREADY_EXISTS = "email_already_exists"
MOBILE_ALREADY_EXISTS = "mobile_already_exists"
INVALID_CREDENTIALS = "invalid_credentials"
UNAUTHORIZED = "unauthorized"
VALIDATION_ERROR = "validation_error"


@dataclass(frozen=True)
class OtpVerificationResult:
    """Outcome of an OTP verification attempt.

    ``data`` is populated only on success. ``code`` is a stable error code
    when verification fails.
    """

    data: dict[str, Any] | None = None
    code: str | None = None
