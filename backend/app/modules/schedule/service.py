"""Cross-entity crop schedule and activity lifecycle operations.

This service extends the existing crop season / stage / activity
lifecycles. It never creates a parallel task system:

- activities stay in ``activities`` (with an append-only
  ``activity_events`` audit trail),
- stages stay in ``crop_stages`` (planned-date overrides are additive),
- crop schedule concurrency uses ``crop_seasons.schedule_revision``,
- idempotent mutation replay uses ``schedule_operations``,
- AI proposals are validated here and applied only after explicit
  confirmation; the model never touches the database.

All agricultural dates are farm-local calendar dates.
"""

from __future__ import annotations

import hashlib
import json
import logging
from datetime import date
from uuid import UUID

from sqlalchemy.orm import Session

from app.core.timezone_utils import farm_today
from app.modules.activity.models import (
    Activity,
    ActivityChangeMethod,
    ActivityEvent,
    ActivityEventType,
    ActivitySkipReason,
    ActivityStatus,
    ActivityType,
)
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
)
from app.modules.crop_stage.models import (
    CropStage,
    CropStageStatus,
)
from app.modules.farmer.models import Farmer
from app.modules.schedule.models import ScheduleOperation
from app.modules.schedule.schemas import (
    ActivityProgressSchema,
    AIProposalResponse,
    BulkApplyResponse,
    BulkPreviewResponse,
    CropScheduleResponse,
    CropScheduleStage,
    CropTaskSummary,
    FarmActivityItem,
    FarmTaskSummary,
    HarvestEstimatePreview,
    ScheduleChangePreview,
    ScheduleTimelineResponse,
    StageImpactActivity,
    StageStartResponse,
    TasksOverviewResponse,
)
from app.shared.exceptions import (
    ActivityNotFoundError,
    CropSeasonNotFoundError,
    FarmAccessDeniedError,
    FarmTimezoneUnresolvedError,
    ScheduleConflictError,
    ValidationError,
)
from app.shared.progress import calculate_activity_progress
from app.modules.hybrid_intelligence.farm_resolver import FarmResolver
from app.modules.hybrid_intelligence.knowledge_retriever import KnowledgeRetriever
from app.modules.hybrid_intelligence.response_assembler import ResponseAssembler
from app.modules.hybrid_intelligence.orchestrator import HybridOrchestrator
from app.modules.hybrid_intelligence.service import HybridChatService

logger = logging.getLogger(__name__)

# Statuses that still represent work the farmer can act on.
OPEN_ACTIVITY_STATUSES = (
    ActivityStatus.PENDING,
    ActivityStatus.IN_PROGRESS,
)

# Statuses that are finished history and must not be rewritten by
# ordinary rescheduling.
RESOLVED_ACTIVITY_STATUSES = (
    ActivityStatus.COMPLETED,
    ActivityStatus.SKIPPED,
)

# Crop statuses excluded from current farm progress.
HISTORICAL_CROP_STATUSES = (
    CropSeasonStatus.HARVESTED,
    CropSeasonStatus.CANCELLED,
)

MAX_REASONABLE_SHIFT_DAYS = 366


# ============================================================
# SMALL HELPERS
# ============================================================


def _status_value(value: object) -> str:
    return str(getattr(value, "value", value))


def _crop_today(crop: CropSeason, *, required: bool) -> date | None:
    today = farm_today(crop.farm)

    if today is None and required:
        raise FarmTimezoneUnresolvedError(
            "Farm timezone is not set. Please update the farm location "
            "before changing the schedule."
        )

    return today


def _verify_ownership(crop: CropSeason, farmer: Farmer) -> None:
    if crop.farm is None or crop.farm.farmer_id != farmer.id:
        raise FarmAccessDeniedError("Access denied.")


def _lock_crop(db: Session, crop_id: UUID) -> CropSeason:
    crop = (
        db.query(CropSeason)
        .filter(CropSeason.id == crop_id)
        .with_for_update()
        .first()
    )

    if crop is None:
        raise CropSeasonNotFoundError("Crop season not found.")

    return crop


def _lock_activity(db: Session, activity_id: UUID) -> Activity | None:
    return (
        db.query(Activity)
        .filter(Activity.id == activity_id)
        .with_for_update()
        .first()
    )


def _lock_stage(db: Session, stage_id: UUID) -> CropStage | None:
    return (
        db.query(CropStage)
        .filter(CropStage.id == stage_id)
        .with_for_update()
        .first()
    )


def _require_revision(crop: CropSeason, expected_revision: int | None) -> None:
    if expected_revision is None:
        return

    if crop.schedule_revision != expected_revision:
        raise ScheduleConflictError(
            "This schedule changed on another device "
            f"(expected revision {expected_revision}, current "
            f"{crop.schedule_revision}). Reload the schedule and try again."
        )


def _request_hash(payload: dict) -> str:
    canonical = json.dumps(payload, sort_keys=True, default=str)

    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def _replay(
    db: Session,
    farmer: Farmer,
    key: str | None,
    request_hash: str,
) -> dict | None:
    if not key:
        return None

    existing = (
        db.query(ScheduleOperation)
        .filter(
            ScheduleOperation.farmer_id == farmer.id,
            ScheduleOperation.idempotency_key == key,
        )
        .first()
    )

    if existing is None:
        return None

    if existing.request_hash and existing.request_hash != request_hash:
        raise ScheduleConflictError(
            "This operation id was already used for a different change. "
            "Use a new operation id."
        )

    summary = dict(existing.result_summary or {})
    summary["replayed"] = True

    return summary


def _store_operation(
    db: Session,
    *,
    farmer: Farmer,
    crop: CropSeason,
    operation_type: str,
    key: str | None,
    request_hash: str,
    result: dict,
) -> None:
    if not key:
        return

    db.add(
        ScheduleOperation(
            farmer_id=farmer.id,
            crop_season_id=crop.id,
            operation_type=operation_type,
            idempotency_key=key,
            request_hash=request_hash,
            result_summary=result,
        )
    )

    db.flush()


def _snapshot(activity: Activity) -> dict:
    return {
        "status": activity.status,
        "scheduled_date": activity.scheduled_date,
        "completed_date": activity.completed_date,
        "skip_reason": activity.skip_reason,
    }


def _record_event(
    db: Session,
    *,
    activity: Activity,
    farmer: Farmer,
    event_type: ActivityEventType,
    method: ActivityChangeMethod,
    revision: int,
    previous: dict,
    note: str | None = None,
) -> None:
    def value(item):
        if item is None:
            return None
        return str(getattr(item, "value", item))

    db.add(
        ActivityEvent(
            activity_id=activity.id,
            crop_season_id=activity.crop_season_id,
            actor_farmer_id=farmer.id,
            event_type=event_type,
            change_method=method,
            previous_status=value(previous.get("status")),
            new_status=value(activity.status),
            previous_scheduled_date=previous.get("scheduled_date"),
            new_scheduled_date=activity.scheduled_date,
            previous_completed_date=previous.get("completed_date"),
            new_completed_date=activity.completed_date,
            skip_reason=value(activity.skip_reason)
            or value(previous.get("skip_reason")),
            schedule_revision=revision,
            note=note,
        )
    )


def _bump(crop: CropSeason) -> int:
    crop.schedule_revision = int(crop.schedule_revision or 0) + 1
    return crop.schedule_revision


def _commit(db: Session) -> None:
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise


def _reconcile_reminders(db: Session, activity: Activity) -> None:
    """Cancel/regenerate activity reminders inside the same transaction."""
    from app.modules.notifications import reminders

    reminders.reconcile_activity_reminders(db, activity)


def _enqueue_schedule_update(
    db: Session,
    crop: CropSeason,
    changed_count: int,
) -> None:
    from app.modules.notifications import reminders

    if crop.farm is None:
        return

    reminders.enqueue_schedule_update(
        db,
        farm=crop.farm,
        crop=crop,
        changed_count=changed_count,
    )


def _require_open_activity(activity: Activity) -> None:
    if activity.status in RESOLVED_ACTIVITY_STATUSES:
        raise ValidationError(
            "This activity is already resolved. Restore or reopen it "
            "before changing its schedule."
        )

    if activity.status not in OPEN_ACTIVITY_STATUSES:
        raise ValidationError(
            "Only pending or in-progress activities can be changed."
        )


def _validate_scheduled_date(
    crop: CropSeason,
    value: date,
) -> None:
    if value < crop.sowing_date:
        raise ValidationError(
            "Activity date cannot be before the crop sowing date."
        )


def _planned_stage_start(stage: CropStage, crop: CropSeason) -> date:
    if stage.planned_start_date is not None:
        return stage.planned_start_date

    from datetime import timedelta

    return crop.sowing_date + timedelta(days=max(stage.start_day - 1, 0))


def _planned_stage_end(stage: CropStage, crop: CropSeason) -> date:
    if stage.planned_end_date is not None:
        return stage.planned_end_date

    from datetime import timedelta

    return crop.sowing_date + timedelta(days=max(stage.end_day - 1, 0))


# ============================================================
# ACTIVITY ITEM MAPPING
# ============================================================


def _to_activity_item(
    activity: Activity,
    today: date | None,
) -> FarmActivityItem:
    crop = activity.crop_season
    stage = activity.stage

    status = activity.status

    is_open = status in OPEN_ACTIVITY_STATUSES

    is_today = bool(
        is_open and today is not None and activity.scheduled_date == today
    )

    is_overdue = bool(
        is_open and today is not None and activity.scheduled_date < today
    )

    is_upcoming = bool(
        is_open and today is not None and activity.scheduled_date > today
    )

    overdue_days = 0

    if is_overdue and today is not None:
        overdue_days = (today - activity.scheduled_date).days

    return FarmActivityItem(
        id=activity.id,
        crop_season_id=activity.crop_season_id,
        crop_name=crop.crop_name if crop is not None else "",
        crop_variety=crop.crop_variety if crop is not None else None,
        stage_id=activity.stage_id,
        stage_name=stage.name if stage is not None else None,
        activity_type=activity.activity_type,
        title=activity.title,
        description=activity.description,
        notes=activity.notes,
        priority=activity.priority,
        status=status,
        scheduled_date=activity.scheduled_date,
        original_scheduled_date=activity.original_scheduled_date,
        completed_date=activity.completed_date,
        actual_start_date=activity.actual_start_date,
        skip_reason=activity.skip_reason,
        skip_reason_note=activity.skip_reason_note,
        is_today=is_today,
        is_overdue=is_overdue,
        is_upcoming=is_upcoming,
        overdue_days=overdue_days,
        crop_status=_status_value(crop.status) if crop is not None else "",
        crop_schedule_revision=int(crop.schedule_revision or 0)
        if crop is not None
        else 0,
        estimated_duration_minutes=activity.estimated_duration_minutes,
        reminder_hour=activity.reminder_hour,
        reminder_minute=activity.reminder_minute,
        updated_at=activity.updated_at,
    )


def _progress_schema(activities: list[Activity], today: date | None) -> ActivityProgressSchema:
    progress = calculate_activity_progress(activities, today)

    return ActivityProgressSchema(
        total=progress.total,
        completed=progress.completed,
        skipped=progress.skipped,
        pending=progress.pending,
        overdue=progress.overdue,
        today=progress.today,
        resolved=progress.resolved,
        percentage=progress.percentage,
        label=progress.label,
    )


# ============================================================
# SINGLE ACTIVITY MUTATIONS
# ============================================================


def reschedule_activity(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    scheduled_date: date,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
    method: ActivityChangeMethod = ActivityChangeMethod.MANUAL,
    note: str | None = None,
) -> dict:
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "reschedule_activity",
            "activity_id": str(activity_id),
            "scheduled_date": scheduled_date,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)
    _require_open_activity(activity)
    _validate_scheduled_date(crop, scheduled_date)

    if activity.scheduled_date == scheduled_date:
        return {
            "crop_season_id": str(crop.id),
            "schedule_revision": crop.schedule_revision,
            "affected_activity_ids": [str(activity.id)],
            "replayed": False,
            "message": "Activity already has this date.",
        }

    previous = _snapshot(activity)

    if activity.original_scheduled_date is None:
        activity.original_scheduled_date = activity.scheduled_date

    activity.scheduled_date = scheduled_date

    revision = _bump(crop)

    _record_event(
        db,
        activity=activity,
        farmer=farmer,
        event_type=ActivityEventType.RESCHEDULED,
        method=method,
        revision=revision,
        previous=previous,
        note=note,
    )

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity rescheduled.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_RESCHEDULE",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _reconcile_reminders(db, activity)

    _commit(db)

    return result


def complete_activity_record(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    completed_date: date | None = None,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
    method: ActivityChangeMethod = ActivityChangeMethod.MANUAL,
    note: str | None = None,
) -> dict:
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "complete_activity",
            "activity_id": str(activity_id),
            "completed_date": completed_date,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    if activity.status == ActivityStatus.COMPLETED:
        if completed_date is None or activity.completed_date == completed_date:
            return {
                "crop_season_id": str(crop.id),
                "schedule_revision": crop.schedule_revision,
                "affected_activity_ids": [str(activity.id)],
                "replayed": False,
                "message": "Activity already completed.",
            }

        raise ValidationError(
            "This activity is already completed with a different date. "
            "Use the correct-record action to fix it."
        )

    if activity.status == ActivityStatus.SKIPPED:
        raise ValidationError(
            "Restore the skipped activity before completing it."
        )

    if activity.status not in OPEN_ACTIVITY_STATUSES:
        raise ValidationError("Only an open activity can be completed.")

    today = _crop_today(crop, required=completed_date is None)

    actual = completed_date or today

    assert actual is not None

    if actual > (today or actual):
        raise ValidationError(
            "Completion date cannot be in the future."
        )

    if actual < crop.sowing_date:
        raise ValidationError(
            "Completion date cannot be before the crop sowing date."
        )

    previous = _snapshot(activity)

    activity.status = ActivityStatus.COMPLETED
    activity.completed_date = actual

    if activity.actual_start_date is None:
        activity.actual_start_date = actual

    revision = _bump(crop)

    _record_event(
        db,
        activity=activity,
        farmer=farmer,
        event_type=ActivityEventType.COMPLETED,
        method=method,
        revision=revision,
        previous=previous,
        note=note,
    )

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity completed.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_COMPLETE",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _reconcile_reminders(db, activity)

    _commit(db)

    return result


def skip_activity_record(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    skip_reason: ActivitySkipReason,
    skip_reason_note: str | None = None,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
    method: ActivityChangeMethod = ActivityChangeMethod.MANUAL,
    note: str | None = None,
) -> dict:
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    if skip_reason == ActivitySkipReason.OTHER and len(
        (skip_reason_note or "").strip()
    ) < 3:
        raise ValidationError(
            "A short explanation is required when the skip reason is OTHER."
        )

    request_hash = _request_hash(
        {
            "op": "skip_activity",
            "activity_id": str(activity_id),
            "skip_reason": _status_value(skip_reason),
            "note": skip_reason_note,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    if activity.status == ActivityStatus.SKIPPED:
        return {
            "crop_season_id": str(crop.id),
            "schedule_revision": crop.schedule_revision,
            "affected_activity_ids": [str(activity.id)],
            "replayed": False,
            "message": "Activity already skipped.",
        }

    if activity.status == ActivityStatus.COMPLETED:
        raise ValidationError(
            "Completed activity cannot be skipped. Reopen it first."
        )

    if activity.status not in OPEN_ACTIVITY_STATUSES:
        raise ValidationError("Only an open activity can be skipped.")

    today = _crop_today(crop, required=True)

    previous = _snapshot(activity)

    activity.status = ActivityStatus.SKIPPED
    activity.completed_date = today
    activity.skip_reason = skip_reason
    activity.skip_reason_note = skip_reason_note

    revision = _bump(crop)

    _record_event(
        db,
        activity=activity,
        farmer=farmer,
        event_type=ActivityEventType.SKIPPED,
        method=method,
        revision=revision,
        previous=previous,
        note=note or skip_reason_note,
    )

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity skipped.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_SKIP",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _reconcile_reminders(db, activity)

    _commit(db)

    return result


def restore_activity(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
    note: str | None = None,
) -> dict:
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {"op": "restore_activity", "activity_id": str(activity_id)}
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    if activity.status != ActivityStatus.SKIPPED:
        raise ValidationError(
            "Only a skipped activity can be restored."
        )

    previous = _snapshot(activity)

    activity.status = ActivityStatus.PENDING
    activity.completed_date = None
    activity.skip_reason = None
    activity.skip_reason_note = None

    revision = _bump(crop)

    _record_event(
        db,
        activity=activity,
        farmer=farmer,
        event_type=ActivityEventType.RESTORED,
        method=ActivityChangeMethod.MANUAL,
        revision=revision,
        previous=previous,
        note=note,
    )

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity restored.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_RESTORE",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _reconcile_reminders(db, activity)

    _commit(db)

    return result


def reopen_activity(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
    note: str | None = None,
) -> dict:
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {"op": "reopen_activity", "activity_id": str(activity_id)}
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    if activity.status != ActivityStatus.COMPLETED:
        raise ValidationError(
            "Only a completed activity can be reopened."
        )

    previous = _snapshot(activity)

    activity.status = ActivityStatus.PENDING
    activity.completed_date = None

    revision = _bump(crop)

    _record_event(
        db,
        activity=activity,
        farmer=farmer,
        event_type=ActivityEventType.REOPENED,
        method=ActivityChangeMethod.MANUAL,
        revision=revision,
        previous=previous,
        note=note,
    )

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity reopened.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_REOPEN",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _reconcile_reminders(db, activity)

    _commit(db)

    return result


def correct_activity_record(    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    completed_date: date | None,
    note: str,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
) -> dict:
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "correct_activity",
            "activity_id": str(activity_id),
            "completed_date": completed_date,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    if activity.status not in RESOLVED_ACTIVITY_STATUSES:
        raise ValidationError(
            "Only a completed or skipped activity can be corrected. "
            "Use reschedule for open activities."
        )

    if completed_date is None:
        raise ValidationError("A corrected date is required.")

    if completed_date == activity.completed_date:
        raise ValidationError("The corrected date is unchanged.")

    today = _crop_today(crop, required=True)

    if today is not None and completed_date > today:
        raise ValidationError(
            "A recorded completion/skip date cannot be in the future."
        )

    if completed_date < crop.sowing_date:
        raise ValidationError(
            "The recorded date cannot be before the crop sowing date."
        )

    previous = _snapshot(activity)

    activity.completed_date = completed_date

    revision = _bump(crop)

    _record_event(
        db,
        activity=activity,
        farmer=farmer,
        event_type=ActivityEventType.CORRECTED,
        method=ActivityChangeMethod.MANUAL,
        revision=revision,
        previous=previous,
        note=note,
    )

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity record corrected.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_CORRECT",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _reconcile_reminders(db, activity)

    _commit(db)

    return result


def set_activity_reminder_time(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
    reminder_hour: int | None,
    reminder_minute: int | None,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
) -> dict:
    """Per-activity reminder time override (farm-local hour/minute)."""
    activity = _lock_activity(db, activity_id)

    if activity is None:
        raise ActivityNotFoundError("Activity not found.")

    crop = _lock_crop(db, activity.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "activity_reminder",
            "activity_id": str(activity_id),
            "hour": reminder_hour,
            "minute": reminder_minute,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    _require_open_activity(activity)

    if reminder_hour is None and reminder_minute is None:
        raise ValidationError("Choose a reminder time.")

    activity.reminder_hour = reminder_hour
    activity.reminder_minute = reminder_minute

    revision = _bump(crop)

    _reconcile_reminders(db, activity)

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [str(activity.id)],
        "replayed": False,
        "message": "Activity reminder time updated.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="ACTIVITY_REMINDER",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _commit(db)

    return result


# ============================================================
# STAGE MUTATIONS
# ============================================================


def _stage_impact(
    db: Session,
    stage: CropStage,
    crop: CropSeason,
) -> list[StageImpactActivity]:
    affected: list[StageImpactActivity] = []

    future_stages = (
        db.query(CropStage)
        .filter(
            CropStage.crop_season_id == crop.id,
            CropStage.stage_order > stage.stage_order,
            CropStage.status == CropStageStatus.PENDING,
        )
        .order_by(CropStage.stage_order.asc())
        .all()
    )

    stage_ids = [item.id for item in future_stages]

    if not stage_ids:
        return affected

    activities = (
        db.query(Activity)
        .filter(
            Activity.stage_id.in_(stage_ids),
            Activity.status.in_(OPEN_ACTIVITY_STATUSES),
        )
        .order_by(Activity.scheduled_date.asc())
        .all()
    )

    stage_names = {item.id: item.name for item in future_stages}

    for activity in activities:
        affected.append(
            StageImpactActivity(
                activity_id=activity.id,
                title=activity.title,
                stage_id=activity.stage_id,
                stage_name=stage_names.get(activity.stage_id),
                scheduled_date=activity.scheduled_date,
                importance=activity.priority,
            )
        )

    return affected


def start_stage_on(
    db: Session,
    *,
    stage_id: UUID,
    farmer: Farmer,
    started_on: date | None = None,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
) -> StageStartResponse:
    stage = _lock_stage(db, stage_id)

    if stage is None:
        raise ValidationError("Crop stage not found.")

    crop = _lock_crop(db, stage.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "start_stage",
            "stage_id": str(stage_id),
            "started_on": started_on,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        # The operation was already applied. Return the current stage
        # state without requiring the original revision again.
        planned_start = _planned_stage_start(stage, crop)
        return StageStartResponse(
            stage=_stage_schema(stage, crop),
            schedule_revision=crop.schedule_revision,
            shift_days=(stage.started_at - planned_start).days
            if stage.started_at
            else 0,
            affected_activities=_stage_impact(db, stage, crop),
        )

    _require_revision(crop, expected_revision)

    if crop.status != CropSeasonStatus.ACTIVE:
        raise ValidationError(
            "Crop farming must be active before starting a stage."
        )

    if stage.status == CropStageStatus.ACTIVE:
        planned_start = _planned_stage_start(stage, crop)
        return StageStartResponse(
            stage=_stage_schema(stage, crop),
            schedule_revision=crop.schedule_revision,
            shift_days=(stage.started_at - planned_start).days
            if stage.started_at
            else 0,
            affected_activities=_stage_impact(db, stage, crop),
        )

    if stage.status != CropStageStatus.PENDING:
        raise ValidationError(
            "Only a pending crop stage can be started."
        )

    active_stage = (
        db.query(CropStage)
        .filter(
            CropStage.crop_season_id == crop.id,
            CropStage.status == CropStageStatus.ACTIVE,
        )
        .first()
    )

    if active_stage is not None:
        raise ValidationError("Another crop stage is already active.")

    first_pending = (
        db.query(CropStage)
        .filter(
            CropStage.crop_season_id == crop.id,
            CropStage.status == CropStageStatus.PENDING,
        )
        .order_by(CropStage.stage_order.asc())
        .first()
    )

    if first_pending is None or first_pending.id != stage.id:
        raise ValidationError(
            "Stages must be completed in order. Complete or skip the "
            "previous stage first."
        )

    today = _crop_today(crop, required=started_on is None)

    actual_start = started_on or today

    assert actual_start is not None

    if actual_start < crop.sowing_date:
        raise ValidationError(
            "A stage cannot start before the crop sowing date."
        )

    if today is not None and actual_start > today:
        raise ValidationError(
            "A stage cannot start in the future."
        )

    planned_start = _planned_stage_start(stage, crop)

    shift_days = (actual_start - planned_start).days

    if abs(shift_days) > MAX_REASONABLE_SHIFT_DAYS:
        raise ValidationError(
            "The selected start date is too far from the planned stage date."
        )

    stage.status = CropStageStatus.ACTIVE
    stage.started_at = actual_start
    stage.completed_at = None

    revision = _bump(crop)

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [],
        "replayed": False,
        "message": "Crop stage started.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="STAGE_START",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _commit(db)

    db.refresh(stage)

    return StageStartResponse(
        stage=_stage_schema(stage, crop),
        schedule_revision=revision,
        shift_days=shift_days,
        affected_activities=_stage_impact(db, stage, crop),
    )


def reschedule_stage(
    db: Session,
    *,
    stage_id: UUID,
    farmer: Farmer,
    planned_start_date: date,
    planned_end_date: date | None = None,
    expected_revision: int | None = None,
    client_operation_id: str | None = None,
) -> dict:
    stage = _lock_stage(db, stage_id)

    if stage is None:
        raise ValidationError("Crop stage not found.")

    crop = _lock_crop(db, stage.crop_season_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "reschedule_stage",
            "stage_id": str(stage_id),
            "planned_start_date": planned_start_date,
            "planned_end_date": planned_end_date,
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return replay

    _require_revision(crop, expected_revision)

    if stage.status in (
        CropStageStatus.COMPLETED,
        CropStageStatus.SKIPPED,
    ):
        raise ValidationError(
            "Completed or skipped stage history cannot be rescheduled."
        )

    if planned_start_date < crop.sowing_date:
        raise ValidationError(
            "A stage cannot be planned before the crop sowing date."
        )

    end = planned_end_date or planned_start_date

    if end < planned_start_date:
        raise ValidationError(
            "Stage end date cannot be before its start date."
        )

    stage.planned_start_date = planned_start_date
    stage.planned_end_date = end

    revision = _bump(crop)

    result = {
        "crop_season_id": str(crop.id),
        "schedule_revision": revision,
        "affected_activity_ids": [],
        "replayed": False,
        "message": "Crop stage rescheduled.",
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="STAGE_RESCHEDULE",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _commit(db)

    return result


# ============================================================
# BULK PREVIEW / APPLY
# ============================================================


def _preview_changes(
    crop: CropSeason,
    changes: list,
    today: date | None,
) -> tuple[list[ScheduleChangePreview], HarvestEstimatePreview, list[str], list[str]]:
    activities = {item.id: item for item in crop.activities}

    previews: list[ScheduleChangePreview] = []
    blocking: list[str] = []
    warnings: list[str] = []

    proposed_by_id: dict[UUID, date] = {}

    for change in changes:
        activity = activities.get(change.activity_id)

        if activity is None:
            blocking.append(
                f"Activity {change.activity_id} does not belong to this crop."
            )
            continue

        proposed_by_id[activity.id] = change.scheduled_date

        item_warnings: list[str] = []

        applicable = activity.status in OPEN_ACTIVITY_STATUSES

        if not applicable:
            blocking.append(
                f"'{activity.title}' is already resolved and cannot be "
                "rescheduled."
            )

        if change.scheduled_date < crop.sowing_date:
            blocking.append(
                f"'{activity.title}' cannot be scheduled before the "
                "sowing date."
            )

        if today is not None and change.scheduled_date < today:
            item_warnings.append(
                "New date is in the past; the activity will show as overdue."
            )

        if activity.stage is not None:
            stage_start = _planned_stage_start(activity.stage, crop)
            if change.scheduled_date < stage_start:
                item_warnings.append(
                    f"Scheduled before stage '{activity.stage.name}' "
                    f"planned start ({stage_start.isoformat()})."
                )

        previews.append(
            ScheduleChangePreview(
                activity_id=activity.id,
                title=activity.title,
                stage_id=activity.stage_id,
                stage_name=activity.stage.name if activity.stage else None,
                importance=activity.priority,
                status=activity.status,
                previous_date=activity.scheduled_date,
                proposed_date=change.scheduled_date,
                changed=change.scheduled_date != activity.scheduled_date,
                applicable=applicable,
                warnings=item_warnings,
            )
        )

        warnings.extend(
            f"{activity.title}: {warning}" for warning in item_warnings
        )

    # Cross-stage ordering is a warning, not a hard failure: real farm
    # operations overlap. AI proposals still must not move activities
    # before their own stage's planned start (checked above).
    pending = [
        item
        for item in activities.values()
        if item.status in OPEN_ACTIVITY_STATUSES and item.id in proposed_by_id
    ]

    for left in pending:
        for right in pending:
            if left.id == right.id:
                continue
            if left.stage is None or right.stage is None:
                continue
            if left.stage.stage_order < right.stage.stage_order:
                left_date = proposed_by_id[left.id]
                right_date = proposed_by_id[right.id]
                if left_date > right_date:
                    warnings.append(
                        f"'{right.title}' is scheduled before earlier stage "
                        f"'{left.title}' after this change."
                    )

    harvest = _harvest_preview(crop, proposed_by_id)

    return previews, harvest, blocking, sorted(set(warnings))


def _harvest_preview(
    crop: CropSeason,
    proposed_by_id: dict[UUID, date],
) -> HarvestEstimatePreview:
    if not proposed_by_id:
        return HarvestEstimatePreview(
            affected=False,
            previous_estimate=crop.expected_harvest_date,
            proposed_estimate=crop.expected_harvest_date,
        )

    last_order = max((stage.stage_order for stage in crop.stages), default=0)

    harvest_activities = [
        activity
        for activity in crop.activities
        if activity.id in proposed_by_id
        and (
            activity.activity_type == ActivityType.HARVEST
            or (
                activity.stage is not None
                and activity.stage.stage_order == last_order
            )
        )
    ]

    if not harvest_activities:
        return HarvestEstimatePreview(
            affected=False,
            previous_estimate=crop.expected_harvest_date,
            proposed_estimate=crop.expected_harvest_date,
        )

    candidate = max(proposed_by_id[item.id] for item in harvest_activities)

    previous = crop.expected_harvest_date

    if previous is not None and candidate < previous and candidate < crop.sowing_date:
        candidate = previous

    return HarvestEstimatePreview(
        affected=True,
        previous_estimate=previous,
        proposed_estimate=max(candidate, crop.sowing_date),
    )


def preview_bulk_reschedule(
    db: Session,
    *,
    crop_id: UUID,
    farmer: Farmer,
    changes: list,
) -> BulkPreviewResponse:
    crop = db.query(CropSeason).filter(CropSeason.id == crop_id).first()

    if crop is None:
        raise CropSeasonNotFoundError("Crop season not found.")

    _verify_ownership(crop, farmer)

    today = _crop_today(crop, required=False)

    previews, harvest, blocking, warnings = _preview_changes(
        crop, changes, today
    )

    return BulkPreviewResponse(
        crop_season_id=crop.id,
        schedule_revision=crop.schedule_revision,
        changes=previews,
        harvest_estimate=harvest,
        blocking_errors=blocking,
        warnings=warnings,
    )


def apply_bulk_reschedule(
    db: Session,
    *,
    crop_id: UUID,
    farmer: Farmer,
    changes: list,
    expected_revision: int,
    client_operation_id: str,
    method: ActivityChangeMethod = ActivityChangeMethod.MANUAL,
    note: str | None = None,
) -> BulkApplyResponse:
    crop = _lock_crop(db, crop_id)

    _verify_ownership(crop, farmer)

    request_hash = _request_hash(
        {
            "op": "bulk_reschedule",
            "crop_id": str(crop_id),
            "changes": [
                {
                    "activity_id": str(change.activity_id),
                    "scheduled_date": change.scheduled_date,
                }
                for change in sorted(
                    changes, key=lambda item: str(item.activity_id)
                )
            ],
        }
    )

    replay = _replay(db, farmer, client_operation_id, request_hash)

    if replay is not None:
        return BulkApplyResponse(
            crop_season_id=crop.id,
            schedule_revision=int(replay.get("schedule_revision", crop.schedule_revision)),
            applied_count=int(replay.get("applied_count", 0)),
            changes=[],
            harvest_estimate=HarvestEstimatePreview(
                affected=False,
                previous_estimate=crop.expected_harvest_date,
                proposed_estimate=crop.expected_harvest_date,
            ),
            client_operation_id=client_operation_id,
            replayed=True,
        )

    _require_revision(crop, expected_revision)

    today = _crop_today(crop, required=False)

    previews, harvest, blocking, _warnings = _preview_changes(
        crop, changes, today
    )

    if blocking:
        raise ValidationError(" ".join(blocking))

    applicable = [item for item in previews if item.applicable and item.changed]

    if not applicable:
        raise ValidationError("No applicable schedule changes were supplied.")

    activity_map = {item.id: item for item in crop.activities}

    for preview in applicable:
        activity = activity_map[preview.activity_id]
        previous = _snapshot(activity)

        if activity.original_scheduled_date is None:
            activity.original_scheduled_date = activity.scheduled_date

        activity.scheduled_date = preview.proposed_date

        _record_event(
            db,
            activity=activity,
            farmer=farmer,
            event_type=ActivityEventType.RESCHEDULED,
            method=method,
            revision=int(crop.schedule_revision or 0) + 1,
            previous=previous,
            note=note,
        )

    revision = _bump(crop)

    if harvest.affected and harvest.proposed_estimate is not None:
        crop.expected_harvest_date = harvest.proposed_estimate
        harvest = HarvestEstimatePreview(
            affected=True,
            previous_estimate=harvest.previous_estimate,
            proposed_estimate=harvest.proposed_estimate,
        )

    for preview in applicable:
        _reconcile_reminders(db, activity_map[preview.activity_id])

    _enqueue_schedule_update(db, crop, len(applicable))

    result = {
        "schedule_revision": revision,
        "applied_count": len(applicable),
    }

    _store_operation(
        db,
        farmer=farmer,
        crop=crop,
        operation_type="BULK_RESCHEDULE",
        key=client_operation_id,
        request_hash=request_hash,
        result=result,
    )

    _commit(db)

    return BulkApplyResponse(
        crop_season_id=crop.id,
        schedule_revision=revision,
        applied_count=len(applicable),
        changes=previews,
        harvest_estimate=harvest,
        client_operation_id=client_operation_id,
        replayed=False,
    )


# ============================================================
# AI PROPOSAL
# ============================================================


AI_SYSTEM_PROMPT = """You are FarmMate AI's crop scheduling assistant.
You propose small, agronomically sensible date changes to an existing crop
plan. You never invent activities, never rename or delete anything, and
never touch completed or skipped history.

Return STRICT JSON only, no markdown, with this shape:
{
  "rationale": "short explanation",
  "changes": [
    {"activity_id": "<existing UUID>", "scheduled_date": "YYYY-MM-DD"}
  ]
}

Rules:
- Only include activities from the supplied open activities.
- Only move dates when the observation, stage timing or weather makes it
  clearly useful. An empty changes list is valid.
- Keep stage order sensible: do not schedule a later stage's activity
  before the planned start of its own stage.
- Never fabricate weather. Use only the weather summary supplied.
"""


def _proposal_context(crop: CropSeason, activities: list[Activity]) -> dict:
    stages = [
        {
            "id": str(stage.id),
            "name": stage.name,
            "order": stage.stage_order,
            "status": _status_value(stage.status),
            "start_day": stage.start_day,
            "end_day": stage.end_day,
            "planned_start_date": (
                stage.planned_start_date or _planned_stage_start(stage, crop)
            ).isoformat(),
            "planned_end_date": (
                stage.planned_end_date or _planned_stage_end(stage, crop)
            ).isoformat(),
            "started_at": stage.started_at.isoformat()
            if stage.started_at
            else None,
            "completed_at": stage.completed_at.isoformat()
            if stage.completed_at
            else None,
        }
        for stage in crop.stages
    ]

    return {
        "farm": {
            "soil_type": str(getattr(crop.farm, "soil_type", "") or ""),
            "irrigation_method": str(
                getattr(crop.farm, "irrigation_method", "") or ""
            ),
            "location": {
                "state": getattr(crop.farm, "state", None),
                "district": getattr(crop.farm, "district", None),
            },
        },
        "crop": {
            "name": crop.crop_name,
            "variety": crop.crop_variety,
            "season": _status_value(crop.season),
            "year": crop.year,
            "sowing_date": crop.sowing_date.isoformat(),
            "expected_harvest_date": crop.expected_harvest_date.isoformat()
            if crop.expected_harvest_date
            else None,
            "land_area": crop.land_area,
            "land_unit": crop.land_unit,
        },
        "stages": stages,
        "open_activities": [
            {
                "id": str(activity.id),
                "title": activity.title,
                "type": _status_value(activity.activity_type),
                "stage_id": str(activity.stage_id)
                if activity.stage_id
                else None,
                "importance": _status_value(activity.priority),
                "status": _status_value(activity.status),
                "scheduled_date": activity.scheduled_date.isoformat(),
                "original_scheduled_date": activity.original_scheduled_date.isoformat()
                if activity.original_scheduled_date
                else None,
                "actual_start_date": activity.actual_start_date.isoformat()
                if activity.actual_start_date
                else None,
            }
            for activity in activities
            if activity.status in OPEN_ACTIVITY_STATUSES
        ],
        "completed_activities": [
            {
                "id": str(activity.id),
                "title": activity.title,
                "completed_date": activity.completed_date.isoformat()
                if activity.completed_date
                else None,
            }
            for activity in activities
            if activity.status == ActivityStatus.COMPLETED
        ],
        "skipped_activities": [
            {
                "id": str(activity.id),
                "title": activity.title,
                "skipped_date": activity.completed_date.isoformat()
                if activity.completed_date
                else None,
                "skip_reason": _status_value(activity.skip_reason)
                if activity.skip_reason
                else None,
            }
            for activity in activities
            if activity.status == ActivityStatus.SKIPPED
        ],
    }


def _parse_json_object(raw: str) -> dict:
    text = (raw or "").strip()

    if text.startswith("```"):
        text = text.strip("`")
        if text.lower().startswith("json"):
            text = text[4:]
        text = text.strip()

    start = text.find("{")
    end = text.rfind("}")

    if start == -1 or end == -1 or end <= start:
        raise ValidationError("The AI did not return a schedule proposal.")

    try:
        value = json.loads(text[start : end + 1])
    except json.JSONDecodeError as exc:
        raise ValidationError(
            "The AI returned an unreadable schedule proposal."
        ) from exc

    if not isinstance(value, dict):
        raise ValidationError("The AI proposal must be a JSON object.")

    return value


async def build_ai_proposal(
    db: Session,
    *,
    crop_id: UUID,
    farmer: Farmer,
    trigger_activity_id: UUID | None = None,
    observation: str | None = None,
    weather_summary: str | None = None,
    provider=None,
) -> AIProposalResponse:
    crop = db.query(CropSeason).filter(CropSeason.id == crop_id).first()

    if crop is None:
        raise CropSeasonNotFoundError("Crop season not found.")

    _verify_ownership(crop, farmer)

    if crop.status in HISTORICAL_CROP_STATUSES:
        raise ValidationError(
            "Historical crop seasons cannot be rescheduled."
        )

    activities = (
        db.query(Activity)
        .filter(Activity.crop_season_id == crop.id)
        .order_by(Activity.scheduled_date.asc())
        .all()
    )

    open_ids = {
        activity.id
        for activity in activities
        if activity.status in OPEN_ACTIVITY_STATUSES
    }

    if not open_ids:
        raise ValidationError("There are no open activities to reschedule.")

    if trigger_activity_id is not None and trigger_activity_id not in {
        activity.id for activity in activities
    }:
        raise ValidationError("The selected activity does not belong to this crop.")

    today = _crop_today(crop, required=False)

    context = _proposal_context(crop, activities)

    context["today"] = today.isoformat() if today else None

    context["trigger_activity_id"] = (
        str(trigger_activity_id) if trigger_activity_id else None
    )

    context["farmer_observation"] = observation

    context["weather"] = weather_summary

    if provider is None:
        # Try local hybrid intelligence first. External AI is only used
        # when explicitly permitted (production approval flags are false,
        # so local intelligence handles all farmer traffic).
        hybrid = HybridChatService(
            chat_service=None,
            farm_resolver=FarmResolver(
                session=db,
                farmer=farmer,
                farm_repository=None,
                crop_repository=None,
                activity_repository=None,
                weather_service=None,
            ),
            knowledge_retriever=KnowledgeRetriever(session=db),
            response_assembler=ResponseAssembler(language="English"),
            allow_external_ai=False,
        )
        hybrid_result = await hybrid.orchestrator.handle(
            question=(
                "Review this crop plan and propose rescheduling only where it "
                f"helps. Context: {json.dumps(context, default=str)}. "
                "Respond with activity rescheduling suggestions."
            ),
            farm_id=str(crop_id),
            language="English",
        )
        raw = hybrid_result.response.text
        # If local hybrid returned insufficient results and external AI is
        # not explicitly permitted, return a graceful limitation.
        if hybrid_result.source in ("insufficient", "unavailable"):
            raise ValidationError(
                "AI-assisted rescheduling is not available. "
                "Please reschedule activities manually."
            )
    else:
        raw = await provider.generate(
        system_prompt=AI_SYSTEM_PROMPT,
        user_prompt=(
            "Review this crop plan and propose rescheduling only where it "
            "helps. Respond with strict JSON.\n\n"
            + json.dumps(context, default=str)
        ),
        temperature=0.2,
    )

    payload = _parse_json_object(raw)

    rationale = payload.get("rationale")
    raw_changes = payload.get("changes", [])

    if not isinstance(raw_changes, list):
        raise ValidationError("AI proposal changes must be a list.")

    seen: set[UUID] = set()
    changes = []

    from app.modules.schedule.schemas import ScheduleChangeItem

    for item in raw_changes:
        if not isinstance(item, dict):
            raise ValidationError("AI proposal contains an invalid change.")

        if set(item.keys()) - {"activity_id", "scheduled_date"}:
            raise ValidationError(
                "AI proposal contains unsupported fields."
            )

        try:
            activity_id = UUID(str(item["activity_id"]))
            scheduled = date.fromisoformat(str(item["scheduled_date"]))
        except (KeyError, ValueError, TypeError) as exc:
            raise ValidationError(
                "AI proposal contains an invalid activity or date."
            ) from exc

        if activity_id not in open_ids:
            raise ValidationError(
                "AI proposal references an unknown or resolved activity."
            )

        if activity_id in seen:
            raise ValidationError("AI proposal contains duplicate activities.")

        seen.add(activity_id)

        changes.append(
            ScheduleChangeItem(
                activity_id=activity_id,
                scheduled_date=scheduled,
            )
        )

    previews, harvest, blocking, warnings = _preview_changes(
        crop, changes, today
    )

    if blocking:
        raise ValidationError(" ".join(blocking))

    # Dependency check: reject proposals that move an activity before its
    # stage's planned start.
    stage_by_id = {stage.id: stage for stage in crop.stages}
    activity_map = {activity.id: activity for activity in activities}

    for change in changes:
        activity = activity_map[change.activity_id]
        stage = stage_by_id.get(activity.stage_id) if activity.stage_id else None
        if stage is not None:
            if change.scheduled_date < _planned_stage_start(stage, crop):
                raise ValidationError(
                    "AI proposal violates stage dependency ordering."
                )

    return AIProposalResponse(
        crop_season_id=crop.id,
        base_revision=crop.schedule_revision,
        changes=previews,
        harvest_estimate=harvest,
        rationale=rationale if isinstance(rationale, str) else None,
        warnings=warnings,
    )


def confirm_ai_proposal(
    db: Session,
    *,
    crop_id: UUID,
    farmer: Farmer,
    changes: list,
    base_revision: int,
    client_operation_id: str,
    rationale: str | None = None,
) -> BulkApplyResponse:
    crop = db.query(CropSeason).filter(CropSeason.id == crop_id).first()

    if crop is None:
        raise CropSeasonNotFoundError("Crop season not found.")

    _verify_ownership(crop, farmer)

    if crop.schedule_revision != base_revision:
        raise ScheduleConflictError(
            "The schedule changed while the AI proposal was being reviewed. "
            "Generate or review it again."
        )

    return apply_bulk_reschedule(
        db,
        crop_id=crop_id,
        farmer=farmer,
        changes=changes,
        expected_revision=base_revision,
        client_operation_id=client_operation_id,
        method=ActivityChangeMethod.AI,
        note=rationale,
    )


# ============================================================
# READ MODELS FOR THE TASKS WORKSPACE
# ============================================================


def _active_crop_query(db: Session, farm_id: UUID):
    return db.query(CropSeason).filter(
        CropSeason.farm_id == farm_id,
        CropSeason.status.notin_(HISTORICAL_CROP_STATUSES),
    )


def _active_stage(db: Session, crop_id: UUID) -> CropStage | None:
    return (
        db.query(CropStage)
        .filter(
            CropStage.crop_season_id == crop_id,
            CropStage.status == CropStageStatus.ACTIVE,
        )
        .first()
    )


def build_farm_task_summary(
    db: Session,
    *,
    farm,
) -> FarmTaskSummary:
    today = farm_today(farm)

    crops = (
        _active_crop_query(db, farm.id)
        .order_by(CropSeason.created_at.asc())
        .all()
    )

    crop_summaries: list[CropTaskSummary] = []
    all_activities: list[Activity] = []

    for crop in crops:
        activities = (
            db.query(Activity)
            .filter(Activity.crop_season_id == crop.id)
            .all()
        )

        all_activities.extend(activities)

        stage = _active_stage(db, crop.id)

        if stage is None:
            stage = (
                db.query(CropStage)
                .filter(
                    CropStage.crop_season_id == crop.id,
                    CropStage.status == CropStageStatus.PENDING,
                )
                .order_by(CropStage.stage_order.asc())
                .first()
            )

        crop_summaries.append(
            CropTaskSummary(
                crop_season_id=crop.id,
                crop_name=crop.crop_name,
                crop_variety=crop.crop_variety,
                status=_status_value(crop.status),
                is_active=bool(crop.is_active),
                stage_id=stage.id if stage else None,
                stage_name=stage.name if stage else None,
                progress=_progress_schema(activities, today),
            )
        )

    return FarmTaskSummary(
        farm_id=farm.id,
        farm_name=farm.farm_name,
        location_label=getattr(farm, "location_label", None)
        or _farm_location_label(farm),
        land_area=farm.land_area,
        land_unit=str(getattr(farm.land_unit, "value", farm.land_unit))
        if farm.land_unit
        else None,
        is_primary=bool(farm.is_primary),
        timezone=getattr(farm, "timezone", None),
        farm_today=today,
        timezone_resolved=today is not None,
        crops=crop_summaries,
        progress=_progress_schema(all_activities, today),
    )


def _farm_location_label(farm) -> str | None:
    parts = [
        getattr(farm, "village", None),
        getattr(farm, "district", None),
        getattr(farm, "state", None),
    ]

    label = ", ".join(str(part) for part in parts if part)

    return label or None


def build_tasks_overview(
    db: Session,
    *,
    farmer: Farmer,
) -> TasksOverviewResponse:
    from app.modules.farm.models import Farm

    farms = (
        db.query(Farm)
        .filter(Farm.farmer_id == farmer.id)
        .order_by(Farm.is_primary.desc(), Farm.farm_name.asc())
        .all()
    )

    summaries = [build_farm_task_summary(db, farm=farm) for farm in farms]

    total = sum(item.progress.total for item in summaries)
    completed = sum(item.progress.completed for item in summaries)
    skipped = sum(item.progress.skipped for item in summaries)
    pending = sum(item.progress.pending for item in summaries)
    overdue = sum(item.progress.overdue for item in summaries)
    today = sum(item.progress.today for item in summaries)

    percentage: int | None
    if total == 0:
        percentage = None
    else:
        percentage = int(completed * 100 / total)
        if percentage == 100 and completed < total:
            percentage = 99

    return TasksOverviewResponse(
        farms=summaries,
        totals=ActivityProgressSchema(
            total=total,
            completed=completed,
            skipped=skipped,
            pending=pending,
            overdue=overdue,
            today=today,
            resolved=completed + skipped,
            percentage=percentage,
            label="No activities planned" if total == 0 else f"{percentage}%",
        ),
    )


def build_schedule_timeline(
    db: Session,
    *,
    farm,
    crop_id: UUID | None = None,
    start_date: date | None = None,
    end_date: date | None = None,
) -> ScheduleTimelineResponse:
    today = farm_today(farm)

    query = (
        db.query(Activity)
        .join(CropSeason, CropSeason.id == Activity.crop_season_id)
        .filter(CropSeason.farm_id == farm.id)
    )

    if crop_id is not None:
        query = query.filter(Activity.crop_season_id == crop_id)

    if start_date is not None:
        query = query.filter(Activity.scheduled_date >= start_date)

    if end_date is not None:
        query = query.filter(Activity.scheduled_date <= end_date)

    activities = query.order_by(
        Activity.scheduled_date.asc(),
        Activity.priority.desc(),
    ).all()

    return ScheduleTimelineResponse(
        farm_id=farm.id,
        farm_today=today,
        timezone_resolved=today is not None,
        activities=[_to_activity_item(item, today) for item in activities],
    )


def _stage_schema(stage: CropStage, crop: CropSeason) -> CropScheduleStage:
    return CropScheduleStage(
        id=stage.id,
        name=stage.name,
        stage_order=stage.stage_order,
        status=_status_value(stage.status),
        start_day=stage.start_day,
        end_day=stage.end_day,
        planned_start_date=stage.planned_start_date
        or _planned_stage_start(stage, crop),
        planned_end_date=stage.planned_end_date
        or _planned_stage_end(stage, crop),
        started_at=stage.started_at,
        completed_at=stage.completed_at,
    )


def build_farm_activity_item(
    db: Session,
    *,
    activity_id: UUID,
    farmer: Farmer,
) -> FarmActivityItem:
    """One enriched activity for notification deep links."""
    activity = db.query(Activity).filter(Activity.id == activity_id).first()

    if activity is None:
        from app.shared.exceptions import ActivityNotFoundError

        raise ActivityNotFoundError("Activity not found.")

    crop = activity.crop_season

    if crop is None:
        raise CropSeasonNotFoundError("Crop season not found.")

    _verify_ownership(crop, farmer)

    today = _crop_today(crop, required=False)

    return _to_activity_item(activity, today)


def build_crop_schedule(    db: Session,
    *,
    crop_id: UUID,
    farmer: Farmer,
) -> CropScheduleResponse:
    crop = db.query(CropSeason).filter(CropSeason.id == crop_id).first()

    if crop is None:
        raise CropSeasonNotFoundError("Crop season not found.")

    _verify_ownership(crop, farmer)

    today = _crop_today(crop, required=False)

    activities = (
        db.query(Activity)
        .filter(Activity.crop_season_id == crop.id)
        .order_by(
            Activity.scheduled_date.asc(),
            Activity.priority.desc(),
        )
        .all()
    )

    return CropScheduleResponse(
        crop_season_id=crop.id,
        crop_name=crop.crop_name,
        crop_variety=crop.crop_variety,
        status=_status_value(crop.status),
        sowing_date=crop.sowing_date,
        expected_harvest_date=crop.expected_harvest_date,
        schedule_revision=crop.schedule_revision,
        farm_today=today,
        timezone_resolved=today is not None,
        stages=[_stage_schema(stage, crop) for stage in crop.stages],
        activities=[_to_activity_item(item, today) for item in activities],
        progress=_progress_schema(activities, today),
    )
