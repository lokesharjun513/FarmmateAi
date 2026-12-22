from datetime import date
from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.modules.ai_engine.providers.ai_provider import (
    AIProviderError,
    AIProviderRateLimitError,
)

from app.modules.crop_recommendation.service import (
    CropRecommendationService,
)

from app.modules.crop_recommendation.schemas import (
    CropRecommendationResponse,
)

from app.shared.exceptions import ValidationError


FARM_ID = uuid4()


class FakeContextBuilder:

    def __init__(
        self,
        context,
    ):

        self.context = context
        self.received_farm_id = None

    async def build(
        self,
        farm_id,
        sowing_date=None,
    ):

        self.received_farm_id = farm_id
        self.received_sowing_date = sowing_date

        return self.context


class FakePlanner:

    def __init__(
        self,
        response,
    ):

        self.response = response
        self.received_context = None

    async def recommend(
        self,
        *,
        context,
    ):

        self.received_context = context

        return self.response


class FakeParser:

    def __init__(
        self,
        result,
    ):

        self.result = result
        self.received_response = None
        self.received_farm_id = None
        self.received_today = None
        self.received_sowing_date = None

    def parse(
        self,
        response,
        *,
        farm_id,
        today=None,
        sowing_date=None,
    ):

        self.received_response = response
        self.received_farm_id = farm_id
        self.received_today = today
        self.received_sowing_date = sowing_date

        return self.result


def valid_result():

    return CropRecommendationResponse(
        farm_id=FARM_ID,
        recommended_sowing_date="2026-08-20",
        recommended_crops=[
            {
                "crop_name": "Rice",
                "confidence": 95,
                "reason": "Suitable crop.",
            },
            {
                "crop_name": "Maize",
                "confidence": 80,
                "reason": "Good alternative.",
            },
            {
                "crop_name": "Groundnut",
                "confidence": 70,
                "reason": "Another suitable option.",
            },
        ],
    )


@pytest.mark.asyncio
async def test_recommend_success():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    context = SimpleNamespace(today=date(2026, 12, 6))

    builder = FakeContextBuilder(
        context,
    )

    planner = FakePlanner(
        '{"recommendation":"data"}',
    )

    parser = FakeParser(
        valid_result(),
    )

    service.context_builder = builder
    service.planner = planner
    service.parser = parser

    result = await service.recommend(
        farm_id=FARM_ID,
    )

    assert result == parser.result


@pytest.mark.asyncio
async def test_recommend_passes_farm_id_to_context_builder():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    planner = FakePlanner(
        "AI response",
    )

    parser = FakeParser(
        valid_result(),
    )

    service.context_builder = builder
    service.planner = planner
    service.parser = parser

    await service.recommend(
        farm_id=FARM_ID,
    )

    assert builder.received_farm_id == FARM_ID


@pytest.mark.asyncio
async def test_recommend_passes_context_to_planner():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    context = SimpleNamespace(today=date(2026, 12, 6))

    builder = FakeContextBuilder(
        context,
    )

    planner = FakePlanner(
        "AI response",
    )

    parser = FakeParser(
        valid_result(),
    )

    service.context_builder = builder
    service.planner = planner
    service.parser = parser

    await service.recommend(
        farm_id=FARM_ID,
    )

    assert planner.received_context is context


@pytest.mark.asyncio
async def test_recommend_passes_ai_response_to_parser():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    planner = FakePlanner(
        "AI RESPONSE",
    )

    parser = FakeParser(
        valid_result(),
    )

    service.context_builder = builder
    service.planner = planner
    service.parser = parser

    await service.recommend(
        farm_id=FARM_ID,
    )

    assert parser.received_response == "AI RESPONSE"


@pytest.mark.asyncio
async def test_recommend_passes_farm_id_to_parser():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    service.planner = FakePlanner(
        "AI RESPONSE",
    )

    parser = FakeParser(
        valid_result(),
    )

    service.parser = parser

    await service.recommend(
        farm_id=FARM_ID,
    )

    assert parser.received_farm_id == FARM_ID


@pytest.mark.asyncio
async def test_recommend_returns_parser_result():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    expected = valid_result()

    service.context_builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    service.planner = FakePlanner(
        "AI RESPONSE",
    )

    service.parser = FakeParser(
        expected,
    )

    result = await service.recommend(
        farm_id=FARM_ID,
    )

    assert result is expected


@pytest.mark.asyncio
async def test_recommend_propagates_context_builder_error():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    class FailingBuilder:

        async def build(
            self,
            farm_id,
            sowing_date=None,
        ):

            raise RuntimeError(
                "context failed",
            )

    service.context_builder = FailingBuilder()

    with pytest.raises(RuntimeError):

        await service.recommend(
            farm_id=FARM_ID,
        )


@pytest.mark.asyncio
async def test_recommend_propagates_planner_error():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    class FailingPlanner:

        async def recommend(
            self,
            *,
            context,
        ):

            raise RuntimeError(
                "planner failed",
            )

    service.planner = FailingPlanner()

    with pytest.raises(RuntimeError):

        await service.recommend(
            farm_id=FARM_ID,
        )


@pytest.mark.asyncio
async def test_recommend_propagates_parser_error():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    service.planner = FakePlanner(
        "AI RESPONSE",
    )

    class FailingParser:

        def parse(
            self,
            response,
            *,
            farm_id,
            today=None,
            sowing_date=None,
        ):

            raise RuntimeError(
                "parser failed",
            )

    service.parser = FailingParser()

    with pytest.raises(RuntimeError):

        await service.recommend(
            farm_id=FARM_ID,
        )


# ============================================================
# SOWING DATE PROPAGATION
# ============================================================


@pytest.mark.asyncio
async def test_recommend_passes_sowing_date_to_context_builder():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    builder = FakeContextBuilder(
        SimpleNamespace(today=date(2026, 12, 6)),
    )

    service.context_builder = builder
    service.planner = FakePlanner("AI response")
    service.parser = FakeParser(valid_result())

    await service.recommend(
        farm_id=FARM_ID,
        sowing_date=date(2026, 12, 20),
    )

    assert builder.received_sowing_date == date(2026, 12, 20)


@pytest.mark.asyncio
async def test_recommend_passes_today_to_parser():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(SimpleNamespace(today=date(2026, 12, 6)))
    service.planner = FakePlanner("AI RESPONSE")

    parser = FakeParser(valid_result())

    service.parser = parser

    await service.recommend(
        farm_id=FARM_ID,
    )

    assert parser.received_today == date(2026, 12, 6)


@pytest.mark.asyncio
async def test_recommend_passes_sowing_date_to_parser():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(SimpleNamespace(today=date(2026, 12, 6)))
    service.planner = FakePlanner("AI RESPONSE")

    parser = FakeParser(valid_result())

    service.parser = parser

    await service.recommend(
        farm_id=FARM_ID,
        sowing_date=date(2026, 12, 20),
    )

    assert parser.received_sowing_date == date(2026, 12, 20)


# ============================================================
# BOUNDED RETRY
# ============================================================


class FailingOncePlanner:

    def __init__(self, response):
        self.response = response
        self.calls = 0

    async def recommend(self, *, context):
        self.calls += 1

        if self.calls == 1:
            raise AIProviderError("AI returned an empty response.")

        return self.response


class AlwaysFailingPlanner:

    def __init__(self, error):
        self.error = error
        self.calls = 0

    async def recommend(self, *, context):
        self.calls += 1

        raise self.error


@pytest.mark.asyncio
async def test_recommend_retries_empty_ai_response():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(SimpleNamespace(today=date(2026, 12, 6)))

    planner = FailingOncePlanner("AI RESPONSE")

    service.planner = planner
    service.parser = FakeParser(valid_result())

    result = await service.recommend(
        farm_id=FARM_ID,
    )

    assert result == valid_result()
    assert planner.calls == 2


@pytest.mark.asyncio
async def test_recommend_retries_validation_error():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(SimpleNamespace(today=date(2026, 12, 6)))
    service.planner = FakePlanner("AI RESPONSE")

    calls = {"count": 0}

    class FlakyParser:

        def parse(self, response, *, farm_id, today=None, sowing_date=None):
            calls["count"] += 1

            if calls["count"] < 2:
                raise ValidationError("AI returned an invalid JSON response.")

            return valid_result()

    service.parser = FlakyParser()

    result = await service.recommend(
        farm_id=FARM_ID,
    )

    assert result == valid_result()
    assert calls["count"] == 2


@pytest.mark.asyncio
async def test_recommend_gives_up_after_max_attempts():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(SimpleNamespace(today=date(2026, 12, 6)))

    planner = AlwaysFailingPlanner(
        AIProviderError("AI returned an empty response."),
    )

    service.planner = planner

    with pytest.raises(AIProviderError):

        await service.recommend(
            farm_id=FARM_ID,
        )

    assert planner.calls == 3


@pytest.mark.asyncio
async def test_recommend_does_not_retry_rate_limit():

    service = CropRecommendationService(
        farm_repository=None,
        weather_service=None,
    )

    service.context_builder = FakeContextBuilder(SimpleNamespace(today=date(2026, 12, 6)))

    planner = AlwaysFailingPlanner(
        AIProviderRateLimitError("AI provider rate limited."),
    )

    service.planner = planner

    with pytest.raises(AIProviderRateLimitError):

        await service.recommend(
            farm_id=FARM_ID,
        )

    assert planner.calls == 1