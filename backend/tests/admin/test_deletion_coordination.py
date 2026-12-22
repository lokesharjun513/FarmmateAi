"""Deletion coordination guard tests (SQLite unit level).

PostgreSQL-specific concurrency behaviour lives in
``test_admin_postgres_integration.py``.
"""

from __future__ import annotations

from datetime import date, datetime, timezone
from uuid import uuid4

import pytest
from sqlalchemy.exc import IntegrityError

from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.notifications.models import Notification, NotificationType
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_outbox import NotificationOutbox
from app.modules.notifications.repository_outbox import (
    NotificationOutboxRepository,
)
from app.modules.scheduler.models import ScheduledJob, ScheduledJobExecution
from app.modules.scheduler.repository import (
    claim_ready_executions,
    get_due_schedules,
)


def _account_with_work(db, index: int, *, pending: bool = False):
    user = User(
        full_name=f"Deletion Farmer {index}",
        mobile=f"98765300{index:02d}",
        email=f"deletion{index}@example.com",
        password_hash="x",
        is_active=True,
        is_email_verified=True,
        deletion_pending_at=datetime.now(timezone.utc) if pending else None,
    )
    db.add(user)
    db.flush()
    farmer = Farmer(user_id=user.id)
    db.add(farmer)
    db.flush()
    farm = Farm(
        farmer_id=farmer.id,
        farm_name="Deletion Farm",
        state="Telangana",
        district="Warangal",
        mandal="Hanamkonda",
        village="Kazipet",
        land_area=1.0,
    )
    db.add(farm)
    db.flush()

    now = datetime.now(timezone.utc)
    job = ScheduledJob(
        farm_id=farm.id,
        job_type="WEATHER_REFRESH",
        local_hour=6,
        local_minute=0,
        next_run_at=now,
    )
    db.add(job)
    db.flush()
    execution = ScheduledJobExecution(
        job_id=job.id,
        job_type="WEATHER_REFRESH",
        farm_id=farm.id,
        scheduled_for=now,
        idempotency_key=f"coordination:{uuid4()}",
        status="PENDING",
    )
    db.add(execution)

    notification = Notification(
        farmer_id=farmer.id,
        title="Queued",
        message="Queued notification",
        type=NotificationType.SYSTEM,
    )
    db.add(notification)
    db.flush()
    outbox = NotificationOutbox(
        notification_id=notification.id,
        farmer_id=farmer.id,
        farm_id=farm.id,
        notification_type="SYSTEM",
        idempotency_key=f"outbox:{uuid4()}",
        scheduled_delivery_at=now,
        farm_local_scheduled_date=date(2026, 1, 1),
        farm_timezone="Asia/Kolkata",
        status="PENDING",
    )
    db.add(outbox)
    db.commit()
    return {
        "user": user,
        "farmer": farmer,
        "farm": farm,
        "job": job,
        "execution": execution,
        "outbox": outbox,
    }


def test_claims_exclude_deletion_pending_accounts(db):
    pending = _account_with_work(db, 1, pending=True)
    healthy = _account_with_work(db, 2, pending=False)

    now = datetime.now(timezone.utc)
    claimed = claim_ready_executions(
        db, worker_id="test", now=now, limit=10, lease_seconds=60
    )
    assert {row.id for row in claimed} == {healthy["execution"].id}

    outbox_claimed = NotificationOutboxRepository(db).claim_due(
        worker_id="test", now=now, limit=10, lease_seconds=60
    )
    assert {row.id for row in outbox_claimed} == {healthy["outbox"].id}

    # Pending account's work is untouched.
    db.expire_all()
    assert db.get(ScheduledJobExecution, pending["execution"].id).status == "PENDING"
    assert db.get(NotificationOutbox, pending["outbox"].id).status == "PENDING"


def test_generation_skips_deletion_pending_schedules(db):
    pending = _account_with_work(db, 1, pending=True)
    healthy = _account_with_work(db, 2, pending=False)

    due = get_due_schedules(db, datetime.now(timezone.utc), limit=10)
    farm_ids = {schedule.farm_id for schedule in due}
    assert pending["farm"].id not in farm_ids
    assert healthy["farm"].id in farm_ids


def test_global_job_is_never_excluded(db):
    _account_with_work(db, 1, pending=True)
    global_job = ScheduledJob(
        farm_id=None,
        job_type="GLOBAL_EXPIRED_SESSION_CLEANUP",
        local_hour=6,
        local_minute=0,
        next_run_at=datetime.now(timezone.utc),
    )
    db.add(global_job)
    db.flush()
    execution = ScheduledJobExecution(
        job_id=global_job.id,
        job_type="GLOBAL_EXPIRED_SESSION_CLEANUP",
        farm_id=None,
        scheduled_for=datetime.now(timezone.utc),
        idempotency_key=f"global:{uuid4()}",
        status="PENDING",
    )
    db.add(execution)
    db.commit()

    claimed = claim_ready_executions(
        db,
        worker_id="test",
        now=datetime.now(timezone.utc),
        limit=10,
        lease_seconds=60,
    )
    assert {row.id for row in claimed} == {execution.id}


def test_worker_cannot_recreate_records_for_deleted_account(db):
    account = _account_with_work(db, 1)
    farmer_id = account["farmer"].id

    db.delete(account["user"])
    db.commit()
    assert db.get(Farmer, farmer_id) is None

    db.add(DeviceToken(farmer_id=farmer_id, fid="orphan-device"))
    with pytest.raises(IntegrityError):
        db.commit()
    db.rollback()
