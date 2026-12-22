"""Rate limits for the authentication endpoints.

Keys are derived from the submitted identifier (normalized exactly as
the login service normalizes it) so that attempts against one account
cannot be spread across many requests without being counted.

Limitations (documented in the P5.1 report): the counters live in
process memory, and the identifier is the primary key. Behind a
reverse proxy without trusted forwarded headers, IP-based keys would
collapse every client into one bucket, so identifier-based keys are
used for credential guessing while a per-process registration bucket
bounds mass account creation.
"""

from fastapi import HTTPException, status

from app.core.config import settings
from app.core.rate_limit import create_limiter


_login_limiter = create_limiter(
    settings.AUTH_LOGIN_MAX_ATTEMPTS,
    settings.AUTH_LOGIN_WINDOW_SECONDS,
)
_otp_limiter = create_limiter(
    settings.AUTH_OTP_MAX_ATTEMPTS,
    settings.AUTH_OTP_WINDOW_SECONDS,
)
_email_limiter = create_limiter(
    settings.AUTH_EMAIL_MAX_REQUESTS,
    settings.AUTH_EMAIL_WINDOW_SECONDS,
)
_register_limiter = create_limiter(
    settings.AUTH_REGISTER_MAX_ATTEMPTS,
    settings.AUTH_REGISTER_WINDOW_SECONDS,
)


def _normalize(identifier: str) -> str:
    return (identifier or "").strip().lower()


def _enforce(limiter, key: str, detail: str) -> None:
    allowed, retry_after = limiter.hit(key)
    if not allowed:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail=detail,
            headers={"Retry-After": str(max(1, int(retry_after) + 1))},
        )


def enforce_login_attempt(identifier: str) -> None:
    _enforce(
        _login_limiter,
        f"login:{_normalize(identifier)}",
        "Too many sign-in attempts. Please try again later.",
    )


def reset_login_attempts(identifier: str) -> None:
    _login_limiter.reset(f"login:{_normalize(identifier)}")


def enforce_otp_attempt(identifier: str) -> None:
    _enforce(
        _otp_limiter,
        f"otp:{_normalize(identifier)}",
        "Too many verification attempts. Please try again later.",
    )


def reset_otp_attempts(identifier: str) -> None:
    _otp_limiter.reset(f"otp:{_normalize(identifier)}")


def enforce_email_request(identifier: str) -> None:
    _enforce(
        _email_limiter,
        f"email:{_normalize(identifier)}",
        "Too many requests. Please try again later.",
    )


def enforce_registration(client_ip: str | None) -> None:
    _enforce(
        _register_limiter,
        f"register:{client_ip or 'unknown'}",
        "Too many registration attempts. Please try again later.",
    )
