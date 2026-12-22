from uuid import UUID

from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.modules.farm.models import Farm
from app.modules.crop_season.models import CropSeason
from app.modules.crop_stage.models import CropStage
from app.modules.activity.models import Activity
from app.modules.notifications.models_outbox import NotificationOutbox
from app.modules.scheduler.models import (
    ScheduledJob,
    ScheduledJobExecution,
)


class FarmRepository:

    def __init__(
        self,
        db: Session,
    ):
        self.db = db

    # ========================================================
    # GET FARM BY ID
    # ========================================================

    def get_by_id(
        self,
        farm_id: UUID,
    ) -> Farm | None:

        return (
            self.db.query(Farm)
            .filter(
                Farm.id == farm_id,
            )
            .first()
        )

    # ========================================================
    # GET FARM BY ID + FARMER
    #
    # Prevents one farmer from accessing another farmer's farm.
    # ========================================================

    def get_by_id_and_farmer(
        self,
        farm_id: UUID,
        farmer_id: UUID,
    ) -> Farm | None:

        return (
            self.db.query(Farm)
            .filter(
                Farm.id == farm_id,
                Farm.farmer_id == farmer_id,
            )
            .first()
        )

    # ========================================================
    # GET FARM BY ID + FARMER WITH ROW LOCK
    # ========================================================

    def get_by_id_and_farmer_for_update(
        self,
        farm_id: UUID,
        farmer_id: UUID,
    ) -> Farm | None:

        return (
            self.db.query(Farm)
            .filter(
                Farm.id == farm_id,
                Farm.farmer_id == farmer_id,
            )
            .with_for_update()
            .first()
        )

    # ========================================================
    # GET ALL FARMS FOR FARMER
    #
    # Primary farm is returned first.
    #
    # A farmer should have only one primary farm.
    #
    # If inconsistent data contains multiple primary farms,
    # the most recently created primary farm becomes the
    # effective primary farm.
    #
    # The correction is persisted to the database.
    # ========================================================

    def get_all_by_farmer(
        self,
        farmer_id: UUID,
    ) -> list[Farm]:

        farms = (
            self.db.query(Farm)
            .filter(
                Farm.farmer_id == farmer_id,
            )
            .order_by(
                Farm.created_at.asc(),
            )
            .all()
        )

        # ----------------------------------------------------
        # Find all farms currently marked as primary.
        # ----------------------------------------------------

        primary_farms = [
            farm
            for farm in farms
            if farm.is_primary
        ]

        # ----------------------------------------------------
        # If multiple farms are marked as primary,
        # keep the newest one as primary.
        # ----------------------------------------------------

        if len(primary_farms) > 1:

            primary_farm = primary_farms[-1]

            # ------------------------------------------------
            # Make all older primary farms non-primary.
            # ------------------------------------------------

            for farm in primary_farms:

                if farm.id != primary_farm.id:
                    farm.is_primary = False

            # ------------------------------------------------
            # Make sure the newest farm remains primary.
            # ------------------------------------------------

            primary_farm.is_primary = True

            # ------------------------------------------------
            # Persist the normalization.
            # ------------------------------------------------

            self.db.commit()

            # ------------------------------------------------
            # Refresh affected farms from the database.
            # ------------------------------------------------

            for farm in primary_farms:
                self.db.refresh(farm)

        # ----------------------------------------------------
        # Primary farm first.
        #
        # Remaining farms are ordered by creation time.
        # ----------------------------------------------------

        farms.sort(
            key=lambda farm: (
                not farm.is_primary,
                farm.created_at,
            ),
        )

        return farms

    # ========================================================
    # SET FARM AS PRIMARY
    #
    # Exactly one farm can be primary for a farmer.
    #
    # Before making the selected farm primary, all other farms
    # belonging to the same farmer are made non-primary.
    # ========================================================

    def set_primary(
        self,
        farm: Farm,
    ) -> None:

        (
            self.db.query(Farm.id)
            .filter(
                Farm.farmer_id == farm.farmer_id,
            )
            .order_by(
                Farm.id.asc(),
            )
            .with_for_update()
            .all()
        )

        (
            self.db.query(Farm)
            .filter(
                Farm.farmer_id == farm.farmer_id,
                Farm.id != farm.id,
            )
            .update(
                {
                    Farm.is_primary: False,
                },
                synchronize_session=False,
            )
        )

        # Explicitly persist the selected row. Assigning the ORM
        # attribute alone is NOT enough: a concurrent transaction may
        # have cleared it after this instance was loaded, leaving the
        # in-memory value True and the assignment a no-op (zero primary
        # farms). The bulk UPDATE always runs.
        (
            self.db.query(Farm)
            .filter(Farm.id == farm.id)
            .update(
                {
                    Farm.is_primary: True,
                },
                synchronize_session=False,
            )
        )

        farm.is_primary = True

    # ========================================================
    # CREATE FARM
    # ========================================================

    def create(
        self,
        farm: Farm,
    ) -> Farm:

        # ----------------------------------------------------
        # Add farm to session.
        # ----------------------------------------------------

        self.db.add(farm)

        # ----------------------------------------------------
        # Flush so the farm is attached to the transaction.
        # ----------------------------------------------------

        try:
            self.db.flush()
        except IntegrityError:
            self.db.rollback()

            # ------------------------------------------------
            # Idempotent retry: the same client request id was
            # already committed (e.g. the response was lost).
            # Return the existing farm instead of a duplicate.
            # ------------------------------------------------

            if farm.client_request_id:
                existing = (
                    self.db.query(Farm)
                    .filter(
                        Farm.farmer_id == farm.farmer_id,
                        Farm.client_request_id == farm.client_request_id,
                    )
                    .first()
                )

                if existing is not None:
                    return existing

            raise

        # ----------------------------------------------------
        # If this farm is primary, remove primary status from
        # all other farms belonging to this farmer.
        # ----------------------------------------------------

        if farm.is_primary:

            self.set_primary(farm)

        # ----------------------------------------------------
        # Commit transaction.
        # ----------------------------------------------------

        self.db.commit()

        # ----------------------------------------------------
        # Refresh farm.
        # ----------------------------------------------------

        self.db.refresh(farm)

        return farm

    # ========================================================
    # UPDATE FARM
    # ========================================================

    def update(
        self,
        farm: Farm,
    ) -> Farm:

        # ----------------------------------------------------
        # If this farm is primary, remove primary status from
        # all other farms first.
        # ----------------------------------------------------

        if farm.is_primary:

            self.set_primary(farm)

        # ----------------------------------------------------
        # Commit changes.
        # ----------------------------------------------------

        self.db.commit()

        # ----------------------------------------------------
        # Refresh updated farm.
        # ----------------------------------------------------

        self.db.refresh(farm)

        return farm

    # ========================================================
    # DELETION PREVIEW
    #
    # Returns counts of records that will be removed when the
    # farm is deleted. These are read in a consistent snapshot —
    # the actual deletion happens in an atomic transaction.
    # ========================================================

    def get_deletion_preview(
        self,
        farm: Farm,
    ) -> dict[str, int]:
        """
        Return the record counts that will be removed with the farm.

        Activities and crop stages belong to the farm's crop seasons;
        scheduled jobs/executions and notification-outbox rows carry the
        farm id directly. All counts are read in one snapshot before the
        atomic deletion.
        """

        crop_season_count = (
            self.db.query(func.count(CropSeason.id))
            .filter(CropSeason.farm_id == farm.id)
            .scalar()
        ) or 0

        activity_count = (
            self.db.query(func.count(Activity.id))
            .join(
                CropSeason,
                Activity.crop_season_id == CropSeason.id,
            )
            .filter(CropSeason.farm_id == farm.id)
            .scalar()
        ) or 0

        crop_stage_count = (
            self.db.query(func.count(CropStage.id))
            .join(
                CropSeason,
                CropStage.crop_season_id == CropSeason.id,
            )
            .filter(CropSeason.farm_id == farm.id)
            .scalar()
        ) or 0

        job_ids = self.db.query(ScheduledJob.id).filter(
            ScheduledJob.farm_id == farm.id,
        )

        scheduled_job_count = job_ids.count()

        execution_count = (
            self.db.query(func.count(ScheduledJobExecution.id))
            .filter(ScheduledJobExecution.job_id.in_(job_ids))
            .scalar()
        ) or 0

        outbox_count = (
            self.db.query(func.count(NotificationOutbox.id))
            .filter(NotificationOutbox.farm_id == farm.id)
            .scalar()
        ) or 0

        return {
            "crop_seasons": int(crop_season_count),
            "activities": int(activity_count),
            "crop_stages": int(crop_stage_count),
            "scheduled_jobs": int(scheduled_job_count),
            "scheduled_job_executions": int(execution_count),
            "notification_outbox": int(outbox_count),
        }

    # ========================================================
    # DELETE FARM
    #
    # Uses FOR UPDATE row-lock so that concurrent requests
    # cannot interleave with this deletion. All cascade
    # deletes happen inside one atomic transaction.
    # ========================================================

    def delete(
        self,
        farm: Farm,
    ) -> None:

        # ----------------------------------------------------
        # Row-lock the farm row so concurrent requests block
        # until this transaction commits or rolls back.
        # ----------------------------------------------------

        locked = (
            self.db.query(Farm)
            .filter(Farm.id == farm.id)
            .with_for_update()
            .first()
        )

        # Another concurrent deletion already removed it.
        if locked is None:
            self.db.rollback()
            return

        farmer_id = locked.farmer_id
        was_primary = locked.is_primary

        # ----------------------------------------------------
        # Cascade deletions run in the same transaction.
        # The FK constraints enforce the delete order:
        #   Farm → CropSeason → [CropStage, Activity]
        # ----------------------------------------------------

        self.db.delete(locked)

        self.db.flush()

        # ----------------------------------------------------
        # Deterministic primary replacement:
        #
        # - deleting the primary farm promotes the oldest
        #   remaining farm (created_at, then id);
        # - if no primary remains for any reason, the oldest
        #   farm is promoted;
        # - all other farms are cleared so exactly one primary
        #   survives the transaction.
        # ----------------------------------------------------

        remaining = (
            self.db.query(Farm)
            .filter(Farm.farmer_id == farmer_id)
            .order_by(Farm.created_at.asc(), Farm.id.asc())
            .all()
        )

        if remaining:

            has_primary = any(item.is_primary for item in remaining)

            if was_primary or not has_primary:

                replacement = remaining[0]

                for item in remaining:
                    item.is_primary = item.id == replacement.id

        self.db.commit()