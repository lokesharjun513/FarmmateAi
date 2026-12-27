"""Lightweight local intent classification for Hybrid Intelligence V1.

Uses deterministic rules, multilingual dictionaries, and existing context.
No external LLM is used for initial intent classification.
"""

from __future__ import annotations

import re
from typing import Literal

# Supported intents
Intent = Literal[
    "greeting",
    "farm_summary",
    "crop_information",
    "crop_age",
    "task_information",
    "weather_information",
    "irrigation_guidance",
    "nutrient_information",
    "disease_information",
    "pest_information",
    "general_agricultural_knowledge",
    "unsupported",
]


# ---------------------------------------------------------------------------
# Multilingual keyword dictionaries
# ---------------------------------------------------------------------------
# Each intent maps to a set of keywords/phrases in English, Telugu, and Hindi.
# Keywords are matched as whole words against the normalized question.

_INTENT_KEYWORDS: dict[Intent, list[str]] = {
    "greeting": [
        # English
        "hello", "hi", "hey", "good morning", "good afternoon", "good evening",
        "namaste", "vanakkam", "salam",
        # Telugu
        "నమస్కారం", "హలో", "హై",
        # Hindi
        "नमस्ते", "नमस्कार", "हैलो", "हाय",
    ],
    "farm_summary": [
        # English
        "farm summary", "my farm", "farm details", "farm info", "land summary",
        "my land", "farm status",
        # Telugu
        "నా పొలం", "పొలం వివరాలు", "పొలం సారాంశం",
        # Hindi
        "मेरा खेत", "खेत का विवरण", "खेत सारांश", "खेत की जानकारी",
    ],
    "crop_information": [
        # English
        "crop", "crops", "crop variety", "crop type", "what crop", "which crop",
        "crop details", "crop information", "about crop",
        # Telugu
        "పంట రకము", "ఎలా పంట", "పంట గురించి",
        # Hindi
        "फसल विवरण", "फसल का प्रकार", "कौन सी फसल", "फसल के बारे में",
    ],
    "crop_age": [
        # English
        "crop age", "age of crop", "days since sowing", "crop stage", "how old",
        "days old", "crop duration",
        # Telugu
        "పంట వయస్సు",
        # Hindi
        "फसल की उम्र", "फसल कितने दिन की", "बुआई के दिन", "फसल अवस्था",
    ],
    "task_information": [
        # English
        "task", "tasks", "activity", "activities", "today task", "pending task",
        "upcoming task", "completed task", "what to do", "schedule",
        # Telugu
        "పని", "పనులు", "ఈరోజు పని",
        # Hindi
        "कार्य", "कार्य सूची", "आज का कार्य", "आने वाला कार्य",
        "क्या करना है", "कार्यक्रम",
    ],
    "weather_information": [
        # English
        "weather", "rain", "rainfall", "temperature", "humidity", "forecast",
        "climate", "will it rain", "weather today",
        # Telugu
        "వాతావరణం", "వర్షం", "ఉష్ణోగ్రత", "తేమ",
        # Hindi
        "मौसम", "बारिश", "तापमान", "आर्द्रता", "पूर्वानुमान", "आज का मौसम",
    ],
    "irrigation_guidance": [
        # English
        "irrigate", "irrigation", "water", "watering", "when to water",
        "how much water", "water schedule",
        # Telugu
        "నీరు", "నీటిపారుదల", "నీరు ఎప్పుడు పెట్టాలి",
        # Hindi
        "सिंचाई", "पानी", "पानी कब दें", "कितना पानी", "पानी का समय",
    ],
    "nutrient_information": [
        # English
        "fertilizer", "nutrient", "nitrogen", "phosphorus", "potassium", "npk",
        "manure", "soil nutrient", "fertilizer dose",
        # Telugu
        "ఎరువు",
        # Hindi
        "खाद", "पोषक तत्व", "नाइट्रोजन", "फास्फोरस", "पोटाश", "एनपीके",
        "खुराक", "मिट्टी पोषक",
    ],
    "disease_information": [
        # English
        "disease", "diseases", "infection", "blight", "wilt", "rot", "spot", "spots",
        "plant disease", "crop disease",
        # Telugu
        "వ్యాధి", "వ్యాధులు", "పంట వ్యాధి",
        # Hindi
        "रोग", "बीमारी", "संक्रमण", "फसल रोग", "पौधा रोग",
    ],
    "pest_information": [
        # English
        "pest", "pests", "insect", "insects", "bug", "bugs", "caterpillar",
        "aphid", "aphids", "borer", "pest control",
        # Telugu
        "కీటకం", "కీటకాలు", "పంట కీటకం",
        # Hindi
        "कीट", "कीट नियंत्रण", "कीटक", "कीटाणु", "कीटनाशक",
    ],
    "general_agricultural_knowledge": [
        # English
        "how to grow", "how to plant", "farming", "agriculture", "cultivation",
        "best practice", "tips", "advice", "recommendation",
        # Telugu
        "వ్యవసాయం", "ఎలా సాగు చేయాలి", "వ్యవసాయ సలహా",
        # Hindi
        "कैसे उगाएं", "कैसे लगाएं", "खेती", "कृषि", "सलाह", "टिप्स",
        "सुझाव", "शीर्ष अभ्यास",
    ],
}


# Intent-specific follow-up keywords that indicate ambiguity
_AMBIGUOUS_TERMS = [
    # English
    "what", "how", "why", "when", "where", "which", "can you", "tell me",
    # Hindi
    "क्या", "कैसे", "क्यों", "कब", "कहाँ", "कौन सा", "बताइए",
    # Telugu
    "ఏం", "ఎలా", "ఎందుకు", "ఎప్పుడు", "ఎక్కడ", "ఎன்னిది", "చెప్పండి",
]


def _normalize(text: str) -> str:
    """Normalize text for keyword matching: lowercase, strip punctuation."""
    text = text.lower().strip()
    # Replace common punctuation with spaces
    text = re.sub(r"[.,!?;:()\"'\[\]{}]", " ", text)
    text = re.sub(r"\s+", " ", text)
    return text


def classify_intent(question: str, language: str | None = None) -> Intent:
    """Classify a farmer's question into one of the supported intents.

    Uses deterministic keyword matching across English, Telugu, and Hindi.
    Returns ``"unsupported"`` when no intent can be determined reliably.
    """
    if not question or not question.strip():
        return "unsupported"

    normalized = _normalize(question)
    if not normalized:
        return "unsupported"

    # Score each intent by keyword match count, weighting longer matches higher.
    # Matches whole words only to avoid substring false positives (e.g. "ghi"
    # containing "hi").
    intent_scores: dict[Intent, int] = {}
    for intent, keywords in _INTENT_KEYWORDS.items():
        score = 0
        for keyword in keywords:
            kw_normalized = _normalize(keyword)
            if kw_normalized:
                # Whole-word match: surround with spaces to avoid substring matches
                if f" {kw_normalized} " in f" {normalized} ":
                    # Longer keywords are more specific; weight them higher
                    score += len(kw_normalized.split())
        if score > 0:
            intent_scores[intent] = score

    if not intent_scores:
        return "unsupported"

    # Find the best matching intent
    best_intent = max(intent_scores, key=intent_scores.get)
    best_score = intent_scores[best_intent]

    # If multiple intents tie, it's ambiguous - ask for clarification
    tied = [i for i, s in intent_scores.items() if s == best_score]
    if len(tied) > 1:
        return "unsupported"

    return best_intent


def is_ambiguous(question: str) -> bool:
    """Return True if the question contains ambiguous terms that warrant
    a clarification request even when an intent keyword matches."""
    normalized = _normalize(question)
    for term in _AMBIGUOUS_TERMS:
        if _normalize(term) in normalized:
            return True
    return False


def needs_clarification(intent: Intent, question: str) -> bool:
    """Determine whether the classifier should ask for clarification."""
    if intent == "unsupported":
        return True
    if is_ambiguous(question):
        # Even if a keyword matched, ambiguous terms suggest the user
        # might mean something else. Ask for clarification.
        return True
    return False
