"""Bounded synthetic benchmarking (en/te/hi).

Prompts are synthetic agricultural questions containing no farmer data.
Validation is deterministic (completion, non-empty visible answer,
script-language match, finish reason). Language/script checks do NOT
prove agricultural correctness - that remains an owner-review gate.
Response text itself is never persisted; only sanitized evidence.
"""

from __future__ import annotations

from dataclasses import dataclass

SUPPORTED_LANGUAGES = ("en", "te", "hi")

_SYSTEM = "You are FarmMate AI, an agricultural assistant. Reply briefly in the same language as the farmer."

_PROMPTS: dict[str, str] = {
    "en": (
        "A farmer asks: My paddy nursery leaves are turning yellow after "
        "20 days. What are two likely causes and one quick check he can do today? "
        "Answer in 2-3 short sentences."
    ),
    "te": (
        "ఒక రైతు అడుగుతున్నాడు: 20 రోజుల తర్వాత నా వరి నారు ఆకులు "
        "పసుపు రంగులోకి మారుతున్నాయి. దీనికి రెండు కారణాలు, ఈ రోజే "
        "చేయగల ఒక సులభ పరీక్ష చెప్పండి. 2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."
    ),
    "hi": (
        "एक किसान पूछ रहा है: 20 दिन बाद मेरी धान की नर्सरी की पत्तियाँ पीली "
        "हो रही हैं। इसके दो संभावित कारण और आज ही किया जाने वाला एक त्वरित "
        "परीक्षण बताइए। 2-3 छोटे वाक्यों में उत्तर दीजिए।"
    ),
}


def benchmark_messages(language: str) -> list[dict]:
    return [
        {"role": "system", "content": _SYSTEM},
        {"role": "user", "content": _PROMPTS[language]},
    ]


@dataclass(frozen=True)
class BenchmarkOutcome:
    language: str
    success: bool
    output_non_empty: bool
    refusal: bool
    language_ok: bool
    latency_ms: float | None
    protocol_compatible: bool
    error_category: str | None
    evidence: dict
