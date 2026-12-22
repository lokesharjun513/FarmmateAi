from types import SimpleNamespace

from firebase_admin import messaging

from app.modules.notifications import fcm_service


def _allow_mocked_delivery(monkeypatch) -> None:
    """
    Bypass the fail-closed environment guard for these unit tests.

    ``send_push_notification`` refuses to run when
    ``settings.is_local_test`` is set so that automated test runs can
    never reach the real Firebase transport. These tests mock the
    entire transport (``_initialize_firebase`` / ``messaging``), so
    delivery is exercised against the mocks only — no real FCM call is
    possible. The isolation guard itself is left untouched.
    """

    monkeypatch.setattr(
        fcm_service,
        "settings",
        SimpleNamespace(
            is_local_test=False,
            APP_ENV="production",
            FIREBASE_SERVICE_ACCOUNT_KEY_PATH=None,
        ),
    )


def test_missing_firebase_configuration_is_non_fatal(monkeypatch):

    _allow_mocked_delivery(monkeypatch)

    monkeypatch.delenv(
        "GOOGLE_APPLICATION_CREDENTIALS",
        raising=False,
    )
    monkeypatch.setattr(fcm_service, "_FIREBASE_READY", None)

    result = fcm_service.send_push_notification(
        fids=["token-1"],
        title="Weather",
        message="Rain expected.",
    )

    assert result == []


def test_delivery_returns_invalid_fids(monkeypatch):
    _allow_mocked_delivery(monkeypatch)

    monkeypatch.setattr(
        fcm_service,
        "_initialize_firebase",
        lambda: True,
    )

    response = SimpleNamespace(
        responses=[
            SimpleNamespace(success=True, exception=None),
            SimpleNamespace(
                success=False,
                exception=messaging.UnregisteredError("unregistered"),
            ),
            SimpleNamespace(
                success=False,
                exception=RuntimeError("temporary failure"),
            ),
        ]
    )

    monkeypatch.setattr(
        fcm_service.messaging,
        "send_each_for_multicast",
        lambda payload: response,
    )

    stale = fcm_service.send_push_notification(
        fids=["valid", "stale", "temporary"],
        title="Weather",
        message="Rain expected.",
    )

    assert stale == ["stale"]


def test_batch_delivery_failure_is_swallowed(monkeypatch):

    _allow_mocked_delivery(monkeypatch)

    monkeypatch.setattr(
        fcm_service,
        "_initialize_firebase",
        lambda: True,
    )

    def fail(payload):
        raise RuntimeError("FCM unavailable")

    monkeypatch.setattr(
        fcm_service.messaging,
        "send_each_for_multicast",
        fail,
    )

    stale = fcm_service.send_push_notification(
        fids=["token-1"],
        title="Weather",
        message="Rain expected.",
    )

    assert stale == []


def test_detailed_result_distinguishes_outcomes(monkeypatch):
    _allow_mocked_delivery(monkeypatch)

    monkeypatch.setattr(
        fcm_service,
        "_initialize_firebase",
        lambda: True,
    )

    response = SimpleNamespace(
        responses=[
            SimpleNamespace(success=True, exception=None),
            SimpleNamespace(
                success=False,
                exception=messaging.UnregisteredError("unregistered"),
            ),
            SimpleNamespace(
                success=False,
                exception=RuntimeError("temporary failure"),
            ),
        ]
    )

    monkeypatch.setattr(
        fcm_service.messaging,
        "send_each_for_multicast",
        lambda payload: response,
    )

    result = fcm_service.send_push_notification_detailed(
        fids=["valid", "stale", "temporary"],
        title="Weather",
        message="Rain expected.",
    )

    assert result.accepted_fids == ["valid"]
    assert result.stale_fids == ["stale"]
    assert result.failed_fids == ["temporary"]
    assert result.transport_errors == 0


def test_detailed_result_reports_batch_transport_error(monkeypatch):
    _allow_mocked_delivery(monkeypatch)

    monkeypatch.setattr(
        fcm_service,
        "_initialize_firebase",
        lambda: True,
    )

    def fail(payload):
        raise RuntimeError("FCM unavailable")

    monkeypatch.setattr(
        fcm_service.messaging,
        "send_each_for_multicast",
        fail,
    )

    result = fcm_service.send_push_notification_detailed(
        fids=["token-1"],
        title="Weather",
        message="Rain expected.",
    )

    assert result.accepted_fids == []
    assert result.failed_fids == ["token-1"]
    assert result.transport_errors == 1


def test_detailed_result_reports_unconfigured_firebase(monkeypatch):
    _allow_mocked_delivery(monkeypatch)

    monkeypatch.delenv("GOOGLE_APPLICATION_CREDENTIALS", raising=False)
    monkeypatch.setattr(fcm_service, "_FIREBASE_READY", None)

    result = fcm_service.send_push_notification_detailed(
        fids=["token-1"],
        title="Weather",
        message="Rain expected.",
    )

    assert result.firebase_unavailable is True
    assert result.failed_fids == ["token-1"]


def test_detailed_result_marks_environment_suppression(monkeypatch):
    monkeypatch.setattr(
        fcm_service,
        "settings",
        SimpleNamespace(
            is_local_test=True,
            APP_ENV="test",
            FIREBASE_SERVICE_ACCOUNT_KEY_PATH=None,
        ),
    )

    result = fcm_service.send_push_notification_detailed(
        fids=["token-1"],
        title="Weather",
        message="Rain expected.",
    )

    assert result.suppressed is True
    assert result.accepted_fids == []
    assert result.failed_fids == []
