from uuid import UUID

from sqlalchemy import select

from app.core.db_locks import acquire_deletion_lock
from app.core.timezone_utils import utc_now
from app.modules.farm.models import Farm
from app.modules.farm.repository import FarmRepository
from app.modules.farm.schemas import (
    FarmCreateRequest,
    FarmDeletionPreviewResponse,
    FarmUpdateRequest,
)
from app.modules.locations.timezone_resolver import resolve_timezone
from app.modules.notifications.models_outbox import (
    NotificationOutbox,
    OutboxStatus,
)
from app.modules.notifications.repository_outbox import NotificationOutboxRepository
from app.modules.scheduler.models import (
    ExecutionStatus,
    ScheduledJob,
    ScheduledJobExecution,
)
from app.modules.scheduler.repository import reconcile_farm_schedules

from app.shared.exceptions import (
    FarmDeletionConflictError,
    FarmNotFoundError,
)


# ============================================================
# TIMEZONE RESOLUTION
# ============================================================


def _resolve_farm_timezone(
    latitude: float | None,
    longitude: float | None,
) -> str | None:
    """
    Resolve the farm's IANA timezone from its coordinates.

    The backend is authoritative: a client-supplied timezone is never
    trusted. Returns None when coordinates are missing or the timezone
    cannot be resolved — never a silent UTC/IST fallback.
    """

    if latitude is None or longitude is None:
        return None

    return resolve_timezone(
        latitude,
        longitude,
    )


# ============================================================
# CREATE FARM
# ============================================================


def create_farm(
    repository: FarmRepository,
    farmer_id: UUID,
    request: FarmCreateRequest,
) -> Farm:
    """
    Create a farm belonging to the specified farmer.

    If the new farm is marked as primary, the repository will
    ensure that it becomes the farmer's only primary farm.

    The farm's timezone is resolved server-side from its
    coordinates and persisted with the farm.
    """

    farm = Farm(
        farmer_id=farmer_id,
        **request.model_dump(),
    )

    farm.timezone = _resolve_farm_timezone(
        farm.latitude,
        farm.longitude,
    )

    created = repository.create(farm)

    # Phase 05/06: create the farm's daily schedules (weather, crop
    # activity evaluation, AI advisory) when a timezone is resolvable.
    db = getattr(repository, "db", None)
    if db is not None:
        reconcile_farm_schedules(
            db,
            created,
        )

    return created


# ============================================================
# GET FARM
# ============================================================


def get_farm(
    repository: FarmRepository,
    farm_id: UUID,
    farmer_id: UUID,
) -> Farm:
    """
    Retrieve a farm only if it belongs to the specified farmer.
    """

    farm = repository.get_by_id_and_farmer(
        farm_id=farm_id,
        farmer_id=farmer_id,
    )

    if farm is None:
        raise FarmNotFoundError()

    return farm


# ============================================================
# LIST FARMS
# ============================================================


def list_farms(
    repository: FarmRepository,
    farmer_id: UUID,
) -> list[Farm]:
    """
    Return all farms belonging to a farmer.
    """

    return repository.get_all_by_farmer(
        farmer_id,
    )


# ============================================================
# UPDATE FARM
# ============================================================


def update_farm(
    repository: FarmRepository,
    farm: Farm,
    request: FarmUpdateRequest,
) -> Farm:
    """
    Update an existing farm.

    Fields explicitly supplied by the client are updated,
    including explicit None values for nullable fields.

    If the coordinates change, the farm's timezone is recalculated
    from the new coordinates. The timezone is always server-resolved
    and never accepted from the client.

    Agricultural date-only fields (sowing/harvest/stage/activity
    dates) are never touched when the timezone changes — they remain
    calendar dates recorded against the farm at the time they were
    created.

    Future scheduled jobs (Phase 05/06) will recompute their next
    UTC execution instant from the new timezone by re-running
    next_local_occurrence for the affected farm; existing execution
    history is retained.
    """

    update_data = request.model_dump(
        exclude_unset=True,
    )

    coordinates_changed = False
    previous_timezone = farm.timezone

    for field, value in update_data.items():
        if field in ("timezone",):
            # Never accept a client-supplied timezone.
            continue

        if field in ("latitude", "longitude") and getattr(farm, field) != value:
            coordinates_changed = True

        setattr(
            farm,
            field,
            value,
        )

    if coordinates_changed:
        farm.timezone = _resolve_farm_timezone(
            farm.latitude,
            farm.longitude,
        )

    updated = repository.update(
        farm,
    )

    # Phase 05/06: reconcile schedules on timezone changes (recompute
    # next UTC run instants) and pause when the timezone is lost.
    db = getattr(repository, "db", None)
    if db is not None:
        reconcile_farm_schedules(
            db,
            updated,
            previous_timezone=previous_timezone,
        )

        # Phase 07: pending push-delivery records were scheduled
        # against the old timezone/coordinates; cancel them so no
        # stale reminder is sent for the moved farm. Daily jobs
        # regenerate against the new farm-local date on their next run.
        if previous_timezone != updated.timezone or coordinates_changed:
            NotificationOutboxRepository(db).cancel_pending_for_farm(
                updated.id,
            )

    return updated


# ============================================================
# GET DELETION PREVIEW
# ============================================================


def get_deletion_preview(
    repository: FarmRepository,
    farm: Farm,
) -> FarmDeletionPreviewResponse:
    """
    Return counts of records that will be removed when the farm
    is deleted.
    """

    counts = repository.get_deletion_preview(farm)

    return FarmDeletionPreviewResponse(
        farm_id=farm.id,
        farm_name=farm.farm_name,
        **counts,
    )


# ============================================================
# DELETE FARM
# ============================================================


def _deletion_blockers(db, farm: Farm) -> list[str]:
    """Return reasons the farm cannot be deleted safely right now."""

    blockers: list[str] = []

    running = db.scalar(
        select(ScheduledJobExecution.id)
        .join(ScheduledJob, ScheduledJob.id == ScheduledJobExecution.job_id)
        .where(
            ScheduledJob.farm_id == farm.id,
            ScheduledJobExecution.status == ExecutionStatus.RUNNING.value,
        )
        .limit(1)
    )

    if running is not None:
        blockers.append(
            "A scheduled job is currently running for this farm. "
            "Wait for it to finish and retry."
        )

    now = utc_now()

    processing = db.scalar(
        select(NotificationOutbox.id)
        .where(
            NotificationOutbox.farm_id == farm.id,
            NotificationOutbox.status == OutboxStatus.PROCESSING.value,
            NotificationOutbox.lease_expires_at.is_not(None),
            NotificationOutbox.lease_expires_at > now,
        )
        .limit(1)
    )

    if processing is not None:
        blockers.append(
            "A notification is being delivered for this farm. "
            "Wait for the delivery lease to expire and retry."
        )

    return blockers


# ============================================================
# DELETE FARM
# ============================================================


def delete_farm(
    repository: FarmRepository,
    farm: Farm,
) -> None:
    """
    Delete a farm atomically.

    Coordination mirrors administrative account deletion:

    1. take the exclusive claim-coordination advisory lock, which waits
       for in-flight scheduler/outbox claims and blocks new ones;
    2. re-read the farm row with ``FOR UPDATE``;
    3. refuse deletion while a scheduled execution is RUNNING or an
       outbox delivery holds an active lease;
    4. delete the farm and promote a deterministic replacement primary
       farm in the same transaction.

    On SQLite (unit tests) advisory locks are no-ops, but the ownership
    and blocker checks still run.
    """

    db = getattr(repository, "db", None)

    if db is not None:
        acquire_deletion_lock(db)

        locked = repository.get_by_id_and_farmer_for_update(
            farm_id=farm.id,
            farmer_id=farm.farmer_id,
        )

        if locked is None:
            raise FarmNotFoundError()

        farm = locked

        blockers = _deletion_blockers(db, farm)

        if blockers:
            raise FarmDeletionConflictError(" ".join(blockers))

    repository.delete(
        farm,
    )