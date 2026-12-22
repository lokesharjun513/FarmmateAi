"""Cryptographic helpers and input hardening for the admin portal."""

from __future__ import annotations

import hashlib
import hmac
import re
import secrets
from urllib.parse import urlparse

from fastapi import Request

from app.core.config import settings

SESSION_COOKIE_NAME = "farmmate_admin_session"
LOGIN_CSRF_COOKIE_NAME = "farmmate_admin_login_csrf"

# Session tokens carry 384 bits of entropy.
_SESSION_TOKEN_BYTES = 48

_SAFE_REASON_RE = re.compile(r"^[^\x00-\x1f\x7f]{3,255}$")


# ============================================================
# TOKEN / CSRF DERIVATION
# ============================================================


def _secret() -> bytes:
    return settings.admin_session_secret.encode("utf-8")


def new_session_token() -> str:
    return secrets.token_urlsafe(_SESSION_TOKEN_BYTES)


def new_csrf_token() -> str:
    return secrets.token_urlsafe(32)


def hash_session_token(raw_token: str) -> str:
    """Keyed hash stored in the database (the raw token is never stored)."""
    return hmac.new(_secret(), raw_token.encode(), hashlib.sha256).hexdigest()


def csrf_token_for_session(raw_token: str) -> str:
    """Derive the per-session CSRF token embedded in rendered forms."""
    return hmac.new(
        _secret(), b"csrf:" + raw_token.encode(), hashlib.sha256
    ).hexdigest()


def hash_identifier(value: str) -> str:
    return hmac.new(
        _secret(), value.strip().lower().encode(), hashlib.sha256
    ).hexdigest()


def constant_time_equals(left: str | None, right: str | None) -> bool:
    if not left or not right:
        return False
    return hmac.compare_digest(left, right)


# ============================================================
# PASSWORDS
# ============================================================


def password_policy_errors(password: str) -> list[str]:
    """Strong-password policy for administrator credentials.

    Returns human-readable violations; an empty list means the
    password is acceptable.
    """
    errors: list[str] = []
    if not password or len(password) < 12:
        errors.append("Password must be at least 12 characters long.")
    if len(password) > 128:
        errors.append("Password must be at most 128 characters long.")
    if password and len(password.encode("utf-8")) > 72:
        # bcrypt cannot represent more than 72 bytes.
        errors.append("Password must be at most 72 bytes when UTF-8 encoded.")
    if not re.search(r"[a-z]", password):
        errors.append("Password must include a lowercase letter.")
    if not re.search(r"[A-Z]", password):
        errors.append("Password must include an uppercase letter.")
    if not re.search(r"\d", password):
        errors.append("Password must include a digit.")
    if not re.search(r"[^A-Za-z0-9]", password):
        errors.append("Password must include a symbol.")
    return errors


# ============================================================
# NETWORK / REDIRECTS
# ============================================================


def client_ip(request: Request) -> str | None:
    """Best-effort client address.

    Forwarded headers are attacker-controlled unless the deployment
    explicitly states that a trusted proxy overwrites them, so they are
    ignored by default (localhost development and Render both work with
    the direct peer address).
    """
    if settings.ADMIN_TRUST_PROXY_HEADERS:
        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            return forwarded.split(",")[0].strip()
    return request.client.host if request.client else None


def safe_next_url(candidate: str | None) -> str:
    """Only allow same-portal relative redirects.

    Rejects absolute URLs, scheme-relative URLs, backslash tricks and
    anything that does not stay under the configured admin base path.
    """
    base_path = settings.ADMIN_BASE_PATH
    if not candidate:
        return base_path

    candidate = candidate.strip()

    if not candidate.startswith("/") or candidate.startswith("//"):
        return base_path
    if "\\" in candidate or "\r" in candidate or "\n" in candidate:
        return base_path

    parsed = urlparse(candidate)
    if parsed.scheme or parsed.netloc:
        return base_path

    if not (candidate == base_path or candidate.startswith(base_path + "/")):
        return base_path

    return candidate


def sanitize_reason(reason: str | None) -> str | None:
    """Validate an administrative reason (free text, no control chars)."""
    if reason is None:
        return None
    reason = reason.strip()
    if not reason:
        return None
    if not _SAFE_REASON_RE.match(reason):
        raise ValueError(
            "Reason must be 3-255 printable characters without control "
            "characters."
        )
    return reason


# ============================================================
# CSV
# ============================================================


_CSV_INJECTION_PREFIXES = ("=", "+", "-", "@", "\t", "\r")


def csv_safe_cell(value: object) -> str:
    """Neutralize spreadsheet formula injection.

    A cell beginning with =, +, -, @, tab or carriage return is
    prefixed with a single quote so spreadsheets treat it as text.
    Leading whitespace is inspected too, because some spreadsheet
    importers trim it before evaluating the cell.
    """
    if value is None:
        return ""
    if isinstance(value, bool):
        return "true" if value else "false"
    text = str(value)
    if text.startswith(_CSV_INJECTION_PREFIXES):
        return "'" + text
    stripped = text.lstrip(" \t\r\n")
    if stripped[:1] in ("=", "+", "-", "@"):
        return "'" + text
    return text
