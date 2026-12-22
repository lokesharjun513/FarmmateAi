import asyncio
from datetime import date
from uuid import UUID

from app.modules.ai_engine.recommendation_context_builder import (
    RecommendationContextBuilder,
)

from app.modules.ai_engine.recommendation_planner import (
    RecommendationPlanner,
)

from app.modules.ai_engine.providers.ai_provider import (
    AIProviderError,
    AIProviderRateLimitError,
)

from app.modules.crop_recommendation.parser import (
    RecommendationParser,
)

from app.modules.crop_recommendation.schemas import (
    CropRecommendationResponse,
)

from app.modules.farm.repository import FarmRepository

from app.modules.weather.service import WeatherService

from app.shared.exceptions import ValidationError


class CropRecommendationService:

    def __init__(
        self,
        *,
        farm_repository: FarmRepository,
        weather_service: WeatherService,
    ):

        self.context_builder = (
            RecommendationContextBuilder(
                farm_repository=farm_repository,
                weather_service=weather_service,
            )
        )

        self.planner = RecommendationPlanner()

        self.parser = RecommendationParser()

    # ========================================================
    # GENERATE RECOMMENDATION
    # ========================================================

    async def recommend(
        self,
        *,
        farm_id: UUID,
        sowing_date: date | None = None,
    ) -> CropRecommendationResponse:

        # ----------------------------------------------------
        # Build farm + weather context
        # ----------------------------------------------------

        context = await self.context_builder.build(
            farm_id,
            sowing_date=sowing_date,
        )

        # ----------------------------------------------------
        # Generate AI response with bounded retries.
        #
        # Retry only transient failures the AI itself can
        # recover from: empty responses and malformed output
        # the parser rejects. Rate limits are never retried —
        # they are client errors and the caller should back off.
        # ----------------------------------------------------

        max_attempts = 3
        last_error: Exception | None = None

        for attempt in range(max_attempts):

            try:

                ai_response = await self.planner.recommend(
                    context=context,
                )

                # -------------------------------------------------
                # Parse AI response.
                #
                # farm_id is injected by the trusted backend rather
                # than trusting the AI to return it.
                # -------------------------------------------------

                return self.parser.parse(
                    ai_response,
                    farm_id=farm_id,
                    today=context.today,
                    sowing_date=sowing_date,
                )

            except AIProviderRateLimitError:
                raise

            except (AIProviderError, ValidationError) as exc:
                last_error = exc

            if attempt < max_attempts - 1:
                await asyncio.sleep(0.4 * (attempt + 1))

        # ----------------------------------------------------
        # All attempts failed.
        # ----------------------------------------------------

        if last_error is not None:
            raise last_error

        raise AIProviderError("AI recommendation failed.")
