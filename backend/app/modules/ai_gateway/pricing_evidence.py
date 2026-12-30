"""Owner-verified provider pricing evidence registry.

Loads ``pricing_evidence.json`` (versioned in git, so every change carries
an auditable author/date trail) and answers, for one exact
``(provider, model_id)`` pair, whether official pricing evidence says the
model is free on the provider's free tier, paid, or unknown.

Fail-closed rules:
- No entry -> unknown (never granted by this registry).
- Expired entry -> grants nothing.
- Duplicate entries with conflicting verdicts -> conflict (veto).
- Structurally incomplete entries (missing source URL, verification or
  expiry dates, or prices for a free verdict) are ignored entirely.
- A ``paid`` verdict vetoes every other evidence path (provider metadata
  claims and ``FREE_MODELS`` allowlists) in ``model_has_free_evidence``.

This registry never approves a provider by itself: a free verdict still
requires the provider's Admin Portal approval and free-tier verification,
plus synthetic benchmarks, before routing. Entries are matched exactly —
never by name similarity — against both the discovered upstream ID and its
completion ID form.
"""

from __future__ import annotations

import json
import logging
from dataclasses import dataclass
from datetime import UTC, date, datetime
from functools import lru_cache
from pathlib import Path

from app.modules.ai_gateway.adapter import completion_model_id

log = logging.getLogger(__name__)

REGISTRY_PATH = Path(__file__).with_name("pricing_evidence.json")


@dataclass(frozen=True)
class PricingEvidence:
    verdict: str  # "free" | "paid" | "conflict" | "expired"
    source_url: str | None = None
    verified_on: str | None = None
    expires_on: str | None = None
    account_tier: str | None = None


def _parse_date(value: object) -> date | None:
    if not isinstance(value, str):
        return None
    try:
        return date.fromisoformat(value)
    except ValueError:
        return None


def _valid_entry(entry: object) -> bool:
    if not isinstance(entry, dict):
        return False
    if not all(isinstance(entry.get(k), str) and entry[k] for k in ("provider", "model_id")):
        return False
    if entry.get("verdict") not in ("free", "paid"):
        return False
    if not (isinstance(entry.get("source_url"), str) and entry["source_url"].startswith("https://")):
        return False
    if _parse_date(entry.get("verified_on")) is None or _parse_date(entry.get("expires_on")) is None:
        return False
    if not (isinstance(entry.get("account_tier"), str) and entry["account_tier"]):
        return False
    if entry["verdict"] == "free":
        # Free evidence must carry explicit zero prices for both directions.
        return entry.get("free_input_price_usd_per_1m") == "0" and entry.get(
            "free_output_price_usd_per_1m"
        ) == "0"
    return True


@lru_cache(maxsize=1)
def _load_registry() -> dict[tuple[str, str], object]:
    """Return {(provider, model_id): entry-dict | "conflict"}."""
    try:
        data = json.loads(REGISTRY_PATH.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        log.warning("ai_gateway pricing evidence registry unavailable; failing closed")
        return {}
    registry: dict[tuple[str, str], object] = {}
    for entry in data.get("entries", []) if isinstance(data, dict) else []:
        if not _valid_entry(entry):
            continue
        key = (entry["provider"], entry["model_id"])
        existing = registry.get(key)
        if existing is None:
            registry[key] = entry
        elif existing != "conflict" and existing.get("verdict") != entry["verdict"]:
            registry[key] = "conflict"
    return registry


def lookup_pricing_evidence(
    provider_name: str, api_url: str, model_id: str, *, today: date | None = None
) -> PricingEvidence | None:
    """Exact-match pricing evidence for one discovered model, or None."""
    registry = _load_registry()
    completion_id = completion_model_id(api_url, model_id)
    candidates = {model_id, completion_id, f"models/{completion_id}"}
    found: PricingEvidence | None = None
    for candidate in candidates:
        entry = registry.get((provider_name, candidate))
        if entry is None:
            continue
        if entry == "conflict":
            return PricingEvidence(verdict="conflict")
        expires = _parse_date(entry.get("expires_on"))
        verdict = entry["verdict"]
        if expires is not None and expires < (today or datetime.now(UTC).date()):
            verdict = "expired"
        evidence = PricingEvidence(
            verdict=verdict,
            source_url=entry.get("source_url"),
            verified_on=entry.get("verified_on"),
            expires_on=entry.get("expires_on"),
            account_tier=entry.get("account_tier"),
        )
        if found is not None and found.verdict != evidence.verdict:
            return PricingEvidence(verdict="conflict")
        found = evidence
    return found
