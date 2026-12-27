"""Response assembler for Hybrid Intelligence V1.

Assembles local responses from database results, deterministic
calculations, agricultural rules, and knowledge retrieval.
Templates are reviewed and localized for English, Telugu, and Hindi.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

ResponseLanguage = Literal["English", "Telugu", "Hindi"]


@dataclass
class LocalResponse:
    """A locally assembled response."""

    text: str
    language: ResponseLanguage
    intent: str
    sources: list[dict] = None
    confidence: str = "medium"
    data: dict = None

    def __post_init__(self):
        if self.sources is None:
            self.sources = []
        if self.data is None:
            self.data = {}


# ---------------------------------------------------------------------------
# Localized templates
# ---------------------------------------------------------------------------
# All templates are reviewed agricultural content. No external
# translation service is used. When a translation is unavailable,
# the caller should fall back to English and indicate the limitation.

_TEMPLATES: dict[str, dict[ResponseLanguage, str]] = {
    "greeting": {
        "English": "Hello! I'm FarmMate AI, your local farming assistant. I can help with crop advice, tasks, weather, and general agriculture questions in English, Telugu, or Hindi. How can I help you today?",
        "Telugu": "నమస్కారం! నేను FarmMate AI, మీ వ్యవసాయ సహాయకుడిని. పంటలు, వ్యవసాయ పనులు, వాతావరణం గురించి తెలుగు, హిందీ లేదా ఇంగ్లీషులో అడగవచ్చు. ఈరోజు మీకు ఏం సహాయం కావాలి?",
        "Hindi": "नमस्ते! मैं फार्ममेट एआई, आपका स्थानीय कृषि सहायक। मैं अंग्रेजी, तेलुगु या हिंदी में फसल सलाह, कार्य, मौसम और सामान्य कृषि प्रश्नों में मदद कर सकता हूं। मैं आपकी कैसे मदद कर सकता हूं?",
    },
    "farm_summary": {
        "English": "Here is your farm summary for {farm_name}:\n- Location: {location}\n- Soil: {soil_type}\n- Land: {land_area} {land_unit}\n- Water source: {water_source}\n- Irrigation: {irrigation_method}\n- Active crop: {crop_name} ({crop_age_days} days old)\n- Today's activities: {activities_count}\n- Pending tasks: {pending_count}\n- Completed today: {completed_count}",
        "Telugu": "మీ పొలం {farm_name} వివరాలు:\n- ప్రదేశం: {location}\n- నేల రకం: {soil_type}\n- విస్తీర్ణం: {land_area} {land_unit}\n- నీటి వనరు: {water_source}\n- నీటిపారుదల పద్ధతి: {irrigation_method}\n- సాగులో ఉన్న పంట: {crop_name}\n- నేటి పనులు: {activities_count}\n- పెండింగ్ పనులు: {pending_count}\n- నేడు పూర్తయిన పనులు: {completed_count}",
        "Hindi": "अपने खेत {farm_name} का सारांश:\n- स्थान: {location}\n- मिट्टी: {soil_type}\n- भूमि: {land_area} {land_unit}\n- जल स्रोत: {water_source}\n- सिंचाई: {irrigation_method}\n- सक्रिय फसल: {crop_name} ({crop_age_days} दिन पुरानी)\n- आज की गतिविधियाँ: {activities_count}\n- लंबित कार्य: {pending_count}\n- आज पूर्ण: {completed_count}",
    },
    "crop_age": {
        "English": "Your {crop_name} crop is {crop_age_days} days old since sowing on {sowing_date}.",
        "Telugu": "మీ {crop_name} పంటను {sowing_date}న విత్తారు. విత్తి {crop_age_days} రోజులు అయ్యాయి.",
        "Hindi": "आपकी {crop_name} फसल बुवाई की तारीख {sowing_date} से {crop_age_days} दिन पुरानी है।",
    },
    "task_information": {
        "English": "Today's tasks for {crop_name}:\n{task_list}\nPending: {pending_count}\nCompleted today: {completed_count}",
        "Telugu": "{crop_name} పంటకు నేటి పనులు:\n{task_list}\nపెండింగ్ పనులు: {pending_count}\nనేడు పూర్తయిన పనులు: {completed_count}",
        "Hindi": "{crop_name} के आज के कार्य:\n{task_list}\nलंबित: {pending_count}\nआज पूर्ण: {completed_count}",
    },
    "weather_information": {
        "English": "Current weather for your farm:\n- Condition: {condition}\n- Temperature: {temperature}°C\n- Humidity: {humidity}%\n- Rain probability: {rain_probability}%",
        "Telugu": "మీ పొలంలో ప్రస్తుత వాతావరణం:\n- పరిస్థితి: {condition}\n- ఉష్ణోగ్రత: {temperature}°C\n- గాలిలో తేమ: {humidity}%\n- వర్షం పడే అవకాశం: {rain_probability}%",
        "Hindi": "अपने खेत का वर्तमान मौसम:\n- स्थिति: {condition}\n- तापमान: {temperature}°C\n- आर्द्रता: {humidity}%\n- बारिश की संभावना: {rain_probability}%",
    },
    "irrigation_guidance": {
        "English": "Irrigation guidance for {crop_name}:\n- Check soil moisture before irrigating.\n- Water early morning or late evening to reduce evaporation.\n- Adjust based on rainfall: {rain_probability}% chance of rain today.\n- Crop age: {crop_age_days} days.\nIf unsure, consult your local agricultural extension officer.",
        "Telugu": "{crop_name} పంటకు నీరు పెట్టే ముందు నేల తేమను పరిశీలించండి. నీటి అవసరం గురించి సందేహం ఉంటే స్థానిక వ్యవసాయ అధికారిని సంప్రదించండి.",
        "Hindi": "{crop_name} के लिए सिंचाई मार्गदर्शन:\n- सिंचाई से पहले मिट्टी की नमी जांचें।\n- वाष्पीकरण कम करने के लिए सुबह या शाम को पानी दें।\n- बारिश के आधार पर समायोजित करें: आज बारिश की {rain_probability}% संभावना।\n- फसल की उम्र: {crop_age_days} दिन।\nअगर संदेह हो, तो अपने स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
    },
    "nutrient_information": {
        "English": "Nutrient guidance for {crop_name}:\n- Use balanced NPK fertilizer based on soil test results.\n- Follow product label instructions.\n- Do not exceed recommended doses.\n- Consult your local agricultural extension officer for crop-specific doses.",
        "Telugu": "{crop_name} పంటకు ఎరువులు ఎంచుకునే ముందు నేల పరీక్ష ఫలితాలను పరిశీలించండి. ఉత్పత్తి లేబుల్ సూచనలను పాటించండి. పంటకు తగిన మోతాదు కోసం స్థానిక వ్యవసాయ అధికారిని సంప్రదించండి.",
        "Hindi": "{crop_name} के लिए पोषक तत्व मार्गदर्शन:\n- मिट्टी परीक्षण के आधार पर संतुलित एनपीके खाद का उपयोग करें।\n- उत्पाद लेबल के निर्देशों का पालन करें।\n- अनुशंसित खुराक से अधिक न लें।\n- फसल-विशिष्ट खुराक के लिए स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
    },
    "disease_information": {
        "English": "Disease guidance for {crop_name}:\n- Identify symptoms carefully before treatment.\n- Do not apply pesticides without confirmation.\n- Consult your local agricultural extension officer.\nIf you describe the symptoms, I can suggest general possibilities.",
        "Telugu": "{crop_name} పంటకు చికిత్స చేసే ముందు కనిపించే లక్షణాలను నమోదు చేయండి. వ్యాధి నిర్ధారణ కాకుండా మందులు వాడకండి. స్థానిక వ్యవసాయ అధికారిని సంప్రదించండి.",
        "Hindi": "{crop_name} के लिए रोग मार्गदर्शन:\n- उपचार से पहले लक्षणों की सावधानीपूर्वक पहचान करें।\n- पुष्टि के बिना कीटनाशक न लगाएं।\n- स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।\nअगर आप लक्षण बताते हैं, तो मैं सामान्य संभावनाएं बता सकता हूं।",
    },
    "pest_information": {
        "English": "Pest guidance for {crop_name}:\n- Identify the pest before applying any control.\n- Prefer integrated pest management.\n- Consult your local agricultural extension officer.\nDescribe the pest or damage for more specific guidance.",
        "Telugu": "{crop_name} పంటలో నివారణ చర్యలు చేపట్టే ముందు పురుగును గుర్తించండి. సమగ్ర సస్యరక్షణ పద్ధతుల కోసం స్థానిక వ్యవసాయ అధికారిని సంప్రదించండి.",
        "Hindi": "{crop_name} के लिए कीट मार्गदर्शन:\n- किसी भी नियंत्रण से पहले कीट की पहचान करें।\n- एकीकृत कीट प्रबंधन को प्राथमिकता दें।\n- स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।\nकीट या नुकसान का वर्णन करने पर अधिक विशिष्ट मार्गदर्शन दिया जा सकता है।",
    },
    "general_agricultural_knowledge": {
        "English": "Here is general agricultural guidance:\n{knowledge_content}\n\nSource: {source_name}\nThis information is from verified agricultural sources. For crop-specific advice, consult your local agricultural extension officer.",
        "Telugu": "ధృవీకరించిన వ్యవసాయ సమాచారం:\n{knowledge_content}\n\nమూలం: {source_name}\nమీ పొలానికి ప్రత్యేక సూచనల కోసం స్థానిక వ్యవసాయ అధికారిని సంప్రదించండి.",
        "Hindi": "सामान्य कृषि मार्गदर्शन:\n{knowledge_content}\n\nस्रोत: {source_name}\nयह जानकारी सत्यापित कृषि स्रोतों से है। फसल-विशिष्ट सलाह के लिए स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
    },
    "unsupported": {
        "English": "I'm sorry, I don't have enough information to answer that question reliably. You can ask me about your farm summary, crop details, tasks, weather, irrigation, nutrients, diseases, pests, or general agriculture. What would you like to know?",
        "Telugu": "ఈ ప్రశ్నకు నమ్మదగిన సమాధానం ఇవ్వడానికి తగిన సమాచారం లేదు. మీ పొలం, పంటలు, పనులు లేదా వాతావరణం గురించి అడగవచ్చు.",
        "Hindi": "क्षमा करें, मेरे पास उस प्रश्न का विश्वसनीय उत्तर देने के लिए पर्याप्त जानकारी नहीं है। आप मुझसे फार्म सारांश, फसल विवरण, कार्य, मौसम, सिंचाई, पोषक तत्व, रोग, कीट या सामान्य कृषि के बारे में पूछ सकते हैं। आप क्या जानना चाहते हैं?",
    },
    "insufficient_knowledge": {
        "English": "I don't have verified information about {topic} for {crop} in {language}. Please consult your local agricultural extension officer for accurate guidance.",
        "Telugu": "ఈ ప్రశ్నకు సరిపోయే ధృవీకరించిన సమాచారం అందుబాటులో లేదు. సరైన మార్గదర్శకత్వం కోసం స్థానిక వ్యవసాయ అధికారిని సంప్రదించండి.",
        "Hindi": "इस प्रश्न के लिए उपयुक्त सत्यापित जानकारी उपलब्ध नहीं है। सही मार्गदर्शन के लिए स्थानीय कृषि विस्तार अधिकारी से संपर्क करें।",
    },
    "english_fallback": {
        "Telugu": "ఈ విషయంపై ధృవీకరించిన తెలుగు సమాచారం లేదు. ఇంగ్లీషులో అందుబాటులో ఉన్న సమాచారం:",
        "Hindi": "इस विषय पर सत्यापित हिंदी जानकारी उपलब्ध नहीं है। उपलब्ध अंग्रेज़ी सामग्री:",
    },
    "weather_unavailable": {
        "English": "Current weather information for your farm is unavailable.",
        "Telugu": "మీ పొలానికి ప్రస్తుత వాతావరణ సమాచారం అందుబాటులో లేదు.",
        "Hindi": "आपके खेत की वर्तमान मौसम जानकारी उपलब्ध नहीं है।",
    },
    "crop_age_unavailable": {
        "English": "I can't calculate crop age without an active crop, sowing date and farm-local date.",
        "Telugu": "సాగులో ఉన్న పంట, విత్తిన తేదీ, పొలం ఉన్న ప్రదేశంలో నేటి తేదీ తెలిస్తేనే పంట వయసును లెక్కించగలను.",
        "Hindi": "फसल की उम्र बताने के लिए सक्रिय फसल, बुवाई की तारीख और खेत की स्थानीय तारीख चाहिए।",
    },
}


def _get(template_key: str, language: ResponseLanguage) -> str:
    """Get a localized template, falling back to English."""
    templates = _TEMPLATES.get(template_key, {})
    return templates.get(language, templates.get("English", ""))


def _format_list(items: list[str], language: ResponseLanguage) -> str:
    """Format a list of items for display."""
    if not items:
        connector = {"English": "None.", "Telugu": "ఏమీ లేదు.", "Hindi": "कोई नहीं।"}
        return connector.get(language, connector["English"])
    lines = [f"- {item}" for item in items]
    return "\n".join(lines)


class ResponseAssembler:
    """Assembles local responses from structured data and knowledge."""

    def __init__(self, language: ResponseLanguage = "English"):
        self.language = language

    @property
    def _unknown(self) -> str:
        return {"English": "Unknown", "Telugu": "తెలియదు", "Hindi": "अज्ञात"}[self.language]

    def greeting(self) -> LocalResponse:
        return LocalResponse(
            text=_get("greeting", self.language),
            language=self.language,
            intent="greeting",
            confidence="high",
        )

    def farm_summary(self, ctx) -> LocalResponse:
        activities_count = len(ctx.today_activities)
        pending_count = len(ctx.pending_tasks)
        text = _get("farm_summary", self.language).format(
            farm_name=ctx.farm_name or self._unknown,
            location=ctx.location or self._unknown,
            soil_type=ctx.soil_type or self._unknown,
            land_area=ctx.land_area or 0,
            land_unit=ctx.land_unit or "acres",
            water_source=ctx.water_source or self._unknown,
            irrigation_method=ctx.irrigation_method or self._unknown,
            crop_name=ctx.crop_name or self._unknown,
            crop_age_days=ctx.crop_age_days,
            activities_count=activities_count,
            pending_count=pending_count,
            completed_count=ctx.completed_tasks_today,
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="farm_summary",
            confidence="high",
            data={
                "farm_name": ctx.farm_name,
                "crop_name": ctx.crop_name,
                "crop_age_days": ctx.crop_age_days,
                "pending_tasks": pending_count,
            },
        )

    def crop_age(self, ctx) -> LocalResponse:
        if not ctx.crop_name or not ctx.sowing_date or ctx.today is None:
            return LocalResponse(
                text=_get("crop_age_unavailable", self.language),
                language=self.language, intent="crop_age", confidence="insufficient",
            )
        text = _get("crop_age", self.language).format(
            crop_name=ctx.crop_name or self._unknown,
            crop_age_days=ctx.crop_age_days,
            sowing_date=ctx.sowing_date or "Unknown",
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="crop_age",
            confidence="high",
            data={"crop_name": ctx.crop_name, "crop_age_days": ctx.crop_age_days},
        )

    def task_information(self, ctx) -> LocalResponse:
        task_list = _format_list(ctx.pending_tasks, self.language)
        text = _get("task_information", self.language).format(
            crop_name=ctx.crop_name or "Unknown",
            task_list=task_list,
            pending_count=len(ctx.pending_tasks),
            completed_count=ctx.completed_tasks_today,
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="task_information",
            confidence="high",
            data={"pending_tasks": ctx.pending_tasks},
        )

    def weather_information(self, ctx) -> LocalResponse:
        if ctx.temperature is None or not ctx.weather_condition:
            return LocalResponse(
                text=_get("weather_unavailable", self.language),
                language=self.language, intent="weather_information",
                confidence="insufficient",
            )
        text = _get("weather_information", self.language).format(
            condition=ctx.weather_condition or "Unknown",
            temperature=ctx.temperature,
            humidity=ctx.humidity if ctx.humidity is not None else "—",
            rain_probability=ctx.rain_probability if ctx.rain_probability is not None else "—",
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="weather_information",
            confidence="high",
            data={
                "condition": ctx.weather_condition,
                "temperature": ctx.temperature,
                "humidity": ctx.humidity,
                "rain_probability": ctx.rain_probability,
            },
        )

    def irrigation_guidance(self, ctx) -> LocalResponse:
        text = _get("irrigation_guidance", self.language).format(
            crop_name=ctx.crop_name or "Unknown",
            rain_probability=ctx.rain_probability or 0,
            crop_age_days=ctx.crop_age_days,
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="irrigation_guidance",
            confidence="medium",
        )

    def nutrient_information(self, ctx) -> LocalResponse:
        text = _get("nutrient_information", self.language).format(
            crop_name=ctx.crop_name or "Unknown",
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="nutrient_information",
            confidence="medium",
        )

    def disease_information(self, ctx) -> LocalResponse:
        text = _get("disease_information", self.language).format(
            crop_name=ctx.crop_name or "Unknown",
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="disease_information",
            confidence="medium",
        )

    def pest_information(self, ctx) -> LocalResponse:
        text = _get("pest_information", self.language).format(
            crop_name=ctx.crop_name or "Unknown",
        )
        return LocalResponse(
            text=text,
            language=self.language,
            intent="pest_information",
            confidence="medium",
        )

    def knowledge_response(
        self,
        results: list,
        query: str,
    ) -> LocalResponse:
        """Assemble a response from knowledge retrieval results."""
        results = [
            item for item in results
            if not item.is_draft and item.verification_status == "verified"
            and item.confidence in ("high", "medium")
        ]
        if not results:
            text = _get("insufficient_knowledge", self.language).format(
                topic=query,
                crop="your crop",
                language=self.language,
            )
            return LocalResponse(
                text=text,
                language=self.language,
                intent="general_agricultural_knowledge",
                confidence="insufficient",
            )

        # Use the best result
        best = results[0]
        sources = [
            {
                "title": best.title,
                "source": best.source_name,
                "url": best.source_url,
                "verification_status": best.verification_status,
            }
        ]
        text = _get("general_agricultural_knowledge", self.language).format(
            knowledge_content=best.content,
            source_name=best.source_name or "Verified agricultural source",
        )
        if self.language != "English" and best.language == "en":
            text = f'{_get("english_fallback", self.language)}\n\n{text}'
        return LocalResponse(
            text=text,
            language=self.language,
            intent="general_agricultural_knowledge",
            confidence=best.confidence,
            sources=sources,
            data={"article_id": str(best.article_id)},
        )

    def unsupported(self) -> LocalResponse:
        return LocalResponse(
            text=_get("unsupported", self.language),
            language=self.language,
            intent="unsupported",
            confidence="high",
        )
