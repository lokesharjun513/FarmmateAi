"""Capability classification for discovered provider models.

Metadata-only classification derived from the provider's `/models` response.
It never infers free pricing, approval, or inference authorization: a model
classified as ``text_generation`` still has to pass every existing free-only,
provider-approval, quota and synthetic-benchmark gate before it can enter
``farmmate-auto`` routing.
"""

from __future__ import annotations

from dataclasses import dataclass

CATEGORIES = (
    "text_generation",
    "image_generation",
    "vision",
    "audio",
    "video",
    "embeddings",
    "other",
    "unknown",
)

_CATEGORY_MARKERS = {
    "embeddings": (
        "embedding", "embed-", "-embed", "text-embedding", "gemini-embedding",
    ),
    "image_generation": (
        "imagen", "dall-e", "image-generation", "image_generation",
        "text-to-image", "text_to_image", "generateimages", "nano-banana",
        "nano_banana", "image generation", "stable-diffusion", "flux-pro",
        "-image", "flash-image",
    ),
    "video": (
        "-video", "video-", "video-generation", "text-to-video", "veo-",
        "generatevideos", "video generation", "omni-1.2-flash", "genie-",
    ),
    "audio": (
        "tts-", "tts_", "-tts", "text-to-speech", "text_to_speech",
        "speech-to-text", "speech_to_text", "whisper", "transcription",
        "audio-generation", "lyria", "generateaudio", "native-audio",
        "live-translate", "live-1", "gemini-transcribe",
    ),
    "vision": (
        "vision-model", "vision-only", "image-understanding",
        "visual-question", "vqa-",
    ),
}

_TEXT_METHODS = ("generatecontent", "chat", "completions", "text_generation", "text-generation")
_TEXT_MARKERS = (
    "chat", "completion", "text-generation", "text_generation",
    "generatecontent", "generate_content", "instruct", "reasoning", "flash",
    "pro", "helium", "hydrogen", "carbon", "neon",
)


@dataclass(frozen=True)
class ModelCapabilities:
    category: str
    tags: tuple[str, ...]
    is_text_generation: bool
    source: str  # "metadata" | "heuristic"

    def as_dict(self) -> dict:
        return {
            "category": self.category,
            "tags": list(self.tags),
            "source": self.source,
        }


def _text(value: object) -> str:
    if isinstance(value, (list, tuple)):
        return " ".join(str(v).lower() for v in value)
    if isinstance(value, dict):
        return " ".join(str(v).lower() for v in value.values())
    return str(value or "").lower()


def classify_capabilities(entry: dict, upstream_id: str) -> ModelCapabilities:
    """Classify one discovered model from its metadata and model ID."""
    meta = entry or {}
    explicit_fields = (
        meta.get("supportedGenerationMethods"),
        meta.get("capabilities"),
        meta.get("architecture"),
        meta.get("type"),
        meta.get("kind"),
        meta.get("task"),
        meta.get("modality"),
        meta.get("input_modalities"),
        meta.get("output_modalities"),
        meta.get("description"),
        meta.get("displayName"),
        meta.get("display_name"),
    )
    explicit_blob = " ".join(_text(v) for v in explicit_fields).strip()
    full_blob = explicit_blob + " " + upstream_id.lower()
    tags: list[str] = []

    category: str | None = None
    for candidate, markers in _CATEGORY_MARKERS.items():
        if any(marker in full_blob for marker in markers):
            category = candidate
            break

    methods = _text(meta.get("supportedGenerationMethods"))
    explicit_text = (
        any(method in methods for method in _TEXT_METHODS)
        or any(
            marker in explicit_blob
            for marker in ("text-generation", "text_generation", "chat completion", "generatecontent")
        )
    )
    # Gemini native /models lists most text-capable models with
    # supportedGenerationMethods=["generateContent", ...]; image/audio/video
    # models are listed there too, so category markers take precedence.
    default_text = not explicit_blob or any(
        marker in upstream_id.lower() for marker in _TEXT_MARKERS
    )

    if category in ("embeddings", "image_generation", "video", "audio"):
        is_text = False
    elif category == "vision":
        is_text = explicit_text
    elif explicit_text or default_text or (not category and not explicit_blob):
        is_text = True
        category = category or "text_generation"
    else:
        is_text = False
        category = category or "other"

    if is_text:
        tags.append("text_generation")
    if category and category not in tags:
        tags.append(category)
    if (
        ("vision" in explicit_blob or "image" in explicit_blob or "multimodal" in explicit_blob)
        and "vision" not in tags
    ):
        tags.append("vision")
    if category == "other" and not explicit_blob:
        category = "unknown"

    return ModelCapabilities(
        category=category or "unknown",
        tags=tuple(dict.fromkeys(tags)) or ("unknown",),
        is_text_generation=is_text,
        source="metadata" if explicit_blob else "heuristic",
    )
