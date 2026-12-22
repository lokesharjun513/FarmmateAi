"""Outbox delivery reliability tests (mocked FCM transport)."""

from datetime import UTC, datetime
from uuid import uuid4

from app.modules.notifications import service_delivery
from app.modules.notifications.fcm_service import PushDeliveryResult
from app.modules.notifications.models import (
    Notification,
    NotificationPriority,
    NotificationType,
)
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_outbox import (
    NotificationOutbox,
    OutboxStatus,
)
from app.modules.notifications.service_delivery import (
    deliver_outbox_record,
)
from app.modules.notifications.tests.test_reminders import make_env

NOW = datetime(2026, 12, 19, 6, 0, tzinfo=UTC)


def _make_outbox(db, farmer, farm, activity, *, attempt_count=1):
    notification = Notification(
        id=uuid4(),
        farmer_id=farmer.id,
        title="Today's activity",
        message="Irrigate field is due today.",
        type=NotificationType.SYSTEM,
        priority=NotificationPriority.MEDIUM,
        is_read=False,
        activity_id=activity.id,
    )
    db.add(notification)
    db.flush()

    outbox = NotificationOutbox(
        id=uuid4(),
        notification_id=notification.id,
        farmer_id=farmer.id,
        farm_id=farm.id,
        crop_season_id=activity.crop_season_id,
        notification_type=NotificationType.SYSTEM.value,
        idempotency_key=(
            f"activity_reminder:{activity.id}:today:"
            f"{activity.scheduled_date.isoformat()}"
        ),
        scheduled_delivery_at=NOW,
        farm_local_scheduled_date=activity.scheduled_date,
        farm_timezone="Asia/Kolkata",
        status=OutboxStatus.PROCESSING.value,
        attempt_count=attempt_count,
        claim_token=uuid4(),
        source_activity_id=activity.id,
        source_activity_date=activity.scheduled_date,
    )
    db.add(outbox)
    db.commit()
    db.refresh(outbox)
    db.refresh(notification)
    return notification, outbox


def _add_device(db, farmer, fid):
    db.add(DeviceToken(id=uuid4(), farmer_id=farmer.id, fid=fid))
    db.commit()


def test_push_runs_without_open_database_transaction(db, monkeypatch):
    farmer, farm, _crop, activity = make_env(db)
    _add_device(db, farmer, "fid-1")
    notification, outbox = _make_outbox(db, farmer, farm, activity)

    observed = {}

    def fake_send(**kwargs):
        observed["in_transaction"] = db.in_transaction()
        observed["data"] = kwargs["data"]
        return PushDeliveryResult(accepted_fids=["fid-1"])

    monkeypatch.setattr(service_delivery, "send_push_notification_detailed", fake_send)

    result = deliver_outbox_record(db, outbox, notification)

    assert observed["in_transaction"] is False
    assert observed["data"]["category"] == "activity_reminder"
    assert observed["data"]["activity_id"] == str(activity.id)
    assert result.status == OutboxStatus.ACCEPTED
    assert result.accepted_fids == ["fid-1"]


def test_partial_failure_retries_only_unaccepted_devices(db, monkeypatch):
    farmer, farm, _crop, activity = make_env(db)
    _add_device(db, farmer, "fid-ok")
    _add_device(db, farmer, "fid-retry")
    notification, outbox = _make_outbox(db, farmer, farm, activity, attempt_count=1)

    monkeypatch.setattr(
        service_delivery,
        "send_push_notification_detailed",
        lambda **kwargs: PushDeliveryResult(
            accepted_fids=["fid-ok"],
            failed_fids=["fid-retry"],
        ),
    )

    result = deliver_outbox_record(db, outbox, notification)

    assert result.status == OutboxStatus.RETRY_PENDING
    assert result.accepted_fids == ["fid-ok"]
    assert result.next_retry_at is not None


def test_exhausted_attempts_mark_failed(db, monkeypatch):
    farmer, farm, _crop, activity = make_env(db)
    _add_device(db, farmer, "fid-1")
    notification, outbox = _make_outbox(db, farmer, farm, activity, attempt_count=4)

    monkeypatch.setattr(
        service_delivery,
        "send_push_notification_detailed",
        lambda **kwargs: PushDeliveryResult(failed_fids=["fid-1"]),
    )

    result = deliver_outbox_record(db, outbox, notification)

    assert result.status == OutboxStatus.FAILED


def test_stale_token_is_removed(db, monkeypatch):
    farmer, farm, _crop, activity = make_env(db)
    _add_device(db, farmer, "fid-stale")
    notification, outbox = _make_outbox(db, farmer, farm, activity)

    monkeypatch.setattr(
        service_delivery,
        "send_push_notification_detailed",
        lambda **kwargs: PushDeliveryResult(stale_fids=["fid-stale"]),
    )

    result = deliver_outbox_record(db, outbox, notification)

    assert result.status == OutboxStatus.ACCEPTED
    assert db.query(DeviceToken).count() == 0


def test_firebase_unavailable_is_retried_not_accepted(db, monkeypatch):
    farmer, farm, _crop, activity = make_env(db)
    _add_device(db, farmer, "fid-1")
    notification, outbox = _make_outbox(db, farmer, farm, activity)

    monkeypatch.setattr(
        service_delivery,
        "send_push_notification_detailed",
        lambda **kwargs: PushDeliveryResult(
            failed_fids=["fid-1"],
            firebase_unavailable=True,
        ),
    )

    result = deliver_outbox_record(db, outbox, notification)

    assert result.status == OutboxStatus.RETRY_PENDING
    assert result.failure_info == "firebase unavailable"


def test_suppressed_transport_does_not_mark_devices_accepted(db, monkeypatch):
    farmer, farm, _crop, activity = make_env(db)
    _add_device(db, farmer, "fid-1")
    notification, outbox = _make_outbox(db, farmer, farm, activity)

    monkeypatch.setattr(
        service_delivery,
        "send_push_notification_detailed",
        lambda **kwargs: PushDeliveryResult(suppressed=True),
    )

    result = deliver_outbox_record(db, outbox, notification)

    assert result.status == OutboxStatus.ACCEPTED
    assert result.accepted_fids is None
    assert "suppressed" in result.failure_info
