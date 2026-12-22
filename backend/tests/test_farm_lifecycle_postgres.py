"""Real PostgreSQL tests for the P1 farm lifecycle.

Opt-in: requires ``TEST_PG_URL`` targeting a disposable local PostgreSQL
cluster. Each test gets a uniquely named database created from template0,
migrated with Alembic, and dropped afterwards. The persistent acceptance
database and production Supabase are never touched.
"""

from __future__ import annotations

import os
import secrets
import subprocess
import sys
import threading
import uuid
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

import pytest
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import sessionmaker

import app.database.models  # noqa: F401 - register every mapper
from app.core.db_locks import (
    acquire_claim_shared_lock,
    acquire_deletion_lock,
)
from app.modules.farm.models import Farm
from app.modules.farm.repository import FarmRepository
from app.modules.farm.service import delete_farm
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
from app.shared.exceptions import FarmDeletionConflictError
from tests.pg_test_support import admin_test_url, connect_admin, url_with_db

BACKEND_DIR = Path(__file__).resolve().parents[1]
NAME_PREFIX = "farmate_farm_p1_test_"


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


def _seed_farm(factory, *, is_primary: bool = True):
    global _counter
    _counter += 1
    index = _counter

    session = factory()
    try:
        user = User(
            full_name=f"P1 Farmer {index}",
            mobile=f"98768{index:05d}",
            email=f"p1farm{index}@example.com",
            password_hash="x",
            is_active=True,
            is_email_verified=True,
        )
        session.add(user)
        session.flush()

        farmer = Farmer(
            user_id=user.id,
            preferred_language="English",
            profile_completion=100,
            onboarding_completed=True,
        )
        session.add(farmer)
        session.flush()

        farm = Farm(
            farmer_id=farmer.id,
            farm_name=f"P1 Farm {index}",
            state="Andhra Pradesh",
            district="Nellore",
            mandal="Kavali",
            village="Ramapuram",
            latitude=14.9167,
            longitude=79.9944,
            land_area=2.5,
            land_unit="Acres",
            is_primary=is_primary,
        )
        session.add(farm)
        session.commit()

        return user.id, farmer.id, farm.id
    finally:
        session.close()


def test_concurrent_creation_with_same_request_id_yields_one_farm(
    pg_session_factory,
):
    _, farmer_id, _ = _seed_farm(pg_session_factory)

    barrier = threading.Barrier(2)
    results: list[str] = []
    lock = threading.Lock()

    def worker() -> None:
        session = pg_session_factory()
        try:
            farm = Farm(
                farmer_id=farmer_id,
                farm_name="Concurrent Farm",
                state="Andhra Pradesh",
                district="Nellore",
                mandal="Kavali",
                village="Ramapuram",
                land_area=1.0,
                land_unit="Acres",
                client_request_id="concurrent-request-1",
            )
            barrier.wait()
            created = FarmRepository(session).create(farm)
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
            select(func.count(Farm.id)).where(
                Farm.farmer_id == farmer_id,
                Farm.client_request_id == "concurrent-request-1",
            )
        )
        assert count == 1
    finally:
        session.close()


def test_concurrent_primary_selection_keeps_exactly_one_primary(
    pg_session_factory,
):
    _, farmer_id, first_id = _seed_farm(pg_session_factory, is_primary=True)

    session = pg_session_factory()
    try:
        second = Farm(
            farmer_id=farmer_id,
            farm_name="Second Farm",
            state="Andhra Pradesh",
            district="Nellore",
            mandal="Kavali",
            village="Ramapuram",
            land_area=1.0,
            land_unit="Acres",
            is_primary=False,
        )
        session.add(second)
        session.commit()
        second_id = second.id
    finally:
        session.close()

    barrier = threading.Barrier(2)
    errors: list[str] = []

    def worker(farm_id) -> None:
        session = pg_session_factory()
        try:
            farm = session.get(Farm, farm_id)
            barrier.wait()
            FarmRepository(session).set_primary(farm)
            session.commit()
        except Exception as exc:  # noqa: BLE001 - reported below
            session.rollback()
            errors.append(type(exc).__name__)
        finally:
            session.close()

    threads = [
        threading.Thread(target=worker, args=(first_id,)),
        threading.Thread(target=worker, args=(second_id,)),
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=60)

    assert not any(thread.is_alive() for thread in threads)
    assert errors == []

    session = pg_session_factory()
    try:
        primaries = session.scalars(
            select(Farm.id).where(
                Farm.farmer_id == farmer_id,
                Farm.is_primary.is_(True),
            )
        ).all()
    finally:
        session.close()

    assert len(primaries) == 1


def test_delete_primary_promotes_replacement_on_postgres(pg_session_factory):
    _, farmer_id, primary_id = _seed_farm(
        pg_session_factory, is_primary=True
    )

    session = pg_session_factory()
    try:
        second = Farm(
            farmer_id=farmer_id,
            farm_name="Replacement Farm",
            state="Andhra Pradesh",
            district="Nellore",
            mandal="Kavali",
            village="Ramapuram",
            land_area=1.0,
            land_unit="Acres",
            is_primary=False,
        )
        session.add(second)
        session.commit()
        second_id = second.id
    finally:
        session.close()

    session = pg_session_factory()
    try:
        farm = session.get(Farm, primary_id)
        FarmRepository(session).delete(farm)
    finally:
        session.close()

    session = pg_session_factory()
    try:
        primaries = session.scalars(
            select(Farm.id).where(
                Farm.farmer_id == farmer_id,
                Farm.is_primary.is_(True),
            )
        ).all()
    finally:
        session.close()

    assert primaries == [second_id]


def _seed_running_execution(factory, farm_id):
    session = factory()
    try:
        job = ScheduledJob(
            farm_id=farm_id,
            job_type=JobType.WEATHER_REFRESH.value,
            status=JobStatus.ACTIVE.value,
            timezone_id="Asia/Kolkata",
            local_hour=5,
            local_minute=45,
            next_run_at=datetime.now(timezone.utc),
        )
        session.add(job)
        session.flush()

        execution = ScheduledJobExecution(
            job_id=job.id,
            job_type=JobType.WEATHER_REFRESH.value,
            farm_id=farm_id,
            scheduled_for=datetime.now(timezone.utc),
            idempotency_key=f"weather:{farm_id}:{secrets.token_hex(4)}",
            status=ExecutionStatus.RUNNING.value,
        )
        session.add(execution)
        session.commit()
        return execution.id
    finally:
        session.close()


def _seed_processing_outbox(factory, farmer_id, farm_id, *, lease_seconds):
    session = factory()
    try:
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
            notification_type=NotificationType.SYSTEM.value,
            idempotency_key=f"outbox:{farm_id}:{secrets.token_hex(4)}",
            scheduled_delivery_at=now,
            farm_local_scheduled_date=date.today(),
            farm_timezone="Asia/Kolkata",
            status=OutboxStatus.PROCESSING.value,
            claimed_at=now,
            lease_expires_at=now + timedelta(seconds=lease_seconds),
            claim_token=uuid.uuid4(),
        )
        session.add(outbox)
        session.commit()
        return outbox.id
    finally:
        session.close()


def test_deletion_lock_waits_for_in_flight_claim(pg_session_factory):
    """Exclusive deletion lock waits for a worker's shared claim lock."""

    claim_session = pg_session_factory()

    acquire_claim_shared_lock(claim_session)

    acquired = threading.Event()

    def worker() -> None:
        session = pg_session_factory()
        try:
            acquire_deletion_lock(session)
            acquired.set()
        finally:
            session.rollback()
            session.close()

    thread = threading.Thread(target=worker)
    thread.start()

    # The deletion lock must not be obtainable while the claim holds the
    # shared lock.
    assert acquired.wait(timeout=0.75) is False

    claim_session.rollback()
    claim_session.close()

    assert acquired.wait(timeout=10) is True

    thread.join(timeout=10)
    assert not thread.is_alive()


def test_delete_farm_blocks_on_running_scheduler_work(pg_session_factory):
    _, _, farm_id = _seed_farm(pg_session_factory)
    _seed_running_execution(pg_session_factory, farm_id)

    session = pg_session_factory()
    try:
        farm = session.get(Farm, farm_id)

        with pytest.raises(FarmDeletionConflictError) as exc_info:
            delete_farm(FarmRepository(session), farm)

        assert "scheduled job" in str(exc_info.value).lower()

        session.rollback()
    finally:
        session.close()

    session = pg_session_factory()
    try:
        assert session.get(Farm, farm_id) is not None
    finally:
        session.close()


def test_delete_farm_blocks_on_active_outbox_lease(pg_session_factory):
    _, farmer_id, farm_id = _seed_farm(pg_session_factory)
    outbox_id = _seed_processing_outbox(
        pg_session_factory, farmer_id, farm_id, lease_seconds=300
    )

    session = pg_session_factory()
    try:
        farm = session.get(Farm, farm_id)

        with pytest.raises(FarmDeletionConflictError) as exc_info:
            delete_farm(FarmRepository(session), farm)

        assert "notification" in str(exc_info.value).lower()

        session.rollback()
    finally:
        session.close()

    # Expire the lease: deletion is now safe and cascades the outbox row.
    session = pg_session_factory()
    try:
        outbox = session.get(NotificationOutbox, outbox_id)
        outbox.lease_expires_at = datetime.now(timezone.utc) - timedelta(
            seconds=1
        )
        session.commit()
    finally:
        session.close()

    session = pg_session_factory()
    try:
        farm = session.get(Farm, farm_id)
        delete_farm(FarmRepository(session), farm)
    finally:
        session.close()

    session = pg_session_factory()
    try:
        assert session.get(Farm, farm_id) is None
        assert session.get(NotificationOutbox, outbox_id) is None
    finally:
        session.close()
