"""PostgreSQL regression tests for identifier/destination resolution (P0.7.1).

Each test uses a disposable database cloned from the migrated template and
mocks only the external email delivery boundary via the shared ``api``
fixture (captured outgoing messages).
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

from sqlalchemy import select

from app.core.email import EmailError
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
)
from app.modules.identity.models import User
from app.modules.identity.repository import UserRepository
from app.modules.identity.security import hash_password
from app.modules.identity.tests.test_identity_postgres import (
    AUTH,
    DEFAULT_PASSWORD,
    NEW_PASSWORD,
    _forgot,
    _login,
    _otp_from_email,
    _register,
    _register_and_verify,
    _reset,
    _verify_email,
    _verify_reset,
)


def test_mobile_login_returns_masked_registered_email(api):
    _, _, payload = _register(api)
    email, mobile = payload["email"], payload["mobile"]

    response = _login(api.client, mobile, DEFAULT_PASSWORD)
    assert response.status_code == 200, response.text
    data = response.json()["data"]

    assert data["verification_required"] is True
    assert data["access_token"] == ""
    assert data["delivery_channel"] == "email"
    assert data["masked_email"] == "fa****@example.com"
    assert mobile not in data["masked_email"]
    assert "@" in data["masked_email"]
    assert email not in data["masked_email"]


def test_email_login_returns_masked_registered_email(api):
    _, _, payload = _register(api)

    response = _login(api.client, payload["email"].upper(), DEFAULT_PASSWORD)
    assert response.status_code == 200, response.text
    data = response.json()["data"]

    assert data["verification_required"] is True
    assert data["access_token"] == ""
    assert data["delivery_channel"] == "email"
    assert data["masked_email"] == "fa****@example.com"


def test_unverified_login_never_issues_access_token(api):
    _, _, payload = _register(api)

    for identifier in (payload["email"], payload["mobile"]):
        response = _login(api.client, identifier, DEFAULT_PASSWORD)
        assert response.status_code == 200
        data = response.json()["data"]
        assert data["verification_required"] is True
        assert data["access_token"] == ""

    me = api.client.get(f"{AUTH}/me")
    assert me.status_code == 401


def test_resend_with_mobile_uses_registered_email_and_ignores_client_email(
    api, pg_session
):
    _, _, payload = _register(api)
    email, mobile = payload["email"], payload["mobile"]
    attacker = "attacker@evil.example"

    user = UserRepository(pg_session).get_by_email(email)
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    challenge.resend_cooldown_until = datetime.now(UTC) - timedelta(seconds=1)
    pg_session.commit()

    sent_count = len(api.sent)
    response = api.client.post(
        f"{AUTH}/resend-email-otp",
        json={"identifier": mobile, "email": attacker},
    )
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["status"] == "sent"
    assert data["delivery_channel"] == "email"
    assert data["delivery_status"] == "queued"

    new_messages = api.sent[sent_count:]
    assert len(new_messages) == 1
    assert new_messages[0]["to_address"] == email
    assert all(message["to_address"] != attacker for message in api.sent)

    otp = _otp_from_email(new_messages[0])
    # Verification uses the original mobile identifier.
    verified = _verify_email(api, mobile, otp)
    assert verified.status_code == 200, verified.text

    login = _login(api.client, mobile, DEFAULT_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["verification_required"] is False
    assert login.json()["data"]["access_token"]


def test_forgot_password_mobile_targets_registered_email_and_is_enumeration_safe(
    api,
):
    payload = _register_and_verify(api)
    email, mobile = payload["email"], payload["mobile"]
    attacker = "attacker@evil.example"

    sent_count = len(api.sent)
    response = _forgot_payload(
        api,
        {"identifier": mobile, "email": attacker},
    )
    assert response.status_code == 200, response.text
    body = response.json()
    data = body["data"]
    assert data["status"] == "sent"
    assert data["delivery_channel"] == "email"
    assert data["delivery_status"] == "queued"
    assert "masked_email" not in data
    assert "email" not in data
    assert "registered email" in body["message"].lower()

    new_messages = api.sent[sent_count:]
    assert len(new_messages) == 1
    assert new_messages[0]["to_address"] == email
    assert all(message["to_address"] != attacker for message in api.sent)

    otp = _otp_from_email(new_messages[0])
    verify = _verify_reset(api, mobile, otp)
    assert verify.status_code == 200, verify.text
    reset_token = verify.json()["data"]["reset_authorization"]
    assert _reset(api, reset_token, NEW_PASSWORD).status_code == 200

    # Unknown identifier returns the same generic message/status and sends
    # no email and exposes no address metadata.
    sent_before_unknown = len(api.sent)
    unknown = _forgot(api, "nobody@example.com")
    assert unknown.status_code == 200
    unknown_body = unknown.json()
    assert unknown_body["message"] == body["message"]
    assert unknown_body["data"]["status"] == body["data"]["status"]
    assert "masked_email" not in unknown_body["data"]
    assert "email" not in unknown_body["data"]
    assert len(api.sent) == sent_before_unknown


def test_forgot_password_email_flow_remains_functional(api):
    payload = _register_and_verify(api)
    email = payload["email"]

    sent_count = len(api.sent)
    response = _forgot(api, email)
    assert response.status_code == 200
    assert response.json()["data"]["delivery_status"] == "queued"
    new_messages = api.sent[sent_count:]
    assert len(new_messages) == 1
    assert new_messages[0]["to_address"] == email

    otp = _otp_from_email(new_messages[0])
    verify = _verify_reset(api, email, otp)
    assert verify.status_code == 200, verify.text
    assert _reset(
        api, verify.json()["data"]["reset_authorization"], NEW_PASSWORD
    ).status_code == 200


class FailingEmailService:
    def send_email(self, *args, **kwargs):
        raise EmailError("provider down")


def test_email_delivery_failure_is_not_exposed_for_forgot_password(
    api, monkeypatch
):
    import app.modules.identity.email_verification_service as ev_module
    import app.modules.password_reset.service as pr_module

    payload = _register_and_verify(api)
    failing_service = FailingEmailService()
    monkeypatch.setattr(ev_module, "get_email_service", lambda: failing_service)
    monkeypatch.setattr(pr_module, "get_email_service", lambda: failing_service)

    sent_count = len(api.sent)
    response = _forgot(api, payload["mobile"])
    assert response.status_code == 200
    data = response.json()["data"]
    assert data["status"] == "sent"
    # A per-email failure must not be observable for a known identifier.
    assert data["delivery_status"] == "queued"
    assert "masked_email" not in data
    assert len(api.sent) == sent_count

    unknown = _forgot(api, "nobody@example.com")
    assert unknown.status_code == 200
    assert unknown.json()["message"] == response.json()["message"]
    assert unknown.json()["data"] == data


def test_email_verification_resend_failure_is_not_exposed(
    api, pg_session, monkeypatch
):
    import app.modules.identity.email_verification_service as ev_module
    import app.modules.password_reset.service as pr_module

    _, _, payload = _register(api)
    email = payload["email"]
    user = UserRepository(pg_session).get_by_email(email)
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    challenge.resend_cooldown_until = datetime.now(UTC) - timedelta(seconds=1)
    pg_session.commit()

    failing_service = FailingEmailService()
    monkeypatch.setattr(ev_module, "get_email_service", lambda: failing_service)
    monkeypatch.setattr(pr_module, "get_email_service", lambda: failing_service)
    response = api.client.post(
        f"{AUTH}/resend-email-otp", json={"identifier": payload["mobile"]}
    )
    assert response.status_code == 200
    data = response.json()["data"]
    assert data["status"] == "sent"
    assert data["delivery_status"] == "queued"

    unknown = api.client.post(
        f"{AUTH}/resend-email-otp", json={"identifier": "nobody@example.com"}
    )
    assert unknown.status_code == 200
    assert unknown.json()["message"] == response.json()["message"]
    assert unknown.json()["data"] == data


def test_disabled_email_provider_is_reported_identically_for_all_identifiers(
    api_client_disabled_email, pg_session
):
    user = User(
        full_name="Disabled Provider Farmer",
        mobile="9000000099",
        email="disabled-provider@example.com",
        password_hash=hash_password(DEFAULT_PASSWORD),
        is_active=True,
        is_email_verified=True,
    )
    pg_session.add(user)
    pg_session.commit()

    response = api_client_disabled_email.post(
        f"{AUTH}/forgot-password",
        json={"identifier": "9000000099"},
    )
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["status"] == "sent"
    assert data["delivery_status"] == "disabled"
    assert "masked_email" not in data

    unknown = api_client_disabled_email.post(
        f"{AUTH}/forgot-password",
        json={"identifier": "nobody@example.com"},
    )
    assert unknown.status_code == 200
    assert unknown.json()["message"] == response.json()["message"]
    assert unknown.json()["data"] == data


def _forgot_payload(api, payload: dict):
    return api.client.post(f"{AUTH}/forgot-password", json=payload)
