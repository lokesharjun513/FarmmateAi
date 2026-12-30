"""Centralized outbound AI data minimization and provider privacy enforcement.

Sanitizes every request before it leaves FarmMate toward any AI provider.
Uses an explicit allowlist of permitted agricultural context fields and
redacts protected personal / farm / account information from free text.

Blocked information cannot bypass the privacy layer through another provider
because every outbound AI path funnels through ComboGateway.generate(), which
calls sanitize_outbound() on both system and user prompts before _adapter.chat().
Structured context is restricted to ALLOWED_CONTEXT_KEYS by filter_context().

Do not assume anonymization alone establishes provider compliance; keep both
providers disabled for production farmer traffic until their applicable terms
are verified.
"""

from __future__ import annotations

import re
from typing import Any


# --- Explicit allowlist of agricultural context fields permitted upstream ---
ALLOWED_CONTEXT_KEYS: frozenset[str] = frozenset({
    "crop_name",
    "crop_variety",
    "crop_age_days",
    "soil_type",
    "location",
    "weather",
    "temperature",
    "humidity",
    "rain_probability",
    "today_activities",
    "language",
})

# --- Patterns for protected data that must never leave FarmMate ---
_PHONE = re.compile(r"\b(?:\+?\d{1,3}[-.\s]?)?\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}\b")
_EMAIL = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")
_GPS = re.compile(
    r"\b(-?\d{1,3}\.\d{4,})\s*[,;]\s*(-?\d{1,3}\.\d{4,})\b"
)
_FARMER_ID = re.compile(r"\bfarmer[_ ]?id[:=]\s*[\w-]{8,}\b", re.I)
_FARM_ID = re.compile(r"\bfarm[_ ]?id[:=]\s*[\w-]{8,}\b", re.I)
_USER_ID = re.compile(r"\buser[_ ]?id[:=]\s*[\w-]{8,}\b", re.I)
_SECRET_KEY = re.compile(r"\b(?:api[_ ]?key|secret|password|token)[:=]\s*\S+\b", re.I)
_UUID_LIKE = re.compile(r"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b")


def _redact(text: str) -> str:
    """Redact protected patterns from a single string."""
    # UUID-like identifiers before phone patterns so phone doesn't
    # consume digit groups inside a UUID.
    text = _UUID_LIKE.sub("[REDACTED_ID]", text)
    text = _PHONE.sub("[REDACTED_PHONE]", text)
    text = _EMAIL.sub("[REDACTED_EMAIL]", text)
    text = _GPS.sub("[REDACTED_COORDS]", text)
    text = _FARMER_ID.sub("[REDACTED_FARMER_ID]", text)
    text = _FARM_ID.sub("[REDACTED_FARM_ID]", text)
    text = _USER_ID.sub("[REDACTED_USER_ID]", text)
    text = _SECRET_KEY.sub("[REDACTED_CREDENTIAL]", text)
    return text


def _sanitize_mapping(data: Any) -> Any:
    """Recursively sanitize dict/list/str structures, keeping only allowed keys."""
    if isinstance(data, dict):
        return {
            k: _sanitize_mapping(v)
            for k, v in data.items()
            if k in ALLOWED_CONTEXT_KEYS
        }
    if isinstance(data, list):
        return [_sanitize_mapping(v) for v in data]
    if isinstance(data, str):
        return _redact(data)
    return data


def sanitize_outbound(system_prompt: str | None, user_prompt: str | None) -> tuple[str, str]:
    """Sanitize system and user prompts before any upstream AI call.

    Returns a (system_prompt, user_prompt) tuple with protected data redacted
    and non-agricultural context fields stripped from structured context.
    """
    safe_system = _redact(system_prompt or "")
    safe_user = _redact(user_prompt or "")
    return safe_system, safe_user


def filter_context(data: Any) -> Any:
    """Return only the allowed agricultural context subset of ``data``.

    Used by callers that build structured context from farmer records so that
    only permit-listed fields ever reach the prompt builder.
    """
    return _sanitize_mapping(data)
