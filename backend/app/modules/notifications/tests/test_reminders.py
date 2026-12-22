from datetime import UTC, date, datetime, time, timedelta
from types import SimpleNamespace
from uuid import uuid4

import pytest

import app.modules.notifications.reminders as reminders

from app.modules.activity.models import (
    Activity,
    ActivityPriority,
    ActivitySkipReason,
    ActivitySource,
    ActivityStatus,
    ActivityType,
)
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
    FarmingSeason,
)
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.notifications.models_outbox import (
    NotificationOutbox,
    OutboxStatus,
)
from app.modules.notifications.models_preferences import (
    NotificationPreference,
)
from app.modules.scheduler.dispatcher import _is_valid_delivery_target

TODAY = date(2026, 12, 19)
NOW = datetime(2026, 12, 19, 0, 0, tzinfo=UTC)


@pytest.fixture(autouse=True)
def fixed_today(monkeypatch):
    # Reconciliation reads UTC independently of the farm-local date.
    monkeypatch.setattr(reminders, "utc_now", lambda: NOW)
    monkeypatch.setattr(
        reminders, "farm_today", lambda farm: TODAY
    )


# ============================================================
# BUILDERS
# ============================================================


def make_farmer(db, language="English"):
    user = User(
        id=uuid4(),
        full_name="Reminder Farmer",
        mobile=uuid4().hex[:10],
        email=f"{uuid4().hex[:10]}@test.com",
        password_hash="hash",
        is_active=True,
    )
    db.add(user)
    db.commit()

    farmer = Farmer(
        id=uuid4(),
        user_id=user.id,
        preferred_language=language,
        experience_years=1,
        profile_completion=100,
        onboarding_completed=True,
    )
    db.add(farmer)
    db.commit()
    db.refresh(farmer)

    return farmer


def make_farm(db, farmer):
    farm = Farm(
        id=uuid4(),
        farmer_id=farmer.id,
        farm_name="Reminder Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village",
        latitude=14.9,
        longitude=79.9,
        timezone="Asia/Kolkata",
        land_area=3.0,
        land_unit="Acres",
        is_primary=True,
    )
    db.add(farm)
    db.commit()
    db.refresh(farm)

    return farm


def make_crop(db, farm, status=CropSeasonStatus.ACTIVE):
    crop = CropSeason(
        id=uuid4(),
        farm_id=farm.id,
        crop_name="Rice",
        crop_variety="BPT",
        land_area=1.0,
        land_unit="Acres",
        season=FarmingSeason.KHARIF,
        year=2026,
        sowing_date=TODAY - timedelta(days=20),
        expected_harvest_date=TODAY + timedelta(days=100),
        status=status,
        is_active=status == CropSeasonStatus.ACTIVE,
    )
    db.add(crop)
    db.commit()
    db.refresh(crop)

    return crop


def make_activity(
    db,
    crop,
    *,
    scheduled=TODAY + timedelta(days=2),
    status=ActivityStatus.PENDING,
):
    completed = (
        TODAY
        if status in (ActivityStatus.COMPLETED, ActivityStatus.SKIPPED)
        else None
    )

    activity = Activity(
        id=uuid4(),
        crop_season_id=crop.id,
        activity_type=ActivityType.IRRIGATION,
        title="Irrigate field",
        scheduled_date=scheduled,
        original_scheduled_date=scheduled,
        completed_date=completed,
        status=status,
        priority=ActivityPriority.HIGH,
        source=ActivitySource.AI_PLANNED,
    )
    db.add(activity)
    db.commit()
    db.refresh(activity)

    return activity


def make_env(db, language="English"):
    farmer = make_farmer(db, language)
    farm = make_farm(db, farmer)
    crop = make_crop(db, farm)
    activity = make_activity(db, crop)

    return farmer, farm, crop, activity


# ============================================================
# LANGUAGE
# ============================================================


def test_language_mapping():
    assert reminders.language_code("English") == "en"
    assert reminders.language_code("తెలుగు") == "te"
    assert reminders.language_code("Telugu") == "te"
    assert reminders.language_code("हिन्दी") == "hi"
    assert reminders.language_code("Hindi") == "hi"
    assert reminders.language_code(None) == "en"
    assert reminders.language_code("Tamil") == "en"


def test_messages_exist_in_all_three_languages():
    for language in ("en", "te", "hi"):
        assert reminders.message(language, "today_title")
        assert reminders.message(
            language, "today_body", crop="Rice", title="Irrigation"
        )


# ============================================================
# QUIET HOURS
# ============================================================


def test_quiet_hours_wraparound():
    preference = NotificationPreference(
        quiet_hours_enabled=True,
        quiet_hours_start_hour=21,
        quiet_hours_end_hour=5,
    )

    assert reminders.is_quiet_hour(datetime(2026, 12, 19, 22), preference)
    assert reminders.is_quiet_hour(datetime(2026, 12, 19, 3), preference)
    assert not reminders.is_quiet_hour(datetime(2026, 12, 19, 6), preference)

    moved = reminders.move_out_of_quiet_hours(
        datetime(2026, 12, 19, 22), preference
    )
    assert moved == datetime(2026, 12, 20, 5)

    moved_same_day = reminders.move_out_of_quiet_hours(
        datetime(2026, 12, 19, 3), preference
    )
    assert moved_same_day == datetime(2026, 12, 19, 5)


def test_quiet_hours_non_wraparound_and_disabled():
    preference = NotificationPreference(
        quiet_hours_enabled=True,
        quiet_hours_start_hour=13,
        quiet_hours_end_hour=15,
    )

    assert reminders.is_quiet_hour(datetime(2026, 12, 19, 14), preference)
    assert reminders.move_out_of_quiet_hours(
        datetime(2026, 12, 19, 14), preference
    ) == datetime(2026, 12, 19, 15)

    preference.quiet_hours_enabled = False

    assert not reminders.is_quiet_hour(
        datetime(2026, 12, 19, 14), preference
    )


# ============================================================
# REMINDER GENERATION
# ============================================================


def test_activity_reminders_use_farm_local_time_and_stable_keys(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    created = reminders.enqueue_activity_reminders(
        db,
        farm=farm,
        activity=activity,
        preference=preference,
        now=NOW,
    )

    db.commit()

    assert created == 3

    rows = db.query(NotificationOutbox).all()
    keys = {row.idempotency_key for row in rows}

    assert (
        f"activity_reminder:{activity.id}:advance:"
        f"{(activity.scheduled_date - timedelta(days=1)).isoformat()}"
    ) in keys
    assert (
        f"activity_reminder:{activity.id}:today:"
        f"{activity.scheduled_date.isoformat()}"
    ) in keys

    # Every delivery instant is a UTC instant converted from farm-local
    # time (SQLite drops tzinfo; PostgreSQL keeps it).
    for row in rows:
        assert row.scheduled_delivery_at is not None
        assert row.source_activity_id == activity.id
        assert row.source_activity_date == activity.scheduled_date
        assert row.farm_timezone == "Asia/Kolkata"


def test_activity_reminders_are_idempotent(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    first = reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    second = reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )

    db.commit()

    assert first == 3
    assert second == 0


def test_activity_reminders_respect_toggle_and_resolved_status(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    preference.activity_reminders_enabled = False

    assert (
        reminders.enqueue_activity_reminders(
            db, farm=farm, activity=activity, preference=preference, now=NOW
        )
        == 0
    )

    preference.activity_reminders_enabled = True
    activity.status = ActivityStatus.COMPLETED
    activity.completed_date = TODAY

    assert (
        reminders.enqueue_activity_reminders(
            db, farm=farm, activity=activity, preference=preference, now=NOW
        )
        == 0
    )


def test_reschedule_cancels_old_reminders_and_generates_new(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    db.commit()

    old_rows = db.query(NotificationOutbox).all()
    assert all(row.status == OutboxStatus.PENDING.value for row in old_rows)

    activity.scheduled_date = activity.scheduled_date + timedelta(days=3)

    reminders.reconcile_activity_reminders(db, activity)
    db.commit()

    for row in old_rows:
        db.refresh(row)
        assert row.status == OutboxStatus.CANCELLED.value

    pending = (
        db.query(NotificationOutbox)
        .filter(NotificationOutbox.status == OutboxStatus.PENDING.value)
        .all()
    )

    assert pending
    assert all(
        row.source_activity_date == activity.scheduled_date for row in pending
    )


def test_skip_cancels_and_restore_rearms(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    db.commit()

    activity.status = ActivityStatus.SKIPPED
    activity.completed_date = TODAY
    activity.skip_reason = ActivitySkipReason.RAIN_OR_WEATHER

    reminders.reconcile_activity_reminders(db, activity)
    db.commit()

    assert (
        db.query(NotificationOutbox)
        .filter(NotificationOutbox.status == OutboxStatus.PENDING.value)
        .count()
        == 0
    )

    activity.status = ActivityStatus.PENDING
    activity.completed_date = None
    activity.skip_reason = None

    reminders.reconcile_activity_reminders(db, activity)
    db.commit()

    pending = (
        db.query(NotificationOutbox)
        .filter(NotificationOutbox.status == OutboxStatus.PENDING.value)
        .all()
    )

    assert pending


def test_overdue_alert_cadence(db):
    farmer, farm, crop, activity = make_env(db)
    activity.scheduled_date = TODAY - timedelta(days=1)
    db.commit()

    first = reminders.generate_overdue_alerts(
        db, farm=farm, today=TODAY, now=NOW
    )
    db.commit()

    assert first == 1

    # Two days overdue: not a repeat day.
    activity.scheduled_date = TODAY - timedelta(days=2)
    db.commit()

    assert (
        reminders.generate_overdue_alerts(
            db, farm=farm, today=TODAY, now=NOW
        )
        == 0
    )

    # Four days overdue: repeat day.
    activity.scheduled_date = TODAY - timedelta(days=4)
    db.commit()

    assert (
        reminders.generate_overdue_alerts(
            db, farm=farm, today=TODAY, now=NOW
        )
        == 1
    )


def test_overdue_reminder_is_not_duplicated_by_periodic_generator(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)
    activity.scheduled_date = TODAY - timedelta(days=1)
    db.commit()

    created = reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    db.commit()

    # Only the first overdue reminder is still in the future; advance and
    # today belong to the past day and are skipped.
    assert created == 1

    # The periodic generator must recognise the already-materialised
    # first overdue reminder instead of delivering a second one.
    assert (
        reminders.generate_overdue_alerts(
            db, farm=farm, today=TODAY, now=NOW
        )
        == 0
    )


def test_schedule_update_notification(db):
    farmer, farm, crop, activity = make_env(db)

    created = reminders.enqueue_schedule_update(
        db, farm=farm, crop=crop, changed_count=4, now=NOW
    )
    db.commit()

    assert created is True

    row = db.query(NotificationOutbox).one()
    assert row.idempotency_key.startswith("schedule_update:")

    # No changes -> no notification.
    assert (
        reminders.enqueue_schedule_update(
            db, farm=farm, crop=crop, changed_count=0, now=NOW
        )
        is False
    )


def test_weather_alerts_only_from_reported_values(db):
    from types import SimpleNamespace

    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    data = SimpleNamespace(
        rain_probability=70,
        wind_speed=35.0,
        temperature=41.0,
    )

    created = reminders.enqueue_weather_alerts(
        db,
        farm=farm,
        weather_data=data,
        preference=preference,
        now=NOW,
    )

    db.commit()

    assert created == 3

    # Missing measurements never produce an alert.
    empty = SimpleNamespace(
        rain_probability=None,
        wind_speed=None,
        temperature=None,
    )

    assert (
        reminders.enqueue_weather_alerts(
            db,
            farm=farm,
            weather_data=empty,
            preference=preference,
            now=NOW,
        )
        == 0
    )

    # Same provider values again are deduplicated by idempotency key.
    assert (
        reminders.enqueue_weather_alerts(
            db,
            farm=farm,
            weather_data=data,
            preference=preference,
            now=NOW,
        )
        == 0
    )

    preference.weather_alerts_enabled = False

    assert (
        reminders.enqueue_weather_alerts(
            db,
            farm=farm,
            weather_data=SimpleNamespace(
                rain_probability=90,
                wind_speed=50.0,
                temperature=45.0,
            ),
            preference=preference,
            now=NOW,
        )
        == 0
    )


def test_weather_alerts_carry_crop_context(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    created = reminders.enqueue_weather_alerts(
        db,
        farm=farm,
        weather_data=SimpleNamespace(
            rain_probability=80,
            wind_speed=None,
            temperature=None,
        ),
        preference=preference,
        now=NOW,
        crop=crop,
    )

    db.commit()

    assert created == 1
    row = (
        db.query(NotificationOutbox)
        .filter(NotificationOutbox.notification_type == "WEATHER")
        .one()
    )
    assert row.crop_season_id == crop.id
    from app.modules.notifications.models import Notification

    notification = db.query(Notification).filter(
        Notification.id == row.notification_id
    ).one()
    assert notification.message.startswith(f"{crop.crop_name}:")


# ============================================================
# DELIVERY-TIME VALIDATION
# ============================================================


def test_delivery_validation_rejects_resolved_and_rescheduled(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    db.commit()

    row = (
        db.query(NotificationOutbox)
        .filter(NotificationOutbox.source_activity_id == activity.id)
        .first()
    )

    valid, reason = _is_valid_delivery_target(db, row, NOW, catchup_days=3)
    assert valid is True, reason

    activity.scheduled_date = activity.scheduled_date + timedelta(days=2)
    db.commit()

    valid, reason = _is_valid_delivery_target(db, row, NOW, catchup_days=3)
    assert valid is False
    assert reason == "activity rescheduled"

    activity.scheduled_date = row.source_activity_date
    activity.status = ActivityStatus.COMPLETED
    activity.completed_date = TODAY
    db.commit()

    valid, reason = _is_valid_delivery_target(db, row, NOW, catchup_days=3)
    assert valid is False
    assert reason is not None and reason.startswith("activity resolved")


def test_delivery_validation_rejects_harvested_crop(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    db.commit()

    row = db.query(NotificationOutbox).first()

    crop.status = CropSeasonStatus.HARVESTED
    crop.is_active = False
    db.commit()

    valid, reason = _is_valid_delivery_target(db, row, NOW, catchup_days=3)
    assert valid is False
    assert "crop season not active" in reason


def test_delivery_validation_enforces_changed_preferences_and_quiet_hours(db):
    farmer, farm, crop, activity = make_env(db)
    preference = reminders.get_or_create_preferences(db, farmer.id)

    reminders.enqueue_activity_reminders(
        db, farm=farm, activity=activity, preference=preference, now=NOW
    )
    db.commit()

    row = (
        db.query(NotificationOutbox)
        .filter(NotificationOutbox.source_activity_id == activity.id)
        .first()
    )

    preference.activity_reminders_enabled = False
    db.commit()

    valid, reason = _is_valid_delivery_target(db, row, NOW, catchup_days=3)
    assert valid is False
    assert reason == "activity reminders disabled"

    preference.activity_reminders_enabled = True
    preference.quiet_hours_enabled = True
    preference.quiet_hours_start_hour = 4
    preference.quiet_hours_end_hour = 6
    db.commit()

    valid, reason = _is_valid_delivery_target(db, row, NOW, catchup_days=3)
    assert valid is False
    assert reason == "quiet hours"


# ============================================================
# PREFERENCES API
# ============================================================


def test_preferences_api_defaults_and_update(db):
    from fastapi.testclient import TestClient

    from app.core.auth import get_current_user
    from app.database.session import get_db
    from app.main import app

    farmer = make_farmer(db)

    def override_db():
        yield db

    def override_user():
        return db.query(User).first()

    app.dependency_overrides[get_db] = override_db
    app.dependency_overrides[get_current_user] = override_user

    try:
        client = TestClient(app)

        response = client.get("/api/v1/notifications/preferences")
        assert response.status_code == 200

        data = response.json()["data"]
        assert data["morning_briefing_enabled"] is True
        assert data["quiet_hours_start_hour"] == 21
        assert data["advance_reminder_days"] == 1

        updated = client.patch(
            "/api/v1/notifications/preferences",
            json={
                "morning_briefing_hour": 7,
                "quiet_hours_enabled": False,
                "advance_reminder_days": 2,
            },
        )
        assert updated.status_code == 200

        payload = updated.json()["data"]
        assert payload["morning_briefing_hour"] == 7
        assert payload["quiet_hours_enabled"] is False
        assert payload["advance_reminder_days"] == 2

        invalid = client.patch(
            "/api/v1/notifications/preferences",
            json={"morning_briefing_hour": 25},
        )
        assert invalid.status_code == 422
    finally:
        app.dependency_overrides.clear()
