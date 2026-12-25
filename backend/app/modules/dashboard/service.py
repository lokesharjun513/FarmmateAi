import logging

from datetime import date, datetime
from zoneinfo import ZoneInfo
from typing import Any

from app.core.timezone_utils import farm_today
from app.modules.activity.models import ActivityStatus
from app.modules.activity.repository import ActivityRepository

from app.modules.advisor.service import AdvisorService

from app.modules.chat.session_repository import SessionRepository

from app.modules.crop_season.models import CropSeason
from app.modules.crop_season.repository import CropSeasonRepository

from app.modules.crop_stage.models import CropStage
from app.modules.crop_stage.repository import CropStageRepository

from app.modules.dashboard.schemas import (
    ActivityItem,
    AdvisorCard,
    AskFMCard,
    CropCard,
    CropStageCard,
    DashboardResponse,
    DashboardStats,
    FarmCard,
    FarmerCard,
    LandTotal,
    WeatherCard,
)

from app.modules.farm.repository import FarmRepository
from app.modules.farmer.models import Farmer
from app.modules.weather.service import WeatherService
from app.modules.locations.timezone_resolver import resolve_timezone
from app.shared.exceptions import ValidationError


logger = logging.getLogger(__name__)


def advisor_reason(error: ValidationError) -> str:
    """Map a context validation error to a stable advisor reason."""
    message = str(error).lower()
    if "no farms" in message:
        return "no_farm"
    if "no active crop" in message:
        return "no_active_crop"
    if "location is required" in message:
        return "farm_location_required"
    if "timezone" in message:
        return "farm_timezone_required"
    return "unavailable"


class DashboardService:

    def __init__(
        self,
        *,
        farm_repository: FarmRepository,
        crop_repository: CropSeasonRepository,
        crop_stage_repository: CropStageRepository,
        activity_repository: ActivityRepository,
        session_repository: SessionRepository,
        weather_service: WeatherService,
        advisor_service: AdvisorService,
    ):
        self.farm_repository = farm_repository
        self.crop_repository = crop_repository
        self.crop_stage_repository = crop_stage_repository
        self.activity_repository = activity_repository
        self.session_repository = session_repository
        self.weather_service = weather_service
        self.advisor_service = advisor_service

    # ========================================================
    # PROGRESS
    # ========================================================

    @staticmethod
    def calculate_progress(
        crop_age_days: int,
        estimated_duration_days: int,
    ) -> int:

        if estimated_duration_days <= 0:
            return 0

        progress = int(
            crop_age_days * 100 / estimated_duration_days
        )

        return max(
            0,
            min(progress, 100),
        )

    # ========================================================
    # GREETING
    # ========================================================

    @staticmethod
    def get_greeting(timezone: str | None = None) -> str:
        """
        Greeting keyed off the user's geographical timezone when
        known. Returns a neutral greeting when the timezone is
        missing or invalid — never a server-local fallback.
        """

        if timezone is None:
            return "Hello"

        try:
            hour = datetime.now(ZoneInfo(timezone)).hour
        except Exception:
            return "Hello"

        if hour < 12:
            return "Good Morning"

        if hour < 17:
            return "Good Afternoon"

        return "Good Evening"

    @staticmethod
    def _resolve_request_timezone(
        latitude: float | None,
        longitude: float | None,
        farm: Any,
    ) -> str | None:
        """
        Decide which IANA timezone governs the dashboard greeting and
        the user's local date.

        Priority:
          1. User GPS coordinates (when provided) → resolved tz.
          2. None — the geographical timezone is unknown (the client
             may fall back to a last-known GPS timezone or render a
             neutral greeting; it must never substitute a farm or
             device timezone).
        """

        if latitude is not None and longitude is not None:
            return resolve_timezone(latitude, longitude)

        return None

    # ========================================================
    # CROP AGE
    # ========================================================

    @staticmethod
    def calculate_crop_age(
        crop: CropSeason,
        today: date | None,
    ) -> int:

        if crop.sowing_date is None or today is None:
            return 0

        return max(
            0,
            (today - crop.sowing_date).days,
        )

    # ========================================================
    # ESTIMATED DURATION
    # ========================================================

    @staticmethod
    def calculate_estimated_duration(
        crop: CropSeason,
    ) -> int:

        if (
            crop.sowing_date is not None
            and crop.expected_harvest_date is not None
        ):

            duration = (
                crop.expected_harvest_date
                - crop.sowing_date
            ).days

            return max(
                duration,
                1,
            )

        # Safe fallback.

        return 120

    # ========================================================
    # STAGE → CARD
    # ========================================================

    @staticmethod
    def _stage_to_card(
        stage: CropStage | None,
    ) -> CropStageCard | None:

        if stage is None:
            return None

        return CropStageCard(
            id=str(stage.id),
            name=stage.name,
            description=stage.description,
            stage_order=stage.stage_order,
            start_day=stage.start_day,
            end_day=stage.end_day,
            status=stage.status.value,
            started_at=(
                str(stage.started_at)
                if stage.started_at is not None
                else None
            ),
            completed_at=(
                str(stage.completed_at)
                if stage.completed_at is not None
                else None
            ),
        )

    # ========================================================
    # GET CURRENT STAGE
    # ========================================================

    def _get_current_stage(
        self,
        crop: CropSeason,
    ) -> CropStage | None:

        return (
            self.crop_stage_repository
            .get_active_by_crop_season(
                crop.id,
            )
        )

    # ========================================================
    # GET NEXT STAGE
    # ========================================================

    def _get_next_stage(
        self,
        current_stage: CropStage | None,
        crop: CropSeason,
    ) -> CropStage | None:

        if current_stage is None:
            return (
                self.crop_stage_repository
                .get_first_pending_stage(
                    crop.id,
                )
            )

        return (
            self.crop_stage_repository
            .get_next_stage(
                crop_season_id=crop.id,
                current_stage_order=current_stage.stage_order,
            )
        )

    def _get_card_stages(
        self,
        crop: CropSeason,
    ) -> tuple[CropStage | None, CropStage | None]:
        """
        Resolve the current and next stage for the crop summary card.

        The real repository loads every stage for the crop in a single
        query (stages per crop are few) and derives the same pair of
        stages the two former per-stage queries returned. Test doubles
        that only implement the legacy methods keep using them.
        """

        loader = getattr(
            self.crop_stage_repository,
            "get_all_by_crop_season",
            None,
        )

        if callable(loader):
            stages = loader(crop.id)

            current_stage = next(
                (
                    stage
                    for stage in stages
                    if self._stage_status_value(stage) == "ACTIVE"
                ),
                None,
            )

            if current_stage is None:
                next_stage = next(
                    (
                        stage
                        for stage in stages
                        if self._stage_status_value(stage) == "PENDING"
                    ),
                    None,
                )
            else:
                next_stage = next(
                    (
                        stage
                        for stage in stages
                        if stage.stage_order > current_stage.stage_order
                    ),
                    None,
                )

            return current_stage, next_stage

        current_stage = self._get_current_stage(crop)
        next_stage = self._get_next_stage(
            current_stage=current_stage,
            crop=crop,
        )
        return current_stage, next_stage

    @staticmethod
    def _stage_status_value(stage: Any) -> str:
        status = stage.status
        return (
            status.value
            if hasattr(status, "value")
            else str(status)
        )

    # ========================================================
    # CROP CARD
    # ========================================================

    def _build_crop_card(
        self,
        crop: CropSeason,
        today: date,
    ) -> CropCard:

        crop_age_days = self.calculate_crop_age(
            crop,
            today,
        )

        estimated_duration_days = (
            self.calculate_estimated_duration(
                crop,
            )
        )

        progress_percentage = self.calculate_progress(
            crop_age_days=crop_age_days,
            estimated_duration_days=estimated_duration_days,
        )

        current_stage, next_stage = self._get_card_stages(
            crop,
        )

        return CropCard(
            id=str(crop.id),

            crop_name=crop.crop_name,

            crop_variety=crop.crop_variety,

            season=crop.season.value,

            year=crop.year,

            status=crop.status.value,

            is_active=crop.is_active,

            sowing_date=str(crop.sowing_date),

            expected_harvest_date=(
                str(crop.expected_harvest_date)
                if crop.expected_harvest_date is not None
                else None
            ),

            harvested_date=(
                str(crop.harvested_date)
                if crop.harvested_date is not None
                else None
            ),

            land_area=float(
                crop.land_area,
            ),

            land_unit=crop.land_unit,

            crop_age_days=crop_age_days,

            estimated_duration_days=estimated_duration_days,

            progress_percentage=progress_percentage,

            current_stage=self._stage_to_card(
                current_stage,
            ),

            next_stage=self._stage_to_card(
                next_stage,
            ),
        )

    # ========================================================
    # WEATHER
    # ========================================================

    async def _fetch_weather(
        self,
        farm: Any,
    ) -> tuple[WeatherCard, Any | None]:
        """
        Fetch weather for the farm once and return both the dashboard
        card and the raw weather data so the advisor can reuse the same
        observation without a second weather lookup.
        """

        unavailable = WeatherCard(
            temperature=0,
            humidity=0,
            condition="Unavailable",
            rain_probability=None,
            wind_speed=None,
            is_available=False,
            location_label=(
                f"{farm.village}, {farm.district}"
                if farm.village or farm.district
                else None
            ),
            has_coordinates=False,
        )

        if (
            farm.latitude is None
            or farm.longitude is None
        ):
            return unavailable, None

        try:

            weather = (
                await self.weather_service
                .get_current_weather(
                    latitude=farm.latitude,
                    longitude=farm.longitude,
                    location=(
                        f"{farm.village}, "
                        f"{farm.district}"
                    ),
                )
            ).data

            return WeatherCard(
                temperature=float(
                    weather.temperature,
                ),
                humidity=int(
                    weather.humidity,
                ),
                condition=weather.weather_condition,
                rain_probability=(
                    int(weather.rain_probability)
                    if weather.rain_probability is not None
                    else None
                ),
                wind_speed=float(weather.wind_speed),
                is_available=True,
                location_label=weather.location,
                provider_location=weather.provider_location,
                last_updated=weather.last_updated,
                has_coordinates=True,
            ), weather

        except Exception:

            return unavailable, None

    async def _get_weather(
        self,
        farm: Any,
    ) -> WeatherCard:

        card, _ = await self._fetch_weather(farm)
        return card

    # ========================================================
    # ADVISOR
    # ========================================================

    async def _get_advisor(
        self,
        current_farmer: Farmer,
        *,
        farms: list[Any] | None = None,
        active_crop: Any = None,
        today: date | None = None,
        activities: list[Any] | None = None,
        weather: Any = None,
    ) -> AdvisorCard:

        try:

            prefetched = getattr(
                self.advisor_service,
                "get_today_advice_prefetched",
                None,
            )

            if callable(prefetched) and farms is not None:
                advisor = await prefetched(
                    current_farmer,
                    farms=farms,
                    active_crop=active_crop,
                    today=today,
                    activities=activities,
                    weather=weather,
                )
            else:
                advisor = (
                    await self.advisor_service
                    .get_today_advice(
                        current_farmer,
                    )
                )

            if advisor is None or getattr(advisor,"is_stale",False) is True:
                return AdvisorCard(summary="FarmMate AI recommendations are temporarily unavailable.",
                    priority="LOW",available=False,reason="unavailable",stale=advisor is not None,
                    generated_at=getattr(advisor,"generated_at",None))
            return AdvisorCard(
                summary=advisor.summary,
                priority=advisor.priority,
                available=True,
                generated_at=getattr(advisor, "generated_at", None),
                stale=bool(getattr(advisor, "is_stale", False)),
            )

        except ValidationError as error:

            reason = advisor_reason(error)
            # Sanitized observability: reason only, never the message or data.
            logger.info("advisor context unavailable: %s", reason)

            return AdvisorCard(
                summary=(
                    "FarmMate AI recommendations "
                    "are temporarily unavailable."
                ),
                priority="LOW",
                available=False,
                reason=reason,
            )

        except Exception as error:

            logger.warning(
                "advisor unavailable: %s",
                type(error).__name__,
            )

            return AdvisorCard(
                summary=(
                    "FarmMate AI recommendations "
                    "are temporarily unavailable."
                ),
                priority="LOW",
                available=False,
                reason="unavailable",
            )

    # ========================================================
    # ACTIVITY PRIORITY
    # ========================================================

    @staticmethod
    def _priority_value(
        activity: Any,
    ) -> str:

        priority = activity.priority

        return (
            priority.value
            if hasattr(priority, "value")
            else str(priority)
        )

    # ========================================================
    # ACTIVITY STATUS
    # ========================================================

    @staticmethod
    def _status_value(
        activity: Any,
    ) -> str:

        status = activity.status

        return (
            status.value
            if hasattr(status, "value")
            else str(status)
        )

    # ========================================================
    # ACTIVITY → CARD
    # ========================================================

    @classmethod
    def _activity_to_card(
        cls,
        activity: Any,
        *,
        farm_id: str | None = None,
        farm_name: str | None = None,
    ) -> ActivityItem:

        activity_type = activity.activity_type

        if hasattr(
            activity_type,
            "value",
        ):
            activity_type = activity_type.value

        return ActivityItem(
            id=str(activity.id),

            title=activity.title,

            description=activity.description,

            activity_type=str(
                activity_type,
            ),

            priority=cls._priority_value(
                activity,
            ),

            status=cls._status_value(
                activity,
            ),

            scheduled_date=str(
                activity.scheduled_date,
            ),

            completed_date=(
                str(activity.completed_date)
                if activity.completed_date is not None
                else None
            ),

            source=(
                activity.source.value
                if hasattr(
                    activity.source,
                    "value",
                )
                else str(activity.source)
                if activity.source is not None
                else None
            ),

            farm_id=farm_id,
            farm_name=farm_name,
        )

    # ========================================================
    # SORT ACTIVITIES
    # ========================================================

    @classmethod
    def _sort_activities(
        cls,
        activities: list[Any],
    ) -> list[Any]:

        priority_order = {
            "HIGH": 0,
            "MEDIUM": 1,
            "LOW": 2,
        }

        status_order = {
            "IN_PROGRESS": 0,
            "PENDING": 1,
            "COMPLETED": 2,
            "SKIPPED": 3,
        }

        return sorted(
            activities,
            key=lambda activity: (
                status_order.get(
                    cls._status_value(activity),
                    4,
                ),
                priority_order.get(
                    cls._priority_value(activity),
                    3,
                ),
                activity.scheduled_date,
            ),
        )

    # ========================================================
    # STATISTICS
    # ========================================================

    @classmethod
    def _build_stats(
        cls,
        all_activities: list[Any],
        today_activities: list[Any],
    ) -> DashboardStats:

        def count_status(
            activities: list[Any],
            status: ActivityStatus,
        ) -> int:

            return sum(
                1
                for activity in activities
                if activity.status == status
            )

        return DashboardStats(

            total_tasks=len(
                all_activities,
            ),

            pending_tasks=count_status(
                all_activities,
                ActivityStatus.PENDING,
            ),

            in_progress_tasks=count_status(
                all_activities,
                ActivityStatus.IN_PROGRESS,
            ),

            completed_tasks=count_status(
                all_activities,
                ActivityStatus.COMPLETED,
            ),

            skipped_tasks=count_status(
                all_activities,
                ActivityStatus.SKIPPED,
            ),

            today_tasks=len(
                today_activities,
            ),

            today_completed_tasks=count_status(
                today_activities,
                ActivityStatus.COMPLETED,
            ),

            today_pending_tasks=count_status(
                today_activities,
                ActivityStatus.PENDING,
            ),

            today_in_progress_tasks=count_status(
                today_activities,
                ActivityStatus.IN_PROGRESS,
            ),
        )

    @classmethod
    def _build_stats_from_counts(
        cls,
        status_counts: dict[ActivityStatus, int],
        today_activities: list[Any],
    ) -> DashboardStats:

        def count_all(status: ActivityStatus) -> int:
            return int(status_counts.get(status, 0))

        def count_today(status: ActivityStatus) -> int:
            return sum(
                1
                for activity in today_activities
                if activity.status == status
            )

        return DashboardStats(
            total_tasks=sum(
                int(value) for value in status_counts.values()
            ),
            pending_tasks=count_all(ActivityStatus.PENDING),
            in_progress_tasks=count_all(
                ActivityStatus.IN_PROGRESS
            ),
            completed_tasks=count_all(ActivityStatus.COMPLETED),
            skipped_tasks=count_all(ActivityStatus.SKIPPED),
            today_tasks=len(today_activities),
            today_completed_tasks=count_today(
                ActivityStatus.COMPLETED
            ),
            today_pending_tasks=count_today(
                ActivityStatus.PENDING
            ),
            today_in_progress_tasks=count_today(
                ActivityStatus.IN_PROGRESS
            ),
        )

    # ========================================================
    # LAND TOTALS (mixed units are kept separate)
    # ========================================================

    @staticmethod
    def _land_totals(
        farms: list[Any],
    ) -> list[LandTotal]:

        totals: dict[str, float] = {}

        for farm in farms:

            area = float(farm.land_area or 0)

            if area <= 0:
                continue

            unit = (farm.land_unit or "Acres").strip()
            key = unit.lower()

            if key in ("acres", "acre"):
                label = "Acres"
            elif key in ("hectares", "hectare"):
                label = "Hectares"
            else:
                label = unit or "Unknown"

            totals[label] = totals.get(label, 0.0) + area

        order = {"Acres": 0, "Hectares": 1}

        return [
            LandTotal(unit=unit, total_area=round(total, 4))
            for unit, total in sorted(
                totals.items(),
                key=lambda item: (order.get(item[0], 9), item[0]),
            )
        ]

    # ========================================================
    # MULTI-FARM ACTIVITIES
    # ========================================================

    def _collect_farm_activity(
        self,
        farms: list[Any],
        today_by_farm: dict[Any, date | None],
        *,
        active_by_farm: dict[Any, Any] | None = None,
    ) -> tuple[
        list[ActivityItem],
        DashboardStats,
        list[tuple[Any, Any]],
        dict[Any, list[Any]],
    ]:

        active_crops: list[tuple[Any, Any]] = []

        today_pairs: list[tuple[Any, Any]] = []
        all_activities: list[Any] = []
        today_by_crop: dict[Any, list[Any]] = {}

        batch_today = getattr(
            self.activity_repository,
            "get_today_activities_by_crops",
            None,
        )
        batch_status_counts = getattr(
            self.activity_repository,
            "count_by_status_for_crop_seasons",
            None,
        )
        use_batch = callable(batch_today) and callable(
            batch_status_counts
        )

        if use_batch:
            crop_dates: dict[Any, date] = {}
            eligible: list[tuple[Any, Any]] = []

            for farm in farms:

                crop = (
                    active_by_farm.get(farm.id)
                    if active_by_farm is not None
                    else self.crop_repository.get_active_by_farm(
                        farm.id
                    )
                )

                if crop is None:
                    continue

                active_crops.append((farm, crop))

                today = today_by_farm.get(farm.id)

                if today is None:
                    continue

                crop_dates[crop.id] = today
                eligible.append((farm, crop))

            grouped_today = (
                batch_today(crop_dates) if crop_dates else {}
            )

            for farm, crop in eligible:
                activities = list(
                    grouped_today.get(crop.id, [])
                )
                today_by_crop[crop.id] = activities
                for activity in activities:
                    today_pairs.append((activity, farm))

            status_counts = (
                batch_status_counts(
                    [crop.id for _, crop in eligible]
                )
                if eligible
                else {}
            )

        else:

            for farm in farms:

                crop = (
                    active_by_farm.get(farm.id)
                    if active_by_farm is not None
                    else self.crop_repository.get_active_by_farm(
                        farm.id
                    )
                )

                if crop is None:
                    continue

                active_crops.append((farm, crop))

                today = today_by_farm.get(farm.id)

                if today is None:
                    continue

                activities = list(
                    self.activity_repository.get_today_activities(
                        crop.id,
                        today,
                    )
                )
                today_by_crop[crop.id] = activities

                for activity in activities:
                    today_pairs.append((activity, farm))

                all_activities.extend(
                    self.activity_repository.get_all_by_crop_season(
                        crop.id
                    )
                )

            status_counts = None

        farm_by_activity = {
            activity.id: farm
            for activity, farm in today_pairs
        }

        sorted_today = self._sort_activities(
            [activity for activity, _ in today_pairs]
        )

        cards = [
            self._activity_to_card(
                activity,
                farm_id=str(farm_by_activity[activity.id].id),
                farm_name=farm_by_activity[activity.id].farm_name,
            )
            for activity in sorted_today
        ]

        if use_batch:
            stats = self._build_stats_from_counts(
                status_counts=status_counts or {},
                today_activities=sorted_today,
            )
        else:
            stats = self._build_stats(
                all_activities=all_activities,
                today_activities=sorted_today,
            )

        return cards, stats, active_crops, today_by_crop

    # ========================================================
    # MAIN DASHBOARD
    # ========================================================

    async def get_dashboard(
        self,
        current_farmer: Farmer,
        *,
        latitude: float | None = None,
        longitude: float | None = None,
    ) -> DashboardResponse:

        # ----------------------------------------------------
        # FARM
        # ----------------------------------------------------

        farms = (
            self.farm_repository
            .get_all_by_farmer(
                current_farmer.id,
            )
        )

        farm = next(
            (
                item
                for item in farms
                if item.is_primary
            ),
            farms[0] if farms else None,
        )

        # Farm-local calendar dates (one per farm). None when a farm's
        # timezone is unresolved. Never silently uses the server date.
        today_by_farm: dict[Any, date | None] = {
            item.id: farm_today(item) for item in farms
        }

        # Batch active-crop lookup (one query for all farms). When the
        # repository does not expose the batch method (test doubles),
        # fall back to the legacy per-farm calls below.
        active_by_farm: dict[Any, Any] | None = None
        prefetched_active_count: int | None = None

        batch_active = getattr(
            self.crop_repository,
            "get_all_active_by_farm_ids",
            None,
        )

        if callable(batch_active):
            active_rows = (
                batch_active([item.id for item in farms])
                if farms
                else []
            )
            active_by_farm = {}
            for row in active_rows:
                active_by_farm.setdefault(row.farm_id, row)
            prefetched_active_count = len(active_rows)

        # ----------------------------------------------------
        # EFFECTIVE TIMEZONE
        #
        # The user's GPS coordinates are the only source for the
        # geographical timezone. None means the greeting is neutral
        # and the client renders no date (never a farm/device
        # timezone substitution).
        # ----------------------------------------------------

        effective_timezone = self._resolve_request_timezone(
            latitude,
            longitude,
            farm,
        )

        # ----------------------------------------------------
        # DEFAULT VALUES
        # ----------------------------------------------------

        active_crop = None

        weather_card = WeatherCard(
            temperature=0,
            humidity=0,
            condition="Unavailable",
            rain_probability=None,
            is_available=False,
        )

        advisor_card = AdvisorCard(
            summary=(
                "No recommendation available."
            ),
            priority="LOW",
            available=False,
        )

        activities_card: list[
            ActivityItem
        ] = []

        stats = DashboardStats(
            total_tasks=0,
            pending_tasks=0,
            in_progress_tasks=0,
            completed_tasks=0,
            skipped_tasks=0,
            today_tasks=0,
            today_completed_tasks=0,
            today_pending_tasks=0,
            today_in_progress_tasks=0,
        )

        ask_fm_card = AskFMCard(
            active_session=False,
        )

        # ----------------------------------------------------
        # ASK FARMATE
        # ----------------------------------------------------

        has_active_session = getattr(
            self.session_repository,
            "has_active_session",
            None,
        )

        if callable(has_active_session):
            session_active = bool(
                has_active_session(current_farmer.id)
            )
        else:
            session_active = (
                self.session_repository.get_active_session(
                    current_farmer.id,
                )
                is not None
            )

        if session_active:

            ask_fm_card = AskFMCard(
                active_session=True,
            )

        # ----------------------------------------------------
        # FARM DATA
        # ----------------------------------------------------

        if farm is None:

            return DashboardResponse(
                greeting=self.get_greeting(effective_timezone),
            timezone=effective_timezone,

                farmer=FarmerCard(
                    id=str(
                        current_farmer.id,
                    ),
                    full_name=(
                        current_farmer
                        .user
                        .full_name
                    ),
                    preferred_language=(
                        current_farmer
                        .preferred_language
                    ),
                ),

                farm=None,

                farm_count=0,
                land_totals=[],
                active_crop_count=0,

                active_crop=None,

                weather=weather_card,

                advisor=advisor_card,

                stats=stats,

                activities=[],

                ask_fm=ask_fm_card,
            )

        # ----------------------------------------------------
        # WEATHER
        # ----------------------------------------------------

        weather_card, weather_data = await self._fetch_weather(
            farm,
        )

        # ----------------------------------------------------
        # MULTI-FARM ACTIVITIES + ACTIVE CROPS
        # ----------------------------------------------------

        (
            activities_card,
            stats,
            active_crops,
            today_by_crop,
        ) = self._collect_farm_activity(
            farms,
            today_by_farm,
            active_by_farm=active_by_farm,
        )

        if prefetched_active_count is not None:
            active_crop_count = prefetched_active_count
        else:
            active_crop_count = len(active_crops)

            # Count every active season when the repository supports it
            # (a farm may have more than one active season).
            count_active = getattr(
                self.crop_repository,
                "count_active_by_farm",
                None,
            )

            if count_active is not None:
                active_crop_count = sum(
                    count_active(item.id) for item in farms
                )

        # Prefer the primary farm's active crop for the summary card;
        # otherwise show the first farm with an active crop. Only build
        # the card when the farm's local date is known (never fabricate
        # crop age or progress).
        ordered_farms = (
            [farm] + [item for item in farms if item is not farm]
            if farm is not None
            else farms
        )

        for candidate in ordered_farms:

            match = next(
                (
                    (item_farm, item_crop)
                    for item_farm, item_crop in active_crops
                    if item_farm.id == candidate.id
                ),
                None,
            )

            if match is None:
                continue

            candidate_today = today_by_farm.get(candidate.id)

            if candidate_today is not None:
                active_crop = self._build_crop_card(
                    match[1],
                    candidate_today,
                )

            break

        # ------------------------------------------------
        # AI ADVISOR
        # ------------------------------------------------

        if active_crops:

            if active_by_farm is not None:
                advisor_crop = active_by_farm.get(farm.id)
            else:
                advisor_crop = next(
                    (
                        item_crop
                        for item_farm, item_crop in active_crops
                        if item_farm.id == farm.id
                    ),
                    None,
                )

            advisor_activities = (
                today_by_crop.get(advisor_crop.id)
                if advisor_crop is not None
                else None
            )

            advisor_card = await self._get_advisor(
                current_farmer,
                farms=farms,
                active_crop=advisor_crop,
                today=today_by_farm.get(farm.id),
                activities=advisor_activities,
                weather=weather_data,
            )

        # ----------------------------------------------------
        # FINAL RESPONSE
        # ----------------------------------------------------

        return DashboardResponse(

            greeting=self.get_greeting(effective_timezone),
            timezone=effective_timezone,

            farmer=FarmerCard(
                id=str(
                    current_farmer.id,
                ),
                full_name=(
                    current_farmer
                    .user
                    .full_name
                ),
                preferred_language=(
                    current_farmer
                    .preferred_language
                ),
            ),

            farm=FarmCard(
                id=str(
                    farm.id,
                ),

                farm_name=farm.farm_name,

                village=farm.village,
                mandal=farm.mandal,
                district=farm.district,
                state=farm.state,

                latitude=(
                    float(farm.latitude)
                    if farm.latitude is not None
                    else None
                ),
                longitude=(
                    float(farm.longitude)
                    if farm.longitude is not None
                    else None
                ),

                # Farm-local timezone for the client's date rendering.
                timezone=farm.timezone,

                soil_type=farm.soil_type,

                water_source=farm.water_source,
                water_availability=(
                    farm.water_availability
                ),
                irrigation_method=(
                    farm.irrigation_method
                ),

                land_area=float(
                    farm.land_area,
                ),

                land_unit=farm.land_unit,
            ),

            farm_count=len(farms),
            land_totals=self._land_totals(farms),
            active_crop_count=active_crop_count,

            active_crop=active_crop,

            weather=weather_card,

            advisor=advisor_card,

            stats=stats,

            activities=activities_card,

            ask_fm=ask_fm_card,
        )
