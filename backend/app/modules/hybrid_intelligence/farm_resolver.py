"""Owner-scoped farm context resolver for Hybrid Intelligence V1.

Resolves farm, crop, task, and weather context from PostgreSQL records
for the authenticated farmer. Never invents data.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date
from uuid import UUID

from app.core.timezone_utils import farm_today
from app.modules.activity.models import ActivityStatus
from app.modules.activity.repository import ActivityRepository
from app.modules.crop_season.models import CropSeasonStatus
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.farm.models import Farm
from app.modules.farm.repository import FarmRepository
from app.modules.farmer.models import Farmer
from app.modules.weather.service import WeatherService
from app.shared.exceptions import WeatherServiceError


@dataclass
class FarmContext:
    """Owner-scoped farm context for local intelligence responses."""

    farmer_id: UUID
    farm_id: UUID | None
    farm_name: str | None
    location: str | None
    soil_type: str | None
    land_area: float | None
    land_unit: str | None
    water_source: str | None
    irrigation_method: str | None
    active_crop_id: UUID | None
    crop_name: str | None
    crop_variety: str | None
    season: str | None
    sowing_date: date | None
    expected_harvest_date: date | None
    crop_age_days: int
    today: date | None
    # Weather fields (no defaults - come before fields with defaults)
    weather_condition: str | None
    temperature: float | None
    humidity: int | None
    rain_probability: int | None
    # Defaulted fields
    has_active_crop: bool = False
    today_activities: list[str] = field(default_factory=list)
    pending_tasks: list[str] = field(default_factory=list)
    completed_tasks_today: int = 0
    region: str | None = None
    latitude: float | None = None
    longitude: float | None = None


class FarmResolver:
    """Resolves owner-scoped farm context for a farmer."""

    def __init__(
        self,
        session,
        farmer: Farmer,
        farm_repository: FarmRepository,
        crop_repository: CropSeasonRepository,
        activity_repository: ActivityRepository,
        weather_service: WeatherService,
    ):
        self.session = session
        self.farmer = farmer
        self.farm_repository = farm_repository
        self.crop_repository = crop_repository
        self.activity_repository = activity_repository
        self.weather_service = weather_service

    def resolve(
        self,
        *,
        farm_id: UUID | None = None,
        language: str | None = None,
    ) -> FarmContext:
        """Resolve farm context for the authenticated farmer.

        Only farms belonging to the authenticated farmer are considered.
        The client-provided farm_id is never trusted for ownership.
        """
        farms = []
        if self.farm_repository is not None:
            try:
                farms = self.farm_repository.get_all_by_farmer(self.farmer.id)
            except Exception:
                farms = []

        farm: Farm | None = None
        if farm_id is not None:
            farm = next(
                (f for f in farms if str(f.id) == str(farm_id)),
                None,
            )
        else:
            farm = self._primary_farm(farms)

        if farm is None:
            return None

        today = farm_today(farm) if farm else None

        crop = None
        if farm is not None and self.crop_repository is not None:
            try:
                crop = self.crop_repository.get_active_by_farm(farm.id)
            except Exception:
                crop = None

        # Crop info
        crop_name = None
        crop_variety = None
        season = None
        sowing_date = None
        expected_harvest_date = None
        crop_age_days = 0
        has_active_crop = False

        if crop is not None:
            crop_name = crop.crop_name
            crop_variety = crop.crop_variety
            season = crop.season.value if hasattr(crop.season, "value") else str(crop.season)
            sowing_date = crop.sowing_date
            expected_harvest_date = crop.expected_harvest_date
            has_active_crop = (
                crop.status == CropSeasonStatus.ACTIVE and crop.is_active
            )
            if today is not None and crop.sowing_date:
                crop_age_days = max(0, (today - crop.sowing_date).days)

        # Activities
        today_activities: list[str] = []
        pending_tasks: list[str] = []
        completed_tasks_today = 0

        if crop is not None and today is not None and self.activity_repository is not None:
            try:
                activities = self.activity_repository.get_today_activities(
                    crop.id, today
                )
            except Exception:
                activities = []
            for activity in activities:
                today_activities.append(activity.title)
                if activity.status == ActivityStatus.PENDING:
                    pending_tasks.append(activity.title)
                elif activity.status == ActivityStatus.COMPLETED:
                    completed_tasks_today += 1

        location = None
        if farm is not None:
            parts = [farm.village, farm.mandal, farm.district, farm.state]
            location = ", ".join(p for p in parts if p) or None

        return FarmContext(
            farmer_id=self.farmer.id,
            farm_id=farm.id if farm else None,
            farm_name=farm.farm_name if farm else None,
            location=location,
            soil_type=farm.soil_type if farm else None,
            land_area=farm.land_area if farm else None,
            land_unit=farm.land_unit if farm else None,
            water_source=farm.water_source if farm else None,
            irrigation_method=farm.irrigation_method if farm else None,
            active_crop_id=crop.id if crop else None,
            crop_name=crop_name,
            crop_variety=crop_variety,
            season=season,
            sowing_date=sowing_date,
            expected_harvest_date=expected_harvest_date,
            crop_age_days=crop_age_days,
            today=today,
            weather_condition=None,
            temperature=None,
            humidity=None,
            rain_probability=None,
            region=farm.state,
            latitude=farm.latitude,
            longitude=farm.longitude,
            has_active_crop=has_active_crop,
            today_activities=today_activities,
            pending_tasks=pending_tasks,
            completed_tasks_today=completed_tasks_today,
        )

    async def load_weather(self, context: FarmContext) -> None:
        if context.latitude is None or context.longitude is None:
            return
        try:
            response = await self.weather_service.get_current_weather(
                latitude=context.latitude, longitude=context.longitude,
                location=context.region or "Farm",
            )
        except WeatherServiceError:
            return
        weather = response.data
        if weather is not None:
            context.weather_condition = weather.weather_condition
            context.temperature = weather.temperature
            context.humidity = weather.humidity
            context.rain_probability = weather.rain_probability

    @staticmethod
    def _primary_farm(farms: list[Farm]) -> Farm | None:
        """Return the primary farm, or the first farm if none is primary."""
        if not farms:
            return None
        for f in farms:
            if f.is_primary:
                return f
        return farms[0]
