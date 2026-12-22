"""
PostgreSQL-backed notification outbox repository (Phase 07).

The outbox holds durable push-delivery records. Business notifications
and outbox rows are written in the same transaction by
``enqueue_notification`` (see service_outbox.py); FCM delivery happens
later, outside any DB transaction.

Concurrency mirrors the Phase 05/06 scheduler: atomic claiming via
``SELECT ... FOR UPDATE SKIP LOCKED``, execution leases, fencing tokens,
bounded retries, and stale-PROCESSING recovery.
"""

from __future__ import annotations

import logging
import uuid
from datetime import date, datetime, timedelta

from sqlalchemy import func, or_, select, update
from sqlalchemy.orm import Session

from app.core.db_locks import acquire_claim_shared_lock
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.notifications.models import NotificationType
from app.modules.notifications.models_outbox import (
    MAX_DELIVERY_ATTEMPTS,
    NotificationOutbox,
    OutboxStatus,
)

logger = logging.getLogger(__name__)

STALE_PROCESSING_RECOVERY_RETRY_MINUTES = 1


class NotificationOutboxRepository:

    def __init__(self, db: Session):
        self.db = db

    # ============================================================
    # CREATE
    # ============================================================

    def create(
        self,
        *,
        notification_id: uuid.UUID,
        farmer_id: uuid.UUID,
        farm_id: uuid.UUID,
        crop_season_id: uuid.UUID | None,
        notification_type: NotificationType,
        idempotency_key: str,
        scheduled_delivery_at: datetime,
        farm_local_scheduled_date: date,
        farm_timezone: str,
        source_activity_id: uuid.UUID | None = None,
        source_activity_date: date | None = None,
    ) -> NotificationOutbox:
        """Create one outbox record (PENDING). Caller owns the commit."""
        entry = NotificationOutbox(
            notification_id=notification_id,
            farmer_id=farmer_id,
            farm_id=farm_id,
            crop_season_id=crop_season_id,
            notification_type=notification_type.value,
            idempotency_key=idempotency_key,
            scheduled_delivery_at=scheduled_delivery_at,
            farm_local_scheduled_date=farm_local_scheduled_date,
            farm_timezone=farm_timezone,
            status=OutboxStatus.PENDING.value,
            attempt_count=0,
            source_activity_id=source_activity_id,
            source_activity_date=source_activity_date,
        )
        self.db.add(entry)
        return entry

    def get_by_idempotency_key(
        self,
        idempotency_key: str,
    ) -> NotificationOutbox | None:
        return (
            self.db.execute(
                select(NotificationOutbox).where(
                    NotificationOutbox.idempotency_key == idempotency_key,
                )
            )
            .scalars()
            .first()
        )

    def reactivate(
        self,
        entry: NotificationOutbox,
        *,
        scheduled_delivery_at: datetime,
        farm_local_scheduled_date: date,
        farm_timezone: str,
    ) -> NotificationOutbox:
        """
        Re-arm a cancelled/failed outbox row for the same logical reminder.

        Used when a reminder key becomes applicable again (e.g. an activity
        is restored). The delivery history of the original row is kept but
        the row is reset to a fresh PENDING attempt.
        """
        entry.status = OutboxStatus.PENDING.value
        entry.scheduled_delivery_at = scheduled_delivery_at
        entry.farm_local_scheduled_date = farm_local_scheduled_date
        entry.farm_timezone = farm_timezone
        entry.attempt_count = 0
        entry.next_retry_at = None
        entry.claimed_at = None
        entry.lease_expires_at = None
        entry.claim_token = None
        entry.completed_at = None
        entry.failure_info = None

        self.db.flush()

        return entry

    # ============================================================
    # CLAIM / LEASE / FENCING
    # ============================================================

    def claim_due(
        self,
        *,
        worker_id: str,
        now: datetime,
        limit: int,
        lease_seconds: int,
    ) -> list[NotificationOutbox]:
        """
        Atomically claim up to ``limit`` due outbox records.

        Eligible: PENDING or RETRY_PENDING whose ``scheduled_delivery_at``
        has passed and whose retry time has passed. Sets PROCESSING +
        lease + worker identity + fencing token, and increments attempts.

        Accounts with a deletion in progress are excluded. The shared
        advisory lock coordinates with account deletion (see
        ``app.core.db_locks``).
        """
        acquire_claim_shared_lock(self.db)

        blocked_farmer_ids = (
            select(Farmer.id)
            .join(User, User.id == Farmer.user_id)
            .where(
                or_(
                    User.deletion_pending_at.is_not(None),
                    User.is_suspended.is_(True),
                )
            )
        )
        eligible = (
            select(NotificationOutbox.id)
            .where(
                NotificationOutbox.status.in_(
                    [
                        OutboxStatus.PENDING.value,
                        OutboxStatus.RETRY_PENDING.value,
                    ]
                ),
                NotificationOutbox.scheduled_delivery_at <= now,
                or_(
                    NotificationOutbox.next_retry_at.is_(None),
                    NotificationOutbox.next_retry_at <= now,
                ),
                # Exhausted records are never claimed again.
                NotificationOutbox.attempt_count < MAX_DELIVERY_ATTEMPTS,
                NotificationOutbox.farmer_id.not_in(
                    blocked_farmer_ids
                ),
            )
            .order_by(NotificationOutbox.scheduled_delivery_at.asc())
            .limit(limit)
            .with_for_update(skip_locked=True)
        )

        rows = (
            self.db.execute(
                update(NotificationOutbox)
                .where(NotificationOutbox.id.in_(eligible))
                .values(
                    status=OutboxStatus.PROCESSING.value,
                    claimed_at=now,
                    lease_expires_at=now + timedelta(seconds=lease_seconds),
                    claim_token=uuid.uuid4(),
                    attempt_count=NotificationOutbox.attempt_count + 1,
                )
                .returning(NotificationOutbox)
                .execution_options(synchronize_session=False)
            )
            .scalars()
            .all()
        )

        self.db.commit()
        return list(rows)

    def renew_lease(
        self,
        *,
        outbox_id: uuid.UUID,
        claim_token: uuid.UUID,
        new_expiry: datetime,
    ) -> bool:
        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.id == outbox_id,
                NotificationOutbox.claim_token == claim_token,
                # A record recovered from an expired lease is no longer
                # PROCESSING; its old worker must not resurrect the lease.
                NotificationOutbox.status == OutboxStatus.PROCESSING.value,
            )
            .values(lease_expires_at=new_expiry)
            .execution_options(synchronize_session=False)
        )
        if result.rowcount == 0:
            self.db.rollback()
            return False
        self.db.commit()
        return True

    def finalize(
        self,
        *,
        outbox_id: uuid.UUID,
        claim_token: uuid.UUID,
        status: OutboxStatus,
        completed_at: datetime | None,
        failure_info: str | None = None,
        accepted_fids: list[str] | None = None,
        next_retry_at: datetime | None = None,
    ) -> bool:
        """Finalize a delivery. False when the fencing token is stale."""
        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.id == outbox_id,
                NotificationOutbox.claim_token == claim_token,
            )
            .values(
                status=status.value,
                completed_at=completed_at,
                failure_info=failure_info,
                accepted_fids=accepted_fids,
                next_retry_at=next_retry_at,
                # Release the fence: a late duplicate finalize from the
                # same worker can no longer overwrite the outcome.
                claim_token=None,
                lease_expires_at=None,
            )
            .execution_options(synchronize_session=False)
        )
        if result.rowcount == 0:
            self.db.rollback()
            return False
        self.db.commit()
        return True

    def recover_stale_processing(
        self,
        *,
        now: datetime,
    ) -> int:
        """
        Recover PROCESSING records whose lease expired.

        Records that used every attempt are marked FAILED; the rest are
        requeued for a short grace delay. Returns the requeued count.
        """
        acquire_claim_shared_lock(self.db)

        exhausted = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.status
                == OutboxStatus.PROCESSING.value,
                NotificationOutbox.lease_expires_at <= now,
                NotificationOutbox.attempt_count
                >= MAX_DELIVERY_ATTEMPTS,
            )
            .values(
                status=OutboxStatus.FAILED.value,
                completed_at=now,
                failure_info="lease expired; attempts exhausted",
                lease_expires_at=None,
            )
            .execution_options(synchronize_session=False)
        ).rowcount

        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.status
                == OutboxStatus.PROCESSING.value,
                NotificationOutbox.lease_expires_at <= now,
            )
            .values(
                status=OutboxStatus.RETRY_PENDING.value,
                next_retry_at=now
                + timedelta(minutes=STALE_PROCESSING_RECOVERY_RETRY_MINUTES),
                failure_info="lease expired; requeued",
            )
            .execution_options(synchronize_session=False)
        )
        count = result.rowcount
        if count or exhausted:
            self.db.commit()
            if count:
                logger.warning(
                    "Recovered %s stale outbox record(s).", count
                )
            if exhausted:
                logger.error(
                    "Marked %s stale outbox record(s) FAILED after "
                    "exhausting their attempts.",
                    exhausted,
                )
        return count

    # ============================================================
    # CANCELLATION (lifecycle reconciliation)
    # ============================================================

    def cancel_pending_for_farm(
        self,
        farm_id: uuid.UUID,
    ) -> int:
        """Cancel not-yet-delivered records for a farm (e.g. tz change)."""
        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.farm_id == farm_id,
                NotificationOutbox.status.in_(
                    [
                        OutboxStatus.PENDING.value,
                        OutboxStatus.RETRY_PENDING.value,
                    ]
                ),
            )
            .values(
                status=OutboxStatus.CANCELLED.value,
                completed_at=func.now(),
                failure_info="cancelled by lifecycle reconciliation",
            )
            .execution_options(synchronize_session=False)
        )
        count = result.rowcount
        if count:
            self.db.commit()
        return count

    def cancel_pending_for_crop_season(
        self,
        crop_season_id: uuid.UUID,
    ) -> int:
        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.crop_season_id == crop_season_id,
                NotificationOutbox.status.in_(
                    [
                        OutboxStatus.PENDING.value,
                        OutboxStatus.RETRY_PENDING.value,
                    ]
                ),
            )
            .values(
                status=OutboxStatus.CANCELLED.value,
                completed_at=func.now(),
                failure_info="cancelled by crop season lifecycle",
            )
            .execution_options(synchronize_session=False)
        )
        count = result.rowcount
        if count:
            self.db.commit()
        return count

    def cancel_pending_for_activity(
        self,
        activity_id: uuid.UUID,
    ) -> int:
        """
        Cancel not-yet-delivered reminders for one activity.

        Does NOT commit: reconciliation runs inside the schedule
        mutation's transaction so a rejected change leaves reminders
        untouched. PROCESSING rows are left alone; delivery-time
        validation rejects them if the activity changed.
        """
        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.source_activity_id == activity_id,
                NotificationOutbox.status.in_(
                    [
                        OutboxStatus.PENDING.value,
                        OutboxStatus.RETRY_PENDING.value,
                    ]
                ),
            )
            .values(
                status=OutboxStatus.CANCELLED.value,
                completed_at=func.now(),
                failure_info="cancelled by activity reconciliation",
            )
            .execution_options(synchronize_session=False)
        )
        return result.rowcount

    def cancel_pending_for_crop_activities(
        self,
        crop_season_id: uuid.UUID,
    ) -> int:
        """Cancel pending activity reminders for every activity of a crop."""
        from app.modules.activity.models import Activity

        activity_ids = select(Activity.id).where(
            Activity.crop_season_id == crop_season_id
        )

        result = self.db.execute(
            update(NotificationOutbox)
            .where(
                NotificationOutbox.source_activity_id.in_(activity_ids),
                NotificationOutbox.status.in_(
                    [
                        OutboxStatus.PENDING.value,
                        OutboxStatus.RETRY_PENDING.value,
                    ]
                ),
            )
            .values(
                status=OutboxStatus.CANCELLED.value,
                completed_at=func.now(),
                failure_info="cancelled by crop lifecycle",
            )
            .execution_options(synchronize_session=False)
        )
        return result.rowcount

    # ============================================================
    # DIAGNOSTICS (aggregate counts only)
    # ============================================================

    def status_counts(self) -> dict[str, int]:
        rows = self.db.execute(
            select(
                NotificationOutbox.status,
                func.count(NotificationOutbox.id),
            ).group_by(NotificationOutbox.status)
        ).all()
        return {status: count for status, count in rows}

    def count_stale_processing(self, now: datetime) -> int:
        return (
            self.db.execute(
                select(func.count(NotificationOutbox.id))
                .where(
                    NotificationOutbox.status == OutboxStatus.PROCESSING.value,
                    NotificationOutbox.lease_expires_at <= now,
                )
            )
            .scalar()
            or 0
        )
