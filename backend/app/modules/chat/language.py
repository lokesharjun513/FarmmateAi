import re
from typing import Literal

Language = Literal["English", "Telugu", "Hindi"]

_LANGUAGES: dict[str, Language] = {
    "english": "English", "en": "English", "en-in": "English",
    "telugu": "Telugu", "te": "Telugu", "te-in": "Telugu",
    "hindi": "Hindi", "hi": "Hindi", "hi-in": "Hindi",
    "తెలుగు": "Telugu", "हिंदी": "Hindi", "हिन्दी": "Hindi",
    "तेलुगु": "Telugu", "हिंदी भाषा": "Hindi", "హిందీ": "Hindi",
    "अंग्रेजी": "English", "अंग्रेज़ी": "English", "ఇంగ్లీషు": "English",
}


def normalize_language(value: str | None) -> Language | None:
    return _LANGUAGES.get((value or "").strip().lower().replace("_", "-"))


# Only this turn can override the selection. A language *mention* (e.g.
# "What is a Hindi name for rice?") is not a request to change languages.
_REQUEST = re.compile(
    r"(?:\b(?:reply|respond|answer|explain|write|say|speak|tell me|translate)"
    r"(?:\s+(?:it|this|that|me|only|please|briefly|the answer))*\s+(?:in|into)"
    r"|\b(?:use|switch to|language:)|(?:^|[.!?,;]\s*)in)\s+"
    r"(?P<english>english|telugu|hindi)\b"
    r"|(?P<devanagari>हिंदी|हिन्दी|तेलुगु|अंग्रेजी|अंग्रेज़ी)\s*में"
    r"|(?P<telugu>తెలుగు|హిందీ|ఇంగ్లీషు)\s*లో"
    r"|(?:^|[.!?,;]\s*)(?P<short>english|hindi|telugu)(?:\s+(?:only|please))?[.!?\s]*$",
    re.IGNORECASE,
)


def response_language(question: str, preference: str | None) -> Language:
    language = normalize_language(preference) or "English"
    for match in _REQUEST.finditer(question.strip()):
        if re.search(r"(?:do not|don't|never|not)\s+$", question.strip()[:match.start()], re.I):
            continue
        language = normalize_language(match[match.lastgroup]) or language
    return language
