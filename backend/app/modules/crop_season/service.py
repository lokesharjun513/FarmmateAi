from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.db_locks import acquire_deletion_lock
from app.core.timezone_utils import farm_today, utc_now
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
)

from app.modules.farm.models import (
    Farm,
)

from app.modules.crop_season.repository import (
    CropSeasonRepository,
)

from app.modules.notifications.repository_outbox import (
    NotificationOutboxRepository,
)

from app.modules.notifications.models_outbox import (
    NotificationOutbox,
    OutboxStatus,
)

from app.modules.scheduler.models import (
    ExecutionStatus,
    ScheduledJob,
    ScheduledJobExecution,
)

from app.modules.crop_season.schemas import (
    CropSeasonCancelRequest,
    CropSeasonCreateRequest,
    CropSeasonHarvestRequest,
    CropSeasonUpdateRequest,
)

from app.modules.crop_stage.models import (
    CropStageStatus,
)

from app.modules.crop_stage.repository import (
    CropStageRepository,
)

from app.shared.exceptions import (
    CropSeasonDeletionConflictError,
    CropSeasonNotFoundError,
    FarmTimezoneUnresolvedError,
    ValidationError,
)


# ============================================================
# LAND UNIT NORMALIZATION
# ============================================================


def _normalize_land_unit(
    value: str | None,
) -> str:

    normalized = (value or "").strip().lower()

    if normalized in ("hectare", "hectares"):

        return "hectares"

    if normalized in ("acre", "acres"):

        return "acres"

    return normalized


# 1 hectare = 2.471053814671653 acres
_ACRES_PER_HECTARE = 2.471053814671653


def _to_acres(
    area: float | None,
    unit: str | None,
) -> float | None:
    """Convert a supported area to acres; None when not comparable."""

    if area is None:
        return None

    normalized = _normalize_land_unit(unit)

    if normalized == "acres":
        return float(area)

    if normalized == "hectares":
        return float(area) * _ACRES_PER_HECTARE

    return None


# ============================================================
# TRANSACTION HELPERS
# ============================================================


def _has_real_session(
    repository: CropSeasonRepository,
) -> bool:

    return isinstance(
        getattr(repository, "db", None),
        Session,
    )


def _lock_crop_season_row(
    repository: CropSeasonRepository,
    crop_season: CropSeason,
) -> CropSeason:
    """Lock and reload one crop season for a lifecycle transition.

    Mock repositories used by unit tests are left untouched.
    """

    if not _has_real_session(repository):
        return crop_season

    locked = repository.get_by_id_for_update(
        crop_season.id,
    )

    if locked is None:

        raise CropSeasonNotFoundError(
            "Crop season not found."
        )

    repository.db.refresh(
        locked,
    )

    return locked


# ============================================================
# CREATE CROP SEASON
# ============================================================


def create_crop_season(
    repository: CropSeasonRepository,
    farm_id: UUID,
    request: CropSeasonCreateRequest,
    farm: Farm | None = None,
) -> CropSeason:

    # --------------------------------------------------------
    # Serialize crop creation per farm.
    #
    # The farm row lock is held until repository.create() commits,
    # so two concurrent creations cannot both pass the land
    # allocation check below.
    # --------------------------------------------------------

    if farm is not None:

        lock_farm = getattr(
            repository,
            "lock_farm",
            None,
        )

        if lock_farm is not None:
            lock_farm(farm_id)

        # ----------------------------------------------------
        # Idempotent replay must be resolved before allocation.
        #
        # Otherwise a retry of the same request would count its own
        # already-committed crop as an overlapping season and could
        # be rejected as an over-allocation.
        # ----------------------------------------------------

        if (
            _has_real_session(repository)
            and request.client_request_id
        ):

            existing = repository.get_by_farm_and_request_id(
                farm_id,
                request.client_request_id,
            )

            if existing is not None:
                return existing

    # --------------------------------------------------------
    # Server-side land allocation validation.
    #
    # Areas are converted to acres before comparison so mixed
    # units (farm in Acres, crop in Hectares) are never silently
    # accepted.
    #
    # Overlapping crop seasons on the same farm are summed. Seasons
    # with no expected harvest date use their sowing date, which keeps
    # sequential planning permissive without pretending to know an
    # unknown duration.
    # --------------------------------------------------------

    if farm is not None and farm.land_area > 0:

        farm_acres = _to_acres(
            farm.land_area,
            farm.land_unit,
        )

        crop_acres = _to_acres(
            request.land_area,
            request.land_unit,
        )

        if (
            farm_acres is not None
            and crop_acres is not None
            and crop_acres > farm_acres + 1e-6
        ):

            raise ValidationError(
                "Crop area cannot exceed farm area."
            )

        get_all_by_farm = getattr(
            repository,
            "get_all_by_farm",
            None,
        )

        if farm_acres is not None and get_all_by_farm is not None:

            new_start = request.sowing_date
            new_end = request.expected_harvest_date or request.sowing_date

            allocated_acres = crop_acres or 0.0

            for existing in get_all_by_farm(farm_id):

                if existing.status not in (
                    CropSeasonStatus.PLANNED,
                    CropSeasonStatus.ACTIVE,
                ):
                    continue

                existing_start = existing.sowing_date
                existing_end = (
                    existing.expected_harvest_date or existing.sowing_date
                )

                if new_end < existing_start or existing_end < new_start:
                    continue

                allocated = _to_acres(
                    existing.land_area,
                    existing.land_unit,
                )

                if allocated is not None:
                    allocated_acres += allocated

            if allocated_acres > farm_acres + 1e-6:

                raise ValidationError(
                    "Total allocated crop area for overlapping seasons "
                    "cannot exceed farm area."
                )

    crop_season = CropSeason(
        farm_id=farm_id,
        client_request_id=request.client_request_id,
        crop_name=request.crop_name,
        crop_variety=request.crop_variety,
        season=request.season,
        year=request.year,
        sowing_date=request.sowing_date,
        expected_harvest_date=request.expected_harvest_date,
        land_area=request.land_area,
        land_unit=request.land_unit,
        status=CropSeasonStatus.PLANNED,
        is_active=False,
        harvested_date=None,
        notes=request.notes,
    )

    try:
        return repository.create(crop_season)

    except Exception:
        repository.rollback()
        raise


# ============================================================
# GET CROP SEASON
# ============================================================


def get_crop_season(
    repository: CropSeasonRepository,
    crop_season_id: UUID,
) -> CropSeason:

    crop_season = repository.get_by_id(
        crop_season_id,
    )

    if crop_season is None:
        raise CropSeasonNotFoundError(
            "Crop season not found."
        )

    return crop_season


# ============================================================
# GET ALL CROP SEASONS
# ============================================================


def get_crop_seasons(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> list[CropSeason]:

    return repository.get_all_by_farm(
        farm_id,
    )


# ============================================================
# GET ACTIVE CROP SEASON
# ============================================================


def get_active_crop_season(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> CropSeason | None:

    return repository.get_active_by_farm(
        farm_id,
    )


# ============================================================
# GET ALL ACTIVE CROP SEASONS
# ============================================================


def get_active_crop_seasons(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> list[CropSeason]:

    return repository.get_all_active_by_farm(
        farm_id,
    )


# ============================================================
# GET PLANNED CROP SEASONS
# ============================================================


def get_planned_crop_seasons(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> list[CropSeason]:

    return repository.get_all_planned_by_farm(
        farm_id,
    )


# ============================================================
# GET HARVESTED CROP SEASONS
# ============================================================


def get_harvested_crop_seasons(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> list[CropSeason]:

    return repository.get_all_harvested_by_farm(
        farm_id,
    )


# ============================================================
# GET CANCELLED CROP SEASONS
# ============================================================


def get_cancelled_crop_seasons(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> list[CropSeason]:

    return repository.get_all_cancelled_by_farm(
        farm_id,
    )


# ============================================================
# GET LATEST CROP SEASON
# ============================================================


def get_latest_crop_season(
    repository: CropSeasonRepository,
    farm_id: UUID,
) -> CropSeason | None:

    return repository.get_latest_by_farm(
        farm_id,
    )


# ============================================================
# UPDATE CROP SEASON
#
# Only PLANNED crop seasons can be edited.
# ============================================================


def update_crop_season(
    repository: CropSeasonRepository,
    crop_season: CropSeason,
    request: CropSeasonUpdateRequest,
    stage_repository: CropStageRepository | None = None,
) -> CropSeason:

    crop_season = _lock_crop_season_row(
        repository,
        crop_season,
    )

    if crop_season.status != CropSeasonStatus.PLANNED:
        raise ValidationError(
            "Only a planned crop season can be edited."
        )

    update_data = request.model_dump(
        exclude_unset=True,
    )

    if not update_data:
        return crop_season

    # --------------------------------------------------------
    # A generated plan stores activity dates derived from the
    # crop timeline. Only notes may change after that point.
    # --------------------------------------------------------

    if stage_repository is not None:

        stages = stage_repository.get_all_by_crop_season(
            crop_season.id,
        )

        if stages and set(update_data) - {"notes"}:
            raise ValidationError(
                "Crop details cannot be edited after a crop "
                "plan has been generated."
            )

    # --------------------------------------------------------
    # Calculate final timeline.
    # --------------------------------------------------------

    final_sowing_date = update_data.get(
        "sowing_date",
        crop_season.sowing_date,
    )

    final_expected_harvest_date = update_data.get(
        "expected_harvest_date",
        crop_season.expected_harvest_date,
    )

    # --------------------------------------------------------
    # Validate final timeline.
    # --------------------------------------------------------

    if (
        final_expected_harvest_date is not None
        and final_expected_harvest_date < final_sowing_date
    ):
        raise ValidationError(
            "Expected harvest date must be greater than "
            "or equal to sowing date."
        )

    # --------------------------------------------------------
    # Keep year synchronized with sowing date.
    # --------------------------------------------------------

    if (
        "sowing_date" in update_data
        and "year" not in update_data
    ):
        update_data["year"] = final_sowing_date.year

    # --------------------------------------------------------
    # Apply changes.
    # --------------------------------------------------------

    for field, value in update_data.items():
        setattr(
            crop_season,
            field,
            value,
        )

    # --------------------------------------------------------
    # Planned state must remain synchronized.
    # --------------------------------------------------------

    crop_season.status = CropSeasonStatus.PLANNED
    crop_season.is_active = False
    crop_season.harvested_date = None

    try:
        return repository.update(
            crop_season,
        )

    except Exception:
        repository.rollback()
        raise


# ============================================================
# ACTIVATE CROP SEASON
#
# PLANNED
#     ↓
# ACTIVE
#
# Also activates first crop stage.
# ============================================================


def _sync_active_flag(
    repository: CropSeasonRepository,
    crop_season: CropSeason,
) -> CropSeason:
    """Repair the compatibility is_active flag for an ACTIVE crop."""

    if crop_season.is_active:
        return crop_season

    try:
        crop_season.is_active = True

        repository.flush()
        repository.commit()

        repository.refresh(
            crop_season,
        )

    except Exception:
        repository.rollback()
        raise

    return crop_season


def activate_crop_season(
    repository: CropSeasonRepository,
    stage_repository: CropStageRepository,
    crop_season: CropSeason,
) -> CropSeason:

    # --------------------------------------------------------
    # Already active.
    #
    # Idempotent behavior.
    # --------------------------------------------------------

    if crop_season.status == CropSeasonStatus.ACTIVE:

        return _sync_active_flag(
            repository,
            crop_season,
        )

    # --------------------------------------------------------
    # Only planned crop can start.
    # --------------------------------------------------------

    if crop_season.status != CropSeasonStatus.PLANNED:
        raise ValidationError(
            "Only a planned crop season can be activated."
        )

    # --------------------------------------------------------
    # Only one active crop per farm.
    #
    # Lock the farm row so concurrent activation attempts
    # cannot both pass the check, then reload the crop row
    # because another request may have activated it while
    # this one waited for the lock.
    # --------------------------------------------------------

    lock_farm = getattr(
        repository,
        "lock_farm",
        None,
    )

    if lock_farm is not None:
        lock_farm(
            crop_season.farm_id,
        )

    crop_season = _lock_crop_season_row(
        repository,
        crop_season,
    )

    if crop_season.status == CropSeasonStatus.ACTIVE:

        return _sync_active_flag(
            repository,
            crop_season,
        )

    if crop_season.status != CropSeasonStatus.PLANNED:
        raise ValidationError(
            "Only a planned crop season can be activated."
        )

    active_crop = repository.get_active_by_farm(
        crop_season.farm_id,
    )

    if (
        active_crop is not None
        and active_crop.id != crop_season.id
    ):
        raise ValidationError(
            "Another crop season is already active "
            "for this farm. Complete or cancel it first."
        )

    # --------------------------------------------------------
    # Get first pending stage.
    # --------------------------------------------------------

    first_stage = (
        stage_repository.get_first_pending_stage(
            crop_season.id,
        )
    )

    if first_stage is None:
        raise ValidationError(
            "Crop plan has not been generated yet. "
            "Generate the crop plan before starting farming."
        )

    # --------------------------------------------------------
    # Verify ownership.
    # --------------------------------------------------------

    if first_stage.crop_season_id != crop_season.id:
        raise ValidationError(
            "The first crop stage does not belong "
            "to this crop season."
        )

    # --------------------------------------------------------
    # First stage must be stage 1.
    # --------------------------------------------------------

    if first_stage.stage_order != 1:
        raise ValidationError(
            "Crop plan must start with stage order 1."
        )

    # --------------------------------------------------------
    # First stage must be pending.
    # --------------------------------------------------------

    if first_stage.status != CropStageStatus.PENDING:
        raise ValidationError(
            "The first crop stage is not available "
            "for activation."
        )

    # --------------------------------------------------------
    # No other active stage.
    # --------------------------------------------------------

    active_stage = (
        stage_repository.get_active_by_crop_season(
            crop_season.id,
        )
    )

    if active_stage is not None:
        raise ValidationError(
            "This crop season already has an active stage."
        )

    try:

        # ----------------------------------------------------
        # Activate crop.
        # ----------------------------------------------------

        repository.mark_active(
            crop_season,
        )

        # ----------------------------------------------------
        # Activate first stage.
        # ----------------------------------------------------

        first_stage.status = CropStageStatus.ACTIVE

        first_stage.started_at = (
            crop_season.sowing_date
        )

        first_stage.completed_at = None

        # ----------------------------------------------------
        # Flush.
        # ----------------------------------------------------

        repository.flush()

        # ----------------------------------------------------
        # Commit.
        # ----------------------------------------------------

        repository.commit()

        # ----------------------------------------------------
        # Refresh.
        # ----------------------------------------------------

        repository.refresh(
            crop_season,
        )

        stage_repository.refresh(
            first_stage,
        )

    except Exception:
        repository.rollback()
        raise

    return crop_season


# ============================================================
# CAN COMPLETE CROP SEASON
# ============================================================


def can_complete_crop_season(
    stage_repository: CropStageRepository,
    crop_season: CropSeason,
) -> bool:

    # --------------------------------------------------------
    # Must be active.
    # --------------------------------------------------------

    if crop_season.status != CropSeasonStatus.ACTIVE:
        return False

    # --------------------------------------------------------
    # No active stage.
    # --------------------------------------------------------

    active_stage = (
        stage_repository.get_active_by_crop_season(
            crop_season.id,
        )
    )

    if active_stage is not None:
        return False

    # --------------------------------------------------------
    # All stages must be finished.
    #
    # COMPLETED + SKIPPED = FINISHED
    # --------------------------------------------------------

    return stage_repository.all_finished(
        crop_season.id,
    )


# ============================================================
# COMPLETE / HARVEST CROP SEASON
#
# ACTIVE
#     ↓
# HARVESTED
# ============================================================


def complete_crop_season(
    repository: CropSeasonRepository,
    stage_repository: CropStageRepository,
    crop_season: CropSeason,
    request: CropSeasonHarvestRequest | None = None,
) -> CropSeason:

    # --------------------------------------------------------
    # Serialize harvest against concurrent stage/cancel work.
    # --------------------------------------------------------

    crop_season = _lock_crop_season_row(
        repository,
        crop_season,
    )

    # --------------------------------------------------------
    # Only active crop can be harvested.
    # --------------------------------------------------------

    if crop_season.status != CropSeasonStatus.ACTIVE:
        raise ValidationError(
            "Only an active crop season can be harvested."
        )

    # --------------------------------------------------------
    # Check active stage.
    # --------------------------------------------------------

    active_stage = (
        stage_repository.get_active_by_crop_season(
            crop_season.id,
        )
    )

    if active_stage is not None:
        raise ValidationError(
            "The current crop stage must be completed "
            "or skipped before harvesting the crop."
        )

    # --------------------------------------------------------
    # Check all stages.
    # --------------------------------------------------------

    if not stage_repository.all_finished(
        crop_season.id,
    ):
        raise ValidationError(
            "All crop stages must be completed or skipped "
            "before harvesting."
        )

    # --------------------------------------------------------
    # Determine harvest date.
    #
    # Defaults to the farm's local calendar date, not the
    # server's, so "today" is the day the farmer experiences.
    # --------------------------------------------------------

    if (
        request is not None
        and request.harvested_date is not None
    ):
        harvested_date = request.harvested_date
    else:
        harvested_date = farm_today(crop_season.farm)

        if harvested_date is None:
            raise FarmTimezoneUnresolvedError(
                "The farm timezone is not resolved. "
                "Provide a harvest date or update the farm location."
            )

    # --------------------------------------------------------
    # Harvest date cannot be before sowing date.
    # --------------------------------------------------------

    if harvested_date < crop_season.sowing_date:
        raise ValidationError(
            "Harvested date cannot be before sowing date."
        )

    try:

        # ----------------------------------------------------
        # ACTIVE → HARVESTED
        # ----------------------------------------------------

        repository.mark_harvested(
            crop_season,
        )

        # ----------------------------------------------------
        # Store actual harvest date.
        # ----------------------------------------------------

        crop_season.harvested_date = harvested_date

        # ----------------------------------------------------
        # Optional harvest notes.
        # ----------------------------------------------------

        if (
            request is not None
            and request.notes is not None
        ):
            crop_season.notes = request.notes

        # ----------------------------------------------------
        # Flush.
        # ----------------------------------------------------

        repository.flush()

        # ----------------------------------------------------
        # Commit.
        # ----------------------------------------------------

        repository.commit()

        # ----------------------------------------------------
        # Refresh.
        # ----------------------------------------------------

        repository.refresh(
            crop_season,
        )

        # Phase 07: Reconcile outbox
        NotificationOutboxRepository(repository.db).cancel_pending_for_crop_season(
            crop_season.id
        )

    except Exception:
        repository.rollback()
        raise

    return crop_season


# ============================================================
# CANCEL CROP SEASON
#
# PLANNED / ACTIVE
#       ↓
# CANCELLED
# ============================================================


def cancel_crop_season(
    repository: CropSeasonRepository,
    crop_season: CropSeason,
    request: CropSeasonCancelRequest | None = None,
    stage_repository: CropStageRepository | None = None,
) -> CropSeason:

    # --------------------------------------------------------
    # Serialize cancellation against concurrent stage work.
    # --------------------------------------------------------

    crop_season = _lock_crop_season_row(
        repository,
        crop_season,
    )

    # --------------------------------------------------------
    # Harvested crop cannot be cancelled.
    # --------------------------------------------------------

    if crop_season.status == CropSeasonStatus.HARVESTED:
        raise ValidationError(
            "Harvested crop season cannot be cancelled."
        )

    # --------------------------------------------------------
    # Already cancelled.
    #
    # Idempotent behavior.
    # --------------------------------------------------------

    if crop_season.status == CropSeasonStatus.CANCELLED:
        return crop_season

    # --------------------------------------------------------
    # Only planned / active can be cancelled.
    # --------------------------------------------------------

    if crop_season.status not in (
        CropSeasonStatus.PLANNED,
        CropSeasonStatus.ACTIVE,
    ):
        raise ValidationError(
            "Only a planned or active crop season "
            "can be cancelled."
        )

    try:

        repository.mark_cancelled(
            crop_season,
        )

        if (
            request is not None
            and request.reason is not None
        ):
            crop_season.cancellation_reason = (
                request.reason
            )

        if stage_repository is not None:

            active_stage = (
                stage_repository.get_active_by_crop_season(
                    crop_season.id,
                )
            )

            if active_stage is not None:

                active_stage.status = CropStageStatus.SKIPPED
                # Farm-local date (from the crop season's farm);
                # left unset when the farm timezone is unresolved.
                active_stage.completed_at = farm_today(
                    crop_season.farm
                )

        repository.commit()

        repository.refresh(
            crop_season,
        )

        # Phase 07: Reconcile outbox
        NotificationOutboxRepository(repository.db).cancel_pending_for_crop_season(
            crop_season.id
        )

    except Exception:
        repository.rollback()
        raise

    return crop_season


# ============================================================
# DELETE CROP SEASON
#
# PLANNED / CANCELLED
#       ↓
#     DELETE
#
# ACTIVE / HARVESTED
#       X
# ============================================================


def _crop_deletion_blockers(
    db,
    crop_season: CropSeason,
) -> list[str]:

    blockers: list[str] = []

    running = db.scalar(
        select(ScheduledJobExecution.id)
        .join(ScheduledJob, ScheduledJob.id == ScheduledJobExecution.job_id)
        .where(
            ScheduledJob.farm_id == crop_season.farm_id,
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
            NotificationOutbox.crop_season_id == crop_season.id,
            NotificationOutbox.status == OutboxStatus.PROCESSING.value,
            NotificationOutbox.lease_expires_at.is_not(None),
            NotificationOutbox.lease_expires_at > now,
        )
        .limit(1)
    )

    if processing is not None:
        blockers.append(
            "A notification is being delivered for this crop. "
            "Wait for the delivery lease to expire and retry."
        )

    return blockers


def _validate_crop_season_deletable(
    crop_season: CropSeason,
) -> None:

    # --------------------------------------------------------
    # Active crop cannot be deleted.
    # --------------------------------------------------------

    if crop_season.status == CropSeasonStatus.ACTIVE:
        raise ValidationError(
            "Active crop season cannot be deleted. "
            "Cancel it first."
        )

    # --------------------------------------------------------
    # Harvested history is permanent.
    # --------------------------------------------------------

    if crop_season.status == CropSeasonStatus.HARVESTED:
        raise ValidationError(
            "Harvested crop season cannot be deleted."
        )

    # --------------------------------------------------------
    # Only planned / cancelled can be deleted.
    # --------------------------------------------------------

    if crop_season.status not in (
        CropSeasonStatus.PLANNED,
        CropSeasonStatus.CANCELLED,
    ):
        raise ValidationError(
            "Crop season cannot be deleted in its "
            "current state."
        )


def delete_crop_season(
    repository: CropSeasonRepository,
    crop_season: CropSeason,
) -> None:

    _validate_crop_season_deletable(
        crop_season,
    )

    try:

        # Coordinate with scheduler/outbox claims, then re-lock the row.
        db = getattr(repository, "db", None)

        if isinstance(db, Session) and hasattr(
            repository, "get_by_id_for_update"
        ):

            acquire_deletion_lock(
                db
            )

            locked = repository.get_by_id_for_update(
                crop_season.id
            )

            if locked is None:
                raise CropSeasonNotFoundError(
                    "Crop season not found."
                )

            # The row may have been activated/harvested while this
            # request waited for the lock: re-validate the locked
            # state, never the stale pre-lock object.
            _validate_crop_season_deletable(
                locked,
            )

            blockers = _crop_deletion_blockers(
                db,
                locked,
            )

            if blockers:
                raise CropSeasonDeletionConflictError(
                    " ".join(blockers)
                )

            crop_season = locked

        # Phase 07: cancel pending push-delivery records first; the
        # outbox FK is ON DELETE SET NULL so it would otherwise survive
        # without its crop context.
        NotificationOutboxRepository(
            repository.db
        ).cancel_pending_for_crop_season(
            crop_season.id
        )

        repository.delete(
            crop_season,
        )

    except Exception:
        repository.rollback()
        raise