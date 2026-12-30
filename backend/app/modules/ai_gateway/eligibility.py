"""Model eligibility classification and language detection.

Discovery alone never authorizes production traffic. A model becomes
eligible for the ``farmmate-auto`` combo only when every gate passes:
text-generation capability, provider approval, verified free-tier
evidence (fail-closed when unknown in free-only mode), and a passing
synthetic benchmark for the requested language.
"""

from __future__ import annotations

from dataclasses import dataclass

from app.core.config import AIProviderConfig
from app.modules.ai_gateway.adapter import DiscoveredModel, completion_model_id
from app.modules.ai_gateway.capabilities import classify_capabilities
from app.modules.ai_gateway.pricing_evidence import lookup_pricing_evidence

# Substrings that reliably indicate a non-chat model in an inventory id.
_NON_TEXT_MARKERS = (
    "embedding",
    "embed-",
    "-embed",
    "whisper",
    "text-to-speech",
    "text_to_speech",
    "tts-",
    "tts_",
    "-tts",
    "speech-to-text",
    "transcription",
    "moderation",
    "rerank",
    "imagen",
    "dall-e",
    "image-generation",
    "image_generation",
    "text-to-image",
    "-video",
    "video-",
    "video-generation",
    "text-to-video",
    "music",
    "audio-generation",
)

# Coding-only families unsuitable as general agricultural chat models.
# Only applied when the inventory gives no chat capability evidence and
# the id looks like a dedicated coding model (not a general router id
# such as "auto/coding:free", which benchmarks must judge).
_CODING_ONLY_MARKERS = (
    "codestral",
    "starcoder",
    "codellama",
    "code-llama",
    "deepseek-coder",
    "coder:",
    "/coder",
    "devstral",
)


@dataclass(frozen=True)
class Classification:
    is_text_generation: bool
    free_evidence: bool | None
    paid_or_unknown_cost: bool
    exclude_reason: str | None = None
    capability_category: str = "text_generation"
    capability_tags: tuple[str, ...] = ()
    pricing_verdict: str | None = None
    pricing_source_url: str | None = None
    pricing_verified_on: str | None = None
    pricing_expires_on: str | None = None
    pricing_account_tier: str | None = None


def _capability_hints(model: DiscoveredModel) -> tuple[bool, bool]:
    """Return (explicit_non_text, explicit_chat) from inventory metadata."""
    meta = model.metadata or {}
    caps = model.capabilities or {}
    blob = " ".join(
        str(value).lower()
        for value in (
            meta.get("architecture"),
            meta.get("type"),
            meta.get("kind"),
            caps.get("modality"),
            caps.get("task"),
            caps.get("endpoint_types"),
        )
    )
    non_text = any(
        word in blob
        for word in (
            "embedding",
            "image",
            "video",
            "audio",
            "speech",
            "music",
            "moderation",
        )
    )
    chat = any(
        word in blob
        for word in (
            "chat",
            "completion",
            "text-generation",
            "generatecontent",
            "text_generation",
        )
    )
    return non_text, chat


def model_has_free_evidence(
    provider: AIProviderConfig, model_id: str, evidence: bool | None
) -> bool:
    # Owner-verified pricing registry: a paid/conflicting verdict vetoes all
    # other evidence paths; a current free verdict grants evidence even when
    # the provider's /models metadata carries no pricing at all. Expired
    # entries grant nothing via the registry (other explicit paths still
    # apply, and provider free-tier verification remains required upstream).
    registry = lookup_pricing_evidence(provider.name, provider.api_url, model_id)
    if registry is not None and registry.verdict in ("paid", "conflict"):
        return False
    if registry is not None and registry.verdict == "free":
        return True
    if evidence is False:
        return False
    completion_id = completion_model_id(provider.api_url, model_id)
    return evidence is True or any(
        completion_model_id(provider.api_url, allowed_id) == completion_id
        for allowed_id in provider.free_models
    )


def classify_model(
    provider: AIProviderConfig,
    model: DiscoveredModel,
    *,
    free_only: bool = True,
) -> Classification:
    upstream = model.upstream_id.lower()
    explicit_non_text, explicit_chat = _capability_hints(model)
    entry = dict(model.metadata or {})
    if model.description:
        entry.setdefault("description", model.description)
    if model.display_name:
        entry.setdefault("displayName", model.display_name)
    if isinstance(model.capabilities, dict):
        entry.setdefault("capabilities", model.capabilities)
    caps = classify_capabilities(entry, model.upstream_id)

    description = (model.description or "").lower()
    is_tool_selection_only = "toolcall" in upstream or (
        "tool" in description and "selection" in description
    )

    exclude_reason: str | None = None
    if caps.category in ("embeddings", "image_generation", "video", "audio"):
        exclude_reason = f"non_text_{caps.category}"
    elif explicit_non_text and not explicit_chat:
        exclude_reason = "non_text_capability"
    elif any(marker in upstream for marker in _NON_TEXT_MARKERS):
        exclude_reason = "non_text_model"
    elif is_tool_selection_only and not explicit_chat:
        exclude_reason = "tool_selection_only"
    elif (
        "coding" in upstream
        or "coding model" in description
        or any(m in upstream for m in _CODING_ONLY_MARKERS)
    ):
        exclude_reason = "coding_only"

    if upstream.startswith("tts"):
        exclude_reason = exclude_reason or "non_text_model"

    is_text = exclude_reason is None
    registry = lookup_pricing_evidence(
        provider.name, provider.api_url, model.upstream_id
    )
    free_evidence = model.free_evidence
    verified = provider.free_tier_verified and model_has_free_evidence(
        provider, model.upstream_id, free_evidence
    )
    paid_or_unknown = not verified
    if free_only and paid_or_unknown and is_text:
        # Unknown cost fails closed: not eligible, but keep the model
        # registered as a text candidate for a future owner approval.
        exclude_reason = exclude_reason or "unverified_cost"
    return Classification(
        is_text_generation=is_text,
        free_evidence=free_evidence,
        paid_or_unknown_cost=paid_or_unknown,
        exclude_reason=exclude_reason,
        capability_category=caps.category,
        capability_tags=caps.tags,
        pricing_verdict=registry.verdict if registry else None,
        pricing_source_url=registry.source_url if registry else None,
        pricing_verified_on=registry.verified_on if registry else None,
        pricing_expires_on=registry.expires_on if registry else None,
        pricing_account_tier=registry.account_tier if registry else None,
    )


def provider_routing_eligible(provider: AIProviderConfig, *, free_only: bool) -> bool:
    """Provider-level gate: enabled, approved, and (in free-only mode)
    owner-verified free-tier. Metadata claims alone never suffice."""
    if not provider.enabled or not provider.approved:
        return False
    return not (free_only and not provider.free_tier_verified)


# ---------------------------------------------------------------------------
# Language detection (script based, deterministic)
# ---------------------------------------------------------------------------

_TELUGU = (0x0C00, 0x0C7F)
_DEVANAGARI = (0x0900, 0x097F)


def _script_counts(text: str) -> tuple[int, int, int]:
    telugu = deva = latin = 0
    for ch in text:
        code = ord(ch)
        if _TELUGU[0] <= code <= _TELUGU[1]:
            telugu += 1
        elif _DEVANAGARI[0] <= code <= _DEVANAGARI[1]:
            deva += 1
        elif ("a" <= ch.lower() <= "z") and ch.isalpha():
            latin += 1
    return telugu, deva, latin


def detect_language(text: str) -> str:
    telugu, deva, latin = _script_counts(text or "")
    if telugu and telugu >= deva and telugu >= latin:
        return "te"
    if deva and deva >= latin:
        return "hi"
    return "en"


def response_matches_language(text: str, language: str) -> bool:
    if not (text or "").strip():
        return False
    telugu, deva, latin = _script_counts(text)
    if language == "te":
        return telugu >= 3 and telugu >= latin
    if language == "hi":
        return deva >= 3 and deva >= latin
    return latin >= 3 and latin >= telugu and latin >= deva
