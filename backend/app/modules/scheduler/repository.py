"""
PostgreSQL-backed scheduler repository (Phase 05/06).

All functions take a SQLAlchemy ``Session``. Concurrency guarantees
come from PostgreSQL:

- Generation: unique ``idempotency_key`` + deterministic next-occurrence
  computation make racing workers converge on one execution per run.
- Claiming: ``SELECT ... FOR UPDATE SKIP LOCKED`` inside an UPDATE so
  concurrent workers claim disjoint batches atomically.
- Fencing: finalization is gated on the ``claim_token`` held by the
  claiming worker; a stale worker cannot overwrite a reclaimed run.
"""

from __future__ import annotations

import logging
import uuid
from datetime import datetime, timedelta

from sqlalchemy import func, or_, select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.db_locks import (
    GLOBAL_JOB_INIT_LOCK_KEY,
    acquire_claim_shared_lock,
    acquire_xact_lock,
)
from app.core.timezone_utils import (
    is_valid_timezone,
    next_local_occurrence,
)
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.scheduler.models import (
    ExecutionStatus,
    JobStatus,
    JobType,
    ScheduledJob,
    ScheduledJobExecution,
)

logger = logging.getLogger(__name__)

# Daily farm-local job definitions, (job_type, local_hour, local_minute).
# Phase 06: weather 05:45, crop activity evaluation 05:50, AI advisory 06:00.
FARM_JOB_DEFINITIONS: tuple[tuple[JobType, int, int], ...] = (
    (JobType.WEATHER_REFRESH, 5, 45),
    (JobType.CROP_ACTIVITY_EVALUATION, 5, 50),
    (JobType.DAILY_AI_ADVISORY, 6, 0),
)

# Global maintenance runs daily at 06:00 UTC (preserves the previous
# server-local 6 AM cadence for session cleanup).
GLOBAL_CLEANUP_HOUR = 6
GLOBAL_CLEANUP_MINUTE = 0

# Stale-running recovery requeues with a short grace delay.
STALE_RECOVERY_RETRY_MINUTES = 1


# ============================================================
# FARM SCHEDULE RECONCILIATION (lifecycle hooks)
# ============================================================


def reconcile_farm_schedules(
    db: Session,
    farm: Farm,
    *,
    previous_timezone: str | None = None,
) -> None:
    """
    Make the farm's schedules match its current timezone state.

    - Valid timezone: ensure the three daily farm jobs exist and are
      ACTIVE; when the timezone actually changed (or a paused schedule
      is reactivated), recompute ``next_run_at`` from the new zone.
    - Missing/invalid timezone: pause ACTIVE farm schedules. The farm
      is skipped (diagnostic logged) rather than guessed.

    Idempotent: calling again with no changes is a no-op.
    """
    tz_valid = is_valid_timezone(farm.timezone)

    existing = {
        s.job_type: s
        for s in get_farm_schedules(db, farm.id)
    }

    if not tz_valid:
        for schedule in existing.values():
            if schedule.status == JobStatus.ACTIVE.value:
                schedule.status = JobStatus.PAUSED.value
                logger.warning(
                    "Farm %s has no resolvable timezone; paused schedule %s.",
                    farm.id,
                    schedule.job_type,
                )
        db.commit()
        return

    tz_changed = previous_timezone != farm.timezone

    for job_type, hour, minute in FARM_JOB_DEFINITIONS:
        schedule = existing.get(job_type.value)

        if schedule is None:
            schedule = ScheduledJob(
                farm_id=farm.id,
                job_type=job_type.value,
                status=JobStatus.ACTIVE.value,
                timezone_id=farm.timezone,
                local_hour=hour,
                local_minute=minute,
                next_run_at=next_local_occurrence(
                    timezone_id=farm.timezone,
                    hour=hour,
                    minute=minute,
                ),
            )
            db.add(schedule)
        elif (
            schedule.status == JobStatus.PAUSED.value
            or tz_changed
            or schedule.timezone_id != farm.timezone
        ):
            schedule.status = JobStatus.ACTIVE.value
            schedule.timezone_id = farm.timezone
            schedule.next_run_at = next_local_occurrence(
                timezone_id=farm.timezone,
                hour=hour,
                minute=minute,
            )

    db.commit()


def ensure_global_maintenance_job(
    db: Session,
    *,
    now: datetime | None = None,
) -> ScheduledJob:
    """
    Create the daily UTC cleanup job (expired session purge) if missing.

    Idempotent and multi-instance safe: an advisory lock serializes the
    check-then-insert across workers (the farm unique constraint does not
    cover NULL farm ids). Safe to call on every dispatcher tick.
    """
    acquire_xact_lock(db, GLOBAL_JOB_INIT_LOCK_KEY)

    schedule = (
        db.execute(
            select(ScheduledJob)
            .where(
                ScheduledJob.farm_id.is_(None),
                ScheduledJob.job_type
                == JobType.GLOBAL_EXPIRED_SESSION_CLEANUP.value,
            )
            .order_by(ScheduledJob.created_at.asc())
        )
        .scalars()
        .first()
    )

    if schedule is not None:
        # End the transaction to release the advisory lock before the
        # rest of the dispatcher tick runs.
        db.commit()
        return schedule

    schedule = ScheduledJob(
        farm_id=None,
        job_type=JobType.GLOBAL_EXPIRED_SESSION_CLEANUP.value,
        status=JobStatus.ACTIVE.value,
        timezone_id=None,  # UTC
        local_hour=GLOBAL_CLEANUP_HOUR,
        local_minute=GLOBAL_CLEANUP_MINUTE,
        next_run_at=next_local_occurrence(
            timezone_id="UTC",
            hour=GLOBAL_CLEANUP_HOUR,
            minute=GLOBAL_CLEANUP_MINUTE,
            now=now,
        ),
    )
    db.add(schedule)
    db.commit()
    return schedule


# ============================================================
# READS
# ============================================================


def get_farm_schedules(
    db: Session,
    farm_id: uuid.UUID,
) -> list[ScheduledJob]:
    return list(
        db.execute(
            select(ScheduledJob).where(
                ScheduledJob.farm_id == farm_id,
            )
        )
        .scalars()
        .all()
    )


def get_due_schedules(
    db: Session,
    now: datetime,
    *,
    limit: int = 200,
) -> list[ScheduledJob]:
    """ACTIVE schedules whose next run is due, oldest first.

    Accounts with a deletion in progress generate no new work. Global
    maintenance jobs (``farm_id IS NULL``) are unaffected.
    """
    blocked_farm_ids = (
        select(Farm.id)
        .join(Farmer, Farmer.id == Farm.farmer_id)
        .join(User, User.id == Farmer.user_id)
        .where(
            or_(
                User.deletion_pending_at.is_not(None),
                User.is_suspended.is_(True),
            )
        )
    )
    return list(
        db.execute(
            select(ScheduledJob)
            .where(
                ScheduledJob.status == JobStatus.ACTIVE.value,
                ScheduledJob.next_run_at <= now,
                or_(
                    ScheduledJob.farm_id.is_(None),
                    ScheduledJob.farm_id.not_in(blocked_farm_ids),
                ),
            )
            .order_by(ScheduledJob.next_run_at.asc())
            .limit(limit)
        )
        .scalars()
        .all()
    )


def execution_exists(
    db: Session,
    idempotency_key: str,
) -> bool:
    return (
        db.execute(
            select(ScheduledJobExecution.id).where(
                ScheduledJobExecution.idempotency_key == idempotency_key,
            )
        )
        .first()
        is not None
    )


# ============================================================
# GENERATION
# ============================================================


def insert_execution(
    db: Session,
    execution: ScheduledJobExecution,
) -> bool:
    """
    Insert an execution; returns False when a duplicate idempotency
    key already exists (racing worker won). The caller handles advance
    of the schedule only on success.
    """
    db.add(execution)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        return False
    return True


def advance_schedule(
    db: Session,
    schedule: ScheduledJob,
    *,
    now: datetime,
) -> None:
    """
    Move a schedule's next run to the next occurrence strictly after
    ``now``. Deterministic given ``now``, so racing workers compute the
    same value and advancing twice is harmless.
    """
    timezone_id = schedule.timezone_id or "UTC"
    schedule.next_run_at = next_local_occurrence(
        timezone_id=timezone_id,
        hour=schedule.local_hour,
        minute=schedule.local_minute,
        now=now,
    )
    db.commit()


def build_idempotency_key(
    schedule: ScheduledJob,
    local_date,
) -> str:
    farm_part = schedule.farm_id if schedule.farm_id is not None else "global"
    return f"{schedule.job_type.lower()}:{farm_part}:{local_date.isoformat()}"


# ============================================================
# CLAIMING (atomic, SKIP LOCKED)
# ============================================================


def claim_ready_executions(
    db: Session,
    *,
    worker_id: str,
    now: datetime,
    limit: int,
    lease_seconds: int,
) -> list[ScheduledJobExecution]:
    """
    Atomically claim up to ``limit`` eligible executions.

    Eligible: PENDING or RETRY_PENDING with no future retry_at. Uses
    ``FOR UPDATE SKIP LOCKED`` so concurrent workers never claim the
    same row. Sets RUNNING + lease + identity + fencing token, and
    increments attempts.

    Accounts with a deletion in progress are excluded. The shared
    advisory lock coordinates with account deletion: deletion waits for
    in-flight claims and no claim starts while it holds the exclusive
    lock.
    """
    acquire_claim_shared_lock(db)

    blocked_farm_ids = (
        select(Farm.id)
        .join(Farmer, Farmer.id == Farm.farmer_id)
        .join(User, User.id == Farmer.user_id)
        .where(
            or_(
                User.deletion_pending_at.is_not(None),
                User.is_suspended.is_(True),
            )
        )
    )
    eligible = (
        select(ScheduledJobExecution.id)
        .join(ScheduledJob, ScheduledJob.id == ScheduledJobExecution.job_id)
        .where(
            ScheduledJobExecution.status.in_(
                [
                    ExecutionStatus.PENDING.value,
                    ExecutionStatus.RETRY_PENDING.value,
                ]
            ),
            or_(
                ScheduledJobExecution.retry_at.is_(None),
                ScheduledJobExecution.retry_at <= now,
            ),
            # A run that exhausted its attempts must never be claimed
            # again (crash loops would otherwise retry forever).
            ScheduledJobExecution.attempts
            < ScheduledJobExecution.max_attempts,
            or_(
                ScheduledJob.farm_id.is_(None),
                ScheduledJob.farm_id.not_in(blocked_farm_ids),
            ),
        )
        .order_by(ScheduledJobExecution.scheduled_for.asc())
        .limit(limit)
        .with_for_update(skip_locked=True, of=ScheduledJobExecution)
    )

    rows = (
        db.execute(
            update(ScheduledJobExecution)
            .where(ScheduledJobExecution.id.in_(eligible))
            .values(
                status=ExecutionStatus.RUNNING.value,
                claimed_at=now,
                lease_expires_at=now
                + timedelta(seconds=lease_seconds),
                worker_id=worker_id,
                claim_token=uuid.uuid4(),
                started_at=now,
                attempts=ScheduledJobExecution.attempts + 1,
            )
            .returning(ScheduledJobExecution)
            .execution_options(synchronize_session=False)
        )
        .scalars()
        .all()
    )

    db.commit()
    return list(rows)


# ============================================================
# LEASE / FENCING
# ============================================================


def renew_lease(
    db: Session,
    *,
    execution_id: uuid.UUID,
    claim_token: uuid.UUID,
    new_expiry: datetime,
) -> bool:
    """Extend the lease; False when the token no longer holds the run."""
    result = db.execute(
        update(ScheduledJobExecution)
        .where(
            ScheduledJobExecution.id == execution_id,
            ScheduledJobExecution.claim_token == claim_token,
            # A run recovered from an expired lease is no longer
            # RUNNING; its old worker must not resurrect the lease.
            ScheduledJobExecution.status == ExecutionStatus.RUNNING.value,
        )
        .values(lease_expires_at=new_expiry)
        .execution_options(synchronize_session=False)
    )
    if result.rowcount == 0:
        db.rollback()
        return False
    db.commit()
    return True


def finalize_execution(
    db: Session,
    *,
    execution_id: uuid.UUID,
    claim_token: uuid.UUID,
    status: str,
    finished_at: datetime,
    error_message: str | None = None,
    retry_at: datetime | None = None,
) -> bool:
    """
    Finalize a run. Returns False when the claim token is stale
    (another worker reclaimed the execution) — the result is dropped.
    """
    result = db.execute(
        update(ScheduledJobExecution)
        .where(
            ScheduledJobExecution.id == execution_id,
            ScheduledJobExecution.claim_token == claim_token,
        )
        .values(
            status=status,
            finished_at=finished_at,
            error_message=error_message,
            retry_at=retry_at,
        )
        .execution_options(synchronize_session=False)
    )
    if result.rowcount == 0:
        db.rollback()
        return False
    db.commit()
    return True


def recover_stale_running(
    db: Session,
    *,
    now: datetime,
) -> int:
    """
    Recover RUNNING executions whose lease expired (worker died or was
    paused).

    - Runs that already used every attempt are marked FAILED; otherwise a
      crash loop could retry forever.
    - The rest are requeued as RETRY_PENDING after a short grace delay.
      The idempotency key plus handler-level side-effect guards make the
      rerun safe.

    Returns the number of executions requeued (not the ones failed).
    """
    acquire_claim_shared_lock(db)

    exhausted = db.execute(
        update(ScheduledJobExecution)
        .where(
            ScheduledJobExecution.status == ExecutionStatus.RUNNING.value,
            ScheduledJobExecution.lease_expires_at <= now,
            ScheduledJobExecution.attempts
            >= ScheduledJobExecution.max_attempts,
        )
        .values(
            status=ExecutionStatus.FAILED.value,
            finished_at=now,
            error_message="lease expired; attempts exhausted",
        )
        .execution_options(synchronize_session=False)
    ).rowcount

    result = db.execute(
        update(ScheduledJobExecution)
        .where(
            ScheduledJobExecution.status == ExecutionStatus.RUNNING.value,
            ScheduledJobExecution.lease_expires_at <= now,
        )
        .values(
            status=ExecutionStatus.RETRY_PENDING.value,
            retry_at=now
            + timedelta(minutes=STALE_RECOVERY_RETRY_MINUTES),
            error_message="lease expired; requeued",
        )
        .execution_options(synchronize_session=False)
    )
    count = result.rowcount
    if count or exhausted:
        db.commit()
        if count:
            logger.warning(
                "Recovered %s stale running execution(s).", count
            )
        if exhausted:
            logger.error(
                "Marked %s stale execution(s) FAILED after exhausting "
                "their attempts.",
                exhausted,
            )
    return count


# ============================================================
# DIAGNOSTICS (no per-farm data)
# ============================================================


def execution_status_counts(db: Session) -> dict[str, int]:
    rows = db.execute(
        select(
            ScheduledJobExecution.status,
            func.count(ScheduledJobExecution.id),
        ).group_by(ScheduledJobExecution.status)
    ).all()
    return {status: count for status, count in rows}


def schedule_status_counts(db: Session) -> dict[str, int]:
    rows = db.execute(
        select(
            ScheduledJob.status,
            func.count(ScheduledJob.id),
        ).group_by(ScheduledJob.status)
    ).all()
    return {status: count for status, count in rows}


def count_stale_running(db: Session, now: datetime) -> int:
    return (
        db.execute(
            select(func.count(ScheduledJobExecution.id))
            .where(
                ScheduledJobExecution.status == ExecutionStatus.RUNNING.value,
                ScheduledJobExecution.lease_expires_at <= now,
            )
        )
        .scalar()
        or 0
    )
