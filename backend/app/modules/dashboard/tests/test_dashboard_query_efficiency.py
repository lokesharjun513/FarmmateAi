"""Deterministic (non-timing) regression tests for P5.2 dashboard query batching.

These tests assert query counts and behavioural parity only; latency and
throughput are measured separately by ``scripts/p52_benchmark.py``.
"""

from datetime import date, datetime, timedelta, timezone
from types import SimpleNamespace
from uuid import uuid4

import pytest
from sqlalchemy import event

from app.modules.activity.models import (
    Activity,
    ActivityPriority,
    ActivitySource,
    ActivityStatus,
    ActivityType,
)
from app.modules.activity.repository import ActivityRepository
from app.modules.chat.models import (
    AskFMMessage,
    AskFMRole,
    AskFMSession,
    AskFMSessionStatus,
)
from app.modules.chat.session_repository import SessionRepository
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
    FarmingSeason,
)
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.crop_stage.models import CropStage, CropStageStatus
from app.modules.crop_stage.repository import CropStageRepository
from app.modules.dashboard.service import DashboardService
from app.modules.farm.models import Farm
from app.modules.farm.repository import FarmRepository
from app.modules.farmer.models import Farmer
from app.modules.farmer.repository import FarmerRepository
from app.modules.identity.models import User


# ============================================================
# FIXTURES / HELPERS
# ============================================================


def _create_user_and_farmer(db, *, full_name="Perf Farmer"):
    user = User(
        full_name=full_name,
        mobile=f"9{uuid4().int % 1_000_000_000:09d}",
        email=f"perf-{uuid4().hex[:12]}@example.com",
        password_hash="not-used-in-tests",
        is_active=True,
        is_email_verified=True,
    )
    db.add(user)
    db.flush()

    farmer = Farmer(
        user_id=user.id,
        preferred_language="English",
        profile_completion=0,
        onboarding_completed=True,
    )
    db.add(farmer)
    db.commit()
    db.refresh(user)
    db.refresh(farmer)
    return user, farmer


def _create_farm(
    db,
    farmer,
    *,
    name="Farm",
    is_primary=False,
    timezone_name="Asia/Kolkata",
    land_area=2.0,
    land_unit="Acres",
):
    farm = Farm(
        farmer_id=farmer.id,
        farm_name=name,
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Village",
        latitude=14.9,
        longitude=79.9,
        timezone=timezone_name,
        land_area=land_area,
        land_unit=land_unit,
        soil_type="Clay",
        water_source="Borewell",
        water_availability="HIGH",
        irrigation_method="Drip",
        is_primary=is_primary,
    )
    db.add(farm)
    db.commit()
    db.refresh(farm)
    return farm


def _create_crop(
    db,
    farm,
    *,
    name="Rice",
    status=CropSeasonStatus.ACTIVE,
    is_active=True,
    created_at=None,
    sowing_date=date(2026, 5, 1),
):
    kwargs = {}
    if created_at is not None:
        kwargs["created_at"] = created_at

    crop = CropSeason(
        farm_id=farm.id,
        crop_name=name,
        crop_variety="BPT-5204",
        land_area=2.0,
        land_unit="Acres",
        season=FarmingSeason.KHARIF,
        year=2026,
        sowing_date=sowing_date,
        expected_harvest_date=date(2026, 9, 1),
        status=status,
        is_active=is_active,
        **kwargs,
    )
    db.add(crop)
    db.commit()
    db.refresh(crop)
    return crop


def _create_stage(
    db,
    crop,
    *,
    order,
    status=CropStageStatus.PENDING,
):
    stage = CropStage(
        crop_season_id=crop.id,
        name=f"Stage {order}",
        description=None,
        stage_order=order,
        start_day=order,
        end_day=order + 5,
        status=status,
    )
    db.add(stage)
    db.commit()
    db.refresh(stage)
    return stage


def _create_activity(
    db,
    crop,
    *,
    title="Task",
    day,
    status=ActivityStatus.PENDING,
    priority=ActivityPriority.MEDIUM,
):
    activity = Activity(
        crop_season_id=crop.id,
        stage_id=None,
        activity_type=ActivityType.IRRIGATION,
        title=title,
        description=None,
        scheduled_date=day,
        original_scheduled_date=day,
        completed_date=(
            day
            if status
            in (ActivityStatus.COMPLETED, ActivityStatus.SKIPPED)
            else None
        ),
        status=status,
        priority=priority,
        source=ActivitySource.FARMER_ADDED,
    )
    db.add(activity)
    db.commit()
    db.refresh(activity)
    return activity


def _create_active_session(db, farmer, *, messages=0):
    now = datetime.now(timezone.utc)
    session = AskFMSession(
        farmer_id=farmer.id,
        status=AskFMSessionStatus.ACTIVE,
        started_at=now,
        last_activity_at=now,
        expires_at=now + timedelta(hours=1),
    )
    db.add(session)
    db.commit()
    db.refresh(session)

    for index in range(1, messages + 1):
        db.add(
            AskFMMessage(
                session_id=session.id,
                message_order=index,
                role=AskFMRole.USER if index % 2 else AskFMRole.ASSISTANT,
                content=f"Message {index}",
            )
        )
    if messages:
        db.commit()

    return session


class _WeatherStub:
    def __init__(self):
        self.calls = []

    async def get_current_weather(self, *, latitude, longitude, location):
        self.calls.append((latitude, longitude, location))
        return SimpleNamespace(
            data=SimpleNamespace(
                temperature=30.0,
                humidity=60,
                weather_condition="Clear",
                rain_probability=10,
                wind_speed=5.0,
                location="Village, Nellore",
                provider_location="Village, Nellore",
                last_updated=None,
            )
        )


class _AdvisorStub:
    def __init__(self):
        self.prefetched_calls = []
        self.legacy_calls = []

    async def get_today_advice_prefetched(
        self,
        current_farmer,
        *,
        farms=None,
        active_crop=None,
        today=None,
        activities=None,
        weather=None,
    ):
        self.prefetched_calls.append(
            {
                "farms": farms,
                "active_crop": active_crop,
                "today": today,
                "activities": activities,
                "weather": weather,
            }
        )
        return SimpleNamespace(summary="Water lightly.", priority="LOW")

    async def get_today_advice(self, current_farmer):
        self.legacy_calls.append(current_farmer)
        return SimpleNamespace(summary="Water lightly.", priority="LOW")


class _LegacyCropRepository:
    """Exposes only the per-farm methods used before P5.2."""

    def __init__(self, real):
        self.real = real

    def get_active_by_farm(self, farm_id):
        return self.real.get_active_by_farm(farm_id)

    def count_active_by_farm(self, farm_id):
        return self.real.count_active_by_farm(farm_id)


class _LegacyActivityRepository:
    def __init__(self, real):
        self.real = real

    def get_today_activities(self, crop_id, today):
        return self.real.get_today_activities(crop_id, today)

    def get_all_by_crop_season(self, crop_id):
        return self.real.get_all_by_crop_season(crop_id)


class _LegacyCropStageRepository:
    def __init__(self, real):
        self.real = real

    def get_active_by_crop_season(self, crop_id):
        return self.real.get_active_by_crop_season(crop_id)

    def get_first_pending_stage(self, crop_id):
        return self.real.get_first_pending_stage(crop_id)

    def get_next_stage(self, *, crop_season_id, current_stage_order):
        return self.real.get_next_stage(
            crop_season_id=crop_season_id,
            current_stage_order=current_stage_order,
        )


class _LegacySessionRepository:
    def __init__(self, real):
        self.real = real

    def get_active_session(self, farmer_id):
        return self.real.get_active_session(farmer_id)


def _build_service(db, *, legacy=False):
    crop_repo = CropSeasonRepository(db)
    activity_repo = ActivityRepository(db)
    stage_repo = CropStageRepository(db)
    session_repo = SessionRepository(db)

    if legacy:
        crop_repo = _LegacyCropRepository(crop_repo)
        activity_repo = _LegacyActivityRepository(activity_repo)
        stage_repo = _LegacyCropStageRepository(stage_repo)
        session_repo = _LegacySessionRepository(session_repo)

    weather = _WeatherStub()
    advisor = _AdvisorStub()
    service = DashboardService(
        farm_repository=FarmRepository(db),
        crop_repository=crop_repo,
        crop_stage_repository=stage_repo,
        activity_repository=activity_repo,
        session_repository=session_repo,
        weather_service=weather,
        advisor_service=advisor,
    )
    return service, weather, advisor


def _count_selects(db, callback):
    statements = []

    def _before(
        conn,
        cursor,
        statement,
        parameters,
        context,
        executemany,
    ):
        if statement.lstrip().upper().startswith("SELECT"):
            statements.append(statement)

    engine = db.get_bind()
    event.listen(engine, "before_cursor_execute", _before)
    try:
        result = callback()
    finally:
        event.remove(engine, "before_cursor_execute", _before)

    return result, statements


# ============================================================
# QUERY COUNT
# ============================================================


@pytest.mark.asyncio
async def test_dashboard_query_count_does_not_grow_with_farm_count(db):
    async def run_for_farm_count(farm_count):
        user, farmer = _create_user_and_farmer(
            db, full_name=f"Farmer {farm_count}"
        )

        for index in range(farm_count):
            farm = _create_farm(
                db,
                farmer,
                name=f"Farm {index}",
                is_primary=index == 0,
            )
            crop = _create_crop(db, farm, name=f"Crop {index}")
            _create_stage(
                db, crop, order=1, status=CropStageStatus.ACTIVE
            )
            _create_stage(db, crop, order=2)
            _create_activity(
                db,
                crop,
                title=f"Task {index}",
                day=date(2026, 6, 15),
                status=ActivityStatus.PENDING,
            )
            _create_activity(
                db,
                crop,
                title=f"Old task {index}",
                day=date(2026, 6, 10),
                status=ActivityStatus.COMPLETED,
            )

        _create_active_session(db, farmer, messages=4)

        loaded_farmer = FarmerRepository(db).get_by_user_id_with_user(
            user.id
        )
        service, weather, advisor = _build_service(db)

        async def call_and_track():
            collected = []

            def _before(
                conn,
                cursor,
                statement,
                parameters,
                context,
                executemany,
            ):
                if statement.lstrip().upper().startswith("SELECT"):
                    collected.append(statement)

            engine = db.get_bind()
            event.listen(engine, "before_cursor_execute", _before)
            try:
                response = await service.get_dashboard(loaded_farmer)
            finally:
                event.remove(
                    engine, "before_cursor_execute", _before
                )
            return response, collected

        response, statements = await call_and_track()
        assert response.farm is not None
        assert len(weather.calls) == 1
        assert len(advisor.prefetched_calls) == 1
        assert advisor.legacy_calls == []
        assert not any(
            "ask_fm_messages" in statement.lower()
            for statement in statements
        ), statements
        return statements

    single_farm_statements = await run_for_farm_count(1)
    five_farm_statements = await run_for_farm_count(5)

    assert len(single_farm_statements) == len(five_farm_statements)
    # Fixed set: farms, active crops, active session, stages, today
    # activities, status counts. No advisor queries because context is
    # reused from the dashboard.
    assert len(single_farm_statements) == 6


# ============================================================
# PARITY: BATCHED VS LEGACY
# ============================================================


@pytest.mark.asyncio
async def test_batched_dashboard_matches_legacy_semantics(db, monkeypatch):
    user, farmer = _create_user_and_farmer(db)
    # The farmer card reads farmer.user; load it once like the dependency.
    loaded_farmer = FarmerRepository(db).get_by_user_id_with_user(user.id)

    non_primary = _create_farm(
        db,
        farmer,
        name="Acres Farm",
        is_primary=False,
        land_area=2.5,
        land_unit="Acres",
    )
    primary = _create_farm(
        db,
        farmer,
        name="Primary Hectare Farm",
        is_primary=True,
        timezone_name="America/New_York",
        land_area=1.0,
        land_unit="Hectares",
    )
    unresolved = _create_farm(
        db,
        farmer,
        name="Unknown TZ Farm",
        is_primary=False,
        timezone_name=None,
        land_area=3.0,
        land_unit="Acres",
    )

    # Two active seasons on the first farm: count both, select newest.
    older_crop = _create_crop(
        db,
        non_primary,
        name="Older Rice",
        created_at=datetime(2026, 1, 1, tzinfo=timezone.utc),
    )
    newer_crop = _create_crop(
        db,
        non_primary,
        name="Newer Rice",
        created_at=datetime(2026, 2, 1, tzinfo=timezone.utc),
    )

    primary_crop = _create_crop(db, primary, name="Primary Maize")
    _create_stage(db, primary_crop, order=1, status=CropStageStatus.COMPLETED)
    current = _create_stage(
        db, primary_crop, order=2, status=CropStageStatus.ACTIVE
    )
    _create_stage(db, primary_crop, order=3, status=CropStageStatus.PENDING)
    _create_stage(db, primary_crop, order=4, status=CropStageStatus.PENDING)

    unresolved_crop = _create_crop(db, unresolved, name="Unresolved Crop")

    local_dates = {
        non_primary.id: date(2026, 6, 15),
        primary.id: date(2026, 6, 14),
        unresolved.id: None,
    }
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: local_dates.get(farm.id),
    )

    # Activities: skipped is never counted as completed; each farm's
    # "today" uses its own local date; unresolved farm is excluded from
    # both today and all-time stats (legacy behaviour).
    _create_activity(
        db,
        older_crop,
        title="Older pending",
        day=date(2026, 6, 10),
        status=ActivityStatus.PENDING,
    )
    _create_activity(
        db,
        newer_crop,
        title="Skipped today",
        day=date(2026, 6, 15),
        status=ActivityStatus.SKIPPED,
    )
    _create_activity(
        db,
        newer_crop,
        title="Pending today",
        day=date(2026, 6, 15),
        status=ActivityStatus.PENDING,
        priority=ActivityPriority.HIGH,
    )
    _create_activity(
        db,
        newer_crop,
        title="Completed old",
        day=date(2026, 6, 12),
        status=ActivityStatus.COMPLETED,
    )
    _create_activity(
        db,
        primary_crop,
        title="Completed today",
        day=date(2026, 6, 14),
        status=ActivityStatus.COMPLETED,
    )
    _create_activity(
        db,
        primary_crop,
        title="In progress today",
        day=date(2026, 6, 14),
        status=ActivityStatus.IN_PROGRESS,
    )
    _create_activity(
        db,
        unresolved_crop,
        title="Should not be counted",
        day=date(2026, 6, 15),
        status=ActivityStatus.COMPLETED,
    )

    _create_active_session(db, farmer, messages=3)

    batched_service, batched_weather, batched_advisor = _build_service(db)
    legacy_service, legacy_weather, legacy_advisor = _build_service(
        db, legacy=True
    )

    batched = await batched_service.get_dashboard(loaded_farmer)
    legacy = await legacy_service.get_dashboard(loaded_farmer)

    assert batched.model_dump() == legacy.model_dump()

    # Explicit expectations documenting preserved semantics.
    assert batched.active_crop_count == 4
    assert batched.active_crop is not None
    assert batched.active_crop.crop_name == "Primary Maize"
    assert batched.active_crop.current_stage is not None
    assert batched.active_crop.current_stage.id == str(current.id)
    assert batched.active_crop.next_stage is not None
    assert batched.active_crop.next_stage.stage_order == 3

    totals = {item.unit: item.total_area for item in batched.land_totals}
    assert totals == {"Acres": 5.5, "Hectares": 1.0}

    # Stats cover the selected active crop per eligible farm (3 newer
    # crop + 2 primary crop activities = 5). The older same-farm active
    # crop and unresolved-farm activity are excluded, matching legacy.
    assert batched.stats.total_tasks == 5
    assert batched.stats.completed_tasks == 2
    assert batched.stats.skipped_tasks == 1
    assert batched.stats.pending_tasks == 1
    assert batched.stats.in_progress_tasks == 1
    assert batched.stats.today_tasks == 4
    assert batched.stats.today_completed_tasks == 1
    assert batched.stats.today_pending_tasks == 1
    assert batched.stats.today_in_progress_tasks == 1

    # Weather/advisor fetched once and advisor received prefetched data.
    assert len(batched_weather.calls) == 1
    assert len(batched_advisor.prefetched_calls) == 1
    assert batched_advisor.legacy_calls == []
    prefetched = batched_advisor.prefetched_calls[0]
    assert prefetched["active_crop"] is not None
    assert prefetched["today"] == date(2026, 6, 14)
    assert prefetched["weather"] is not None


# ============================================================
# ACTIVE SESSION EXISTENCE
# ============================================================


def test_has_active_session_uses_lightweight_query_without_messages(db):
    _, farmer = _create_user_and_farmer(db)
    session = _create_active_session(db, farmer, messages=5)
    farmer_id = farmer.id

    repository = SessionRepository(db)
    db.expire_all()

    exists, statements = _count_selects(
        db,
        lambda: repository.has_active_session(farmer_id),
    )

    assert exists is True
    assert len(statements) == 1
    assert "ask_fm_messages" not in statements[0].lower()
    assert "ask_fm_sessions" in statements[0].lower()

    # Loading the session and accessing messages still works explicitly.
    loaded = SessionRepository(db).get_active_session(farmer.id)
    assert loaded is not None
    assert loaded.id == session.id
    assert [message.message_order for message in loaded.messages] == [
        1,
        2,
        3,
        4,
        5,
    ]


def test_has_active_session_ignores_expired_and_expired_status(db):
    _, farmer = _create_user_and_farmer(db)
    repository = SessionRepository(db)

    now = datetime.now(timezone.utc)
    expired_session = AskFMSession(
        farmer_id=farmer.id,
        status=AskFMSessionStatus.ACTIVE,
        started_at=now - timedelta(hours=2),
        last_activity_at=now - timedelta(hours=2),
        expires_at=now - timedelta(hours=1),
    )
    db.add(expired_session)
    db.commit()

    assert repository.has_active_session(farmer.id) is False

    _create_active_session(db, farmer)
    assert repository.has_active_session(farmer.id) is True


# ============================================================
# FARMER EAGER USER LOAD
# ============================================================


def test_farmer_lookup_with_user_does_not_lazy_load(db):
    user, farmer = _create_user_and_farmer(db, full_name="Eager Farmer")
    user_id = user.id
    repository = FarmerRepository(db)
    db.expire_all()

    loaded, statements = _count_selects(
        db,
        lambda: repository.get_by_user_id_with_user(user_id),
    )

    assert loaded is not None
    assert loaded.id == farmer.id
    assert len(statements) == 1

    # Accessing the relationship must not emit another SELECT.
    engine = db.get_bind()
    lazy_statements = []

    def _before(conn, cursor, statement, parameters, context, executemany):
        if statement.lstrip().upper().startswith("SELECT"):
            lazy_statements.append(statement)

    event.listen(engine, "before_cursor_execute", _before)
    try:
        full_name = loaded.user.full_name
    finally:
        event.remove(engine, "before_cursor_execute", _before)

    assert full_name == "Eager Farmer"
    assert lazy_statements == []
