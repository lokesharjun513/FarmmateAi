"""End-to-end password reset flow tests.

These exercise the public HTTP API (/api/v1/auth/...) against an
in-memory SQLite database with all email delivery mocked/disabled.
The global EMAIL_PROVIDER is forced to "disabled" in the pytest
environment, so no external email can be sent from these tests.
"""

from datetime import datetime, timedelta, timezone
from unittest.mock import MagicMock
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.core.email import EmailError
from app.database.session import get_db
from app.main import app
from app.modules.identity.models import User
from app.modules.identity.security import hash_password
from app.modules.password_reset.models import PasswordResetChallenge, hash_otp
from app.modules.password_reset.repository import PasswordResetChallengeRepository

BASE_URL = "/api/v1/auth"
CORRECT_OTP = "123456"


# ============================================================
# Helpers
# ============================================================


def create_user(db, *, email="test@example.com", password="OldPass123!", active=True):
    user = User(
        id=uuid4(),
        full_name="Flow Tester",
        mobile="9876500001",
        email=email,
        password_hash=hash_password(password),
        is_active=active,
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


@pytest.fixture
def client(db, monkeypatch):
    def override_db():
        yield db

    app.dependency_overrides[get_db] = override_db
    # Deterministic OTP so tests can verify without reading the hash.
    monkeypatch.setattr(
        "app.modules.password_reset.service.generate_otp",
        lambda: CORRECT_OTP,
    )
    test_client = TestClient(app)
    yield test_client
    app.dependency_overrides.clear()


def request_reset(client, email):
    return client.post(
        f"{BASE_URL}/forgot-password", json={"identifier": email}
    )


def verify_otp(client, email, otp=CORRECT_OTP):
    return client.post(
        f"{BASE_URL}/verify-reset-otp",
        json={"email": email, "otp": otp},
    )


def reset_password(client, token, new_password):
    return client.post(
        f"{BASE_URL}/reset-password",
        json={"reset_token": token, "new_password": new_password},
    )


# ============================================================
# Forgot password
# ============================================================


def test_forgot_password_known_account_returns_sent(client, db):
    user = create_user(db)

    response = request_reset(client, user.email)

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["status"] == "sent"
    assert "reset code will be sent" in body["message"]

    challenge = PasswordResetChallengeRepository(db).get_active_challenge(str(user.id))
    assert challenge is not None
    assert challenge.resend_cooldown_until is not None


def test_forgot_password_unknown_account_is_enumeration_safe(client):
    response = request_reset(client, "nobody@example.com")

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["status"] == "sent"
    assert "reset code will be sent" in body["message"]


def test_forgot_password_unknown_and_known_return_identical_messages(client, db):
    user = create_user(db)

    known = request_reset(client, user.email).json()
    unknown = request_reset(client, "nobody@example.com").json()

    assert known["message"] == unknown["message"]
    assert known["data"]["status"] == unknown["data"]["status"]


def test_forgot_password_inactive_account_returns_generic(client, db):
    user = create_user(db, active=False)

    response = request_reset(client, user.email)

    assert response.status_code == 200
    assert response.json()["data"]["status"] == "sent"


def test_forgot_password_resend_cooldown_is_not_exposed(client, db):
    user = create_user(db)

    first = request_reset(client, user.email)
    second = request_reset(client, user.email)

    assert first.json()["data"]["status"] == "sent"
    assert second.status_code == 200
    assert second.json()["message"] == first.json()["message"]
    assert second.json()["data"] == first.json()["data"]
    assert "resend_cooldown_until" not in second.json()["data"]


def test_forgot_password_after_cooldown_can_resend(client, db, monkeypatch):
    user = create_user(db)
    # Zero the cooldown so a second request is immediately allowed.
    monkeypatch.setattr(
        "app.modules.password_reset.repository.RESEND_COOLDOWN_SECONDS",
        0,
    )

    first = request_reset(client, user.email)
    second = request_reset(client, user.email)

    assert first.json()["data"]["status"] == "sent"
    assert second.json()["data"]["status"] == "sent"


def test_email_delivery_failure_returns_sent_and_challenge_remains(client, db, monkeypatch):
    user = create_user(db)
    monkeypatch.setattr(
        "app.modules.password_reset.service.send_password_reset_otp",
        MagicMock(side_effect=EmailError("provider down")),
    )

    response = request_reset(client, user.email)

    # Public contract unchanged: user still sees the generic sent message.
    assert response.status_code == 200
    assert response.json()["data"]["status"] == "sent"

    # The OTP challenge still exists so a later successful delivery can
    # still be used; the user is not permanently locked out.
    challenge = PasswordResetChallengeRepository(db).get_active_challenge(str(user.id))
    assert challenge is not None
    assert verify_otp(client, user.email).status_code == 200


# ============================================================
# Verify OTP
# ============================================================


def test_verify_correct_otp_returns_reset_authorization(client, db):
    user = create_user(db)
    request_reset(client, user.email)

    response = verify_otp(client, user.email)

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["reset_authorization"]
    assert body["data"]["expires_at"]


def test_verify_wrong_otp_rejected(client, db):
    user = create_user(db)
    request_reset(client, user.email)

    response = verify_otp(client, user.email, otp="999999")

    assert response.status_code == 400
    assert response.json()["detail"] == "Invalid or expired verification code."
    assert response.json()["code"] == "otp_incorrect"


def test_verify_after_max_attempts_consumes_challenge(client, db):
    user = create_user(db)
    request_reset(client, user.email)

    codes = []
    for _ in range(5):
        response = verify_otp(client, user.email, otp="999999")
        assert response.status_code == 400
        codes.append(response.json()["code"])

    assert "otp_max_attempts" in codes
    assert codes[-1] == "otp_max_attempts"

    # Even the correct OTP is now rejected: challenge consumed.
    response = verify_otp(client, user.email)
    assert response.status_code == 400
    assert response.json()["code"] == "otp_not_requested"


def test_increment_attempts_is_capped_atomically(db):
    """The attempt counter can never exceed max_attempts."""
    user = create_user(db, email="cap@example.com", password="OldPass123!")
    challenge = PasswordResetChallenge(
        user_id=str(user.id),
        otp_hash=hash_otp(CORRECT_OTP),
        expires_at=datetime.now(timezone.utc) + timedelta(minutes=5),
    )
    db.add(challenge)
    db.commit()
    db.refresh(challenge)

    repository = PasswordResetChallengeRepository(db)
    results = [
        repository.increment_attempts(challenge.id) for _ in range(6)
    ]

    assert results[: challenge.max_attempts] == list(
        range(1, challenge.max_attempts + 1)
    )
    assert results[challenge.max_attempts] is None


def test_verify_expired_otp_rejected_and_consumed(client, db):
    user = create_user(db)
    # Insert a directly-expired challenge.
    db.add(
        PasswordResetChallenge(
            user_id=str(user.id),
            otp_hash=hash_otp(CORRECT_OTP),
            expires_at=datetime.now(timezone.utc) - timedelta(minutes=1),
        )
    )
    db.commit()

    response = verify_otp(client, user.email)
    assert response.status_code == 400
    assert response.json()["code"] == "otp_expired"

    challenge = PasswordResetChallengeRepository(db).get_active_challenge(str(user.id))
    assert challenge is None


def test_verify_otp_single_use(client, db):
    user = create_user(db)
    request_reset(client, user.email)

    assert verify_otp(client, user.email).status_code == 200
    # Reusing the same OTP must fail: the challenge was consumed.
    assert verify_otp(client, user.email).status_code == 400


def test_verify_unknown_account_rejected_generically(client):
    response = verify_otp(client, "nobody@example.com")

    assert response.status_code == 400
    assert response.json()["detail"] == "Invalid or expired verification code."
    assert response.json()["code"] == "otp_not_requested"


# ============================================================
# Complete reset flow
# ============================================================


def test_complete_reset_flow_allows_login_with_new_password(client, db):
    user = create_user(db)

    request_reset(client, user.email)
    verify = verify_otp(client, user.email)
    token = verify.json()["data"]["reset_authorization"]

    response = reset_password(client, token, "NewPass456!")

    assert response.status_code == 200
    assert response.json()["success"] is True

    # New password works.
    login = client.post(
        f"{BASE_URL}/login",
        json={"identifier": user.email, "password": "NewPass456!"},
    )
    assert login.status_code == 200
    assert login.json()["data"]["access_token"]

    # Old password rejected.
    old_login = client.post(
        f"{BASE_URL}/login",
        json={"identifier": user.email, "password": "OldPass123!"},
    )
    assert old_login.status_code == 401


def test_reset_password_with_invalid_token_rejected(client):
    response = reset_password(client, "not-a-token", "NewPass456!")

    assert response.status_code == 400
    assert response.json()["detail"] == "Invalid or expired reset authorization."
    assert response.json()["code"] == "reset_authorization_invalid"


def test_reset_password_short_password_rejected(client, db):
    user = create_user(db)
    request_reset(client, user.email)
    token = verify_otp(client, user.email).json()["data"]["reset_authorization"]

    response = reset_password(client, token, "short")

    assert response.status_code == 422


def test_password_reset_invalidates_old_jwt(client, db):
    """Old JWT access token is rejected after password reset."""
    user = create_user(db, active=True)
    user.is_email_verified = True
    db.commit()

    # Log in to get an access token
    login = client.post(
        f"{BASE_URL}/login",
        json={"identifier": user.email, "password": "OldPass123!"},
    )
    assert login.status_code == 200
    old_token = login.json()["data"]["access_token"]

    # Request password reset
    request_reset(client, user.email)
    verify = verify_otp(client, user.email)
    reset_token = verify.json()["data"]["reset_authorization"]

    # Reset password
    reset_response = reset_password(client, reset_token, "NewPass456!")
    assert reset_response.status_code == 200

    # Old JWT should be rejected by /auth/me (GET endpoint)
    me_response = client.get(
        f"{BASE_URL}/me",
        headers={"Authorization": f"Bearer {old_token}"},
    )
    assert me_response.status_code == 401

    # New password works for login
    new_login = client.post(
        f"{BASE_URL}/login",
        json={"identifier": user.email, "password": "NewPass456!"},
    )
    assert new_login.status_code == 200
    assert new_login.json()["data"]["access_token"]


def test_reset_revokes_outstanding_challenges(client, db):
    user = create_user(db)
    request_reset(client, user.email)
    token = verify_otp(client, user.email).json()["data"]["reset_authorization"]

    reset_password(client, token, "NewPass456!")

    # No active challenge remains after a completed reset.
    challenge = PasswordResetChallengeRepository(db).get_active_challenge(str(user.id))
    assert challenge is None
