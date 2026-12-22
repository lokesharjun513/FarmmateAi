"""Real PostgreSQL tests for the P3 crop lifecycle.

Opt-in: requires ``TEST_PG_URL`` targeting a disposable local PostgreSQL
cluster. Each test gets a uniquely named database created from template0,
migrated with Alembic, and dropped afterwards.
"""

from __future__ import annotations

import os
import secrets
import subprocess
import sys
import threading
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

import pytest
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import sessionmaker

import app.database.models  # noqa: F401 - register every mapper
from app.modules.activity.models import (
    Activity,
    ActivitySource,
    ActivityStatus,
    ActivityType,
)
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
    FarmingSeason,
)
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.crop_season.schemas import CropSeasonCreateRequest
from app.modules.crop_season.service import (
    create_crop_season,
    delete_crop_season,
)
from app.modules.crop_stage.models import CropStage, CropStageStatus
from app.modules.crop_stage.repository import CropStageRepository
from app.modules.crop_stage.service import complete_stage
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.notifications.models import Notification, NotificationType
from app.modules.notifications.models_outbox import (
    NotificationOutbox,
    OutboxStatus,
)
from app.modules.scheduler.models import (
    ExecutionStatus,
    JobStatus,
    JobType,
    ScheduledJob,
    ScheduledJobExecution,
)
from app.shared.exceptions import (
    CropSeasonDeletionConflictError,
    ValidationError,
)
from tests.pg_test_support import admin_test_url, connect_admin, url_with_db

BACKEND_DIR = Path(__file__).resolve().parents[1]
NAME_PREFIX = "farmate_crop_p3_test_"


@pytest.fixture
def pg_database_url():
    name = NAME_PREFIX + secrets.token_hex(6)
    base = admin_test_url()
    connection = connect_admin()
    connection.autocommit = True

    with connection.cursor() as cursor:
        cursor.execute(f'CREATE DATABASE "{name}" TEMPLATE template0')

    database_url = url_with_db(base, name)
    env = dict(os.environ)
    env["APP_ENV"] = "testing"
    env["DATABASE_URL"] = database_url

    try:
        proc = subprocess.run(
            [sys.executable, "-m", "alembic", "upgrade", "head"],
            cwd=str(BACKEND_DIR),
            env=env,
            capture_output=True,
            text=True,
            timeout=300,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                "Alembic upgrade failed for disposable database: "
                + proc.stderr[-2000:]
            )
        yield database_url
    finally:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE datname = %s AND pid <> pg_backend_pid()",
                (name,),
            )
            cursor.execute(f'DROP DATABASE IF EXISTS "{name}"')
        connection.close()


@pytest.fixture
def pg_session_factory(pg_database_url):
    engine = create_engine(pg_database_url)
    factory = sessionmaker(bind=engine, expire_on_commit=False)
    try:
        yield factory
    finally:
        engine.dispose()


_counter = 0


def _seed_crop(factory, *, status=CropSeasonStatus.PLANNED):
    global _counter
    _counter += 1
    index = _counter

    session = factory()
    try:
        user = User(
            full_name=f"P3 Farmer {index}",
            mobile=f"98769{index:05d}",
            email=f"p3crop{index}@example.com",
            password_hash="x",
            is_active=True,
            is_email_verified=True,
        )
        session.add(user)
        session.flush()

        farmer = Farmer(
            user_id=user.id,
            profile_completion=100,
            onboarding_completed=True,
        )
        session.add(farmer)
        session.flush()

        farm = Farm(
            farmer_id=farmer.id,
            farm_name=f"P3 Farm {index}",
            state="Andhra Pradesh",
            district="Nellore",
            mandal="Kavali",
            village="Ramapuram",
            latitude=14.9167,
            longitude=79.9944,
            land_area=5.0,
            land_unit="Acres",
            is_primary=True,
        )
        session.add(farm)
        session.flush()

        crop = CropSeason(
            farm_id=farm.id,
            crop_name="Rice",
            season=FarmingSeason.KHARIF,
            year=2026,
            sowing_date=date(2026, 6, 1),
            expected_harvest_date=date(2026, 10, 1),
            land_area=1.5,
            land_unit="Acres",
            status=status,
            is_active=False,
        )
        session.add(crop)
        session.commit()

        return farm.id, crop.id
    finally:
        session.close()


def _request_crop(farm_id, request_id):
    return CropSeason(
        farm_id=farm_id,
        client_request_id=request_id,
        crop_name="Rice",
        land_area=1.0,
        land_unit="Acres",
        season=FarmingSeason.KHARIF,
        year=2026,
        sowing_date=date(2026, 6, 1),
        expected_harvest_date=date(2026, 10, 1),
        status=CropSeasonStatus.PLANNED,
        is_active=False,
    )


def test_concurrent_creation_with_same_request_id_yields_one_crop(
    pg_session_factory,
):
    farm_id, _ = _seed_crop(pg_session_factory)

    barrier = threading.Barrier(2)
    results: list[str] = []
    lock = threading.Lock()

    def worker() -> None:
        session = pg_session_factory()
        try:
            barrier.wait()
            created = CropSeasonRepository(session).create(
                _request_crop(farm_id, "concurrent-crop-request")
            )
            with lock:
                results.append(str(created.id))
        finally:
            session.close()

    threads = [threading.Thread(target=worker) for _ in range(2)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=60)

    assert not any(thread.is_alive() for thread in threads)
    assert len(results) == 2
    assert len(set(results)) == 1

    session = pg_session_factory()
    try:
        count = session.scalar(
            select(func.count(CropSeason.id)).where(
                CropSeason.farm_id == farm_id,
                CropSeason.client_request_id == "concurrent-crop-request",
            )
        )
        assert count == 1
    finally:
        session.close()


def _seed_running_execution(factory, farm_id):
    session = factory()
    try:
        job = ScheduledJob(
            farm_id=farm_id,
            job_type=JobType.CROP_ACTIVITY_EVALUATION.value,
            status=JobStatus.ACTIVE.value,
            timezone_id="Asia/Kolkata",
            local_hour=5,
            local_minute=50,
            next_run_at=datetime.now(timezone.utc),
        )
        session.add(job)
        session.flush()

        session.add(
            ScheduledJobExecution(
                job_id=job.id,
                job_type=JobType.CROP_ACTIVITY_EVALUATION.value,
                farm_id=farm_id,
                scheduled_for=datetime.now(timezone.utc),
                idempotency_key=f"crop-eval:{uuid4()}",
                status=ExecutionStatus.RUNNING.value,
            )
        )
        session.commit()
    finally:
        session.close()


def _seed_processing_outbox(factory, farm_id, crop_id, *, lease_seconds):
    session = factory()
    try:
        crop = session.get(CropSeason, crop_id)
        farmer_id = session.scalar(
            select(Farm.farmer_id).where(Farm.id == farm_id)
        )
        notification = Notification(
            farmer_id=farmer_id,
            title="Test",
            message="Test delivery",
            type=NotificationType.SYSTEM,
        )
        session.add(notification)
        session.flush()

        now = datetime.now(timezone.utc)

        outbox = NotificationOutbox(
            notification_id=notification.id,
            farmer_id=farmer_id,
            farm_id=farm_id,
            crop_season_id=crop.id,
            notification_type=NotificationType.SYSTEM.value,
            idempotency_key=f"crop-outbox:{uuid4()}",
            scheduled_delivery_at=now,
            farm_local_scheduled_date=date.today(),
            farm_timezone="Asia/Kolkata",
            status=OutboxStatus.PROCESSING.value,
            claimed_at=now,
            lease_expires_at=now + timedelta(seconds=lease_seconds),
            claim_token=uuid4(),
        )
        session.add(outbox)
        session.commit()
        return outbox.id
    finally:
        session.close()


def test_delete_crop_blocks_on_running_scheduler_work(pg_session_factory):
    farm_id, crop_id = _seed_crop(pg_session_factory)
    _seed_running_execution(pg_session_factory, farm_id)

    session = pg_session_factory()
    try:
        crop = session.get(CropSeason, crop_id)

        with pytest.raises(CropSeasonDeletionConflictError) as exc_info:
            delete_crop_season(CropSeasonRepository(session), crop)

        assert "scheduled job" in str(exc_info.value).lower()

        session.rollback()
    finally:
        session.close()

    session = pg_session_factory()
    try:
        assert session.get(CropSeason, crop_id) is not None
    finally:
        session.close()


def test_delete_crop_blocks_on_active_outbox_lease(pg_session_factory):
    farm_id, crop_id = _seed_crop(pg_session_factory)
    _seed_processing_outbox(
        pg_session_factory, farm_id, crop_id, lease_seconds=300
    )

    session = pg_session_factory()
    try:
        crop = session.get(CropSeason, crop_id)

        with pytest.raises(CropSeasonDeletionConflictError) as exc_info:
            delete_crop_season(CropSeasonRepository(session), crop)

        assert "notification" in str(exc_info.value).lower()

        session.rollback()
    finally:
        session.close()


def test_delete_crop_succeeds_with_expired_outbox_lease(pg_session_factory):
    farm_id, crop_id = _seed_crop(pg_session_factory)
    _seed_processing_outbox(
        pg_session_factory, farm_id, crop_id, lease_seconds=-60
    )

    session = pg_session_factory()
    try:
        crop = session.get(CropSeason, crop_id)
        delete_crop_season(CropSeasonRepository(session), crop)
    finally:
        session.close()

    session = pg_session_factory()
    try:
        assert session.get(CropSeason, crop_id) is None
    finally:
        session.close()


def _seed_farm(factory, *, land_area=2.0, land_unit="Acres"):
    """Create an owned farm with a resolved timezone."""

    session = factory()
    try:
        user = User(
            full_name="P3 Allocation Farmer",
            mobile=f"98768{uuid4().hex[:5]}",
            email=f"p3alloc{uuid4().hex[:8]}@example.com",
            password_hash="x",
            is_active=True,
            is_email_verified=True,
        )
        session.add(user)
        session.flush()

        farmer = Farmer(
            user_id=user.id,
            profile_completion=100,
            onboarding_completed=True,
        )
        session.add(farmer)
        session.flush()

        farm = Farm(
            farmer_id=farmer.id,
            farm_name="Allocation Farm",
            state="Andhra Pradesh",
            district="Nellore",
            mandal="Kavali",
            village="Ramapuram",
            latitude=14.9167,
            longitude=79.9944,
            timezone="Asia/Kolkata",
            land_area=land_area,
            land_unit=land_unit,
            is_primary=True,
        )
        session.add(farm)
        session.commit()
        return farm.id
    finally:
        session.close()


def _allocation_request(request_id, *, area=1.5, unit="Acres"):
    return CropSeasonCreateRequest(
        crop_name="Rice",
        season=FarmingSeason.KHARIF,
        year=2026,
        sowing_date=date(2026, 6, 1),
        expected_harvest_date=date(2026, 10, 1),
        land_area=area,
        land_unit=unit,
        client_request_id=request_id,
    )


def _run_parallel(worker, count=2):
    barrier = threading.Barrier(count)
    results: list[tuple[str, str]] = []
    lock = threading.Lock()

    def wrapped(index: int) -> None:
        outcome = worker(index, barrier)
        with lock:
            results.append(outcome)

    threads = [
        threading.Thread(target=wrapped, args=(index,))
        for index in range(count)
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=90)

    assert not any(thread.is_alive() for thread in threads)
    return results


def test_concurrent_creation_cannot_bypass_land_allocation(
    pg_session_factory,
):
    farm_id = _seed_farm(pg_session_factory, land_area=2.0)

    def worker(index, barrier):
        session = pg_session_factory()
        try:
            farm = session.get(Farm, farm_id)
            barrier.wait()
            crop = create_crop_season(
                CropSeasonRepository(session),
                farm_id,
                _allocation_request(f"allocation-{index}"),
                farm=farm,
            )
            return ("ok", str(crop.id))
        except ValidationError as exc:
            session.rollback()
            return ("error", str(exc))
        finally:
            session.close()

    results = _run_parallel(worker)

    successes = [value for kind, value in results if kind == "ok"]
    errors = [value for kind, value in results if kind == "error"]

    assert len(successes) == 1
    assert len(errors) == 1
    assert "cannot exceed farm area" in errors[0].lower()

    session = pg_session_factory()
    try:
        count = session.scalar(
            select(func.count(CropSeason.id)).where(
                CropSeason.farm_id == farm_id,
            )
        )
        assert count == 1
    finally:
        session.close()


def test_concurrent_identical_requests_return_one_crop(
    pg_session_factory,
):
    farm_id = _seed_farm(pg_session_factory, land_area=4.0)

    def worker(index, barrier):
        session = pg_session_factory()
        try:
            farm = session.get(Farm, farm_id)
            barrier.wait()
            crop = create_crop_season(
                CropSeasonRepository(session),
                farm_id,
                _allocation_request("identical-request"),
                farm=farm,
            )
            return ("ok", str(crop.id))
        finally:
            session.close()

    results = _run_parallel(worker)

    assert len(results) == 2
    assert len({value for _, value in results}) == 1

    session = pg_session_factory()
    try:
        count = session.scalar(
            select(func.count(CropSeason.id)).where(
                CropSeason.farm_id == farm_id,
                CropSeason.client_request_id == "identical-request",
            )
        )
        assert count == 1
    finally:
        session.close()


def _seed_crop_with_children(factory, *, status=CropSeasonStatus.PLANNED):
    farm_id, crop_id = _seed_crop(factory, status=status)

    session = factory()
    try:
        stage = CropStage(
            crop_season_id=crop_id,
            name="Land preparation",
            stage_order=1,
            start_day=1,
            end_day=10,
            status=CropStageStatus.PENDING,
        )
        session.add(stage)
        session.flush()

        activity = Activity(
            crop_season_id=crop_id,
            stage_id=stage.id,
            activity_type=ActivityType.IRRIGATION,
            title="Pre-sowing irrigation",
            scheduled_date=date(2026, 6, 2),
            status=ActivityStatus.PENDING,
            source=ActivitySource.AI_PLANNED,
        )
        session.add(activity)
        session.commit()

        return farm_id, crop_id, stage.id, activity.id
    finally:
        session.close()


def test_delete_planned_crop_removes_its_children_only(
    pg_session_factory,
):
    farm_id, crop_id, stage_id, activity_id = _seed_crop_with_children(
        pg_session_factory
    )

    session = pg_session_factory()
    try:
        other = CropSeason(
            farm_id=farm_id,
            crop_name="Maize",
            season=FarmingSeason.KHARIF,
            year=2026,
            sowing_date=date(2026, 6, 1),
            land_area=0.5,
            land_unit="Acres",
            status=CropSeasonStatus.PLANNED,
            is_active=False,
        )
        session.add(other)
        session.commit()
        other_id = other.id
    finally:
        session.close()

    session = pg_session_factory()
    try:
        crop = session.get(CropSeason, crop_id)
        delete_crop_season(CropSeasonRepository(session), crop)
    finally:
        session.close()

    session = pg_session_factory()
    try:
        assert session.get(CropSeason, crop_id) is None
        assert session.get(CropStage, stage_id) is None
        assert session.get(Activity, activity_id) is None
        assert session.get(CropSeason, other_id) is not None
    finally:
        session.close()


def _seed_active_crop_with_stages(factory):
    farm_id = _seed_farm(factory)

    session = factory()
    try:
        crop = CropSeason(
            farm_id=farm_id,
            crop_name="Rice",
            season=FarmingSeason.KHARIF,
            year=2026,
            sowing_date=date(2026, 6, 1),
            land_area=1.0,
            land_unit="Acres",
            status=CropSeasonStatus.ACTIVE,
            is_active=True,
        )
        session.add(crop)
        session.flush()

        first = CropStage(
            crop_season_id=crop.id,
            name="Vegetative",
            stage_order=1,
            start_day=1,
            end_day=20,
            status=CropStageStatus.ACTIVE,
            started_at=date(2026, 6, 1),
        )
        second = CropStage(
            crop_season_id=crop.id,
            name="Flowering",
            stage_order=2,
            start_day=21,
            end_day=40,
            status=CropStageStatus.PENDING,
        )
        session.add_all([first, second])
        session.commit()
        return crop.id, first.id, second.id
    finally:
        session.close()


def _seed_planned_crop_with_stage(factory):
    farm_id = _seed_farm(factory)

    session = factory()
    try:
        crop = CropSeason(
            farm_id=farm_id,
            crop_name="Rice",
            season=FarmingSeason.KHARIF,
            year=2026,
            sowing_date=date(2026, 6, 1),
            land_area=1.0,
            land_unit="Acres",
            status=CropSeasonStatus.PLANNED,
            is_active=False,
        )
        session.add(crop)
        session.flush()

        stage = CropStage(
            crop_season_id=crop.id,
            name="Land preparation",
            stage_order=1,
            start_day=1,
            end_day=10,
            status=CropStageStatus.PENDING,
        )
        session.add(stage)
        session.commit()
        return crop.id, stage.id
    finally:
        session.close()


def test_concurrent_activation_keeps_one_active_stage(
    pg_session_factory,
):
    from app.modules.crop_season.service import activate_crop_season

    crop_id, stage_id = _seed_planned_crop_with_stage(pg_session_factory)

    def worker(index, barrier):
        session = pg_session_factory()
        try:
            crop = session.get(CropSeason, crop_id)
            barrier.wait()
            activate_crop_season(
                CropSeasonRepository(session),
                CropStageRepository(session),
                crop,
            )
            return ("ok", str(crop.status))
        except ValidationError as exc:
            session.rollback()
            return ("error", str(exc))
        finally:
            session.close()

    results = _run_parallel(worker)

    assert len(results) == 2
    assert all(kind == "ok" for kind, _ in results)

    session = pg_session_factory()
    try:
        crop = session.get(CropSeason, crop_id)
        stage = session.get(CropStage, stage_id)

        assert crop.status == CropSeasonStatus.ACTIVE
        assert crop.is_active is True

        assert stage.status == CropStageStatus.ACTIVE
        assert stage.started_at == crop.sowing_date

        active_count = session.scalar(
            select(func.count(CropStage.id)).where(
                CropStage.crop_season_id == crop_id,
                CropStage.status == CropStageStatus.ACTIVE,
            )
        )
        assert active_count == 1
    finally:
        session.close()


def _seed_harvestable_crop(factory):
    farm_id = _seed_farm(factory)

    session = factory()
    try:
        crop = CropSeason(
            farm_id=farm_id,
            crop_name="Rice",
            season=FarmingSeason.KHARIF,
            year=2026,
            sowing_date=date(2026, 6, 1),
            land_area=1.0,
            land_unit="Acres",
            status=CropSeasonStatus.ACTIVE,
            is_active=True,
        )
        session.add(crop)
        session.flush()

        stage = CropStage(
            crop_season_id=crop.id,
            name="Vegetative",
            stage_order=1,
            start_day=1,
            end_day=30,
            status=CropStageStatus.COMPLETED,
            started_at=date(2026, 6, 1),
            completed_at=date(2026, 7, 1),
        )
        session.add(stage)
        session.commit()
        return crop.id
    finally:
        session.close()


def test_concurrent_harvest_completes_once(
    pg_session_factory,
):
    from app.modules.crop_season.schemas import CropSeasonHarvestRequest
    from app.modules.crop_season.service import complete_crop_season

    crop_id = _seed_harvestable_crop(pg_session_factory)

    def worker(index, barrier):
        session = pg_session_factory()
        try:
            crop = session.get(CropSeason, crop_id)
            barrier.wait()
            complete_crop_season(
                CropSeasonRepository(session),
                CropStageRepository(session),
                crop,
                request=CropSeasonHarvestRequest(
                    harvested_date=date(2026, 8, 15),
                ),
            )
            return ("ok", str(crop.harvested_date))
        except ValidationError as exc:
            session.rollback()
            return ("error", str(exc))
        finally:
            session.close()

    results = _run_parallel(worker)

    successes = [value for kind, value in results if kind == "ok"]
    errors = [value for kind, value in results if kind == "error"]

    assert successes == ["2026-08-15"]
    assert len(errors) == 1

    session = pg_session_factory()
    try:
        crop = session.get(CropSeason, crop_id)

        assert crop.status == CropSeasonStatus.HARVESTED
        assert crop.is_active is False
        assert crop.harvested_date == date(2026, 8, 15)
    finally:
        session.close()


def test_concurrent_stage_completion_keeps_one_consistent_state(
    pg_session_factory,
):
    crop_id, first_id, second_id = _seed_active_crop_with_stages(
        pg_session_factory
    )

    def worker(index, barrier):
        session = pg_session_factory()
        try:
            stage = session.get(CropStage, first_id)
            barrier.wait()
            complete_stage(CropStageRepository(session), stage)
            return ("ok", str(stage.id))
        except ValidationError as exc:
            session.rollback()
            return ("error", str(exc))
        finally:
            session.close()

    results = _run_parallel(worker)

    successes = [value for kind, value in results if kind == "ok"]
    errors = [value for kind, value in results if kind == "error"]

    assert len(successes) == 1
    assert len(errors) == 1

    session = pg_session_factory()
    try:
        first = session.get(CropStage, first_id)
        second = session.get(CropStage, second_id)

        assert first.status == CropStageStatus.COMPLETED
        assert first.completed_at is not None

        assert second.status == CropStageStatus.ACTIVE
        assert second.started_at is not None

        active_count = session.scalar(
            select(func.count(CropStage.id)).where(
                CropStage.crop_season_id == crop_id,
                CropStage.status == CropStageStatus.ACTIVE,
            )
        )
        assert active_count == 1
    finally:
        session.close()
