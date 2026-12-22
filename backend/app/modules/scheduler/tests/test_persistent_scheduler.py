"""
Phase 05/06 regression tests — run against real PostgreSQL.

SQLite cannot verify ``SELECT ... FOR UPDATE SKIP LOCKED`` semantics,
leases, and fencing, so the suite requires a local PostgreSQL test
database. Default: ``SCHEDULER_POSTGRES_TEST_URL`` (no embedded credentials)
(override with ``SCHEDULER_POSTGRES_TEST_URL``).

Every test operates inside a dedicated ``scheduler_test`` schema that
is dropped/recreated per module run — the shared public schema is never
touched.
"""

from __future__ import annotations

import asyncio
import os
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, date, datetime, timedelta
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock
from uuid import uuid4

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker

from app.database.base import Base
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.scheduler.dispatcher import (
    MAX_ATTEMPTS,
    _retry_delay_for,
    dispatcher_tick,
)
from app.modules.scheduler.executor import (
    ACTIVITY_NOTIFICATION_TITLE,
    ADVISORY_NOTIFICATION_TITLE,
    JobOutcome,
    SchedulerJobExecutor,
)
from app.modules.scheduler.models import (
    ExecutionStatus,
    JobStatus,
    JobType,
    ScheduledJob,
    ScheduledJobExecution,
)
from app.modules.scheduler.repository import (
    advance_schedule,
    build_idempotency_key,
    claim_ready_executions,
    execution_exists,
    finalize_execution,
    get_farm_schedules,
    insert_execution,
    reconcile_farm_schedules,
    recover_stale_running,
    renew_lease,
)
from app.core.timezone_utils import (
    local_to_utc,
    next_local_occurrence,
    utc_now,
)

# Explicit disposable PostgreSQL only. There is deliberately no
# default: the old default (localhost:5432/test_db) pointed at the
# persistent acceptance database, which this suite drops/creates
# schemas in.
POSTGRES_TEST_URL = os.environ.get(
    "SCHEDULER_POSTGRES_TEST_URL"
) or os.environ.get("TEST_PG_URL")

if not POSTGRES_TEST_URL:
    pytest.skip(
        "TEST_PG_URL not set - skipping scheduler PostgreSQL tests",
        allow_module_level=True,
    )

from tests.pg_test_support import validate_test_cluster  # noqa: E402

_parsed_pg = validate_test_cluster(POSTGRES_TEST_URL)
if (_parsed_pg.host or "").lower() not in {"127.0.0.1", "localhost", "::1"}:
    pytest.fail("Scheduler PostgreSQL tests require a loopback test cluster")
if (_parsed_pg.database or "") in {"farmate_test_db", "test_db"}:
    pytest.fail(
        "Scheduler PostgreSQL tests must not target the persistent "
        "acceptance database"
    )

SCHEMA = "scheduler_test"

KOLKATA = "Asia/Kolkata"
NEW_YORK = "America/New_York"


# ============================================================
# FIXTURES
# ============================================================


@pytest.fixture
def pg_engine():
    admin = create_engine(POSTGRES_TEST_URL)
    with admin.begin() as conn:
        conn.execute(text(f"DROP SCHEMA IF EXISTS {SCHEMA} CASCADE"))
        conn.execute(text(f"CREATE SCHEMA {SCHEMA}"))

    engine = create_engine(
        POSTGRES_TEST_URL,
        connect_args={"options": f"-c search_path={SCHEMA}"},
    )

    Base.metadata.create_all(bind=engine)

    yield engine

    with admin.begin() as conn:
        conn.execute(text(f"DROP SCHEMA IF EXISTS {SCHEMA} CASCADE"))
    admin.dispose()
    engine.dispose()


@pytest.fixture
def pg_session_factory(pg_engine):
    maker = sessionmaker(
        bind=pg_engine,
        autoflush=False,
        autocommit=False,
        expire_on_commit=False,
    )

    def factory():
        return maker()

    return factory


@pytest.fixture
def pg_db(pg_session_factory):
    session = pg_session_factory()
    try:
        yield session
    finally:
        session.close()


def make_settings(**overrides):
    values = {
        "SCHEDULER_MAX_GENERATE_PER_TICK": 200,
        "SCHEDULER_BATCH_SIZE": 10,
        "SCHEDULER_MAX_CONCURRENCY": 4,
        "SCHEDULER_LEASE_SECONDS": 300,
        "SCHEDULER_LEASE_RENEW_SECONDS": 60,
        "NOTIFICATION_OUTBOX_BATCH_SIZE": 50,
        "NOTIFICATION_CATCHUP_WINDOW_DAYS": 2,
    }
    values.update(overrides)
    return SimpleNamespace(**values)


def make_user(session, i=0):
    uid = uuid4().hex[:10]
    user = User(
        full_name=f"Test User {i}",
        mobile=f"9{uid[-9:]}",
        email=f"sched-{uid}@example.com",
        password_hash="x",
    )
    session.add(user)
    session.flush()
    return user


def make_farmer(session, user=None):
    farmer = Farmer(user=user or make_user(session))
    session.add(farmer)
    session.flush()
    return farmer


def make_farm(
    session,
    farmer=None,
    *,
    timezone="Asia/Kolkata",
    latitude=14.4426,
    longitude=79.9865,
):
    farm = Farm(
        farmer=farmer or make_farmer(session),
        farm_name="Test Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="M",
        village="V",
        land_area=1.0,
        timezone=timezone,
        latitude=latitude,
        longitude=longitude,
    )
    session.add(farm)
    session.commit()
    session.refresh(farm)
    return farm


def make_schedule(
    session,
    *,
    farm=None,
    job_type=JobType.DAILY_AI_ADVISORY.value,
    hour=6,
    minute=0,
    timezone="Asia/Kolkata",
    next_run_at=None,
    status=JobStatus.ACTIVE.value,
):
    schedule = ScheduledJob(
        farm_id=farm.id if farm is not None else None,
        job_type=job_type,
        status=status,
        timezone_id=timezone,
        local_hour=hour,
        local_minute=minute,
        next_run_at=next_run_at
        or next_local_occurrence(
            timezone_id=timezone,
            hour=hour,
            minute=minute,
        ),
    )
    session.add(schedule)
    session.commit()
    session.refresh(schedule)
    return schedule


def make_execution(
    session,
    schedule,
    *,
    scheduled_for=None,
    status=ExecutionStatus.PENDING.value,
    attempts=0,
):
    timezone_id = schedule.timezone_id or "UTC"
    moment = scheduled_for or schedule.next_run_at
    local_date = moment.astimezone(_tz(timezone_id)).date()
    execution = ScheduledJobExecution(
        job_id=schedule.id,
        job_type=schedule.job_type,
        farm_id=schedule.farm_id,
        scheduled_for=moment,
        # Tests may create several executions for one schedule; unique
        # constraint applies to the key, so suffix it.
        idempotency_key=f"{build_idempotency_key(schedule, local_date)}:{uuid4().hex[:8]}",
        status=status,
        attempts=attempts,
        max_attempts=MAX_ATTEMPTS,
    )
    session.add(execution)
    session.commit()
    session.refresh(execution)
    return execution


def _tz(timezone_id: str):
    from zoneinfo import ZoneInfo

    return ZoneInfo(timezone_id or "UTC")


# Fake executor: handlers never touch the real services.
class FakeExecutor:
    def __init__(self, db, outcome=JobOutcome("ok")):
        self.db = db
        self.outcome = outcome
        self.calls = []

    async def execute_weather_refresh(self, farm_id):
        self.calls.append(("weather", farm_id))
        return self.outcome

    async def execute_crop_activity_evaluation(self, farm_id):
        self.calls.append(("activity", farm_id))
        return self.outcome

    async def execute_daily_ai_advisory(self, farm_id):
        self.calls.append(("advisory", farm_id))
        return self.outcome

    async def execute_expired_session_cleanup(self):
        self.calls.append(("cleanup", None))
        return self.outcome


# ============================================================
# SCHEDULING / GENERATION
# ============================================================


def test_next_run_at_matches_farm_local_time(pg_db):
    # 06:00 Asia/Kolkata should be 00:30 UTC.
    now = utc_now()
    expected = next_local_occurrence(
        timezone_id=KOLKATA,
        hour=6,
        minute=0,
        now=now,
    )
    schedule = make_schedule(
        pg_db,
        job_type=JobType.DAILY_AI_ADVISORY.value,
        hour=6,
        minute=0,
        timezone=KOLKATA,
        next_run_at=expected,
    )
    utc_instant = schedule.next_run_at.astimezone(UTC)
    local = utc_instant.astimezone(_tz(KOLKATA))
    assert (local.hour, local.minute) == (6, 0)
    assert utc_instant == expected


def test_two_farms_different_timezones_have_different_utc_instants(pg_db):
    # 21:00 UTC: both farms' next 06:00 fall on the same UTC day.
    now = datetime(2026, 12, 7, 21, 0, tzinfo=UTC)
    kolkata = next_local_occurrence(
        timezone_id=KOLKATA, hour=6, minute=0, now=now
    )
    ny = next_local_occurrence(
        timezone_id=NEW_YORK, hour=6, minute=0, now=now
    )
    assert kolkata != ny
    # Standard time: Kolkata UTC+5:30, New York UTC-5 -> ~10.5h.
    diff = abs((kolkata - ny).total_seconds()) / 3600
    assert 10.0 < diff < 11.0


def test_generation_creates_pending_execution_with_key(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm, hour=6, minute=0)
    now = utc_now()
    # Force due.
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    assert summary.jobs_generated == 1

    executions = pg_db.query(ScheduledJobExecution).all()
    assert len(executions) == 1
    execution = executions[0]
    assert execution.status == ExecutionStatus.SUCCEEDED.value
    assert execution.job_type == schedule.job_type
    assert execution.farm_id == farm.id
    assert execution.idempotency_key.startswith("daily_ai_advisory:")
    assert execution.max_attempts == MAX_ATTEMPTS


def test_generation_is_idempotent(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    first = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    second = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    assert first.jobs_generated == 1
    assert second.jobs_generated == 0
    assert pg_db.query(ScheduledJobExecution).count() == 1


def test_generation_advances_schedule_to_tomorrow(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm, hour=6, minute=0)
    now = utc_now()
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    pg_db.refresh(schedule)
    # Advanced beyond now (tomorrow 06:00 IST).
    assert schedule.next_run_at > now
    local = schedule.next_run_at.astimezone(_tz(KOLKATA))
    assert (local.hour, local.minute) == (6, 0)


def test_same_day_late_run_still_generates(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    # Farm-local today at 06:00, expressed as UTC.
    today = datetime.now(_tz(KOLKATA)).date()
    six_local = local_to_utc(
        datetime.combine(today, datetime.min.time()).replace(hour=6),
        KOLKATA,
    )
    now = local_to_utc(
        datetime.combine(today, datetime.min.time()).replace(hour=10),
        KOLKATA,
    )
    schedule = make_schedule(
        pg_db,
        farm=farm,
        hour=6,
        minute=0,
        next_run_at=six_local,
    )

    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    assert summary.jobs_generated == 1
    assert pg_db.query(ScheduledJobExecution).count() == 1


def test_prior_day_missed_run_skipped_and_advanced(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    yesterday = datetime.now(_tz(KOLKATA)).date() - timedelta(days=1)
    six_yesterday = local_to_utc(
        datetime.combine(yesterday, datetime.min.time()).replace(hour=6),
        KOLKATA,
    )
    now = utc_now()
    schedule = make_schedule(
        pg_db,
        farm=farm,
        hour=6,
        minute=0,
        next_run_at=six_yesterday,
    )

    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    assert summary.missed_skipped == 1
    assert summary.jobs_generated == 0
    assert pg_db.query(ScheduledJobExecution).count() == 0
    pg_db.refresh(schedule)
    assert schedule.next_run_at > now


def test_global_maintenance_job_is_utc_based(pg_db, pg_session_factory):
    now = utc_now()
    asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    job = (
        pg_db.query(ScheduledJob)
        .filter(
            ScheduledJob.job_type
            == JobType.GLOBAL_EXPIRED_SESSION_CLEANUP.value,
            ScheduledJob.farm_id.is_(None),
        )
        .first()
    )
    assert job is not None
    assert job.timezone_id is None  # UTC
    local_utc = job.next_run_at.astimezone(UTC)
    assert (local_utc.hour, local_utc.minute) == (6, 0)


def test_paused_schedule_is_not_generated(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    now = utc_now()
    schedule = make_schedule(
        pg_db,
        farm=farm,
        next_run_at=now - timedelta(minutes=5),
        status=JobStatus.PAUSED.value,
    )
    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    assert summary.jobs_generated == 0
    assert pg_db.query(ScheduledJobExecution).count() == 0


# ============================================================
# CLAIMING / CONCURRENCY / LEASE / FENCING
# ============================================================


def _claim(db_factory, worker_id, now, limit=10, lease_seconds=300):
    """Claim from a fresh session, like the dispatcher does."""
    db = db_factory()
    try:
        return claim_ready_executions(
            db,
            worker_id=worker_id,
            now=now,
            limit=limit,
            lease_seconds=lease_seconds,
        )
    finally:
        db.close()


def test_claim_sets_running_identity_and_increments_attempts(
    pg_db, pg_session_factory
):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    execution = make_execution(pg_db, schedule)

    now = utc_now()
    claimed = _claim(pg_session_factory, "worker-1", now)
    assert len(claimed) == 1
    claimed_exec = claimed[0]
    assert claimed_exec.id == execution.id
    assert claimed_exec.status == ExecutionStatus.RUNNING.value
    assert claimed_exec.worker_id == "worker-1"
    assert claimed_exec.claim_token is not None
    assert claimed_exec.attempts == 1
    assert claimed_exec.claimed_at is not None
    assert claimed_exec.lease_expires_at > now


def test_claimed_execution_not_claimable_again(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    make_execution(pg_db, schedule)

    now = utc_now()
    first = _claim(pg_session_factory, "w1", now)
    # Second worker sees nothing claimable.
    second = _claim(pg_session_factory, "w2", now)
    assert len(first) == 1
    assert second == []


def test_concurrent_claims_are_disjoint(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    for _ in range(20):
        make_execution(pg_db, schedule)
    pg_db.commit()

    def claim(worker, limit=10):
        db = pg_session_factory()
        try:
            got = claim_ready_executions(
                db,
                worker_id=worker,
                now=utc_now(),
                limit=limit,
                lease_seconds=300,
            )
            return [e.id for e in got]
        finally:
            db.close()

    with ThreadPoolExecutor(max_workers=2) as pool:
        future1 = pool.submit(claim, "w1")
        future2 = pool.submit(claim, "w2")
        ids1 = future1.result()
        ids2 = future2.result()

    assert len(ids1) + len(ids2) == 20
    assert len(set(ids1) & set(ids2)) == 0
    assert len(set(ids1) | set(ids2)) == 20


def test_retry_eligible_when_due(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(
        pg_db,
        schedule,
        status=ExecutionStatus.RETRY_PENDING.value,
        attempts=1,
    )
    # retry_at in the past -> eligible.
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.retry_at = now - timedelta(minutes=1)
    pg_db.commit()

    claimed = _claim(pg_session_factory, "w1", now)
    assert len(claimed) == 1
    assert claimed[0].attempts == 2


def test_retry_not_yet_due_not_claimable(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(
        pg_db,
        schedule,
        status=ExecutionStatus.RETRY_PENDING.value,
        attempts=1,
    )
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.retry_at = now + timedelta(minutes=5)
    pg_db.commit()

    claimed = _claim(pg_session_factory, "w1", now)
    assert claimed == []


def test_lease_expired_recovery_requeues(pg_db):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(pg_db, schedule, status=ExecutionStatus.RUNNING.value)
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.lease_expires_at = now - timedelta(seconds=1)
    execution.worker_id = "dead-worker"
    pg_db.commit()

    recovered = recover_stale_running(pg_db, now=now)
    assert recovered == 1
    pg_db.refresh(execution)
    assert execution.status == ExecutionStatus.RETRY_PENDING.value
    assert execution.retry_at is not None
    assert "lease expired" in (execution.error_message or "")


def test_lease_expired_exhausted_attempts_marks_failed(pg_db):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(
        pg_db,
        schedule,
        status=ExecutionStatus.RUNNING.value,
        attempts=MAX_ATTEMPTS,
    )
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.lease_expires_at = now - timedelta(seconds=1)
    pg_db.commit()

    recovered = recover_stale_running(pg_db, now=now)

    assert recovered == 0
    pg_db.refresh(execution)
    assert execution.status == ExecutionStatus.FAILED.value
    assert "attempts exhausted" in (execution.error_message or "")


def test_exhausted_execution_is_never_claimed(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(
        pg_db,
        schedule,
        scheduled_for=now - timedelta(minutes=5),
        attempts=MAX_ATTEMPTS,
    )

    assert _claim(pg_session_factory, "w1", now) == []


def test_renew_lease_rejected_after_stale_recovery(pg_db):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(pg_db, schedule, status=ExecutionStatus.RUNNING.value)
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.claim_token = uuid4()
    execution.lease_expires_at = now - timedelta(seconds=1)
    pg_db.commit()

    recover_stale_running(pg_db, now=now)

    ok = renew_lease(
        pg_db,
        execution_id=execution.id,
        claim_token=execution.claim_token,
        new_expiry=now + timedelta(seconds=600),
    )

    assert ok is False


def test_renew_lease_refreshes_expiry(pg_db):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(pg_db, schedule, status=ExecutionStatus.RUNNING.value)
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.claim_token = uuid4()
    pg_db.commit()

    ok = renew_lease(
        pg_db,
        execution_id=execution.id,
        claim_token=execution.claim_token,
        new_expiry=now + timedelta(seconds=600),
    )
    assert ok is True
    pg_db.refresh(execution)
    assert execution.lease_expires_at > now + timedelta(seconds=500)


def test_stale_worker_finalize_rejected(pg_db):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(pg_db, schedule, status=ExecutionStatus.RUNNING.value)
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.claim_token = uuid4()
    pg_db.commit()

    ok = finalize_execution(
        pg_db,
        execution_id=execution.id,
        claim_token=uuid4(),  # wrong token
        status=ExecutionStatus.SUCCEEDED.value,
        finished_at=now,
    )
    assert ok is False
    pg_db.refresh(execution)
    assert execution.status == ExecutionStatus.RUNNING.value


def test_finalize_success_with_token(pg_db):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    make_execution(pg_db, schedule, status=ExecutionStatus.RUNNING.value)
    execution = pg_db.query(ScheduledJobExecution).first()
    execution.claim_token = uuid4()
    pg_db.commit()

    ok = finalize_execution(
        pg_db,
        execution_id=execution.id,
        claim_token=execution.claim_token,
        status=ExecutionStatus.SUCCEEDED.value,
        finished_at=now,
    )
    assert ok is True
    pg_db.refresh(execution)
    assert execution.status == ExecutionStatus.SUCCEEDED.value
    assert execution.finished_at is not None


# ============================================================
# RETRY BACKOFF AND DISPATCHER STATUS TRANSITIONS
# ============================================================


def test_retry_delay_sequence():
    assert _retry_delay_for(1) == timedelta(minutes=1)
    assert _retry_delay_for(2) == timedelta(minutes=5)
    assert _retry_delay_for(3) == timedelta(minutes=15)
    assert MAX_ATTEMPTS == 4


def test_failure_first_attempt_schedules_retry(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    class FailingExecutor(FakeExecutor):
        def __init__(self, db):
            super().__init__(db, outcome=JobOutcome("ok"))

        async def execute_daily_ai_advisory(self, farm_id):
            raise RuntimeError("boom")

    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FailingExecutor,
        )
    )
    assert summary.claimed == 1
    assert summary.retry_pending == 1

    execution = pg_db.query(ScheduledJobExecution).first()
    assert execution.status == ExecutionStatus.RETRY_PENDING.value
    assert execution.attempts == 1
    assert execution.retry_at is not None
    delay = (execution.retry_at - execution.finished_at).total_seconds()
    assert 59 <= delay <= 61


def test_failure_exhausts_attempts_marks_failed(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    # Pre-create the global maintenance job with a future next_run_at so
    # ensure_global_maintenance_job() returns it without changing its
    # schedule. This prevents the global job from becoming due during the
    # test loop (which would cause more than one execution to be claimed).
    from app.modules.scheduler.models import (
        JobStatus,
        JobType,
        ScheduledJob,
    )
    from app.core.timezone_utils import next_local_occurrence

    global_job = ScheduledJob(
        farm_id=None,
        job_type=JobType.GLOBAL_EXPIRED_SESSION_CLEANUP.value,
        status=JobStatus.ACTIVE.value,
        timezone_id=None,
        local_hour=6,
        local_minute=0,
        next_run_at=utc_now() + timedelta(days=7),
    )
    pg_db.add(global_job)
    pg_db.commit()

    class FailingExecutor(FakeExecutor):
        def __init__(self, db):
            super().__init__(db, outcome=JobOutcome("ok"))

        async def execute_daily_ai_advisory(self, farm_id):
            raise RuntimeError("boom")

    for i in range(4):
        now = now + timedelta(hours=1)
        summary = asyncio_run(
            dispatcher_tick(
                settings=make_settings(),
                now=now,
                db_factory=pg_session_factory,
                executor_factory=FailingExecutor,
            )
        )
        assert summary.claimed == 1

    execution = pg_db.query(ScheduledJobExecution).first()
    assert execution.attempts == 4
    assert execution.status == ExecutionStatus.FAILED.value
    assert "boom" in (execution.error_message or "")


def test_dispatcher_success_finalizes_succeeded(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=FakeExecutor,
        )
    )
    assert summary.succeeded == 1
    execution = pg_db.query(ScheduledJobExecution).first()
    assert execution.status == ExecutionStatus.SUCCEEDED.value
    assert execution.finished_at is not None


def test_dispatcher_skipped_outcome_records_skipped(pg_db, pg_session_factory):
    farm = make_farm(pg_db)
    schedule = make_schedule(pg_db, farm=farm)
    now = utc_now()
    schedule.next_run_at = now - timedelta(minutes=1)
    pg_db.commit()

    class SkippingExecutor(FakeExecutor):
        def __init__(self, db):
            super().__init__(db, outcome=JobOutcome("skipped", "no crop"))

    summary = asyncio_run(
        dispatcher_tick(
            settings=make_settings(),
            now=now,
            db_factory=pg_session_factory,
            executor_factory=SkippingExecutor,
        )
    )
    assert summary.skipped == 1
    execution = pg_db.query(ScheduledJobExecution).first()
    assert execution.status == ExecutionStatus.SKIPPED.value
    assert execution.error_message == "no crop"


# ============================================================
# BUSINESS OPERATIONS (executor handlers, mocked externals)
# ============================================================


def make_crop(session, farm):
    from app.modules.crop_season.models import CropSeason

    crop = CropSeason(
        farm_id=farm.id,
        crop_name="Rice",
        crop_variety="Sona",
        land_area=1.0,
        season="RABI",
        year=2026,
        sowing_date=date.today() - timedelta(days=30),
        status="ACTIVE",
        is_active=True,
    )
    session.add(crop)
    session.commit()
    session.refresh(crop)
    return crop


def _executor_with_mocks(pg_db, **overrides):
    weather_service = MagicMock()
    weather_service.get_current_weather = AsyncMock(
        return_value=SimpleNamespace(data=SimpleNamespace(
            weather_condition="Sunny",
            temperature=30.0,
            humidity=50,
            rain_probability=10,
        ))
    )
    planner = MagicMock()
    planner.generate_daily_advice = AsyncMock(
        return_value=SimpleNamespace(summary="Apply irrigation today.")
    )
    session_repo = MagicMock()
    session_repo.delete_expired_sessions = MagicMock(return_value=3)

    defaults = {
        "weather_service": weather_service,
        "advisor_planner": planner,
        "session_repository": session_repo,
    }
    defaults.update(overrides)
    return SchedulerJobExecutor(pg_db, **defaults), defaults


def test_weather_job_uses_farm_coords(pg_db):
    farm = make_farm(pg_db)
    executor, mocks = _executor_with_mocks(pg_db)

    outcome = asyncio_run(executor.execute_weather_refresh(farm.id))
    assert outcome.status == "ok"
    mocks["weather_service"].get_current_weather.assert_awaited_once_with(
        latitude=farm.latitude,
        longitude=farm.longitude,
        location="V, Nellore",
    )


def test_weather_job_skips_farm_without_coords(pg_db):
    farm = make_farm(pg_db, latitude=None, longitude=None)
    executor, mocks = _executor_with_mocks(pg_db)

    outcome = asyncio_run(executor.execute_weather_refresh(farm.id))
    assert outcome.status == "skipped"
    mocks["weather_service"].get_current_weather.assert_not_awaited()


def test_advisory_job_creates_notification(pg_db):
    farm = make_farm(pg_db)
    crop = make_crop(pg_db, farm)

    executor, mocks = _executor_with_mocks(pg_db)
    outcome = asyncio_run(executor.execute_daily_ai_advisory(farm.id))
    assert outcome.status == "ok"

    notification = (
        pg_db.query(
            __import__("app.modules.notifications.models", fromlist=["Notification"]).Notification
        )
        .filter_by(farmer_id=farm.farmer_id)
        .first()
    )
    assert notification is not None
    assert notification.title == ADVISORY_NOTIFICATION_TITLE
    assert notification.message == "Apply irrigation today."


def test_advisory_job_skips_without_active_crop(pg_db):
    farm = make_farm(pg_db)
    executor, mocks = _executor_with_mocks(pg_db)

    outcome = asyncio_run(executor.execute_daily_ai_advisory(farm.id))
    assert outcome.status == "skipped"
    mocks["advisor_planner"].generate_daily_advice.assert_not_awaited()


def test_activity_job_creates_notification(pg_db):
    farm = make_farm(pg_db)
    crop = make_crop(pg_db, farm)

    activity_repo = MagicMock()
    activity = SimpleNamespace(
        id=uuid4(),
        title="Apply fertilizer",
    )
    activity_repo.get_today_activities = MagicMock(return_value=[activity])

    executor, mocks = _executor_with_mocks(
        pg_db,
        activity_repository=activity_repo,
    )
    outcome = asyncio_run(
        executor.execute_crop_activity_evaluation(farm.id)
    )
    assert outcome.status == "ok"

    from app.modules.notifications.models import Notification

    notification = (
        pg_db.query(Notification)
        .filter_by(farmer_id=farm.farmer_id)
        .first()
    )
    assert notification is not None
    assert notification.title == ACTIVITY_NOTIFICATION_TITLE
    assert "Apply fertilizer" in notification.message


def test_activity_job_skips_without_active_crop(pg_db):
    farm = make_farm(pg_db)
    activity_repo = MagicMock()
    executor, _ = _executor_with_mocks(
        pg_db,
        activity_repository=activity_repo,
    )
    outcome = asyncio_run(
        executor.execute_crop_activity_evaluation(farm.id)
    )
    assert outcome.status == "skipped"
    activity_repo.get_today_activities.assert_not_called()


def test_cleanup_job_deletes_expired_sessions(pg_db):
    executor, mocks = _executor_with_mocks(pg_db)
    outcome = asyncio_run(executor.execute_expired_session_cleanup())
    assert outcome.status == "ok"
    mocks["session_repository"].delete_expired_sessions.assert_called_once()


def test_advisory_notification_idempotent_same_day(pg_db):
    farm = make_farm(pg_db)
    crop = make_crop(pg_db, farm)

    executor, mocks = _executor_with_mocks(pg_db)
    first = asyncio_run(executor.execute_daily_ai_advisory(farm.id))
    second = asyncio_run(executor.execute_daily_ai_advisory(farm.id))
    assert first.status == "ok" and second.status == "ok"

    from app.modules.notifications.models import Notification

    count = (
        pg_db.query(Notification)
        .filter_by(farmer_id=farm.farmer_id)
        .count()
    )
    assert count == 1


# ============================================================
# LIFECYCLE RECONCILIATION
# ============================================================


def test_farm_reconcile_creates_three_schedules(pg_db):
    farm = make_farm(pg_db)
    reconcile_farm_schedules(pg_db, farm)

    schedules = get_farm_schedules(pg_db, farm.id)
    assert len(schedules) == 3
    by_type = {s.job_type: s for s in schedules}
    assert by_type[JobType.WEATHER_REFRESH.value].local_hour == 5
    assert by_type[JobType.WEATHER_REFRESH.value].local_minute == 45
    assert by_type[JobType.CROP_ACTIVITY_EVALUATION.value].local_minute == 50
    assert by_type[JobType.DAILY_AI_ADVISORY.value].local_hour == 6
    for s in schedules:
        assert s.status == JobStatus.ACTIVE.value
        assert s.timezone_id == KOLKATA


def test_farm_timezone_change_recomputes_next_run(pg_db):
    farm = make_farm(pg_db)
    reconcile_farm_schedules(pg_db, farm)
    before = {
        s.job_type: s.next_run_at
        for s in get_farm_schedules(pg_db, farm.id)
    }

    farm.timezone = NEW_YORK
    pg_db.commit()
    reconcile_farm_schedules(pg_db, farm, previous_timezone=KOLKATA)

    after = {
        s.job_type: s.next_run_at
        for s in get_farm_schedules(pg_db, farm.id)
    }
    for job_type in before:
        assert after[job_type] != before[job_type]
        assert after[job_type] > utc_now()


def test_farm_without_timezone_creates_no_schedules(pg_db):
    farm = make_farm(pg_db, timezone=None)
    reconcile_farm_schedules(pg_db, farm)
    assert get_farm_schedules(pg_db, farm.id) == []


def test_farm_timezone_removed_pauses_schedules(pg_db):
    farm = make_farm(pg_db)
    reconcile_farm_schedules(pg_db, farm)

    farm.timezone = None
    pg_db.commit()
    reconcile_farm_schedules(pg_db, farm, previous_timezone=KOLKATA)

    schedules = get_farm_schedules(pg_db, farm.id)
    assert len(schedules) == 3
    for s in schedules:
        assert s.status == JobStatus.PAUSED.value


def test_farm_delete_cascades_schedules_and_executions(pg_db):
    farm = make_farm(pg_db)
    reconcile_farm_schedules(pg_db, farm)
    schedule = pg_db.query(ScheduledJob).first()
    make_execution(pg_db, schedule)

    assert pg_db.query(ScheduledJob).count() == 3
    assert pg_db.query(ScheduledJobExecution).count() == 1

    pg_db.delete(farm)
    pg_db.commit()

    assert pg_db.query(ScheduledJob).count() == 0
    assert pg_db.query(ScheduledJobExecution).count() == 0


def test_reconcile_is_idempotent(pg_db):
    farm = make_farm(pg_db)
    reconcile_farm_schedules(pg_db, farm)
    first = {
        s.job_type: s.next_run_at
        for s in get_farm_schedules(pg_db, farm.id)
    }
    reconcile_farm_schedules(pg_db, farm)
    second = {
        s.job_type: s.next_run_at
        for s in get_farm_schedules(pg_db, farm.id)
    }
    assert first == second
    assert pg_db.query(ScheduledJob).count() == 3


# ============================================================
# HELPERS
# ============================================================


def asyncio_run(coro):
    return asyncio.run(coro)
