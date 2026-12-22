"""
UTC dispatcher for the persistent scheduler (Phase 05/06).

A single in-process asyncio loop polls PostgreSQL every
``SCHEDULER_INTERVAL_SECONDS``. Each tick:

1. Recovers stale RUNNING executions whose lease expired.
2. Generates executions for due schedules (idempotent via the unique
   idempotency key) and advances each schedule to its next occurrence.
3. Claims a batch with ``SELECT ... FOR UPDATE SKIP LOCKED``.
4. Executes each run with a lease-renewing, fenced worker.
5. (Phase 07) Dispatches due notification outbox records via FCM.

PostgreSQL is the source of truth; the loop holds no in-memory job
state across restarts. Multiple workers (uvicorn) are safe: claims are
disjoint and finalization is fenced by the claim token.
"""

from __future__ import annotations

import asyncio
import logging
import os
import socket
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import TYPE_CHECKING

from app.core.config import settings as default_settings
from app.core.timezone_utils import (
    to_local_date,
    utc_now,
)
from app.database.session import SessionLocal
from app.modules.scheduler.executor import SchedulerJobExecutor
from app.modules.scheduler.models import (
    ExecutionStatus,
    JobType,
    ScheduledJobExecution,
)
from app.modules.scheduler.repository import (
    advance_schedule,
    build_idempotency_key,
    claim_ready_executions,
    count_stale_running,
    ensure_global_maintenance_job,
    execution_exists,
    execution_status_counts,
    finalize_execution,
    get_due_schedules,
    insert_execution,
    recover_stale_running,
    renew_lease,
    schedule_status_counts,
)
from app.modules.notifications.models_outbox import (
    MAX_DELIVERY_ATTEMPTS,
    OutboxStatus,
)
from app.modules.notifications.repository_outbox import (
    NotificationOutboxRepository,
)
from app.modules.notifications.service_delivery import (
    deliver_outbox_record,
    retry_delay_for,
)

if TYPE_CHECKING:
    from uuid import UUID

    from sqlalchemy.orm import Session

logger = logging.getLogger(__name__)

# Worker identity: stable per process, visible in execution records.
WORKER_ID = f"scheduler-{socket.gethostname()}-{os.getpid()}"

# Bounded retry backoff (minutes) after the 1st, 2nd and 3rd failure;
# the 4th failure marks the execution FAILED. Total 4 attempts.
RETRY_DELAYS_MINUTES: tuple[int, ...] = (1, 5, 15)
MAX_ATTEMPTS = len(RETRY_DELAYS_MINUTES) + 1

# Heartbeat for diagnostics (module-level; not authoritative state).
_last_tick_at: datetime | None = None
_dispatcher_running: bool = False


def last_tick_at() -> datetime | None:
    return _last_tick_at


def dispatcher_running() -> bool:
    return _dispatcher_running


def set_last_tick(now: datetime) -> None:
    global _last_tick_at
    _last_tick_at = now


def set_dispatcher_running(value: bool) -> None:
    global _dispatcher_running
    _dispatcher_running = value


JOB_HANDLERS: dict[str, str] = {
    JobType.WEATHER_REFRESH.value: "execute_weather_refresh",
    JobType.CROP_ACTIVITY_EVALUATION.value: "execute_crop_activity_evaluation",
    JobType.DAILY_AI_ADVISORY.value: "execute_daily_ai_advisory",
    JobType.GLOBAL_EXPIRED_SESSION_CLEANUP.value: (
        "execute_expired_session_cleanup"
    ),
}


@dataclass
class TickSummary:
    stale_recovered: int = 0
    jobs_generated: int = 0
    duplicates: int = 0
    missed_skipped: int = 0
    claimed: int = 0
    succeeded: int = 0
    skipped: int = 0
    failed: int = 0
    retry_pending: int = 0
    lost_lease: int = 0
    # Phase 07: outbox dispatch
    outbox_dispatched: int = 0
    outbox_accepted: int = 0
    outbox_retry_pending: int = 0
    outbox_failed: int = 0
    outbox_lost_lease: int = 0
    outbox_stale_recovered: int = 0


# ============================================================
# GENERATION
# ============================================================


def _plan_generation(db, schedule, now: datetime) -> str:
    """
    Decide what to do for a due schedule.

    Returns one of:
    - "missed": the run's local date is before today -> skip and
      advance (explicit catch-up policy: never replay stale days).
    - "duplicate": an execution for this run already exists.
    - "run": generate an execution.
    """
    timezone_id = schedule.timezone_id or "UTC"
    local_date = to_local_date(schedule.next_run_at, timezone_id)
    # Derive "today" from the injected clock, never the process clock,
    # so dispatcher ticks are deterministic in tests.
    today = to_local_date(now, timezone_id)

    if local_date < today:
        return "missed"

    key = build_idempotency_key(schedule, local_date)
    if execution_exists(db, key):
        return "duplicate"

    return "run"


def _generate_due_runs(
    db,
    settings,
    now: datetime,
    summary: TickSummary,
) -> None:
    due = get_due_schedules(
        db,
        now,
        limit=settings.SCHEDULER_MAX_GENERATE_PER_TICK,
    )

    for schedule in due:
        plan = _plan_generation(db, schedule, now)

        if plan == "missed":
            advance_schedule(db, schedule, now=now)
            summary.missed_skipped += 1
            logger.info(
                "Missed run skipped for schedule %s (farm=%s).",
                schedule.job_type,
                schedule.farm_id,
            )
            continue

        if plan == "duplicate":
            advance_schedule(db, schedule, now=now)
            summary.duplicates += 1
            continue

        timezone_id = schedule.timezone_id or "UTC"
        local_date = to_local_date(schedule.next_run_at, timezone_id)

        execution = ScheduledJobExecution(
            job_id=schedule.id,
            job_type=schedule.job_type,
            farm_id=schedule.farm_id,
            scheduled_for=schedule.next_run_at,
            idempotency_key=build_idempotency_key(
                schedule,
                local_date,
            ),
            status=ExecutionStatus.PENDING.value,
            attempts=0,
            max_attempts=MAX_ATTEMPTS,
        )

        inserted = insert_execution(db, execution)
        if inserted:
            advance_schedule(db, schedule, now=now)
            summary.jobs_generated += 1
        else:
            # Racing worker inserted the same execution; it advanced
            # the schedule too, so we just move on.
            summary.duplicates += 1


# ============================================================
# EXECUTION (lease + fencing)
# ============================================================


def _retry_delay_for(attempts: int) -> timedelta:
    """Backoff after the given attempt count (1-based)."""
    index = min(attempts, len(RETRY_DELAYS_MINUTES)) - 1
    return timedelta(minutes=RETRY_DELAYS_MINUTES[index])


async def _execute_with_lease(
    execution: ScheduledJobExecution,
    *,
    settings,
    db_factory,
    handler_call,
) -> str | None:
    """
    Run one claimed execution with lease renewal and fenced finalize.

    Returns the final execution status recorded by this worker, or
    None when the lease was lost (fence rejected, result dropped).
    """
    lease_seconds = settings.SCHEDULER_LEASE_SECONDS
    renew_seconds = settings.SCHEDULER_LEASE_RENEW_SECONDS

    async def renew_loop():
        while True:
            await asyncio.sleep(renew_seconds)
            db = db_factory()
            try:
                ok = renew_lease(
                    db,
                    execution_id=execution.id,
                    claim_token=execution.claim_token,
                    new_expiry=utc_now()
                    + timedelta(seconds=lease_seconds),
                )
            finally:
                db.close()
            if not ok:
                return False

    renew_task = asyncio.create_task(renew_loop())

    try:
        outcome_status = "ok"
        outcome_message = None
        try:
            result = await handler_call
            outcome_status = result.status
            outcome_message = result.message
        except Exception as exc:  # noqa: BLE001
            logger.exception(
                "Job execution failed (job=%s execution=%s).",
                execution.job_type,
                execution.id,
            )
            outcome_status = "error"
            outcome_message = f"{type(exc).__name__}: {exc}"

        finished_at = utc_now()
        db = db_factory()
        try:
            if outcome_status == "ok":
                final_status = ExecutionStatus.SUCCEEDED.value
                finalized = finalize_execution(
                    db,
                    execution_id=execution.id,
                    claim_token=execution.claim_token,
                    status=final_status,
                    finished_at=finished_at,
                )
            elif outcome_status == "skipped":
                final_status = ExecutionStatus.SKIPPED.value
                finalized = finalize_execution(
                    db,
                    execution_id=execution.id,
                    claim_token=execution.claim_token,
                    status=final_status,
                    finished_at=finished_at,
                    error_message=outcome_message,
                )
            else:
                attempts = execution.attempts
                if attempts >= MAX_ATTEMPTS:
                    final_status = ExecutionStatus.FAILED.value
                    finalized = finalize_execution(
                        db,
                        execution_id=execution.id,
                        claim_token=execution.claim_token,
                        status=final_status,
                        finished_at=finished_at,
                        error_message=outcome_message,
                    )
                else:
                    final_status = ExecutionStatus.RETRY_PENDING.value
                    finalized = finalize_execution(
                        db,
                        execution_id=execution.id,
                        claim_token=execution.claim_token,
                        status=final_status,
                        finished_at=finished_at,
                        error_message=outcome_message,
                        retry_at=finished_at + _retry_delay_for(attempts),
                    )
        finally:
            db.close()

        if not finalized:
            return None
        return final_status
    finally:
        renew_task.cancel()


# ============================================================
# OUTBOX DISPATCH (Phase 07)
# ============================================================


def _preference_blocks_delivery(
    db: "Session",
    outbox,
    farm,
    now: datetime,
) -> str | None:
    """Return a reason when current preferences forbid this delivery.

    Preferences may change between materialisation and delivery; the
    pre-send check is the authoritative enforcement point. Quiet hours
    are re-evaluated in the farm's local timezone.
    """
    from zoneinfo import ZoneInfo

    from app.modules.notifications import reminders
    from app.modules.notifications.models_preferences import (
        NotificationPreference,
    )

    preference = (
        db.query(NotificationPreference)
        .filter(NotificationPreference.farmer_id == outbox.farmer_id)
        .first()
    )
    if preference is None:
        return None

    key = outbox.idempotency_key or ""

    if key.startswith(("activity_reminder:", "overdue_activity:")):
        if not preference.activity_reminders_enabled:
            return "activity reminders disabled"
    if key.startswith("overdue_activity:"):
        if not preference.overdue_alerts_enabled:
            return "overdue alerts disabled"
    if key.startswith("weather_alert:"):
        if not preference.weather_alerts_enabled:
            return "weather alerts disabled"
    if key.startswith("daily_ai_advisory:"):
        if not preference.ai_recommendations_enabled:
            return "AI recommendations disabled"
    if key.startswith("daily_activity_summary:"):
        if not preference.morning_briefing_enabled:
            return "morning briefing disabled"
    if key.startswith("evening_activity_summary:"):
        if not preference.evening_summary_enabled:
            return "evening summary disabled"
    if key.startswith("harvest_reminder:"):
        if not preference.harvest_reminders_enabled:
            return "harvest reminders disabled"
    if key.startswith("stage_alert:"):
        if not preference.crop_stage_alerts_enabled:
            return "crop stage alerts disabled"

    if farm.timezone:
        try:
            local_now = now.astimezone(ZoneInfo(farm.timezone))
        except (ValueError, KeyError):
            return "farm timezone invalid"
        if reminders.is_quiet_hour(local_now, preference):
            return "quiet hours"

    return None


def _is_valid_delivery_target(
    db: "Session",
    outbox,
    now: datetime,
    catchup_days: int,
) -> tuple[bool, str | None]:
    """
    Verify the outbox record still points to live business state.

    Returns (valid, reason_if_invalid).  reason_if_invalid is None
    when valid.

    - Farm must exist and its timezone must match the outbox's recorded
      timezone (reconciles farm deletion and timezone changes).
    - Crop season must be active (reconciles completion/deletion).
    - Farmer must exist (reconciles account deletion).
    - Farm-local scheduled date must be within the catch-up window
      (prevents indefinitely replaying old notifications).
    """
    from app.modules.farm.repository import FarmRepository
    from app.modules.crop_season.repository import CropSeasonRepository
    from app.modules.farmer.repository import FarmerRepository

    # Farm exists + timezone unchanged
    farm_repo = FarmRepository(db)
    farm = farm_repo.get_by_id(outbox.farm_id)
    if farm is None:
        return False, "farm not found"
    if farm.farmer_id != outbox.farmer_id:
        return False, "farm ownership mismatch"
    if farm.timezone != outbox.farm_timezone:
        return False, "farm timezone changed"

    # Farmer exists
    farmer_repo = FarmerRepository(db)
    farmer = farmer_repo.get_by_id(outbox.farmer_id)
    if farmer is None:
        return False, "farmer not found"

    # Crop season active (if linked)
    if outbox.crop_season_id:
        crop_repo = CropSeasonRepository(db)
        crop = crop_repo.get_by_id(outbox.crop_season_id)
        if crop is None:
            return False, "crop season not found"
        if str(crop.status.value).upper() != "ACTIVE":
            return False, f"crop season not active (status={crop.status.value})"

    # Activity reminder still points at open, unchanged work.
    if outbox.source_activity_id:
        from app.modules.activity.models import Activity, ActivityStatus

        activity = (
            db.query(Activity)
            .filter(Activity.id == outbox.source_activity_id)
            .first()
        )
        if activity is None:
            return False, "source activity not found"
        if activity.status not in (
            ActivityStatus.PENDING,
            ActivityStatus.IN_PROGRESS,
        ):
            return False, f"activity resolved (status={activity.status.value})"
        if (
            outbox.source_activity_date is not None
            and activity.scheduled_date != outbox.source_activity_date
        ):
            return False, "activity rescheduled"

    # Current preferences (they may have changed since scheduling).
    blocked = _preference_blocks_delivery(db, outbox, farm, now)
    if blocked is not None:
        return False, blocked

    # Catch-up window check
    from app.core.timezone_utils import to_local_date

    farm_local_today = to_local_date(now, farm.timezone)
    age_days = (farm_local_today - outbox.farm_local_scheduled_date).days
    if age_days > catchup_days:
        return False, f"catch-up window expired ({age_days} days old)"

    return True, None


def _dispatch_outbox(
    db,
    *,
    now: datetime,
    batch_size: int,
    lease_seconds: int,
    catchup_days: int,
) -> tuple[int, int, int, int, int]:
    """
    Dispatch due notification outbox records for this tick.

    Steps:
    1. Recover stale PROCESSING records.
    2. Claim a batch of due PENDING/RETRY_PENDING records.
    3. For each record: validate business state, deliver via FCM,
       finalize (fenced).

    Returns (dispatched, accepted, retry_pending, failed, stale_recovered).
    """
    outbox_repo = NotificationOutboxRepository(db)

    # 1. Recover stale processing
    stale_recovered = outbox_repo.recover_stale_processing(now=now)

    # 2. Claim due records
    claimed = outbox_repo.claim_due(
        worker_id=WORKER_ID,
        now=now,
        limit=batch_size,
        lease_seconds=lease_seconds,
    )

    if not claimed:
        return 0, 0, 0, 0, stale_recovered

    # Load full Notification objects for the notification payload
    from app.modules.notifications.repository import NotificationRepository

    notif_repo = NotificationRepository(db)
    notifications_by_id = {
        n.id: n for n in notif_repo.get_all_by_ids(
            [r.notification_id for r in claimed]
        )
    }

    dispatched = accepted = retry_pending = failed = lost_lease = 0

    for entry in claimed:
        # Snapshot fence values: delivery commits/rollbacks may expire
        # ORM attributes in some session configurations.
        claim_token = entry.claim_token
        attempt_count = entry.attempt_count or 0

        notification = notifications_by_id.get(entry.notification_id)
        if notification is None:
            # Notification was deleted — cancel the outbox.
            outbox_repo.finalize(
                outbox_id=entry.id,
                claim_token=claim_token,
                status=OutboxStatus.CANCELLED,
                completed_at=now,
                failure_info="notification not found",
            )
            failed += 1
            continue

        if notification.farmer_id != entry.farmer_id:
            # Defensive ownership check: an outbox row may only ever
            # deliver a notification of its own farmer.
            outbox_repo.finalize(
                outbox_id=entry.id,
                claim_token=claim_token,
                status=OutboxStatus.CANCELLED,
                completed_at=now,
                failure_info="notification ownership mismatch",
            )
            dispatched += 1
            continue

        # Validate business state before sending
        valid, reason = _is_valid_delivery_target(
            db, entry, now, catchup_days
        )
        if not valid:
            outbox_repo.finalize(
                outbox_id=entry.id,
                claim_token=claim_token,
                status=OutboxStatus.CANCELLED,
                completed_at=now,
                failure_info=reason,
            )
            # Cancelled by lifecycle — not counted as failed.
            dispatched += 1
            continue

        # Deliver via FCM. Any unexpected exception is treated as an
        # uncertain outcome: finalize for a bounded retry instead of
        # sending again in the same tick (a second send could duplicate
        # a push that was already accepted).
        try:
            result = deliver_outbox_record(db, entry, notification)
        except Exception as exc:  # noqa: BLE001
            logger.exception(
                "Outbox delivery raised for outbox_id=%s",
                entry.id,
            )
            db.rollback()
            if attempt_count >= MAX_DELIVERY_ATTEMPTS:
                status = OutboxStatus.FAILED
                next_retry_at = None
            else:
                status = OutboxStatus.RETRY_PENDING
                next_retry_at = now + retry_delay_for(attempt_count)
            outbox_repo.finalize(
                outbox_id=entry.id,
                claim_token=claim_token,
                status=status,
                completed_at=None,
                failure_info=f"delivery error: {type(exc).__name__}",
                next_retry_at=next_retry_at,
            )
            failed += 1
            continue

        finalized = outbox_repo.finalize(
            outbox_id=entry.id,
            claim_token=claim_token,
            status=result.status,
            completed_at=(
                None
                if result.status == OutboxStatus.RETRY_PENDING
                else now
            ),
            failure_info=result.failure_info,
            accepted_fids=result.accepted_fids,
            next_retry_at=result.next_retry_at,
        )

        dispatched += 1
        if not finalized:
            lost_lease += 1
        elif result.status == OutboxStatus.ACCEPTED:
            accepted += 1
        elif result.status == OutboxStatus.RETRY_PENDING:
            retry_pending += 1
        else:
            failed += 1

    return dispatched, accepted, retry_pending, failed, stale_recovered


# ============================================================
# TICK
# ============================================================


async def dispatcher_tick(
    *,
    settings=default_settings,
    now: datetime | None = None,
    db_factory=SessionLocal,
    executor_factory=SchedulerJobExecutor,
) -> TickSummary:
    """
    Run one full dispatcher cycle.

    ``executor_factory`` maps a Session to a SchedulerJobExecutor;
    tests inject fakes/mocks here.
    """
    now = now or utc_now()
    summary = TickSummary()

    # ---- generation phase (short transaction) -----------------
    db = db_factory()
    try:
        ensure_global_maintenance_job(db, now=now)
        summary.stale_recovered = recover_stale_running(db, now=now)
        _generate_due_runs(db, settings, now, summary)
    finally:
        db.close()

    # ---- claim phase (atomic, SKIP LOCKED) --------------------
    db = db_factory()
    try:
        executions = claim_ready_executions(
            db,
            worker_id=WORKER_ID,
            now=now,
            limit=settings.SCHEDULER_BATCH_SIZE,
            lease_seconds=settings.SCHEDULER_LEASE_SECONDS,
        )
    finally:
        db.close()

    summary.claimed = len(executions)
    if not executions:
        # ---- outbox dispatch even when no jobs claimed ------------
        db = db_factory()
        try:
            (
                summary.outbox_dispatched,
                summary.outbox_accepted,
                summary.outbox_retry_pending,
                summary.outbox_failed,
                summary.outbox_stale_recovered,
            ) = _dispatch_outbox(
                db,
                now=now,
                batch_size=settings.NOTIFICATION_OUTBOX_BATCH_SIZE,
                lease_seconds=settings.SCHEDULER_LEASE_SECONDS,
                catchup_days=settings.NOTIFICATION_CATCHUP_WINDOW_DAYS,
            )
        finally:
            db.close()
        return summary

    # ---- execution phase (bounded concurrency) ----------------
    semaphore = asyncio.Semaphore(
        settings.SCHEDULER_MAX_CONCURRENCY,
    )

    async def run_one(execution: ScheduledJobExecution) -> str | None:
        handler_name = JOB_HANDLERS.get(execution.job_type)
        async with semaphore:
            if handler_name is None:
                db = db_factory()
                try:
                    finalize_execution(
                        db,
                        execution_id=execution.id,
                        claim_token=execution.claim_token,
                        status=ExecutionStatus.FAILED.value,
                        finished_at=utc_now(),
                        error_message=(
                            f"unknown job type {execution.job_type}"
                        ),
                    )
                finally:
                    db.close()
                return ExecutionStatus.FAILED.value

            # Handler session stays open for the whole run (the
            # executor's services are bound to it).
            db = db_factory()
            try:
                executor = executor_factory(db)
                handler = getattr(executor, handler_name)
                handler_call = (
                    handler(execution.farm_id)
                    if execution.farm_id is not None
                    else handler()
                )
                return await _execute_with_lease(
                    execution,
                    settings=settings,
                    db_factory=db_factory,
                    handler_call=handler_call,
                )
            finally:
                db.close()

    outcomes = await asyncio.gather(
        *(run_one(e) for e in executions)
    )

    for outcome in outcomes:
        if outcome is None:
            summary.lost_lease += 1
        elif outcome == ExecutionStatus.SUCCEEDED.value:
            summary.succeeded += 1
        elif outcome == ExecutionStatus.SKIPPED.value:
            summary.skipped += 1
        elif outcome == ExecutionStatus.RETRY_PENDING.value:
            summary.retry_pending += 1
        else:
            summary.failed += 1

    # ---- outbox dispatch phase (Phase 07) ----------------------
    db = db_factory()
    try:
        (
            summary.outbox_dispatched,
            summary.outbox_accepted,
            summary.outbox_retry_pending,
            summary.outbox_failed,
            summary.outbox_stale_recovered,
        ) = _dispatch_outbox(
            db,
            now=now,
            batch_size=settings.NOTIFICATION_OUTBOX_BATCH_SIZE,
            lease_seconds=settings.SCHEDULER_LEASE_SECONDS,
            catchup_days=settings.NOTIFICATION_CATCHUP_WINDOW_DAYS,
        )
    finally:
        db.close()

    return summary


# ============================================================
# DISPATCHER LOOP
# ============================================================


class Dispatcher:

    def __init__(
        self,
        *,
        settings=default_settings,
        db_factory=SessionLocal,
    ):
        self.settings = settings
        self.db_factory = db_factory
        self._task: asyncio.Task | None = None

    @property
    def running(self) -> bool:
        return self._task is not None and not self._task.done()

    def start(self) -> None:
        if self.running:
            return
        set_dispatcher_running(True)
        self._task = asyncio.create_task(self._loop())

    def stop(self) -> None:
        if self._task is not None:
            self._task.cancel()
            self._task = None
        set_dispatcher_running(False)

    async def _loop(self) -> None:
        interval = self.settings.SCHEDULER_INTERVAL_SECONDS
        while True:
            cycle_start = utc_now()
            try:
                await dispatcher_tick(
                    settings=self.settings,
                    db_factory=self.db_factory,
                )
            except Exception:  # noqa: BLE001
                logger.exception("Scheduler tick failed.")
            finally:
                set_last_tick(cycle_start)
            await asyncio.sleep(interval)


# ============================================================
# DIAGNOSTICS HELPERS
# ============================================================


def build_diagnostics_payload(
    db,
    *,
    now: datetime | None = None,
) -> dict:
    now = now or utc_now()
    outbox_repo = NotificationOutboxRepository(db)
    return {
        "dispatcher_running": dispatcher_running(),
        "last_tick_at": last_tick_at(),
        "worker_id": WORKER_ID,
        "now": now,
        "executions": execution_status_counts(db),
        "schedules": schedule_status_counts(db),
        "stale_running": count_stale_running(db, now),
        "retry_delays_minutes": list(RETRY_DELAYS_MINUTES),
        "max_attempts": MAX_ATTEMPTS,
        # Phase 07: outbox diagnostics (aggregate counts only — safe)
        "outbox": outbox_repo.status_counts(),
        "outbox_stale_processing": outbox_repo.count_stale_processing(now),
    }