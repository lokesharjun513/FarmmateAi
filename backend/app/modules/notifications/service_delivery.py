"""
Notification outbox delivery (Phase 07).

Delivers one claimed outbox record to the farmer's registered devices
via the existing FCM integration. The external push call runs with no
open database transaction.

Guarantees:
- Only devices not already accepted receive the push (partial-multicast
  retry safety; FCM is at-least-once, not exactly-once).
- Invalid registrations detected by FCM are removed.
- Bounded attempts, then FAILED (never retried forever).
- Sanitized logging: no FIDs, no credentials.
"""

from __future__ import annotations

import logging
from datetime import datetime, timedelta
from typing import TYPE_CHECKING

from app.modules.notifications.fcm_service import (
    send_push_notification_detailed,
)
from app.modules.notifications.models import Notification
from app.modules.notifications.models_outbox import (
    MAX_DELIVERY_ATTEMPTS,
    OutboxStatus,
)
from app.modules.notifications.repository_device import DeviceTokenRepository

if TYPE_CHECKING:
    from sqlalchemy.orm import Session

    from app.modules.notifications.models_outbox import NotificationOutbox

logger = logging.getLogger(__name__)

# Bounded backoff after the 1st, 2nd and 3rd failure; the 4th
# failure marks the record FAILED. Deliberately not unbounded:
# a permanently failing device must not retry forever.
RETRY_DELAYS_MINUTES: tuple[int, ...] = (1, 5, 15)


def retry_delay_for(attempt_count: int) -> timedelta:
    """Backoff after the given attempt count (1-based, clamped)."""
    index = min(attempt_count, len(RETRY_DELAYS_MINUTES)) - 1
    return timedelta(minutes=RETRY_DELAYS_MINUTES[index])


# Backwards-compatible private alias.
_retry_delay_for = retry_delay_for


class DeliveryResult:
    def __init__(
        self,
        *,
        status: OutboxStatus,
        accepted_fids: list[str] | None = None,
        failure_info: str | None = None,
        next_retry_at: datetime | None = None,
    ) -> None:
        self.status = status
        self.accepted_fids = accepted_fids
        self.failure_info = failure_info
        self.next_retry_at = next_retry_at


def _category_for(outbox: "NotificationOutbox") -> str:
    """Stable category derived from the logical idempotency key.

    The mobile client uses it to resolve a notification tap to a specific
    destination without trusting free-form payload routes.
    """
    key = (outbox.idempotency_key or "").strip()
    if not key:
        return "general"
    return key.split(":", 1)[0].lower()


def deliver_outbox_record(
    db: "Session",
    outbox: "NotificationOutbox",
    notification: Notification,
) -> DeliveryResult:
    """
    Deliver one claimed outbox record.

    The caller has already claimed the row (PROCESSING, lease, fencing
    token) and commits the returned status with :meth:`finalize`.

    Read-only work happens first; the session's transaction is then
    ended so the FCM network call never runs inside a database
    transaction. Post-send bookkeeping (stale token removal) starts a
    fresh transaction.
    """
    device_repository = DeviceTokenRepository(db)
    tokens = device_repository.get_by_farmer(outbox.farmer_id)

    already_accepted = set(outbox.accepted_fids or [])
    pending_fids = [
        token.fid for token in tokens if token.fid not in already_accepted
    ]

    if not pending_fids:
        # Every device either got it previously or none are registered.
        # The in-app notification already exists, so this is not an error.
        return DeliveryResult(
            status=OutboxStatus.ACCEPTED,
            accepted_fids=sorted(already_accepted) or None,
        )

    # Snapshot everything needed by the external call BEFORE ending the
    # transaction (ORM attributes may expire on commit in some sessions).
    push_data = {
        "notification_id": str(notification.id),
        "notification_type": notification.type,
        "farm_id": str(outbox.farm_id),
        "category": _category_for(outbox),
    }
    # FCM requires every data value to be a string; omit absent keys
    # instead of sending None.
    if outbox.source_activity_id:
        push_data["activity_id"] = str(outbox.source_activity_id)

    title = notification.title
    body = notification.message
    attempt_count = outbox.attempt_count

    # No database transaction may be open during the network call.
    db.commit()

    result = send_push_notification_detailed(
        fids=pending_fids,
        title=title,
        message=body,
        data=push_data,
    )

    if result.stale_fids:
        try:
            device_repository.delete_by_fids(result.stale_fids)
        except Exception:  # noqa: BLE001 - never lose the delivery outcome
            logger.exception("Failed removing stale device registrations.")
            db.rollback()

    accepted = already_accepted | set(result.accepted_fids)

    if result.suppressed:
        # Development/test transport guard: no push was attempted and no
        # device can be marked accepted. Do not retry forever either.
        return DeliveryResult(
            status=OutboxStatus.ACCEPTED,
            accepted_fids=sorted(already_accepted) or None,
            failure_info="push suppressed in this environment",
        )

    failed = list(result.failed_fids)

    if failed:
        if attempt_count >= MAX_DELIVERY_ATTEMPTS:
            return DeliveryResult(
                status=OutboxStatus.FAILED,
                accepted_fids=sorted(accepted) or None,
                failure_info=(
                    f"{len(failed)} device(s) failed after "
                    f"{attempt_count} attempts"
                ),
            )
        return DeliveryResult(
            status=OutboxStatus.RETRY_PENDING,
            accepted_fids=sorted(accepted) or None,
            failure_info=(
                "firebase unavailable"
                if result.firebase_unavailable
                else "transient fcm failure"
            ),
            next_retry_at=_delay_for(attempt_count),
        )

    return DeliveryResult(
        status=OutboxStatus.ACCEPTED,
        accepted_fids=sorted(accepted) or None,
    )


def _delay_for(attempt_count: int) -> datetime:
    """Next retry instant for the current (post-increment) attempt count."""
    from app.core.timezone_utils import utc_now

    return utc_now() + retry_delay_for(attempt_count)
