"""
Notification outbox service (Phase 07).

Coordinates notification creation + outbox enqueue in one transaction.
Delivery is orchestrated by the scheduler dispatcher tick.
"""

from __future__ import annotations

import logging
import uuid
from datetime import datetime
from typing import TYPE_CHECKING

from app.modules.notifications.models import (
    Notification,
    NotificationPriority,
    NotificationType,
)
from app.modules.notifications.repository import NotificationRepository
from app.modules.notifications.repository_outbox import (
    NotificationOutboxRepository,
)

if TYPE_CHECKING:
    from sqlalchemy.orm import Session

logger = logging.getLogger(__name__)


# ============================================================
# OUTBOX ENQUEUE (one transaction: notification + delivery record)
# ============================================================


def enqueue_notification(
    db: Session,
    *,
    farmer_id: uuid.UUID,
    farm_id: uuid.UUID,
    title: str,
    message: str,
    notification_type: NotificationType,
    idempotency_key: str,
    scheduled_delivery_at: datetime,
    farm_local_scheduled_date,
    farm_timezone: str,
    crop_season_id: uuid.UUID | None = None,
    priority: NotificationPriority = NotificationPriority.MEDIUM,
    activity_id: uuid.UUID | None = None,
    source_activity_id: uuid.UUID | None = None,
    source_activity_date=None,
) -> Notification | None:
    """
    Create the business notification and its durable push-delivery
    record in the SAME transaction (caller commits).

    Returns None when an outbox row with the same idempotency key
    already exists (duplicate delivery suppressed) — in that case no
    notification is created either, so retries never duplicate.
    """
    outbox_repository = NotificationOutboxRepository(db)

    existing = outbox_repository.get_by_idempotency_key(idempotency_key)

    if existing is not None:
        from app.modules.notifications.models_outbox import OutboxStatus

        if existing.status in (
            OutboxStatus.CANCELLED.value,
            OutboxStatus.FAILED.value,
        ):
            # The same logical reminder became applicable again (e.g. a
            # skipped activity was restored). Re-arm it instead of
            # silently dropping the reminder.
            outbox_repository.reactivate(
                existing,
                scheduled_delivery_at=scheduled_delivery_at,
                farm_local_scheduled_date=farm_local_scheduled_date,
                farm_timezone=farm_timezone,
            )
        else:
            logger.info(
                "Outbox record already exists for key %s; skipping.",
                idempotency_key,
            )
        return None

    notification = Notification(
        farmer_id=farmer_id,
        title=title,
        message=message,
        type=notification_type,
        priority=priority,
        is_read=False,
        activity_id=activity_id,
    )
    db.add(notification)
    db.flush()  # assign notification.id before outbox row

    outbox_repository.create(
        notification_id=notification.id,
        farmer_id=farmer_id,
        farm_id=farm_id,
        crop_season_id=crop_season_id,
        notification_type=notification_type,
        idempotency_key=idempotency_key,
        scheduled_delivery_at=scheduled_delivery_at,
        farm_local_scheduled_date=farm_local_scheduled_date,
        farm_timezone=farm_timezone,
        source_activity_id=source_activity_id,
        source_activity_date=source_activity_date,
    )
    return notification
