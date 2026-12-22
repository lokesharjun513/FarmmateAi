"""PostgreSQL regression tests for the P0.7.2 registration/verification flow."""

from __future__ import annotations

import logging
from datetime import UTC, datetime, timedelta

from sqlalchemy import func, select

from app.core.email import EmailError
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
)
from app.modules.identity.models import User
from app.modules.password_reset.models import PasswordResetChallenge
from app.modules.identity.tests.conftest import RecordingEmailService
from app.modules.identity.tests.test_identity_postgres import (
    AUTH,
    DEFAULT_PASSWORD,
    _forgot,
    _login,
    _otp_from_email,
    _register,
    _register_and_verify,
    _register_json,
    _verify_email,
)


class FailingEmailService:
    def send_email(self, *args, **kwargs):
        raise EmailError("provider down")


class CapturingBackgroundTasks:
    def __init__(self):
        self.tasks: list[tuple] = []

    def add_task(self, func, *args, **kwargs):
        self.tasks.append((func, args, kwargs))

    def run(self):
        for func, args, kwargs in self.tasks:
            func(*args, **kwargs)


def test_registration_returns_delivery_metadata_and_requires_verification(
    api, pg_session
):
    _, _, payload = _register(api)
    response = _login(api.client, payload["email"], DEFAULT_PASSWORD)
    assert response.status_code == 200
    data = response.json()["data"]

    assert data["verification_required"] is True
    assert data["access_token"] == ""
    assert data["delivery_channel"] == "email"
    assert data["masked_email"] == "fa****@example.com"

    user = pg_session.execute(
        select(User).where(User.email == payload["email"])
    ).scalar_one()
    assert user.is_active is False
    assert user.is_email_verified is False


def test_registration_response_is_safe_and_has_expected_metadata(api):
    payload = _register_json(email="flow@example.com")
    response = api.client.post(f"{AUTH}/register", json=payload)
    assert response.status_code == 200, response.text
    body = response.json()
    data = body["data"]
    assert data["masked_email"] == "fl**@example.com"
    assert data["delivery_channel"] == "email"
    assert data["delivery_status"] == "accepted"
    assert data["email"] == "flow@example.com"
    assert "password" not in data
    assert "password_hash" not in data


def test_verification_issues_token_that_authenticates_me(api):
    _, otp, payload = _register(api)
    verified = _verify_email(api, payload["email"], otp)
    assert verified.status_code == 200, verified.text
    body = verified.json()
    assert body["message"] == (
        "Email verified successfully. You are now signed in."
    )
    token = body["data"]["access_token"]
    assert token
    assert body["data"]["token_type"] == "bearer"

    me = api.client.get(
        f"{AUTH}/me", headers={"Authorization": f"Bearer {token}"}
    )
    assert me.status_code == 200, me.text
    me_body = me.json()
    assert me_body["success"] is True
    assert me_body["data"]["email"] == payload["email"]
    assert "masked_email" not in me_body["data"]

    login = _login(api.client, payload["email"], DEFAULT_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["verification_required"] is False


def test_unverified_login_never_auto_sends_otp_or_issues_token(api):
    _, _, payload = _register(api)
    sent_count = len(api.sent)

    for identifier in (payload["email"], payload["mobile"]):
        response = _login(api.client, identifier, DEFAULT_PASSWORD)
        assert response.status_code == 200
        data = response.json()["data"]
        assert data["verification_required"] is True
        assert data["access_token"] == ""

    assert len(api.sent) == sent_count
    assert api.client.get(f"{AUTH}/me").status_code == 401


def test_registration_delivery_failure_retains_recoverable_account(
    api, pg_session, monkeypatch
):
    import app.modules.identity.email_verification_service as ev_module

    failing_service = FailingEmailService()
    monkeypatch.setattr(ev_module, "get_email_service", lambda: failing_service)

    payload = _register_json(email="recover@example.com")
    response = api.client.post(f"{AUTH}/register", json=payload)
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["delivery_status"] == "failed"
    assert data["masked_email"] == "re*****@example.com"
    assert len(api.sent) == 0

    user = pg_session.execute(
        select(User).where(User.email == payload["email"])
    ).scalar_one()
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    challenge.resend_cooldown_until = datetime.now(UTC) - timedelta(seconds=1)
    pg_session.commit()

    sent: list[dict] = []
    recording_service = RecordingEmailService(sent)
    monkeypatch.setattr(ev_module, "get_email_service", lambda: recording_service)

    resend = api.client.post(
        f"{AUTH}/resend-email-otp", json={"identifier": payload["mobile"]}
    )
    assert resend.status_code == 200, resend.text
    assert resend.json()["data"]["delivery_status"] == "queued"
    assert len(sent) == 1
    assert sent[0]["to_address"] == payload["email"]

    verified = _verify_email(api, payload["email"], _otp_from_email(sent[0]))
    assert verified.status_code == 200, verified.text
    assert verified.json()["data"]["access_token"]

    user_count = pg_session.execute(
        select(func.count())
        .select_from(User)
        .where(User.email == payload["email"])
    ).scalar_one()
    assert user_count == 1


def test_resend_response_is_identical_for_known_cooldown_and_unknown(
    api, pg_session
):
    _, _, payload = _register(api)
    sent_count = len(api.sent)

    known = api.client.post(
        f"{AUTH}/resend-email-otp", json={"identifier": payload["email"]}
    )
    unknown = api.client.post(
        f"{AUTH}/resend-email-otp", json={"identifier": "nobody@example.com"}
    )
    disabled = api.client.post(
        f"{AUTH}/resend-email-otp", json={"identifier": "not-an-email"}
    )

    assert known.status_code == unknown.status_code == disabled.status_code == 200
    assert known.json()["message"] == unknown.json()["message"]
    assert known.json()["message"] == disabled.json()["message"]
    assert known.json()["data"] == unknown.json()["data"]
    assert known.json()["data"] == disabled.json()["data"]
    assert known.json()["data"]["status"] == "sent"
    assert known.json()["data"]["delivery_channel"] == "email"
    assert known.json()["data"]["delivery_status"] == "queued"
    assert "resend_cooldown_until" not in known.json()["data"]
    assert len(api.sent) == sent_count


def test_forgot_password_response_is_identical_during_cooldown(api):
    payload = _register_and_verify(api)
    sent_count = len(api.sent)

    first = _forgot(api, payload["email"])
    cooling_down = _forgot(api, payload["email"])
    unknown = _forgot(api, "nobody@example.com")

    assert first.status_code == cooling_down.status_code == unknown.status_code == 200
    assert first.json()["message"] == cooling_down.json()["message"]
    assert first.json()["message"] == unknown.json()["message"]
    assert first.json()["data"] == cooling_down.json()["data"]
    assert first.json()["data"] == unknown.json()["data"]
    assert "resend_cooldown_until" not in cooling_down.json()["data"]
    assert len(api.sent) == sent_count + 1


def test_forgot_password_background_delivery_uses_committed_challenge_after_session_closed(
    api, pg_session_factory, monkeypatch
):
    import app.modules.password_reset.service as pr_module

    payload = _register_and_verify(api)
    email = payload["email"]
    sent: list[dict] = []
    monkeypatch.setattr(
        pr_module,
        "get_email_service",
        lambda: RecordingEmailService(sent),
    )
    tasks = CapturingBackgroundTasks()

    db = pg_session_factory()
    try:
        result = pr_module.forgot_password(
            payload["mobile"],
            db,
            background_tasks=tasks,
        )
    finally:
        db.close()

    assert result["delivery_status"] == "queued"
    assert len(tasks.tasks) == 1
    assert sent == []

    with pg_session_factory() as check_db:
        user = check_db.execute(select(User).where(User.email == email)).scalar_one()
        challenge = check_db.execute(
            select(PasswordResetChallenge).where(
                PasswordResetChallenge.user_id == str(user.id)
            )
        ).scalar_one()
        assert challenge.is_consumed == 0
        assert challenge.is_revoked == 0
        assert challenge.resend_cooldown_until is not None

    tasks.run()
    assert len(sent) == 1
    assert sent[0]["to_address"] == email


def test_resend_email_background_delivery_uses_registered_email_after_session_closed(
    api, pg_session_factory, monkeypatch
):
    import app.modules.identity.email_verification_service as ev_module

    _, _, payload = _register(api)
    email, mobile = payload["email"], payload["mobile"]
    with pg_session_factory() as setup_db:
        user = setup_db.execute(select(User).where(User.email == email)).scalar_one()
        challenge = setup_db.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user.id
            )
        ).scalar_one()
        challenge.resend_cooldown_until = datetime.now(UTC) - timedelta(seconds=1)
        setup_db.commit()

    sent: list[dict] = []
    monkeypatch.setattr(
        ev_module,
        "get_email_service",
        lambda: RecordingEmailService(sent),
    )
    tasks = CapturingBackgroundTasks()
    db = pg_session_factory()
    try:
        result = ev_module.resend_email_otp(
            mobile,
            db,
            background_tasks=tasks,
        )
    finally:
        db.close()

    assert result["delivery_status"] == "queued"
    assert len(tasks.tasks) == 1
    assert sent == []

    tasks.run()
    assert len(sent) == 1
    assert sent[0]["to_address"] == email
    verified = _verify_email(api, mobile, _otp_from_email(sent[0]))
    assert verified.status_code == 200, verified.text
    assert verified.json()["data"]["access_token"]


def test_background_delivery_failure_log_has_no_sensitive_values(
    api, pg_session_factory, monkeypatch, caplog
):
    import app.modules.password_reset.service as pr_module

    payload = _register_and_verify(api)
    email, mobile = payload["email"], payload["mobile"]

    class LeakyFailureEmailService:
        def send_email(self, to_address, subject, html_content, text_content):
            raise EmailError(
                f"rejected {to_address} mobile={mobile} body={text_content}"
            )

    monkeypatch.setattr(
        pr_module,
        "get_email_service",
        lambda: LeakyFailureEmailService(),
    )
    tasks = CapturingBackgroundTasks()
    db = pg_session_factory()
    try:
        pr_module.forgot_password(mobile, db, background_tasks=tasks)
    finally:
        db.close()

    with caplog.at_level(logging.ERROR):
        tasks.run()

    assert "Scheduled password reset email delivery failed (EmailError)." in caplog.text
    assert email not in caplog.text
    assert mobile not in caplog.text
    assert "password reset code" not in caplog.text.lower()
    assert "rejected" not in caplog.text
