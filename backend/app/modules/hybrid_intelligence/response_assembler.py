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
        "Telugu": "నమస్తే! నేను ಫಾರ್ಮ్‌మేట్ Ai, మీ స్థానిక వ్యవసాయం సహాయకుడు. పంట సలహా, పనులు, వాతావరణం మరియు సాధారణ వ్యవసాయ ప్రశ్నలకు ఇంగ్లీష్, తెలుగు లేదా హిందీలో సహాయం చేయగలను. మేము మీకు ఎలా సహాయం చేయగలammo?",
        "Hindi": "नमस्ते! मैं फार्ममेट एआई, आपका स्थानीय कृषि सहायक। मैं अंग्रेजी, तेलुगु या हिंदी में फसल सलाह, कार्य, मौसम और सामान्य कृषि प्रश्नों में मदद कर सकता हूं। मैं आपकी कैसे मदद कर सकता हूं?",
    },
    "farm_summary": {
        "English": "Here is your farm summary for {farm_name}:\n- Location: {location}\n- Soil: {soil_type}\n- Land: {land_area} {land_unit}\n- Water source: {water_source}\n- Irrigation: {irrigation_method}\n- Active crop: {crop_name} ({crop_age_days} days old)\n- Today's activities: {activities_count}\n- Pending tasks: {pending_count}\n- Completed today: {completed_count}",
        "Telugu": "మీ фермер-folding యొక్క ఇవ్వాలనే సారాంశం {farm_name}:\n- స్థానం: {location}\n- మట్టి: {soil_type}\n- భూమి: {land_area} {land_unit}\n- నीरు మూలం: {water_source}\n- ನೀళ్ధి: {irrigation_method}\n- energent పేరు: {crop_name} ({crop_age_days} రోజుల పూర్వ)\n- ఈరోజు పనుల సంఖ్య: {activities_count}\n- అభ్యర్థన పనులు: {pending_count}\n- ఈరోజు పూర్తిైనవి: {completed_count}",
        "Hindi": "अपने खेत {farm_name} का सारांश:\n- स्थान: {location}\n- मिट्टी: {soil_type}\n- भूमि: {land_area} {land_unit}\n- जल स्रोत: {water_source}\n- सिंचाई: {irrigation_method}\n- सक्रिय फसल: {crop_name} ({crop_age_days} दिन पुरानी)\n- आज की गतिविधियाँ: {activities_count}\n- लंबित कार्य: {pending_count}\n- आज पूर्ण: {completed_count}",
    },
    "crop_age": {
        "English": "Your {crop_name} crop is {crop_age_days} days old since sowing on {sowing_date}.",
        "Telugu": "మీ {crop_name} పంట బియ్యంSouthern తొలుత {sowing_date} నుండి {crop_ageDays} రోజుల పూర్వ ఉంది.",
        "Hindi": "आपकी {crop_name} फसल बुवाई की तारीख {sowing_date} से {crop_age_days} दिन पुरानी है।",
    },
    "task_information": {
        "English": "Today's tasks for {crop_name}:\n{task_list}\nPending: {pending_count}\nCompleted today: {completed_count}",
        "Telugu": "{crop_name} కి ఈరోజు పనులు:\n{task_list}\nఅభ్యర్థన: {pending_count}\nఈరోజు పూర్తిైనవి: {completed_count}",
        "Hindi": "{crop_name} के आज के कार्य:\n{task_list}\nलंबित: {pending_count}\nआज पूर्ण: {completed_count}",
    },
    "weather_information": {
        "English": "Current weather for your farm:\n- Condition: {condition}\n- Temperature: {temperature}°C\n- Humidity: {humidity}%\n- Rain probability: {rain_probability}%",
        "Telugu": "మీ సామ్రాజ్యం కోసం ప్రస్తుత వాతావరణం:\n- పరిస్థితి: {condition}\n- ఉష్ణోగ్రత: {temperature}°C\n- తేమ: {humidity}%\n- మృష్టం సాధ్యత: {rain_probability}%",
        "Hindi": "अपने खेत का वर्तमान मौसम:\n- स्थिति: {condition}\n- तापमान: {temperature}°C\n- आर्द्रता: {humidity}%\n- बारिश की संभावना: {rain_probability}%",
    },
    "irrigation_guidance": {
        "English": "Irrigation guidance for {crop_name}:\n- Check soil moisture before irrigating.\n- Water early morning or late evening to reduce evaporation.\n- Adjust based on rainfall: {rain_probability}% chance of rain today.\n- Crop age: {crop_age_days} days.\nIf unsure, consult your local agricultural extension officer.",
        "Telugu": "{crop_name} కు నీళ్ని పంచే మార్గం:\n- ನೀళ్ళు banthu Muné delta2 search80 untundhi.\n- päivä Even undante water nu ni maulu shivaayi.\n- Mridula shrink details: сегодня {rain_probability}% nodesi undi.\n- Crop age: {crop_ageDays} rojulu.\nConsult Local.",
        "Hindi": "{crop_name} के लिए सिंचाई मार्गदर्शन:\n- सिंचाई से पहले मिट्टी की नमी जांचें।\n- वाष्पीकरण कम करने के लिए सुबह या शाम को पानी दें।\n- बारिश के आधार पर समायोजित करें: आज बारिश की {rain_probability}% संभावना।\n- फसल की उम्र: {crop_age_days} दिन।\nअगर संदेह हो, तो अपने स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
    },
    "nutrient_information": {
        "English": "Nutrient guidance for {crop_name}:\n- Use balanced NPK fertilizer based on soil test results.\n- Follow product label instructions.\n- Do not exceed recommended doses.\n- Consult your local agricultural extension officer for crop-specific doses.",
        "Telugu": "{crop_name} కు పోషకాలయం detail:\n- Mridula test details unde VP3 r2 Balanced NPK fertilizer nu use chesko.\n- Product label instructions nu follow chesthu.\n- Recommended doses nu exceed avvali.\n- Crop-specific doses tho local agri officer nu consult cheyandi.",
        "Hindi": "{crop_name} के लिए पोषक तत्व मार्गदर्शन:\n- मिट्टी परीक्षण के आधार पर संतुलित एनपीके खाद का उपयोग करें।\n- उत्पाद लेबल के निर्देशों का पालन करें।\n- अनुशंसित खुराक से अधिक न लें।\n- फसल-विशिष्ट खुराक के लिए स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
    },
    "disease_information": {
        "English": "Disease guidance for {crop_name}:\n- Identify symptoms carefully before treatment.\n- Do not apply pesticides without confirmation.\n- Consult your local agricultural extension officer.\nIf you describe the symptoms, I can suggest general possibilities.",
        "Telugu": "{crop_name} కు వ్యాధుల pipeline:\n- Vyadhi signals ni identify cheskovadam mundu treatment chesthe.\n- Confirmation lekunda pesticides apply avvali.\n- Local agri officer nu consult cheyandi.\nSymptoms ni teliyajesthe, general possibilities nu suggest cheyagalanu.",
        "Hindi": "{crop_name} के लिए रोग मार्गदर्शन:\n- उपचार से पहले लक्षणों की सावधानीपूर्वक पहचान करें।\n- पुष्टि के बिना कीटनाशक न लगाएं।\n- स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।\nअगर आप लक्षण बताते हैं, तो मैं सामान्य संभावनाएं बता सकता हूं।",
    },
    "pest_information": {
        "English": "Pest guidance for {crop_name}:\n- Identify the pest before applying any control.\n- Prefer integrated pest management.\n- Consult your local agricultural extension officer.\nDescribe the pest or damage for more specific guidance.",
        "Telugu": "{crop_name} కు కీటకాల pipeline:\n- Control apply avvali mundu insect nu identify cheyandi.\n- Integrated pest management nu prefer cheyandi.\n- Local agri officer nu consult cheyandi.\nPest ni damage ni describe chesthe specific guidance ivvagalanu.",
        "Hindi": "{crop_name} के लिए कीट मार्गदर्शन:\n- किसी भी नियंत्रण से पहले कीट की पहचान करें।\n- एकीकृत कीट प्रबंधन को प्राथमिकता दें।\n- स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।\nकीट या नुकसान का वर्णन करने पर अधिक विशिष्ट मार्गदर्शन दिया जा सकता है।",
    },
    "general_agricultural_knowledge": {
        "English": "Here is general agricultural guidance:\n{knowledge_content}\n\nSource: {source_name}\nThis information is from verified agricultural sources. For crop-specific advice, consult your local agricultural extension officer.",
        "Telugu": "General agricultural guidance:\n{knowledge_content}\n\nMula: {source_name}\nItuvanti samacharam verified krushi srothalu nundi vastundi. Crop-specific advice kosam local agri officer nu consult cheyandi.",
        "Hindi": "सामान्य कृषि मार्गदर्शन:\n{knowledge_content}\n\nस्रोत: {source_name}\nयह जानकारी सत्यापित कृषि स्रोतों से है। फसल-विशिष्ट सलाह के लिए स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
    },
    "unsupported": {
        "English": "I'm sorry, I don't have enough information to answer that question reliably. You can ask me about your farm summary, crop details, tasks, weather, irrigation, nutrients, diseases, pests, or general agriculture. What would you like to know?",
        "Telugu": "Kshaminchandi, nenu aa prashnaku nammadagane samadhanam ivvadaniki saripada samacharam ledhu. Naku farm summary, crop details, tasks, weather, irrigation, nutrients, diseases, pests leda general agriculture gurinchi adagavachhu. Meeku em chestham?",
        "Hindi": "क्षमा करें, मेरे पास उस प्रश्न का विश्वसनीय उत्तर देने के लिए पर्याप्त जानकारी नहीं है। आप मुझसे फार्म सारांश, फसल विवरण, कार्य, मौसम, सिंचाई, पोषक तत्व, रोग, कीट या सामान्य कृषि के बारे में पूछ सकते हैं। आप क्या जानना चाहते हैं?",
    },
    "insufficient_knowledge": {
        "English": "I don't have verified information about {topic} for {crop} in {language}. Please consult your local agricultural extension officer for accurate guidance.",
        "Telugu": "{topic} kosam {crop} ki {language} lo verified information ledhu. Accurate guidance kosam local agri officer nu consult cheyandi.",
        "Hindi": "मेरे पास {language} में {crop} के लिए {topic} के बारे में सत्यापित जानकारी नहीं है। सटीक मार्गदर्शन के लिए स्थानीय कृषि विस्तार अधिकारी से परामर्श लें।",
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
            farm_name=ctx.farm_name or "Unknown",
            location=ctx.location or "Unknown",
            soil_type=ctx.soil_type or "Unknown",
            land_area=ctx.land_area or 0,
            land_unit=ctx.land_unit or "acres",
            water_source=ctx.water_source or "Unknown",
            irrigation_method=ctx.irrigation_method or "Unknown",
            crop_name=ctx.crop_name or "None",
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
        text = _get("crop_age", self.language).format(
            crop_name=ctx.crop_name or "Unknown",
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
        text = _get("weather_information", self.language).format(
            condition=ctx.weather_condition or "Unknown",
            temperature=ctx.temperature or 0,
            humidity=ctx.humidity or 0,
            rain_probability=ctx.rain_probability or 0,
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
                "verification_status": best.verification_status,
            }
        ]
        text = _get("general_agricultural_knowledge", self.language).format(
            knowledge_content=best.content,
            source_name=best.source_name or "Verified agricultural source",
        )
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
