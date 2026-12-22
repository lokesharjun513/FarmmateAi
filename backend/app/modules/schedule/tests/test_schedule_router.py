from datetime import date, timedelta
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

import app.modules.schedule.service as schedule_service
from app.core.dependencies import get_current_farmer
from app.database.session import get_db
from app.main import app
from app.modules.activity.models import (
    Activity,
    ActivityPriority,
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

TODAY = date(2026, 12, 19)

BASE = "/api/v1/schedule"


@pytest.fixture(autouse=True)
def fixed_today(monkeypatch):
    monkeypatch.setattr(
        schedule_service,
        "farm_today",
        lambda farm: TODAY,
    )


# ============================================================
# BUILDERS
# ============================================================


def make_farmer(db, name="Router Farmer"):
    user = User(
        id=uuid4(),
        full_name=name,
        mobile=f"{uuid4().hex[:10]}",
        email=f"{uuid4().hex[:10]}@test.com",
        password_hash="hash",
        is_active=True,
    )
    db.add(user)
    db.commit()

    farmer = Farmer(
        id=uuid4(),
        user_id=user.id,
        preferred_language="English",
        experience_years=2,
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
        farm_name="Router Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village",
        latitude=14.9,
        longitude=79.9,
        timezone="Asia/Kolkata",
        land_area=4.0,
        land_unit="Acres",
        is_primary=True,
    )
    db.add(farm)
    db.commit()
    db.refresh(farm)

    return farm


def make_crop(db, farm):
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
        status=CropSeasonStatus.ACTIVE,
        is_active=True,
    )
    db.add(crop)
    db.commit()
    db.refresh(crop)

    return crop


def make_activity(db, crop, *, scheduled=TODAY, status=ActivityStatus.PENDING):
    completed = TODAY if status in (
        ActivityStatus.COMPLETED,
        ActivityStatus.SKIPPED,
    ) else None

    activity = Activity(
        id=uuid4(),
        crop_season_id=crop.id,
        activity_type=ActivityType.IRRIGATION,
        title="Irrigate field",
        scheduled_date=scheduled,
        original_scheduled_date=scheduled,
        completed_date=completed,
        status=status,
        priority=ActivityPriority.MEDIUM,
        source=ActivitySource.AI_PLANNED,
    )
    db.add(activity)
    db.commit()
    db.refresh(activity)

    return activity


def make_client(db, farmer):
    def override_db():
        yield db

    def override_farmer():
        return farmer

    app.dependency_overrides[get_db] = override_db
    app.dependency_overrides[get_current_farmer] = override_farmer

    return TestClient(app)


@pytest.fixture
def environment(db):
    farmer = make_farmer(db)
    farm = make_farm(db, farmer)
    crop = make_crop(db, farm)
    activity = make_activity(db, crop)

    client = make_client(db, farmer)

    yield client, db, farmer, farm, crop, activity

    app.dependency_overrides.clear()


# ============================================================
# AUTH
# ============================================================


def test_requires_authentication(db):
    def override_db():
        yield db

    app.dependency_overrides[get_db] = override_db

    try:
        response = TestClient(app).get(f"{BASE}/tasks")
        assert response.status_code == 401
    finally:
        app.dependency_overrides.clear()


# ============================================================
# TASKS WORKSPACE
# ============================================================


def test_tasks_overview(environment):
    client, db, farmer, farm, crop, activity = environment

    response = client.get(f"{BASE}/tasks")

    assert response.status_code == 200

    body = response.json()
    assert body["success"] is True
    assert body["data"]["farms"][0]["farm_id"] == str(farm.id)
    assert body["data"]["totals"]["total"] == 1
    assert body["data"]["totals"]["percentage"] == 0


def test_farm_timeline(environment):
    client, db, farmer, farm, crop, activity = environment

    response = client.get(f"{BASE}/farms/{farm.id}/timeline")

    assert response.status_code == 200

    items = response.json()["data"]["activities"]
    assert len(items) == 1
    assert items[0]["id"] == str(activity.id)
    assert items[0]["is_today"] is True


def test_cross_account_farm_is_forbidden(environment):
    client, db, farmer, farm, crop, activity = environment

    other = make_farmer(db, name="Other")

    other_client = make_client(db, other)

    response = other_client.get(f"{BASE}/farms/{farm.id}/timeline")

    assert response.status_code == 403

    app.dependency_overrides.clear()


# ============================================================
# ACTIVITY MUTATIONS
# ============================================================


def test_reschedule_activity_and_reject_stale_revision(environment):
    client, db, farmer, farm, crop, activity = environment

    new_date = (TODAY + timedelta(days=2)).isoformat()

    response = client.patch(
        f"{BASE}/activities/{activity.id}/reschedule",
        json={
            "scheduled_date": new_date,
            "expected_revision": 0,
            "client_operation_id": "op-router-reschedule-1",
        },
    )

    assert response.status_code == 200
    assert response.json()["data"]["schedule_revision"] == 1

    stale = client.patch(
        f"{BASE}/activities/{activity.id}/reschedule",
        json={
            "scheduled_date": (TODAY + timedelta(days=3)).isoformat(),
            "expected_revision": 0,
            "client_operation_id": "op-router-reschedule-2",
        },
    )

    assert stale.status_code == 409
    assert stale.json()["code"] == "schedule_conflict"


def test_skip_requires_a_reason(environment):
    client, db, farmer, farm, crop, activity = environment

    response = client.patch(
        f"{BASE}/activities/{activity.id}/skip",
        json={},
    )

    assert response.status_code == 422

    response = client.patch(
        f"{BASE}/activities/{activity.id}/skip",
        json={"skip_reason": "RAIN_OR_WEATHER"},
    )

    assert response.status_code == 200

    db.refresh(activity)
    assert activity.skip_reason.value == "RAIN_OR_WEATHER"


def test_skip_other_requires_note(environment):
    client, db, farmer, farm, crop, activity = environment

    response = client.patch(
        f"{BASE}/activities/{activity.id}/skip",
        json={"skip_reason": "OTHER"},
    )

    assert response.status_code == 422


def test_history_lists_events(environment):
    client, db, farmer, farm, crop, activity = environment

    client.patch(
        f"{BASE}/activities/{activity.id}/reschedule",
        json={"scheduled_date": (TODAY + timedelta(days=1)).isoformat()},
    )

    response = client.get(f"{BASE}/activities/{activity.id}/history")

    assert response.status_code == 200

    events = response.json()["data"]
    assert len(events) == 1
    assert events[0]["event_type"] == "RESCHEDULED"
    assert events[0]["previous_scheduled_date"] == TODAY.isoformat()


def test_bulk_preview_and_apply(environment):
    client, db, farmer, farm, crop, activity = environment

    payload = {
        "changes": [
            {
                "activity_id": str(activity.id),
                "scheduled_date": (TODAY + timedelta(days=5)).isoformat(),
            }
        ]
    }

    preview = client.post(f"{BASE}/crops/{crop.id}/preview", json=payload)

    assert preview.status_code == 200
    assert preview.json()["data"]["blocking_errors"] == []

    applied = client.post(
        f"{BASE}/crops/{crop.id}/apply",
        json={
            **payload,
            "expected_revision": 0,
            "client_operation_id": "op-router-bulk-1",
        },
    )

    assert applied.status_code == 200
    assert applied.json()["data"]["applied_count"] == 1

    db.refresh(crop)
    assert crop.schedule_revision == 1


def test_complete_with_historical_date(environment):
    client, db, farmer, farm, crop, activity = environment

    historical = (TODAY - timedelta(days=1)).isoformat()

    response = client.patch(
        f"{BASE}/activities/{activity.id}/complete",
        json={"completed_date": historical},
    )

    assert response.status_code == 200

    db.refresh(activity)
    assert activity.completed_date.isoformat() == historical


def test_restore_and_reopen(environment):
    client, db, farmer, farm, crop, activity = environment

    client.patch(
        f"{BASE}/activities/{activity.id}/skip",
        json={"skip_reason": "NOT_REQUIRED"},
    )

    restored = client.patch(
        f"{BASE}/activities/{activity.id}/restore",
        json={},
    )

    assert restored.status_code == 200

    db.refresh(activity)
    assert activity.status == ActivityStatus.PENDING

    client.patch(f"{BASE}/activities/{activity.id}/complete", json={})

    reopened = client.patch(
        f"{BASE}/activities/{activity.id}/reopen",
        json={"note": "Completed by mistake."},
    )

    assert reopened.status_code == 200

    db.refresh(activity)
    assert activity.status == ActivityStatus.PENDING


def test_set_individual_activity_reminder_time(environment):
    client, db, farmer, farm, crop, activity = environment

    response = client.patch(
        f"{BASE}/activities/{activity.id}/reminder",
        json={"reminder_hour": 7, "reminder_minute": 30},
    )

    assert response.status_code == 200
    assert response.json()["data"]["schedule_revision"] == 1

    db.refresh(activity)
    assert activity.reminder_hour == 7
    assert activity.reminder_minute == 30

    invalid = client.patch(
        f"{BASE}/activities/{activity.id}/reminder",
        json={"reminder_hour": 24},
    )

    assert invalid.status_code == 422


def test_get_activity_deep_link_payload(environment):
    client, db, farmer, farm, crop, activity = environment

    response = client.get(f"{BASE}/activities/{activity.id}")

    assert response.status_code == 200

    data = response.json()["data"]

    assert data["id"] == str(activity.id)
    assert data["crop_name"] == "Rice"
    assert data["crop_schedule_revision"] == 0
    assert data["is_today"] is True
