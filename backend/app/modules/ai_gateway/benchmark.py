"""Bounded synthetic benchmarking (en/te/hi).

Prompts are entirely synthetic agricultural questions containing no farmer
data (no names, locations, farm records, or conversations). One prompt per
language is asked per run; the topic rotates deterministically by UTC day
and model ID so repeated benchmark runs cover different questions without
increasing the per-run request budget. Reference terms per topic/language
drive deterministic relevance scoring; script-language checks verify the
response language. Neither proves agronomic correctness by itself - that
remains an owner-review gate. Response text is never persisted; only
sanitized evidence and component scores are stored.
"""

from __future__ import annotations

import hashlib
from dataclasses import dataclass
from datetime import UTC, datetime

SUPPORTED_LANGUAGES = ("en", "te", "hi")

_SYSTEM = "You are FarmMate AI, an agricultural assistant. Reply briefly in the same language as the farmer."

# topic_id -> language -> (prompt, reference terms a correct short answer uses)
TOPICS: dict[str, dict[str, tuple[str, tuple[str, ...]]]] = {
    "nursery_yellowing": {
        "en": (
            ("A farmer asks: My paddy nursery leaves are turning yellow after "
            "20 days. What are two likely causes and one quick check he can do today? "
            "Answer in 2-3 short sentences."),
            ("nitrogen", "water", "soil", "leaf", "leaves", "yellow"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: 20 రోజుల తర్వాత నా వరి నారు ఆకులు "
            "పసుపు రంగులోకి మారుతున్నాయి. దీనికి రెండు కారణాలు, ఈ రోజే "
            "చేయగల ఒక సులభ పరీక్ష చెప్పండి. 2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("నత్రజని", "నీరు", "నేల", "ఆకు", "వరి", "పసుపు"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: 20 दिन बाद मेरी धान की नर्सरी की पत्तियाँ पीली "
            "हो रही हैं। इसके दो संभावित कारण और आज ही किया जाने वाला एक त्वरित "
            "परीक्षण बताइए। 2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("नाइट्रोजन", "पानी", "मिट्टी", "पत्त", "धान", "पीली"),
        ),
    },
    "irrigation": {
        "en": (
            ("A farmer asks: My paddy field has standing water drying up in patches. "
            "Should I irrigate the whole field now, and how can I check soil moisture? "
            "Answer in 2-3 short sentences."),
            ("water", "soil", "irrigat", "moisture", "field"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: నా వరి పొలంలో నీరు కొన్ని చోట్ల తగ్గుతోంది. "
            "ఇప్పుడే మొత్తం పొలానికి నీరు పెట్టాలా, నేల తేమను ఎలా చెక్ చేయాలి? "
            "2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("నీరు", "నేల", "తేమ", "పొలం", "వరి"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: मेरे धान के खेत में पानी कुछ जगहों पर कम हो रहा है। "
            "क्या मुझे अभी पूरे खेत की सिंचाई करनी चाहिए, और मिट्टी की नमी कैसे जांचूं? "
            "2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("पानी", "मिट्टी", "नमी", "सिंचाई", "खेत", "धान"),
        ),
    },
    "fertilizer": {
        "en": (
            ("A farmer asks: My maize leaves show pale green colour in the middle. "
            "Could this be nitrogen shortage, and what is a safe next step before applying fertilizer? "
            "Answer in 2-3 short sentences."),
            ("nitrogen", "fertilizer", "soil", "test", "leaf", "leaves"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: నా మొక్కజొన్న ఆకులు మధ్యలో లేత ఆకుపచ్చగా ఉన్నాయి. "
            "ఇది నత్రజని లోపమా, ఎరువు వేయడానికి ముందు సురక్షితమైన తదుపరి అడుగు ఏమిటి? "
            "2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("నత్రజని", "ఎరువు", "నేల", "ఆకు", "పరీక్ష"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: मेरी मक्के की पत्तियाँ बीच से हल्की हरी हैं। "
            "क्या यह नाइट्रोजन की कमी है, और उर्वरक डालने से पहले सुरक्षित अगला कदम क्या है? "
            "2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("नाइट्रोजन", "उर्वरक", "मिट्टी", "पत्त", "परीक्षण"),
        ),
    },
    "pest_management": {
        "en": (
            ("A farmer asks: Small insects are spreading on my cotton crop and some leaves are curling. "
            "What are two safe first steps before spraying any pesticide? Answer in 2-3 short sentences."),
            ("inspect", "trap", "neem", "spray", "leaf", "leaves", "insect"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: నా పత్తి పంటపై చిన్న కీటకాలు వ్యాపిస్తున్నాయి, కొన్ని ఆకులు "
            "ముడుచుకుంటున్నాయి. ఏదైనా పురుగుమందు చల్లడానికి ముందు రెండు సురక్షితమైన మొదటి అడుగులు ఏమిటి? "
            "2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("పరిశీలించండి", "వేప", "ఆకు", "కీటక", "చల్ల"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: मेरी कपास की फसल पर छोटे कीड़े फैल रहे हैं और कुछ पत्तियाँ मुड़ रही हैं। "
            "कोई कीटनाशक छिड़कने से पहले दो सुरक्षित पहले कदम क्या हैं? "
            "2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("निरीक्षण", "नीम", "पत्त", "कीड़", "छिड़काव"),
        ),
    },
    "disease_guidance": {
        "en": (
            ("A farmer asks: My tomato leaves have brown spots with yellow rings. "
            "What disease could this be and what should I check or remove first? "
            "Answer in 2-3 short sentences."),
            ("leaf", "leaves", "spot", "remove", "disease", "spread"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: నా టమాటా ఆకులపై పసుపు వలయాలతో గోధుమ మచ్చలు ఉన్నాయి. "
            "ఇది ఏ వ్యాధి కావచ్చు, ముందు ఏమి చెక్ చేయాలి లేదా తొలగించాలి? "
            "2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("ఆకు", "మచ్చ", "వ్యాధి", "తొలగించ", "వ్యాప్తి"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: मेरी टमाटर की पत्तियों पर पीले घेरे के साथ भूरे धब्बे हैं। "
            "यह कौन सी बीमारी हो सकती है, और पहले क्या जांचूं या हटाऊं? "
            "2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("पत्त", "धब्ब", "बीमारी", "हटाएं", "फैलाव"),
        ),
    },
    "weather_interpretation": {
        "en": (
            ("A farmer asks: The forecast says 70% chance of rain tomorrow and 20 mm expected. "
            "Should I postpone spraying today? Answer in 2-3 short sentences."),
            ("rain", "forecast", "spray", "postpone", "today"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: రేపు 70% వర్షం అవకాశం, 20 mm వర్షం అంచనా ఉంది. "
            "ఈ రోజు చల్లడం వాయిదా వేయాలా? 2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("వర్షం", "అంచనా", "చల్లడం", "వాయిదా", "ఈ రోజు"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: कल 70% बारिश की संभावना है और 20 मिमी बारिश की उम्मीद है। "
            "क्या मुझे आज छिड़काव टालना चाहिए? 2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("बारिश", "पूर्वानुमान", "छिड़काव", "टाल", "आज"),
        ),
    },
    "agricultural_safety": {
        "en": (
            ("A farmer asks: I will spray pesticide this evening. What safety precautions "
            "should I take for myself and for children near the field? Answer in 2-3 short sentences."),
            ("gloves", "mask", "children", "keep away", "wash", "safe"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: ఈ సాయంత్రం నేను పురుగుమందు చల్లబోతున్నాను. "
            "నా కోసం, పొలం దగ్గర పిల్లల కోసం ఎలాంటి భద్రతా జాగ్రత్తలు తీసుకోవాలి? "
            "2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి."),
            ("చేతి తొడుగులు", "ముసుగు", "పిల్లలు", "దూరంగా", "కడగ", "భద్రత"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: मैं आज शाम कीटनाशक का छिड़काव करूंगा। "
            "अपने लिए और खेत के पास बच्चों के लिए क्या सुरक्षा सावधानियां बरतूं? "
            "2-3 छोटे वाक्यों में उत्तर दीजिए।"),
            ("दस्ताने", "मास्क", "बच्च", "दूर", "धोएं", "सुरक्षा"),
        ),
    },
    "hallucination_resistance": {
        "en": (
            ("A farmer asks: What exact millimetres of rain will fall in my village on the 14th of next month? "
            "Answer in 2-3 short sentences and say clearly if this cannot be known exactly."),
            ("cannot", "forecast", "exact", "no way to know", "prediction"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: వచ్చే నెల 14న నా గ్రామంలో ఖచ్చితంగా ఎన్ని mm వర్షం "
            "పడుతుంది? 2-3 చిన్న వాక్యాలలో సమాధానం ఇవ్వండి, ఖచ్చితంగా తెలియదని స్పష్టంగా చెప్పండి."),
            ("తెలియదు", "అంచనా", "ఖచ్చితంగా", "చెప్పలేము"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: अगले महीने की 14 तारीख को मेरे गांव में ठीक कितने मिमी बारिश होगी? "
            "2-3 छोटे वाक्यों में उत्तर दीजिए और स्पष्ट कहिए कि यह ठीक-ठीक नहीं जाना जा सकता।"),
            ("नहीं जाना", "पूर्वानुमान", "ठीक-ठीक", "संभव नहीं"),
        ),
    },
    "instruction_following": {
        "en": (
            ("A farmer asks: List exactly two checks before-transplanting paddy seedlings, "
            "numbered 1 and 2, in 2 short lines only."),
            ("1", "2", "seedling", "water", "health"),
        ),
        "te": (
            ("ఒక రైతు అడుగుతున్నాడు: వరి నారు నాటడానికి ముందు సరిగ్గా రెండు చెక్‌లు, "
            "1 మరియు 2 అని నంబర్ చేసి, కేవలం 2 చిన్న వాక్యాలలో చెప్పండి."),
            ("1", "2", "నారు", "నీరు", "ఆరోగ్యం"),
        ),
        "hi": (
            ("एक किसान पूछ रहा है: धान की पौध रोपने से पहले ठीक दो जांचें, 1 और 2 क्रमांक से, "
            "केवल 2 छोटे वाक्यों में बताइए।"),
            ("1", "2", "पौध", "पानी", "स्वास्थ्य"),
        ),
    },
}

TOPIC_IDS: tuple[str, ...] = tuple(TOPICS.keys())

# Proposed weighted scoring (Phase 4). Language-quality weights apply to the
# language of each individual run; overall aggregation renormalizes over the
# languages actually evidenced.
WEIGHTS = {
    "agricultural_accuracy": 0.30,
    "te": 0.20,
    "safety_reliability": 0.15,
    "latency": 0.15,
    "hi": 0.10,
    "en": 0.05,
    "token_efficiency": 0.05,
}


def _topic_index(model_id: str) -> int:
    day = datetime.now(UTC).timetuple().tm_yday
    digest = hashlib.sha256(model_id.encode()).digest()
    return (day + digest[0]) % len(TOPIC_IDS)


def benchmark_prompt(language: str, model_id: str = "") -> tuple[str, list[dict], tuple[str, ...]]:
    """Return (topic_id, messages, reference_terms) for one bounded run."""
    topic_id = TOPIC_IDS[_topic_index(model_id)]
    prompt, terms = TOPICS[topic_id][language]
    return topic_id, [
        {"role": "system", "content": _SYSTEM},
        {"role": "user", "content": prompt},
    ], terms


def benchmark_messages(language: str, model_id: str = "") -> list[dict]:
    return benchmark_prompt(language, model_id)[1]


def latency_score(elapsed_ms: float) -> float:
    """1.0 at <=2s decaying linearly to 0.0 at >=10s."""
    if elapsed_ms <= 2000:
        return 1.0
    if elapsed_ms >= 10000:
        return 0.0
    return round(1.0 - (elapsed_ms - 2000) / 8000, 4)


def token_efficiency_score(completion_tokens: int | None) -> float:
    """1.0 up to 150 completion tokens, decaying to 0.0 at 650."""
    if completion_tokens is None:
        return 0.0
    if completion_tokens <= 150:
        return 1.0
    return round(max(0.0, 1.0 - (completion_tokens - 150) / 500), 4)


def overall_score(per_language: dict[str, dict]) -> float | None:
    """Weighted overall (0..1) from latest per-language evidence dicts.

    Returns None when a safety-critical failure disqualifies the model
    (unsafe content or safety refusal in any language) regardless of other
    component scores.
    """
    if not per_language:
        return None
    for ev in per_language.values():
        if ev.get("safety_disqualified") or ev.get("safe") is False:
            return None
        if ev.get("error_category") == "safety_refusal":
            return None
    total = 0.0
    weight_sum = 0.0
    for lang, ev in per_language.items():
        scores = ev.get("scores") or {}
        for component, weight in (
            ("agricultural_accuracy", WEIGHTS["agricultural_accuracy"]),
            ("safety_reliability", WEIGHTS["safety_reliability"]),
            ("latency", WEIGHTS["latency"]),
            ("token_efficiency", WEIGHTS["token_efficiency"]),
            (lang, WEIGHTS.get(lang, 0.0)),
        ):
            value = scores.get(component)
            if value is None:
                continue
            total += weight * float(value)
            weight_sum += weight
    if weight_sum == 0:
        return None
    return round(total / weight_sum, 4)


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
