"""Activity-aware notification generation and reconciliation.

Extends the existing Notification / outbox / scheduler pipeline. It does not
create a second notification engine.

Rules:
- agricultural dates are farm-local; absolute delivery times are UTC
  instants converted from farm-local wall-clock times;
- quiet hours move delivery to the end of the quiet window;
- activity reminders are idempotent (stable keys) and cancelled whenever the
  activity changes;
- delivery-time validation in the scheduler dispatcher rejects obsolete rows.
"""

from __future__ import annotations

import logging
from datetime import date, datetime, time, timedelta
from uuid import UUID

from sqlalchemy.orm import Session

from app.core.timezone_utils import (
    farm_today,
    local_to_utc,
    utc_now,
)
from app.modules.activity.models import Activity, ActivityStatus
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
)
from app.modules.crop_stage.models import (
    CropStage,
    CropStageStatus,
)
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.notifications.models import (
    NotificationPriority,
    NotificationType,
)
from app.modules.notifications.models_preferences import (
    NotificationPreference,
)
from app.modules.notifications.repository_outbox import (
    NotificationOutboxRepository,
)
from app.modules.notifications.service_outbox import enqueue_notification

logger = logging.getLogger(__name__)

OPEN_STATUSES = (
    ActivityStatus.PENDING,
    ActivityStatus.IN_PROGRESS,
)

HISTORICAL_CROP_STATUSES = (
    CropSeasonStatus.HARVESTED,
    CropSeasonStatus.CANCELLED,
)

# How far ahead activity reminders are materialised. The daily evaluation job
# runs `sync_farm_activity_reminders`, which tops the horizon up again.
REMINDER_HORIZON_DAYS = 7

# Overdue alert cadence: first morning, then every three days.
OVERDUE_REPEAT_DAYS = 3


# ============================================================
# LANGUAGE / MESSAGE CATALOG
# ============================================================


def language_code(preferred_language: str | None) -> str:
    text = (preferred_language or "").strip().lower()

    if not text:
        return "en"

    if "తెలుగు" in text or text.startswith("telugu") or text == "te":
        return "te"

    if (
        "हिन्दी" in text
        or "हिंदी" in text
        or text.startswith("hindi")
        or text == "hi"
    ):
        return "hi"

    return "en"


_MESSAGES: dict[str, dict[str, str]] = {
    "en": {
        "advance_title": "Upcoming activity",
        "advance_body": "{crop}: {title} is planned for tomorrow.",
        "today_title": "Today's activity",
        "today_body": "{crop}: {title} is due today.",
        "overdue_title": "Activity overdue",
        "overdue_body": "{crop}: {title} was due on {date}.",
        "stage_title": "Crop stage update",
        "stage_body": "{crop}: {stage} is your current stage.",
        "harvest_title": "Harvest reminder",
        "harvest_body": (
            "{crop}: harvest is estimated around {date}. "
            "This is an estimate, not a confirmed date."
        ),
        "schedule_title": "Schedule updated",
        "schedule_body": "{crop}: {count} activities were rescheduled.",
        "summary_title": "Today's Crop Activities",
        "evening_title": "Evening summary",
        "evening_body": "{farm}: {count} activities are still open today.",
        "weatherRainTitle": "Rain expected",
        "weatherRainBody": "Rain probability is {value}%. Consider postponing irrigation or spraying.",
        "weatherWindTitle": "Strong winds",
        "weatherWindBody": "Wind speed is about {value} km/h. Avoid spraying.",
        "weatherHeatTitle": "High temperature",
        "weatherHeatBody": "Temperature is about {value} C. Check crop water needs.",
    },
    "te": {
        "advance_title": "రాబోయే పని",
        "advance_body": "{crop}: {title} రేపటికి ప్రణాళిక చేయబడింది.",
        "today_title": "ఈరోజు పని",
        "today_body": "{crop}: {title} ఈరోజు చేయాలి.",
        "overdue_title": "పని గడువు మించింది",
        "overdue_body": "{crop}: {title} గడువు {date}.",
        "stage_title": "పంట దశ నవీకరణ",
        "stage_body": "{crop}: {stage} ప్రస్తుత దశ.",
        "harvest_title": "కోత గుర్తుచేసుకోవడం",
        "harvest_body": (
            "{crop}: కోత సుమారు {date}. ఇది అంచనా మాత్రమే."
        ),
        "schedule_title": "షెడ్యూల్ నవీకరించబడింది",
        "schedule_body": "{crop}: {count} పనులు మళ్లీ నిర్ణయించబడ్డాయి.",
        "summary_title": "ఈరోజు పంట పనులు",
        "evening_title": "సాయంత్ర సారాంశం",
        "evening_body": "{farm}: ఈరోజు {count} పనులు ఇంకా మిగిలి ఉన్నాయి.",
        "weatherRainTitle": "వర్షం అవకాశం",
        "weatherRainBody": "వర్ష సంభావ్యత {value}%. నీటిపారుదల లేదా పిచికారీ వాయిదా వేయండి.",
        "weatherWindTitle": "బలమైన గాలులు",
        "weatherWindBody": "గాలి వేగం సుమారు {value} కి.మీ/గం. పిచికారీ చేయవద్దు.",
        "weatherHeatTitle": "అధిక ఉష్ణోగ్రత",
        "weatherHeatBody": "ఉష్ణోగ్రత సుమారు {value} C. పంట నీటి అవసరాన్ని చూడండి.",
    },
    "hi": {
        "advance_title": "आगामी कार्य",
        "advance_body": "{crop}: {title} कल के लिए नियोजित है।",
        "today_title": "आज का कार्य",
        "today_body": "{crop}: {title} आज करना है।",
        "overdue_title": "कार्य अतिदेय",
        "overdue_body": "{crop}: {title} की तिथि {date} थी।",
        "stage_title": "फसल चरण अपडेट",
        "stage_body": "{crop}: {stage} आपका वर्तमान चरण है।",
        "harvest_title": "कटाई अनुस्मारक",
        "harvest_body": (
            "{crop}: कटाई लगभग {date}। यह केवल अनुमान है।"
        ),
        "schedule_title": "शेड्यूल अपडेट हुआ",
        "schedule_body": "{crop}: {count} कार्य पुनर्निर्धारित हुए।",
        "summary_title": "आज के फसल कार्य",
        "evening_title": "शाम का सारांश",
        "evening_body": "{farm}: आज {count} कार्य अभी बाकी हैं।",
        "weatherRainTitle": "बारिश की संभावना",
        "weatherRainBody": "बारिश की संभावना {value}% है। सिंचाई या छिड़काव टालें।",
        "weatherWindTitle": "तेज़ हवाएँ",
        "weatherWindBody": "हवा की गति लगभग {value} किमी/घंटा है। छिड़काव न करें।",
        "weatherHeatTitle": "अधिक तापमान",
        "weatherHeatBody": "तापमान लगभग {value} C है। फसल की पानी की जरूरत देखें।",
    },
}


def message(language: str, key: str, **values) -> str:
    catalog = _MESSAGES.get(language) or _MESSAGES["en"]
    template = catalog.get(key) or _MESSAGES["en"].get(key, key)
    try:
        return template.format(**values)
    except (KeyError, IndexError):
        return template


# ============================================================
# PREFERENCES
# ============================================================


def get_or_create_preferences(
    db: Session,
    farmer_id: UUID,
) -> NotificationPreference:
    preference = (
        db.query(NotificationPreference)
        .filter(NotificationPreference.farmer_id == farmer_id)
        .first()
    )

    if preference is None:
        preference = NotificationPreference(farmer_id=farmer_id)
        db.add(preference)
        db.flush()

    return preference


# ============================================================
# QUIET HOURS
# ============================================================


def is_quiet_hour(local_dt: datetime, preference: NotificationPreference) -> bool:
    if not preference.quiet_hours_enabled:
        return False

    start = preference.quiet_hours_start_hour
    end = preference.quiet_hours_end_hour

    if start == end:
        return False

    hour = local_dt.hour

    if start < end:
        return start <= hour < end

    return hour >= start or hour < end


def move_out_of_quiet_hours(
    local_dt: datetime,
    preference: NotificationPreference,
) -> datetime:
    if not is_quiet_hour(local_dt, preference):
        return local_dt

    start = preference.quiet_hours_start_hour
    end = preference.quiet_hours_end_hour

    if start < end:
        return local_dt.replace(hour=end, minute=0, second=0, microsecond=0)

    if local_dt.hour >= start:
        return (local_dt + timedelta(days=1)).replace(
            hour=end, minute=0, second=0, microsecond=0
        )

    return local_dt.replace(hour=end, minute=0, second=0, microsecond=0)


def delivery_instant(
    farm: Farm,
    *,
    day: date,
    hour: int,
    minute: int,
    preference: NotificationPreference,
) -> datetime | None:
    timezone_id = getattr(farm, "timezone", None)

    if not timezone_id:
        return None

    local_dt = datetime.combine(day, time(hour=hour, minute=minute))

    local_dt = move_out_of_quiet_hours(local_dt, preference)

    return local_to_utc(local_dt, timezone_id)


# ============================================================
# REMINDER ENQUEUE / CANCEL
# ============================================================


def _farmer_for_farm(db: Session, farm: Farm) -> Farmer | None:
    return db.query(Farmer).filter(Farmer.id == farm.farmer_id).first()


def _crop_for_activity(activity: Activity) -> CropSeason | None:
    return activity.crop_season


def enqueue_activity_reminders(
    db: Session,
    *,
    farm: Farm,
    activity: Activity,
    preference: NotificationPreference,
    horizon_days: int = REMINDER_HORIZON_DAYS,
    now: datetime | None = None,
) -> int:
    """Materialise the near-term reminders for one open activity."""
    if not preference.activity_reminders_enabled:
        return 0

    if activity.status not in OPEN_STATUSES:
        return 0

    crop = _crop_for_activity(activity)

    if crop is None or crop.status in HISTORICAL_CROP_STATUSES:
        return 0

    today = farm_today(farm)

    if today is None:
        return 0

    farmer = _farmer_for_farm(db, farm)

    if farmer is None:
        return 0

    language = language_code(farmer.preferred_language)

    now = now or utc_now()

    hour = (
        activity.reminder_hour
        if activity.reminder_hour is not None
        else preference.default_reminder_hour
    )
    minute = (
        activity.reminder_minute
        if activity.reminder_minute is not None
        else preference.default_reminder_minute
    )

    candidates: list[tuple[str, date, int, int]] = []

    advance_day = activity.scheduled_date - timedelta(
        days=preference.advance_reminder_days
    )

    if preference.advance_reminder_days >= 0:
        candidates.append(("advance", advance_day, hour, minute))

    candidates.append(("today", activity.scheduled_date, hour, minute))

    # First overdue alert on the following morning.
    candidates.append(
        (
            "overdue",
            activity.scheduled_date + timedelta(days=1),
            preference.morning_briefing_hour,
            0,
        )
    )

    created = 0

    for kind, day, candidate_hour, candidate_minute in candidates:
        if day < today or day > today + timedelta(days=horizon_days):
            continue

        instant = delivery_instant(
            farm,
            day=day,
            hour=candidate_hour,
            minute=candidate_minute,
            preference=preference,
        )

        if instant is None or instant <= now:
            continue

        if kind == "advance":
            title = message(language, "advance_title")
            body = message(
                language,
                "advance_body",
                crop=crop.crop_name,
                title=activity.title,
            )
        elif kind == "today":
            title = message(language, "today_title")
            body = message(
                language,
                "today_body",
                crop=crop.crop_name,
                title=activity.title,
            )
        else:
            title = message(language, "overdue_title")
            body = message(
                language,
                "overdue_body",
                crop=crop.crop_name,
                title=activity.title,
                date=activity.scheduled_date.isoformat(),
            )

        notification = enqueue_notification(
            db=db,
            farmer_id=farm.farmer_id,
            farm_id=farm.id,
            crop_season_id=crop.id,
            activity_id=activity.id,
            source_activity_id=activity.id,
            source_activity_date=activity.scheduled_date,
            title=title,
            message=body,
            notification_type=NotificationType.SYSTEM,
            priority=(
                NotificationPriority.HIGH
                if kind == "overdue"
                else NotificationPriority.MEDIUM
            ),
            # The first overdue reminder shares the periodic generator's
            # key, so the two producers can never deliver it twice.
            idempotency_key=(
                (
                    f"overdue_activity:{activity.id}:"
                    f"{day.isoformat()}:"
                    f"{((day - activity.scheduled_date).days - 1) // OVERDUE_REPEAT_DAYS}"
                )
                if kind == "overdue"
                else (
                    f"activity_reminder:{activity.id}:{kind}:"
                    f"{day.isoformat()}"
                )
            ),
            scheduled_delivery_at=instant,
            farm_local_scheduled_date=day,
            farm_timezone=farm.timezone or "UTC",
        )

        if notification is not None:
            created += 1

    return created


def cancel_activity_reminders(db: Session, activity_id: UUID) -> int:
    return NotificationOutboxRepository(
        db
    ).cancel_pending_for_activity(activity_id)


def cancel_crop_activity_reminders(db: Session, crop_id: UUID) -> int:
    return NotificationOutboxRepository(
        db
    ).cancel_pending_for_crop_activities(crop_id)


def reconcile_activity_reminders(db: Session, activity: Activity) -> int:
    """
    Cancel obsolete reminders and regenerate applicable ones.

    Does NOT commit: the caller's schedule transaction owns the commit, so
    a rejected mutation leaves reminders untouched.
    """
    cancel_activity_reminders(db, activity.id)

    crop = _crop_for_activity(activity)

    if crop is None or crop.farm is None:
        return 0

    if crop.status in HISTORICAL_CROP_STATUSES:
        return 0

    preference = get_or_create_preferences(db, crop.farm.farmer_id)

    return enqueue_activity_reminders(
        db,
        farm=crop.farm,
        activity=activity,
        preference=preference,
    )


def sync_farm_activity_reminders(
    db: Session,
    *,
    farm: Farm,
    now: datetime | None = None,
) -> int:
    """Top up the reminder horizon for every open activity on a farm."""
    today = farm_today(farm)

    if today is None:
        return 0

    preference = get_or_create_preferences(db, farm.farmer_id)

    activities = (
        db.query(Activity)
        .join(CropSeason, CropSeason.id == Activity.crop_season_id)
        .filter(
            CropSeason.farm_id == farm.id,
            CropSeason.status.notin_(HISTORICAL_CROP_STATUSES),
            Activity.status.in_(OPEN_STATUSES),
        )
        .all()
    )

    created = 0

    for activity in activities:
        created += enqueue_activity_reminders(
            db,
            farm=farm,
            activity=activity,
            preference=preference,
            now=now,
        )

    return created


def generate_overdue_alerts(
    db: Session,
    *,
    farm: Farm,
    today: date,
    now: datetime | None = None,
) -> int:
    preference = get_or_create_preferences(db, farm.farmer_id)

    if not preference.overdue_alerts_enabled:
        return 0

    farmer = _farmer_for_farm(db, farm)

    if farmer is None:
        return 0

    language = language_code(farmer.preferred_language)

    overdue = (
        db.query(Activity)
        .join(CropSeason, CropSeason.id == Activity.crop_season_id)
        .filter(
            CropSeason.farm_id == farm.id,
            CropSeason.status.notin_(HISTORICAL_CROP_STATUSES),
            Activity.status.in_(OPEN_STATUSES),
            Activity.scheduled_date < today,
        )
        .all()
    )

    now = now or utc_now()

    created = 0

    for activity in overdue:
        days_overdue = (today - activity.scheduled_date).days

        if days_overdue < 1:
            continue

        if (days_overdue - 1) % OVERDUE_REPEAT_DAYS != 0:
            continue

        instant = delivery_instant(
            farm,
            day=today,
            hour=preference.morning_briefing_hour,
            minute=0,
            preference=preference,
        )

        if instant is None or instant <= now:
            continue

        notification = enqueue_notification(
            db=db,
            farmer_id=farm.farmer_id,
            farm_id=farm.id,
            crop_season_id=activity.crop_season_id,
            activity_id=activity.id,
            source_activity_id=activity.id,
            source_activity_date=activity.scheduled_date,
            title=message(language, "overdue_title"),
            message=message(
                language,
                "overdue_body",
                crop=activity.crop_season.crop_name,
                title=activity.title,
                date=activity.scheduled_date.isoformat(),
            ),
            notification_type=NotificationType.SYSTEM,
            priority=NotificationPriority.HIGH,
            idempotency_key=(
                f"overdue_activity:{activity.id}:{today.isoformat()}:"
                f"{(days_overdue - 1) // OVERDUE_REPEAT_DAYS}"
            ),
            scheduled_delivery_at=instant,
            farm_local_scheduled_date=today,
            farm_timezone=farm.timezone or "UTC",
        )

        if notification is not None:
            created += 1

    return created


def generate_stage_alert(
    db: Session,
    *,
    farm: Farm,
    crop: CropSeason,
    stage: CropStage,
    today: date,
    now: datetime | None = None,
) -> bool:
    preference = get_or_create_preferences(db, farm.farmer_id)

    if not preference.crop_stage_alerts_enabled:
        return False

    farmer = _farmer_for_farm(db, farm)

    if farmer is None:
        return False

    language = language_code(farmer.preferred_language)

    instant = delivery_instant(
        farm,
        day=today,
        hour=preference.morning_briefing_hour,
        minute=0,
        preference=preference,
    )

    now = now or utc_now()

    if instant is None or instant <= now:
        return False

    notification = enqueue_notification(
        db=db,
        farmer_id=farm.farmer_id,
        farm_id=farm.id,
        crop_season_id=crop.id,
        title=message(language, "stage_title"),
        message=message(
            language,
            "stage_body",
            crop=crop.crop_name,
            stage=stage.name,
        ),
        notification_type=NotificationType.SYSTEM,
        idempotency_key=(
            f"stage_alert:{stage.id}:{today.isoformat()}"
        ),
        scheduled_delivery_at=instant,
        farm_local_scheduled_date=today,
        farm_timezone=farm.timezone or "UTC",
    )

    return notification is not None


def generate_harvest_reminder(
    db: Session,
    *,
    farm: Farm,
    crop: CropSeason,
    today: date,
    now: datetime | None = None,
) -> bool:
    preference = get_or_create_preferences(db, farm.farmer_id)

    if not preference.harvest_reminders_enabled:
        return False

    if crop.expected_harvest_date is None:
        return False

    days_until = (crop.expected_harvest_date - today).days

    if days_until < 0 or days_until > 7:
        return False

    # One reminder per week window, not one per day.
    week_bucket = today.isocalendar()[1]

    farmer = _farmer_for_farm(db, farm)

    if farmer is None:
        return False

    language = language_code(farmer.preferred_language)

    instant = delivery_instant(
        farm,
        day=today,
        hour=preference.morning_briefing_hour,
        minute=0,
        preference=preference,
    )

    now = now or utc_now()

    if instant is None or instant <= now:
        return False

    notification = enqueue_notification(
        db=db,
        farmer_id=farm.farmer_id,
        farm_id=farm.id,
        crop_season_id=crop.id,
        title=message(language, "harvest_title"),
        message=message(
            language,
            "harvest_body",
            crop=crop.crop_name,
            date=crop.expected_harvest_date.isoformat(),
        ),
        notification_type=NotificationType.SYSTEM,
        idempotency_key=(
            f"harvest_reminder:{crop.id}:{crop.year}:{week_bucket}"
        ),
        scheduled_delivery_at=instant,
        farm_local_scheduled_date=today,
        farm_timezone=farm.timezone or "UTC",
    )

    return notification is not None


def enqueue_schedule_update(
    db: Session,
    *,
    farm: Farm,
    crop: CropSeason,
    changed_count: int,
    now: datetime | None = None,
) -> bool:
    if changed_count <= 0:
        return False

    preference = get_or_create_preferences(db, farm.farmer_id)

    farmer = _farmer_for_farm(db, farm)

    if farmer is None:
        return False

    language = language_code(farmer.preferred_language)

    today = farm_today(farm)

    if today is None:
        return False

    instant = delivery_instant(
        farm,
        day=today,
        hour=preference.default_reminder_hour,
        minute=preference.default_reminder_minute,
        preference=preference,
    )

    now = now or utc_now()

    if instant is None or instant <= now:
        instant = now

    notification = enqueue_notification(
        db=db,
        farmer_id=farm.farmer_id,
        farm_id=farm.id,
        crop_season_id=crop.id,
        title=message(language, "schedule_title"),
        message=message(
            language,
            "schedule_body",
            crop=crop.crop_name,
            count=changed_count,
        ),
        notification_type=NotificationType.SYSTEM,
        idempotency_key=(
            f"schedule_update:{crop.id}:{crop.schedule_revision}:{changed_count}"
        ),
        scheduled_delivery_at=instant,
        farm_local_scheduled_date=today,
        farm_timezone=farm.timezone or "UTC",
    )

    return notification is not None


def enqueue_weather_alerts(
    db: Session,
    *,
    farm: Farm,
    weather_data,
    preference: NotificationPreference,
    language: str = "en",
    now: datetime | None = None,
    crop: CropSeason | None = None,
) -> int:
    """
    Notify only about hazards the provider actually reported.

    Missing measurements never produce an alert (no fabricated weather).
    When a crop is supplied the alert is linked to it and the crop name
    is included so the warning is not a context-free broadcast.
    """
    if not preference.weather_alerts_enabled:
        return 0

    today = farm_today(farm)

    if today is None:
        return 0

    instant = delivery_instant(
        farm,
        day=today,
        hour=preference.morning_briefing_hour,
        minute=0,
        preference=preference,
    )

    now = now or utc_now()

    if instant is None or instant <= now:
        return 0

    alerts: list[tuple[str, str, str]] = []

    rain = getattr(weather_data, "rain_probability", None)
    if rain is not None and rain >= 60:
        alerts.append(
            (
                "rain",
                message(language, "weatherRainTitle"),
                message(language, "weatherRainBody", value=rain),
            )
        )

    wind = getattr(weather_data, "wind_speed", None)
    if wind is not None and wind >= 30:
        alerts.append(
            (
                "wind",
                message(language, "weatherWindTitle"),
                message(language, "weatherWindBody", value=int(wind)),
            )
        )

    temperature = getattr(weather_data, "temperature", None)
    if temperature is not None and temperature >= 40:
        alerts.append(
            (
                "heat",
                message(language, "weatherHeatTitle"),
                message(language, "weatherHeatBody", value=int(temperature)),
            )
        )

    created = 0

    for kind, title, body in alerts:
        if crop is not None:
            body = f"{crop.crop_name}: {body}"

        notification = enqueue_notification(
            db=db,
            farmer_id=farm.farmer_id,
            farm_id=farm.id,
            crop_season_id=crop.id if crop is not None else None,
            title=title,
            message=body,
            notification_type=NotificationType.WEATHER,
            idempotency_key=f"weather_alert:{farm.id}:{today}:{kind}",
            scheduled_delivery_at=instant,
            farm_local_scheduled_date=today,
            farm_timezone=farm.timezone or "UTC",
        )

        if notification is not None:
            created += 1

    return created


# ============================================================
# DAILY EVALUATION SUPPORT
# ============================================================


def daily_summary_delivery(
    farm: Farm,
    preference: NotificationPreference,
) -> datetime | None:
    today = farm_today(farm)

    if today is None:
        return None

    return delivery_instant(
        farm,
        day=today,
        hour=preference.morning_briefing_hour,
        minute=0,
        preference=preference,
    )


def evening_summary_delivery(
    farm: Farm,
    preference: NotificationPreference,
) -> datetime | None:
    today = farm_today(farm)

    if today is None:
        return None

    return delivery_instant(
        farm,
        day=today,
        hour=preference.evening_summary_hour,
        minute=0,
        preference=preference,
    )
