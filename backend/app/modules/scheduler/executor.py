"""
Per-job handlers for the persistent scheduler (Phase 05/06).

Each handler executes one scheduled run against the real services
(weather cache, advisor planner, activity evaluation, session cleanup).
Handlers are idempotent at the side-effect level so a lease-fence
re-run does not duplicate user-visible effects (notifications).

Outcomes:
- ``JobOutcome(status="ok")``     -> execution SUCCEEDED
- ``JobOutcome(status="skipped", message=...)`` -> execution SKIPPED
- exception                        -> execution retry/FAILED path
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from uuid import UUID

from app.core.config import settings
from app.core.timezone_utils import farm_today, local_to_utc, utc_now
from app.modules.activity.repository import ActivityRepository
from app.modules.ai_engine.advisor_planner import AdvisorPlanner
from app.modules.ai_engine.context import AIContext
from app.modules.chat.session_repository import SessionRepository
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.farm.repository import FarmRepository
from app.modules.farmer.repository import FarmerRepository
from app.modules.notifications.models import (
    Notification,
    NotificationPriority,
    NotificationType,
)
from app.modules.notifications.repository import NotificationRepository
from app.modules.notifications.service_outbox import enqueue_notification
from app.modules.weather.service import WeatherService

logger = logging.getLogger(__name__)

ACTIVITY_NOTIFICATION_TITLE = "Today's Crop Activities"
ADVISORY_NOTIFICATION_TITLE = "Today's AI Advice"


@dataclass(frozen=True)
class JobOutcome:
    status: str  # "ok" | "skipped"
    message: str | None = None


class SchedulerJobExecutor:

    def __init__(
        self,
        db,
        *,
        farm_repository: FarmRepository | None = None,
        farmer_repository: FarmerRepository | None = None,
        crop_repository: CropSeasonRepository | None = None,
        activity_repository: ActivityRepository | None = None,
        notification_repository: NotificationRepository | None = None,
        session_repository: SessionRepository | None = None,
        weather_service: WeatherService | None = None,
        advisor_planner: AdvisorPlanner | None = None,
    ):
        self.db = db
        self.farm_repository = farm_repository or FarmRepository(db)
        self.farmer_repository = farmer_repository or FarmerRepository(db)
        self.crop_repository = crop_repository or CropSeasonRepository(db)
        self.activity_repository = activity_repository or ActivityRepository(db)
        self.notification_repository = (
            notification_repository or NotificationRepository(db)
        )
        self.session_repository = session_repository or SessionRepository(db)
        self.weather_service = weather_service or WeatherService()
        self.advisor_planner = advisor_planner or AdvisorPlanner()

    # ============================================================
    # WEATHER REFRESH (05:45 farm-local)
    # ============================================================

    async def execute_weather_refresh(
        self,
        farm_id: UUID,
    ) -> JobOutcome:
        farm = self.farm_repository.get_by_id(farm_id)
        if farm is None:
            return JobOutcome("skipped", "farm not found")

        if farm.latitude is None or farm.longitude is None:
            return JobOutcome(
                "skipped",
                "farm has no coordinates",
            )

        weather = await self.weather_service.get_current_weather(
            latitude=farm.latitude,
            longitude=farm.longitude,
            location=(
                f"{farm.village}, {farm.district}"
                if farm.village and farm.district
                else None
            ),
        )

        # ------------------------------------------------
        # Relevant weather alerts from actual provider data.
        # No value is ever invented: a missing measurement
        # simply produces no alert for that hazard.
        # ------------------------------------------------
        from app.modules.farmer.models import Farmer
        from app.modules.notifications import reminders

        if getattr(weather, "stale", False):
            # The provider failed and the cache served an old payload:
            # never turn stale measurements into a fresh alert.
            logger.warning(
                "Skipping weather alerts for farm %s: weather data is stale.",
                farm.id,
            )
            return JobOutcome("ok")

        preference = reminders.get_or_create_preferences(
            self.db, farm.farmer_id
        )

        farmer = (
            self.db.query(Farmer)
            .filter(Farmer.id == farm.farmer_id)
            .first()
        )

        import app.modules.scheduler.executor as _self  # noqa: F401

        crop = self.crop_repository.get_active_by_farm(farm.id)

        created = reminders.enqueue_weather_alerts(
            self.db,
            farm=farm,
            weather_data=weather.data,
            preference=preference,
            language=reminders.language_code(
                farmer.preferred_language if farmer else None
            ),
            crop=crop,
        )

        if created:
            self.db.commit()

        return JobOutcome("ok")

    # ============================================================
    # CROP ACTIVITY EVALUATION (05:50 farm-local)
    # ============================================================

    async def execute_crop_activity_evaluation(
        self,
        farm_id: UUID,
    ) -> JobOutcome:
        farm = self.farm_repository.get_by_id(farm_id)
        if farm is None:
            return JobOutcome("skipped", "farm not found")

        crop = self.crop_repository.get_active_by_farm(farm_id)
        if crop is None:
            return JobOutcome("skipped", "no active crop season")

        today = farm_today(farm)
        if today is None:
            return JobOutcome("skipped", "farm has no timezone")

        from app.modules.crop_season.models import (
            CropSeason,
            CropSeasonStatus,
        )
        from app.modules.crop_stage.models import (
            CropStage,
            CropStageStatus,
        )
        from app.modules.farmer.models import Farmer
        from app.modules.notifications import reminders

        preference = reminders.get_or_create_preferences(
            self.db, farm.farmer_id
        )

        farmer = (
            self.db.query(Farmer)
            .filter(Farmer.id == farm.farmer_id)
            .first()
        )

        language = reminders.language_code(
            farmer.preferred_language if farmer else None
        )

        activities = self.activity_repository.get_today_activities(
            crop.id,
            today,
        )

        midnight = _farm_local_midnight(farm)

        # ----------------------------------------------------
        # Morning briefing (respects preferences and quiet hours)
        # ----------------------------------------------------
        if (
            activities
            and preference.morning_briefing_enabled
            and midnight is not None
            and not self.notification_repository.get_by_farmer_and_type_since(
                farmer_id=farm.farmer_id,
                type=NotificationType.SYSTEM,
                since=midnight,
            )
        ):
            titles = [a.title for a in activities[:8]]
            summary = ", ".join(titles)
            if len(activities) > 8:
                summary += f" (+{len(activities) - 8} more)"

            delivery = reminders.daily_summary_delivery(farm, preference)

            if delivery is not None:
                enqueue_notification(
                    db=self.db,
                    farmer_id=farm.farmer_id,
                    farm_id=farm.id,
                    title=reminders.message(language, "summary_title"),
                    message=summary,
                    notification_type=NotificationType.SYSTEM,
                    idempotency_key=(
                        f"daily_activity_summary:{farm.id}:{today}"
                    ),
                    scheduled_delivery_at=delivery,
                    farm_local_scheduled_date=today,
                    farm_timezone=farm.timezone or "UTC",
                    crop_season_id=crop.id,
                )

        # ----------------------------------------------------
        # Optional evening summary
        # ----------------------------------------------------
        if preference.evening_summary_enabled and activities:
            evening_delivery = reminders.evening_summary_delivery(
                farm, preference
            )

            if evening_delivery is not None:
                enqueue_notification(
                    db=self.db,
                    farmer_id=farm.farmer_id,
                    farm_id=farm.id,
                    title=reminders.message(language, "evening_title"),
                    message=reminders.message(
                        language,
                        "evening_body",
                        farm=farm.farm_name,
                        count=len(
                            [
                                item
                                for item in activities
                                if item.status.value
                                in ("PENDING", "IN_PROGRESS")
                            ]
                        ),
                    ),
                    notification_type=NotificationType.SYSTEM,
                    idempotency_key=(
                        f"evening_activity_summary:{farm.id}:{today}"
                    ),
                    scheduled_delivery_at=evening_delivery,
                    farm_local_scheduled_date=today,
                    farm_timezone=farm.timezone or "UTC",
                    crop_season_id=crop.id,
                )

        # ----------------------------------------------------
        # Per-activity reminders, overdue alerts, stage and
        # harvest reminders. All idempotent.
        # ----------------------------------------------------
        reminders.sync_farm_activity_reminders(self.db, farm=farm)

        reminders.generate_overdue_alerts(
            self.db, farm=farm, today=today
        )

        active_crops = (
            self.db.query(CropSeason)
            .filter(
                CropSeason.farm_id == farm.id,
                CropSeason.status == CropSeasonStatus.ACTIVE,
            )
            .all()
        )

        for active_crop in active_crops:
            stage = (
                self.db.query(CropStage)
                .filter(
                    CropStage.crop_season_id == active_crop.id,
                    CropStage.status == CropStageStatus.ACTIVE,
                )
                .first()
            )

            if stage is not None:
                reminders.generate_stage_alert(
                    self.db,
                    farm=farm,
                    crop=active_crop,
                    stage=stage,
                    today=today,
                )

            reminders.generate_harvest_reminder(
                self.db,
                farm=farm,
                crop=active_crop,
                today=today,
            )

        self.db.commit()
        return JobOutcome("ok")

    # ============================================================
    # DAILY AI ADVISORY (06:00 farm-local)
    # ============================================================

    async def execute_daily_ai_advisory(
        self,
        farm_id: UUID,
    ) -> JobOutcome:
        farm = self.farm_repository.get_by_id(farm_id)
        if farm is None:
            return JobOutcome("skipped", "farm not found")

        if farm.latitude is None or farm.longitude is None:
            return JobOutcome("skipped", "farm has no coordinates")

        crop = self.crop_repository.get_active_by_farm(farm_id)
        if crop is None:
            return JobOutcome("skipped", "no active crop season")

        # Advisory is per-farm (unlike the manual /run endpoint, which
        # keeps the legacy primary-farm selection). Each farm schedule
        # therefore produces advice about *that* farm.
        today = farm_today(farm)
        if today is None:
            return JobOutcome("skipped", "farm has no timezone")

        from app.modules.notifications import reminders

        preference = reminders.get_or_create_preferences(
            self.db, farm.farmer_id
        )

        if not preference.ai_recommendations_enabled:
            return JobOutcome("skipped", "AI recommendations disabled")

        crop_age_days = max(0, (today - crop.sowing_date).days)

        activities = self.activity_repository.get_today_activities(
            crop.id,
            today,
        )

        location = ", ".join(
            filter(None, [farm.village, farm.district])
        )

        weather = (
            await self.weather_service.get_current_weather(
                latitude=farm.latitude,
                longitude=farm.longitude,
                location=location or None,
            )
        ).data

        context = AIContext(
            crop_name=crop.crop_name,
            crop_variety=crop.crop_variety,
            crop_age_days=crop_age_days,
            soil_type=farm.soil_type,
            location=location,
            weather=weather.weather_condition,
            temperature=weather.temperature,
            humidity=weather.humidity or 0,
            rain_probability=weather.rain_probability or 0,
            today_activities=[activity.title for activity in activities],
        )

        advice = await self.advisor_planner.generate_daily_advice(
            context=context,
        )

        # Idempotent side effect: one advisory notification per farmer
        # per farm-local day.
        midnight = _farm_local_midnight(farm)
        if midnight is not None:
            if self.notification_repository.get_by_farmer_and_type_since(
                farmer_id=farm.farmer_id,
                type=NotificationType.AI_ADVISOR,
                since=midnight,
            ):
                return JobOutcome("ok")

        # Notification + durable push-delivery record in ONE transaction.
        # Duplicate suppression is handled by the outbox idempotency key,
        # so a lease-fenced re-run can never create a second advisory
        # notification for the same farm-local day.
        notification = enqueue_notification(
            db=self.db,
            farmer_id=farm.farmer_id,
            farm_id=farm.id,
            title=ADVISORY_NOTIFICATION_TITLE,
            message=advice.summary,
            notification_type=NotificationType.AI_ADVISOR,
            idempotency_key=f"daily_ai_advisory:{farm.id}:{today}",
            scheduled_delivery_at=(
                reminders.delivery_instant(
                    farm,
                    day=today,
                    hour=6,
                    minute=0,
                    preference=preference,
                )
                or utc_now()
            ),
            farm_local_scheduled_date=today,
            farm_timezone=farm.timezone or "UTC",
            crop_season_id=crop.id,
        )
        self.db.commit()
        return JobOutcome("ok")

    # ============================================================
    # GLOBAL MAINTENANCE (UTC)
    # ============================================================

    async def execute_expired_session_cleanup(
        self,
    ) -> JobOutcome:
        self.session_repository.delete_expired_sessions(
            utc_now(),
        )
        return JobOutcome("ok")


def _farm_local_reminder_time(farm, *, hour: int) -> datetime | None:
    """
    A farm-local time today as a UTC instant.

    ``hour`` is 0-23.  Used for the daily summary (7 AM default)
    and any future date-only activity reminders.

    Returns None when the farm has no timezone (cannot compute a
    farm-local time without a geographical timezone).
    """
    today = farm_today(farm)
    if today is None:
        return None
    local_time = datetime.combine(today, datetime.min.time()).replace(
        hour=hour,
    )
    if farm.timezone:
        return local_to_utc(local_time, farm.timezone)
    return None


def _farm_local_midnight(farm) -> datetime | None:
    """Farm-local midnight (start of today) as a UTC instant."""
    return _farm_local_reminder_time(farm, hour=0)
