"""PostgreSQL compatibility tests for email-or-mobile OTP identifiers.

The OTP initiation endpoints (login, forgot-password) accept either a
registered email or mobile number. These tests verify the follow-up
verify/resend steps accept the same identifier and always deliver mail
to the account's registered email address.

Each test runs on a disposable database cloned from the migrated
template (see ``conftest.py``); the persistent acceptance database is
never touched. Email is captured at the mocked provider boundary.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

from sqlalchemy import select

from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
)
from app.modules.identity.repository import UserRepository
from app.modules.identity.tests.test_identity_postgres import (
    AUTH,
    DEFAULT_PASSWORD,
    NEW_PASSWORD,
    _emails,
    _forgot,
    _login,
    _otp_from_email,
    _register,
    _register_and_verify,
    _reset,
    _verify_email,
    _verify_reset,
)


def test_inactive_unverified_account_without_challenge_recovers_via_resend(
    api, pg_session
):
    from app.modules.identity.models import User
    from app.modules.identity.security import hash_password

    email = "recovery@example.com"
    user = User(
        full_name="Recovery Farmer",
        mobile="9000000021",
        email=email,
        password_hash=hash_password(DEFAULT_PASSWORD),
        is_active=False,
        is_email_verified=False,
    )
    pg_session.add(user)
    pg_session.commit()

    assert (
        pg_session.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user.id
            )
        )
        .scalars()
        .all()
        == []
    )

    login = _login(api.client, email, DEFAULT_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["verification_required"] is True
    assert login.json()["data"]["access_token"] == ""

    resent = api.client.post(f"{AUTH}/resend-email-otp", json={"email": email})
    assert resent.status_code == 200, resent.text
    assert resent.json()["data"]["status"] == "sent"

    emails = _emails(api, email, "Verify Your Email")
    assert len(emails) == 1
    otp = _otp_from_email(emails[0])

    assert (
        pg_session.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user.id
            )
        ).scalar_one().is_consumed
        == 0
    )

    verified = _verify_email(api, email, otp)
    assert verified.status_code == 200, verified.text

    pg_session.expire_all()
    users = (
        pg_session.execute(select(User).where(User.email == email))
        .scalars()
        .all()
    )
    assert len(users) == 1
    assert users[0].id == user.id
    assert users[0].is_active is True
    assert users[0].is_email_verified is True

    login = _login(api.client, email, DEFAULT_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["verification_required"] is False
    token = login.json()["data"]["access_token"]
    me = api.client.get(
        f"{AUTH}/me", headers={"Authorization": f"Bearer {token}"}
    )
    assert me.status_code == 200


def test_mobile_identifier_resends_and_verifies_email_otp(api, pg_session):
    _, _, payload = _register(api)
    email, mobile = payload["email"], payload["mobile"]

    user = UserRepository(pg_session).get_by_email(email)
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    challenge.resend_cooldown_until = datetime.now(UTC) - timedelta(
        seconds=1
    )
    pg_session.commit()

    resent = api.client.post(f"{AUTH}/resend-email-otp", json={"email": mobile})
    assert resent.status_code == 200, resent.text
    assert resent.json()["data"]["status"] == "sent"

    # Delivery still targets the registered email, never the mobile.
    emails = _emails(api, email, "Verify Your Email")
    assert len(emails) == 2
    otp = _otp_from_email(emails[-1])

    verified = _verify_email(api, mobile, otp)
    assert verified.status_code == 200, verified.text

    login = _login(api.client, mobile, DEFAULT_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["access_token"]


def test_mobile_identifier_completes_password_reset(api):
    _register_and_verify(api)
    email = "farmer@example.com"
    mobile = "9876543210"

    response = _forgot(api, mobile)
    assert response.status_code == 200
    assert response.json()["data"]["status"] == "sent"

    emails = _emails(api, email, "Password Reset Code")
    assert len(emails) == 1
    otp = _otp_from_email(emails[0])

    verify = _verify_reset(api, mobile, otp)
    assert verify.status_code == 200, verify.text
    reset_token = verify.json()["data"]["reset_authorization"]

    assert _reset(api, reset_token, NEW_PASSWORD).status_code == 200

    login = _login(api.client, mobile, NEW_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["access_token"]
