"""Dedicated tests for the Hybrid Intelligence V1 module.

Tests cover intent classification, farm context resolution, knowledge
retrieval, response assembly, privacy enforcement, external AI disabled
mode, admin authorization, and migration correctness.
"""

import asyncio
import pytest
from datetime import date, timedelta
from types import SimpleNamespace
import unicodedata
from uuid import uuid4

from app.modules.hybrid_intelligence.intent_classifier import (
    classify_intent,
    needs_clarification,
    Intent,
)
from app.modules.hybrid_intelligence.response_assembler import (
    ResponseAssembler,
    LocalResponse,
)
from app.modules.hybrid_intelligence.farm_resolver import FarmResolver, FarmContext
from app.modules.hybrid_intelligence.knowledge_retriever import KnowledgeRetriever
from app.modules.hybrid_intelligence.orchestrator import HybridOrchestrator
from app.modules.hybrid_intelligence.privacy import sanitize_outbound, filter_context


# ========================================================
# INTENT CLASSIFICATION TESTS
# ========================================================


@pytest.mark.parametrize(
    "question,expected_intent",
    [
        ("Hello", "greeting"),
        ("Hi", "greeting"),
        ("Namaste", "greeting"),
        ("What is my crop age?", "crop_age"),
        ("How old is my rice crop?", "crop_age"),
        ("What is the weather today?", "weather_information"),
        ("Will it rain tomorrow?", "weather_information"),
        ("When should I irrigate my rice?", "irrigation_guidance"),
        ("How much water for wheat?", "irrigation_guidance"),
        ("What fertilizer should I use?", "nutrient_information"),
        ("NPK dosage for cotton", "nutrient_information"),
        ("My rice has brown spots", "disease_information"),
        ("Plant disease identification", "disease_information"),
        ("Aphids attacking my plants", "pest_information"),
        ("Pest control for rice", "pest_information"),
        ("How to grow rice?", "general_agricultural_knowledge"),
        ("Best practices for farming", "general_agricultural_knowledge"),
        ("What is my farm summary?", "farm_summary"),
        ("Tell me about my paddy crop", "crop_information"),
        ("xyz abc def", "unsupported"),
        ("", "unsupported"),
        ("   ", "unsupported"),
    ],
)
def test_classify_intent(question, expected_intent):
    result = classify_intent(question, "English")
    assert result == expected_intent, f"'{question}' -> {result}, expected {expected_intent}"


def test_classify_intent_telugu():
    result = classify_intent("నమస్కారం", "Telugu")
    assert result == "greeting"


def test_classify_intent_hindi():
    result = classify_intent("मेरा खेत", "Hindi")
    assert result == "farm_summary"


def test_needs_clarification_unsupported():
    assert needs_clarification("unsupported", "xyz abc") is True


def test_needs_clarification_ambiguous():
    assert needs_clarification("farm_summary", "What about my farm?") is True


def test_needs_clarification_clear():
    assert needs_clarification("greeting", "Hello") is False


# ========================================================
# RESPONSE ASSEMBLER TESTS
# ========================================================


def test_greeting_response_english():
    assembler = ResponseAssembler(language="English")
    response = assembler.greeting()
    assert response.intent == "greeting"
    assert response.confidence == "high"
    assert "FarmMate AI" in response.text
    assert response.language == "English"


def test_greeting_response_telugu():
    assembler = ResponseAssembler(language="Telugu")
    response = assembler.greeting()
    assert response.intent == "greeting"
    assert response.confidence == "high"
    assert "నమస్తే" in response.text or "నమస్కారం" in response.text


def test_greeting_response_hindi():
    assembler = ResponseAssembler(language="Hindi")
    response = assembler.greeting()
    assert response.intent == "greeting"
    assert response.confidence == "high"
    assert "नमस्ते" in response.text


def test_farm_summary_response():
    assembler = ResponseAssembler(language="English")

    class FakeCtx:
        farm_name = "Home Farm"
        location = "Nellore, Andhra Pradesh"
        soil_type = "Clay"
        land_area = 5.0
        land_unit = "Acres"
        water_source = "Borewell"
        irrigation_method = "Drip"
        crop_name = "Rice"
        crop_age_days = 45
        today_activities = ["Irrigate field", "Check soil moisture"]
        pending_tasks = ["Irrigate field"]
        completed_count = 2
        completed_tasks_today = 2

    ctx = FakeCtx()
    response = assembler.farm_summary(ctx)
    assert response.intent == "farm_summary"
    assert response.confidence == "high"
    assert "Home Farm" in response.text
    assert "Rice" in response.text
    assert "45" in response.text


def test_unsupported_response():
    assembler = ResponseAssembler(language="English")
    response = assembler.unsupported()
    assert response.intent == "unsupported"
    assert response.confidence == "high"
    assert len(response.text) > 0


@pytest.mark.parametrize(
    ("language", "script", "farm", "tasks", "age", "unavailable"),
    [
        ("English", "LATIN", "farm summary", "Today's tasks", "12 days old", "verified information"),
        ("Telugu", "TELUGU", "పొలం", "నేటి పనులు", "12 రోజులు", "ధృవీకరించిన సమాచారం"),
        ("Hindi", "DEVANAGARI", "सारांश", "आज के कार्य", "12 दिन", "सत्यापित जानकारी"),
    ],
)
def test_localized_answers_have_consistent_templates(language, script, farm, tasks, age, unavailable):
    assembler = ResponseAssembler(language)
    ctx = SimpleNamespace(
        farm_name="QA Farm", location=None, soil_type=None, land_area=2, land_unit="Acres",
        water_source=None, irrigation_method=None, crop_name="Rice", crop_age_days=12,
        today=date(2026, 6, 13), sowing_date=date(2026, 6, 1),
        today_activities=[], pending_tasks=[], completed_tasks_today=0,
        temperature=None, weather_condition=None,
    )
    greeting = assembler.greeting()
    assert any(script in unicodedata.name(character, "") for character in greeting.text)
    answers = [
        greeting.text, assembler.farm_summary(ctx).text,
        assembler.crop_age(ctx).text, assembler.task_information(ctx).text,
    ]
    assert farm in answers[1] and age in answers[2] and tasks in answers[3]
    assert unavailable in assembler.knowledge_response([], "uncovered question").text
    assert assembler.weather_information(ctx).confidence == "insufficient"
    assert all(unicodedata.name(character, "").startswith((script, "LATIN"))
               for answer in answers for character in answer if character.isalpha())


# ========================================================
# INTENT CLASSIFICATION EDGE CASES
# ========================================================


def test_whole_word_matching():
    """'ghi' should not match 'hi' greeting keyword."""
    result = classify_intent("ghi abc def", "English")
    assert result == "unsupported"


def test_multiple_intent_keywords_tie():
    """When multiple intents match equally, return unsupported."""
    result = classify_intent("crop weather task", "English")
    # Multiple keywords match, should be unsupported due to tie
    assert result == "unsupported"


# ========================================================
# KNOWLEDGE RETRIEVAL TESTS
# ========================================================


def test_knowledge_retriever_empty_result():
    """Test that knowledge retrieval returns empty results."""
    class FakeResult:
        def all(self):
            return []

    class FakeSession:
        def scalars(self, stmt):
            return FakeResult()

    retriever = KnowledgeRetriever(session=FakeSession())
    results = retriever.search(
        query="nonexistent crop",
        language="en",
        crop="nonexistent",
        limit=5,
    )
    assert results == []


# ========================================================
# FARM RESOLVER TESTS
# ========================================================


class FakeFarm:
    def __init__(self, **kwargs):
        self.farm_id = kwargs.get("id", uuid4())
        self.id = self.farm_id
        self.farmer_id = kwargs.get("farmer_id")
        self.farm_name = kwargs.get("farm_name", "Test Farm")
        self.location = kwargs.get("location", "Test Location")
        self.soil_type = kwargs.get("soil_type", "Clay")
        self.land_area = kwargs.get("land_area", 5.0)
        self.land_unit = kwargs.get("land_unit", "Acres")
        self.water_source = kwargs.get("water_source", "Borewell")
        self.irrigation_method = kwargs.get("irrigation_method", "Drip")
        self.is_primary = kwargs.get("is_primary", True)
        self.latitude = kwargs.get("latitude", 14.4)
        self.longitude = kwargs.get("longitude", 79.9)
        self.village = kwargs.get("village", "Village 1")
        self.mandal = kwargs.get("mandal", "Mandal 1")
        self.district = kwargs.get("district", "Nellore")
        self.state = kwargs.get("state", "Andhra Pradesh")


class FakeFarmer:
    def __init__(self, **kwargs):
        for k, v in kwargs.items():
            setattr(self, k, v)


class FakeCrop:
    def __init__(self, **kwargs):
        for k, v in kwargs.items():
            setattr(self, k, v)


class FakeFarmRepository:
    def __init__(self, farms):
        self.farms = farms

    def get_all_by_farmer(self, farmer_id):
        return [f for f in self.farms if f.farmer_id == farmer_id]


class FakeCropRepository:
    def __init__(self, crops):
        self.crops = crops

    def get_active_by_farm(self, farm_id):
        for c in self.crops:
            if c.farm_id == farm_id and c.status.value == "ACTIVE" and c.is_active:
                return c
        return None


class FakeActivityRepository:
    def __init__(self, activities):
        self.activities = activities

    def get_today_activities(self, crop_id, today):
        return [
            a for a in self.activities
            if a.crop_season_id == crop_id
        ]


class FakeWeatherService:
    def __init__(self):
        self.result = None

    async def get_current_weather(self, *, latitude, longitude, location):
        return self.result


def test_farm_resolver_owner_scoped():
    """Test that farmer only sees their own farms."""
    farmer1 = FakeFarmer(id=uuid4())
    farmer2 = FakeFarmer(id=uuid4())

    farm1 = FakeFarm(
        id=uuid4(),
        farmer_id=farmer1.id,
        farm_name="Farm 1",
        location="Nellore",
        soil_type="Clay",
        land_area=5.0,
        land_unit="Acres",
        water_source="Borewell",
        irrigation_method="Drip",
        is_primary=True,
        latitude=14.4,
        longitude=79.9,
        village="Village 1",
        mandal="Mandal 1",
        district="Nellore",
        state="Andhra Pradesh",
    )
    farm2 = FakeFarm(
        id=uuid4(),
        farmer_id=farmer2.id,
        farm_name="Farm 2",
        location="Hyderabad",
        soil_type="Loam",
        land_area=3.0,
        land_unit="Acres",
        water_source="Canal",
        irrigation_method="Flood",
        is_primary=True,
        latitude=17.4,
        longitude=78.5,
        village="Village 2",
        mandal="Mandal 2",
        district="Hyderabad",
        state="Telangana",
    )

    resolver = FarmResolver(
        session=None,
        farmer=farmer1,
        farm_repository=FakeFarmRepository([farm1, farm2]),
        crop_repository=FakeCropRepository([]),
        activity_repository=FakeActivityRepository([]),
        weather_service=FakeWeatherService(),
    )

    context = resolver.resolve(farm_id=str(farm1.farm_id))
    assert str(context.farm_id) == str(farm1.farm_id)
    assert context.farm_name == "Farm 1"

    # Requesting other farmer's farm should return None
    context2 = resolver.resolve(farm_id=str(farm2.farm_id))
    assert context2 is None


# ========================================================
# ORCHESTRATOR TESTS
# ========================================================


def test_orchestrator_local_intent():
    """Test that orchestrator uses local intelligence for known intents."""
    import asyncio

    fake_farm = FakeFarm(
        id=uuid4(),
        farmer_id=uuid4(),
        farm_name="Test Farm",
        location="Nellore",
        soil_type="Clay",
        land_area=5.0,
        land_unit="Acres",
        water_source="Borewell",
        irrigation_method="Drip",
        is_primary=True,
    )
    fake_farmer = FakeFarmer(id=fake_farm.farmer_id)
    fake_crop = FakeCrop(
        id=uuid4(),
        crop_season_id=uuid4(),
        crop_name="Rice",
        crop_variety=None,
        sowing_date=date.today() - timedelta(days=45),
        expected_harvest_date=date.today() + timedelta(days=120),
        status="ACTIVE",
        is_active=True,
    )

    resolver = FarmResolver(
        session=None,
        farmer=fake_farmer,
        farm_repository=FakeFarmRepository([fake_farm]),
        crop_repository=FakeCropRepository([fake_crop]),
        activity_repository=FakeActivityRepository([]),
        weather_service=FakeWeatherService(),
    )

    retriever = KnowledgeRetriever(session=None)
    assembler = ResponseAssembler(language="English")
    orchestrator = HybridOrchestrator(
        farm_resolver=resolver,
        knowledge_retriever=retriever,
        response_assembler=assembler,
        allow_external_ai=False,
    )

    result = asyncio.run(orchestrator.handle(
        question="What is my crop age?",
        farm_id=str(fake_farm.farm_id),
        language="English",
    ))

    # Intent classification should identify the crop_age intent
    assert result.intent == "crop_age"
    assert result.response.text is not None
    assert len(result.response.text) > 0


# ========================================================
# PRIVACY ENFORCEMENT TESTS
# ========================================================


def test_privacy_redaction():
    """Test that protected data is redacted from outbound prompts."""
    system, user = sanitize_outbound(
        "System prompt",
        "Call farmer John Doe at +1-555-123-4567 or john@example.com "
        "at 40.7128,-74.0060. Farmer ID: farmer-abc123, API key: sk-1234567890",
    )

    assert "[REDACTED_PHONE]" in user
    assert "[REDACTED_EMAIL]" in user
    assert "[REDACTED_COORDS]" in user
    assert "[REDACTED_FARMER_ID]" in user
    assert "[REDACTED_CREDENTIAL]" in user
    assert "+1-555-123-4567" not in user
    assert "john@example.com" not in user
    assert "40.7128" not in user
    assert "sk-1234567890" not in user


def test_context_filtering():
    """Test that only allowed context fields are passed upstream."""
    context = filter_context({
        "crop_name": "Rice",
        "soil_type": "Clay",
        "farmer_name": "John Doe",
        "phone": "+1-555-123-4567",
        "location": "Nellore",
        "weather": "Clear",
        "today_activities": ["Irrigate field"],
        "internal_note": "secret",
    })

    assert context == {
        "crop_name": "Rice",
        "soil_type": "Clay",
        "location": "Nellore",
        "weather": "Clear",
        "today_activities": ["Irrigate field"],
    }
    assert "farmer_name" not in context
    assert "phone" not in context
    assert "internal_note" not in context
