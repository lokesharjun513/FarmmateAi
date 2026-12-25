import asyncio
import hashlib
import logging
import time
from datetime import datetime, timezone

from app.core.timezone_utils import farm_today
from app.modules.activity.repository import ActivityRepository
from app.modules.advisor.schemas import DailyAdvisorResponse
from app.modules.ai_engine.advisor_planner import AdvisorPlanner
from app.modules.ai_engine.context import AIContext
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.farm.repository import FarmRepository
from app.modules.farmer.models import Farmer
from app.modules.hybrid_intelligence.farm_resolver import FarmResolver
from app.modules.hybrid_intelligence.knowledge_retriever import KnowledgeRetriever
from app.modules.hybrid_intelligence.response_assembler import ResponseAssembler
from app.modules.hybrid_intelligence.orchestrator import HybridOrchestrator
from app.modules.hybrid_intelligence.service import HybridChatService
from app.modules.weather.service import WeatherService

from app.shared.exceptions import ValidationError

logger = logging.getLogger(__name__)

# Dashboard advisor cache (single-process). Fresh entries are served
# directly; stale entries are served immediately with a background
# refresh so dashboard latency never waits on upstream generation.
# The key includes farmer/farm/crop/date plus a hash of the exact
# context used for generation, so relevant context changes naturally
# miss the cache. Stale advice is always labelled via generated_at /
# is_stale and never presented as current beyond the stale window.
_ADVISOR_CACHE: dict[tuple, tuple[DailyAdvisorResponse, float, str]] = {}
_ADVISOR_REFRESHING: set[tuple] = set()
_ADVISOR_TASKS: set[asyncio.Task] = set()
ADVISOR_FRESH_TTL_SECONDS = 1800.0
ADVISOR_STALE_TTL_SECONDS = 7200.0


def _advisor_cache_key(farmer_id, farm, crop, today, context: AIContext) -> tuple:
    signature = repr(
        (
            context.crop_name,
            context.location,
            getattr(farm,"updated_at",None),
            getattr(crop,"updated_at",None),
            context.crop_variety,
            context.crop_age_days,
            context.soil_type,
            context.weather,
            context.temperature,
            context.humidity,
            context.rain_probability,
            tuple(context.today_activities or []),
        )
    )
    digest = hashlib.sha256(signature.encode("utf-8")).hexdigest()[:16]
    return (str(farmer_id), str(farm.id), str(crop.id), today.isoformat(), digest)


def _clear_advisor_cache() -> None:
    """Test/maintenance hook."""
    _ADVISOR_CACHE.clear()
    _ADVISOR_REFRESHING.clear()


class AdvisorService:

    def __init__(
        self,
        farm_repository: FarmRepository,
        crop_repository: CropSeasonRepository,
        activity_repository: ActivityRepository,
    ):
        self.farm_repository = farm_repository
        self.crop_repository = crop_repository
        self.activity_repository = activity_repository

        self.weather_service = WeatherService()
        self.planner = AdvisorPlanner()

    async def get_today_advice(
        self,
        current_farmer: Farmer,
    ) -> DailyAdvisorResponse:

        farms = self.farm_repository.get_all_by_farmer(
            current_farmer.id,
        )

        if not farms:
            raise ValidationError(
                "Farmer has no farms."
            )

        farm = next(
            (
                farm
                for farm in farms
                if farm.is_primary
            ),
            farms[0],
        )

        if (
            farm.latitude is None
            or farm.longitude is None
        ):
            raise ValidationError(
                "Farm location is required to generate daily advice."
            )

        crop = self.crop_repository.get_active_by_farm(
            farm.id,
        )

        if crop is None:
            raise ValidationError(
                "No active crop season found."
            )

        # Farm-local calendar date; unresolved timezone means we cannot
        # compute crop age or today's activities. Raise so the caller
        # can surface actionable guidance.
        today = farm_today(farm)
        if today is None:
            raise ValidationError(
                "Farm timezone is not set. Please update the farm "
                "location so daily advice can be computed.",
            )

        activities = (
            self.activity_repository.get_today_activities(
                crop.id,
                today,
            )
        )

        return await self._generate_for_farm(
            farmer_id=current_farmer.id,
            farm=farm,
            crop=crop,
            today=today,
            activities=activities,
            weather=None,
        )

    async def get_today_advice_prefetched(
        self,
        current_farmer: Farmer,
        *,
        farms: list | None = None,
        active_crop: object | None = None,
        today: object | None = None,
        activities: list | None = None,
        weather: object | None = None,
    ) -> DailyAdvisorResponse:
        """
        Same advice generation using context the dashboard already
        loaded. ``farms``, ``activities`` and ``weather`` fall back to
        the normal lookup when ``None``. ``active_crop`` and ``today``
        keep their original failure semantics (``None`` means no active
        crop / unresolved farm timezone) so callers cannot bypass
        validation.
        """

        if farms is None:
            farms = self.farm_repository.get_all_by_farmer(
                current_farmer.id,
            )

        if not farms:
            raise ValidationError(
                "Farmer has no farms."
            )

        farm = next(
            (
                farm
                for farm in farms
                if farm.is_primary
            ),
            farms[0],
        )

        if (
            farm.latitude is None
            or farm.longitude is None
        ):
            raise ValidationError(
                "Farm location is required to generate daily advice."
            )

        crop = active_crop

        if crop is None:
            raise ValidationError(
                "No active crop season found."
            )

        if today is None:
            raise ValidationError(
                "Farm timezone is not set. Please update the farm "
                "location so daily advice can be computed.",
            )

        if activities is None:
            activities = (
                self.activity_repository.get_today_activities(
                    crop.id,
                    today,
                )
            )

        return await self._generate_for_farm(
            farmer_id=current_farmer.id,
            farm=farm,
            crop=crop,
            today=today,
            activities=activities,
            weather=weather,
            dashboard=True,
        )

    async def _generate_for_farm(
        self,
        *,
        farmer_id=None,
        dashboard=False,
        farm,
        crop,
        today,
        activities,
        weather,
    ) -> DailyAdvisorResponse:

        crop_age_days = max(
            0,
            (today - crop.sowing_date).days,
        )

        location = ", ".join(
            filter(
                None,
                [
                    farm.village,
                    farm.district,
                ],
            )
        )

        if weather is None:
            if dashboard:
                raise ValidationError("Weather unavailable")
            weather = (await self.weather_service.get_current_weather(
                latitude=farm.latitude,
                longitude=farm.longitude,
                location=location,
            )).data

        context = AIContext(
            crop_name=crop.crop_name,
            crop_variety=crop.crop_variety,
            crop_age_days=crop_age_days,
            soil_type=farm.soil_type,
            location=farm.district or "Unknown",
            weather=weather.weather_condition,
            temperature=weather.temperature,
            humidity=weather.humidity or 0,
            rain_probability=weather.rain_probability or 0,
            today_activities=[
                activity.title
                for activity in activities
            ],
        )

        key = _advisor_cache_key(farmer_id, farm, crop, today, context)
        cached = _ADVISOR_CACHE.get(key)
        if cached is not None:
            response, generated_mono, generated_iso = cached
            age = time.monotonic() - generated_mono
            if age <= ADVISOR_FRESH_TTL_SECONDS:
                return response.model_copy(
                    update={"generated_at": generated_iso, "is_stale": False}
                )
            if age <= ADVISOR_STALE_TTL_SECONDS:
                self._schedule_advisor_refresh(key, context)
                return response.model_copy(
                    update={"generated_at": generated_iso, "is_stale": True}
                )
            del _ADVISOR_CACHE[key]

        if dashboard:
            self._schedule_advisor_refresh(key,context)
            return None
        response = await self._generate_local_advice(
            context=context,
            farmer_id=farmer_id,
            farm=farm,
            crop=crop,
            today=today,
            activities=activities,
            weather=weather,
        )
        generated_iso = datetime.now(timezone.utc).isoformat()
        _store(key,response,generated_iso)
        return response.model_copy(
            update={"generated_at": generated_iso, "is_stale": False}
        )

    async def _generate_local_advice(
        self,
        *,
        context: AIContext,
        farmer_id=None,
        farm,
        crop,
        today,
        activities,
        weather,
    ) -> DailyAdvisorResponse:
        """Generate daily advice using local hybrid intelligence only.

        External AI is never called for advisory responses. If local
        intelligence cannot produce a verified answer, returns a
        graceful limited-capability response.

        When no database session is available (e.g., tests with fake
        repositories), falls back to the configured planner so existing
        test infrastructure continues to work.
        """
        db_session = getattr(
            getattr(self, "farm_repository", None), "db", None
        )
        if db_session is not None:
            hybrid = HybridChatService(
                chat_service=self,
                farm_resolver=FarmResolver(
                    session=db_session,
                    farmer=None,
                    farm_repository=self.farm_repository,
                    crop_repository=self.crop_repository,
                    activity_repository=self.activity_repository,
                    weather_service=self.weather_service,
                ),
                knowledge_retriever=KnowledgeRetriever(session=db_session),
                response_assembler=ResponseAssembler(language="English"),
                allow_external_ai=False,
            )

            # Build a question from the advisory context
            question_parts = [
                f"Crop: {context.crop_name}",
                f"Variety: {context.crop_variety or 'Unknown'}",
                f"Crop age: {context.crop_age_days} days",
                f"Soil: {context.soil_type or 'Unknown'}",
                f"Location: {context.location}",
                f"Weather: {context.weather}",
                f"Temperature: {context.temperature}\u00b0C",
                f"Rain probability: {context.rain_probability}%",
                f"Activities: {', '.join(context.today_activities) if context.today_activities else 'None'}",
                "Provide daily farming advice.",
            ]
            question = ". ".join(question_parts)

            hybrid_result = await hybrid.orchestrator.handle(
                question=question,
                farm_id=str(crop.farm_id) if crop else None,
                language=context.language or "English",
            )

            return DailyAdvisorResponse(
                summary=hybrid_result.response.text[:200],
                warnings=[],
                recommendations=[hybrid_result.response.text],
                priority="LOW",
            )

        # No DB session available; fall back to the planner.
        return await self.planner.generate_daily_advice(context=context)

    def _schedule_advisor_refresh(self, key: tuple, context: AIContext) -> None:
        if key in _ADVISOR_REFRESHING or len(_ADVISOR_TASKS) >= 2:
            return

        _ADVISOR_REFRESHING.add(key)

        async def _refresh() -> None:
            try:
                db_session = getattr(
                    getattr(self, "farm_repository", None), "db", None
                )
                if db_session is not None:
                    hybrid = HybridChatService(
                        chat_service=self,
                        farm_resolver=FarmResolver(
                            session=db_session,
                            farmer=None,
                            farm_repository=self.farm_repository,
                            crop_repository=self.crop_repository,
                            activity_repository=self.activity_repository,
                            weather_service=self.weather_service,
                        ),
                        knowledge_retriever=KnowledgeRetriever(session=db_session),
                        response_assembler=ResponseAssembler(language="English"),
                        allow_external_ai=False,
                    )
                    question_parts = [
                        f"Crop: {context.crop_name}",
                        f"Variety: {context.crop_variety or 'Unknown'}",
                        f"Crop age: {context.crop_age_days} days",
                        f"Soil: {context.soil_type or 'Unknown'}",
                        f"Location: {context.location}",
                        f"Weather: {context.weather}",
                        f"Temperature: {context.temperature}\u00b0C",
                        f"Rain probability: {context.rain_probability}%",
                        f"Activities: {', '.join(context.today_activities) if context.today_activities else 'None'}",
                        "Provide daily farming advice.",
                    ]
                    question = ". ".join(question_parts)
                    hybrid_result = await hybrid.orchestrator.handle(
                        question=question,
                        language=context.language or "English",
                    )
                    response = DailyAdvisorResponse(
                        summary=hybrid_result.response.text[:200],
                        warnings=[],
                        recommendations=[hybrid_result.response.text],
                        priority="LOW",
                    )
                else:
                    # No DB session available; fall back to the planner.
                    response = await self.planner.generate_daily_advice(
                        context=context
                    )
                _store(key, response, datetime.now(timezone.utc).isoformat())
            except Exception as exc:  # stale entry remains labelled stale
                logger.warning(
                    "advisor background refresh failed: %s", type(exc).__name__
                )
            finally:
                _ADVISOR_REFRESHING.discard(key)

        task = asyncio.create_task(_refresh())
        _ADVISOR_TASKS.add(task)
        task.add_done_callback(_ADVISOR_TASKS.discard)


def _store(key,response,iso):
    if len(_ADVISOR_CACHE)>=512:
        _ADVISOR_CACHE.pop(next(iter(_ADVISOR_CACHE)))
    _ADVISOR_CACHE[key]=(response,time.monotonic(),iso)


async def stop_advisor_tasks():
    tasks=list(_ADVISOR_TASKS)
    for task in tasks:
        task.cancel()
    await asyncio.gather(*tasks,return_exceptions=True)
    _clear_advisor_cache()
