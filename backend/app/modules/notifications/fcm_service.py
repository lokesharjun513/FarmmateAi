import logging
import os
import threading
from collections.abc import Sequence
from dataclasses import dataclass, field

import firebase_admin
from firebase_admin import credentials, messaging

from app.core.config import settings

logger = logging.getLogger(__name__)

_FIREBASE_READY: bool | None = None
_FIREBASE_LOCK = threading.Lock()

_MAX_MULTICAST_TOKENS = 500


@dataclass
class PushDeliveryResult:
    """Per-device outcome of one logical multicast push.

    FCM is at-least-once: an ``accepted`` FID means the transport took
    the message, not that the device displayed it.
    """

    accepted_fids: list[str] = field(default_factory=list)
    stale_fids: list[str] = field(default_factory=list)
    failed_fids: list[str] = field(default_factory=list)
    transport_errors: int = 0
    firebase_unavailable: bool = False
    suppressed: bool = False

    @property
    def attempted(self) -> bool:
        return not self.suppressed and (
            bool(self.accepted_fids)
            or bool(self.stale_fids)
            or bool(self.failed_fids)
        )


def _initialize_firebase() -> bool:
    """
    Initialize Firebase Admin lazily.

    The application must not fail to start when Firebase credentials
    are not configured (for example in local development or tests).
    """

    global _FIREBASE_READY

    if _FIREBASE_READY is not None:
        return _FIREBASE_READY

    with _FIREBASE_LOCK:
        if _FIREBASE_READY is not None:
            return _FIREBASE_READY

        if firebase_admin._apps:
            _FIREBASE_READY = True
            return True

        credential_path = (
            settings.FIREBASE_SERVICE_ACCOUNT_KEY_PATH
            or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS")
        )

        if not credential_path:
            logger.warning(
                "Firebase Admin is not configured. "
                "Set FIREBASE_SERVICE_ACCOUNT_KEY_PATH or "
                "GOOGLE_APPLICATION_CREDENTIALS to enable push delivery."
            )
            _FIREBASE_READY = False
            return False

        if not os.path.isfile(credential_path):
            logger.error(
                "Firebase service account file was not found at the "
                "configured path."
            )
            _FIREBASE_READY = False
            return False

        try:
            firebase_admin.initialize_app(
                credentials.Certificate(credential_path)
            )
        except Exception:
            logger.exception("Failed to initialize Firebase Admin.")
            _FIREBASE_READY = False
            return False

        _FIREBASE_READY = True
        return True


def _is_invalid_registration(exception: Exception | None) -> bool:
    return isinstance(
        exception,
        (
            messaging.UnregisteredError,
            messaging.SenderIdMismatchError,
        ),
    )


def _chunks(values: Sequence[str], size: int) -> list[list[str]]:
    return [
        list(values[index : index + size])
        for index in range(0, len(values), size)
    ]


def send_push_notification_detailed(
    fids: Sequence[str],
    title: str,
    message: str,
    data: dict[str, str] | None = None,
) -> PushDeliveryResult:
    """
    Send a push and report the outcome for every FID.

    Unlike :func:`send_push_notification`, this never folds a failed
    transport into "everything was fine": the outbox uses it to decide
    between ACCEPTED, RETRY_PENDING and FAILED.
    """
    clean_fids = [fid.strip() for fid in fids if fid.strip()]

    if not clean_fids:
        return PushDeliveryResult()

    # Never deliver real device pushes from local development or test
    # environments, even if Firebase credentials are present.
    if settings.is_local_test or settings.APP_ENV in ("testing", "development"):
        return PushDeliveryResult(suppressed=True)

    if not _initialize_firebase():
        return PushDeliveryResult(
            failed_fids=clean_fids,
            firebase_unavailable=True,
        )

    result = PushDeliveryResult()

    for batch in _chunks(clean_fids, _MAX_MULTICAST_TOKENS):
        payload = messaging.MulticastMessage(
            notification=messaging.Notification(
                title=title,
                body=message,
            ),
            data=data or {},
            fids=batch,
        )

        try:
            response = messaging.send_each_for_multicast(payload)
        except Exception:  # noqa: BLE001 - transport failure is per batch
            logger.exception("FCM multicast delivery failed.")
            result.transport_errors += 1
            result.failed_fids.extend(batch)
            continue

        for fid, item in zip(batch, response.responses):
            if item.success:
                result.accepted_fids.append(fid)
            elif _is_invalid_registration(item.exception):
                result.stale_fids.append(fid)
            else:
                result.failed_fids.append(fid)
                logger.warning(
                    "FCM delivery failed for a device registration: %s",
                    type(item.exception).__name__,
                )

    return result


def send_push_notification(
    fids: Sequence[str],
    title: str,
    message: str,
    data: dict[str, str] | None = None,
) -> list[str]:
    """
    Send a notification to one or more Firebase Installation IDs.

    Returns FIDs that FCM reported as permanently invalid so the
    caller can remove them. Delivery failures are logged and never
    raised to the notification creation flow.

    Callers that need to distinguish accepted, stale and transiently
    failed devices must use :func:`send_push_notification_detailed`.
    """

    return send_push_notification_detailed(
        fids=fids,
        title=title,
        message=message,
        data=data,
    ).stale_fids


def send_multicast_notification(
    fids: Sequence[str],
    title: str,
    message: str,
    data: dict[str, str] | None = None,
) -> list[str]:
    return send_push_notification(
        fids=fids,
        title=title,
        message=message,
        data=data,
    )
