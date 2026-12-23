"""Refresh-token lifecycle: issue, rotation, reuse detection, revocation."""

from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.database.session import get_db
from app.main import app
from app.modules.identity.email_verification_repository import (
    EmailVerificationChallengeRepository,
)
from app.modules.identity.models import User
from app.modules.identity.refresh_models import RefreshToken
from app.modules.identity.refresh_service import (
    cleanup_refresh_tokens,
    count_expired_refresh_tokens,
)
from app.modules.identity.security import hash_password


BASE_URL = "/api/v1/auth"
PASSWORD = "FarmMateTest@2026"


def create_verified_user(db, *, email=None, mobile=None):
    user = User(
        id=uuid4(),
        full_name="Refresh Tester",
        mobile=mobile or ("9" + uuid4().hex[:9]),
        email=email or f"refresh-{uuid4().hex[:8]}@example.com",
        password_hash=hash_password(PASSWORD),
        is_active=True,
        is_email_verified=True,
        email_verified_at=datetime.now(UTC),
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


@pytest.fixture
def client(db):
    def override_db():
        yield db

    app.dependency_overrides[get_db] = override_db
    test_client = TestClient(app)
    yield test_client
    app.dependency_overrides.clear()


def login(client, user):
    response = client.post(
        f"{BASE_URL}/login",
        json={"identifier": user.email, "password": PASSWORD},
    )
    assert response.status_code == 200, response.text
    return response.json()["data"]


def refresh(client, token):
    return client.post(
        f"{BASE_URL}/refresh",
        json={"refresh_token": token},
    )


# ============================================================
# ISSUE
# ============================================================


def test_login_issues_access_and_refresh_tokens(client, db):
    user = create_verified_user(db)

    data = login(client, user)

    assert data["access_token"]
    assert data["refresh_token"]
    assert data["expires_in"] == 30 * 60

    stored = db.query(RefreshToken).one()
    # Only the hash is persisted - never the raw token.
    assert stored.token_hash != data["refresh_token"]
    assert len(stored.token_hash) == 64


# ============================================================
# ROTATION
# ============================================================


def test_refresh_rotates_and_old_token_becomes_reusable_once(client, db):
    user = create_verified_user(db)
    first = login(client, user)["refresh_token"]

    response = refresh(client, first)

    assert response.status_code == 200, response.text
    rotated = response.json()["data"]
    assert rotated["access_token"]
    assert rotated["refresh_token"] != first

    # The rotated pair keeps working.
    second = refresh(client, rotated["refresh_token"])
    assert second.status_code == 200

    # Replaying the already-used token is rejected and revokes the family,
    # killing the token that was rotated from it.
    replay = refresh(client, first)
    assert replay.status_code == 401

    after_family_revocation = refresh(
        client, second.json()["data"]["refresh_token"]
    )
    assert after_family_revocation.status_code == 401


def test_expired_refresh_token_is_rejected(client, db):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]

    row = db.query(RefreshToken).one()
    row.expires_at = datetime.now(UTC) - timedelta(minutes=1)
    db.commit()

    assert refresh(client, token).status_code == 401


def test_unknown_refresh_token_is_rejected(client):
    assert refresh(client, "x" * 64).status_code == 401


def test_suspended_user_cannot_refresh(client, db):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]

    user.is_suspended = True
    db.commit()

    assert refresh(client, token).status_code == 401


# ============================================================
# LOGOUT
# ============================================================


def test_logout_revokes_refresh_token(client, db):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]

    response = client.post(
        f"{BASE_URL}/logout",
        json={"refresh_token": token},
    )
    assert response.status_code == 200

    assert refresh(client, token).status_code == 401

    # Logout is idempotent.
    assert (
        client.post(f"{BASE_URL}/logout", json={"refresh_token": token}).status_code
        == 200
    )


# ============================================================
# ACCESS TOKEN SEMANTICS ARE UNCHANGED
# ============================================================


def test_refresh_token_is_not_accepted_as_access_token(client, db):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]

    response = client.get(
        f"{BASE_URL}/me",
        headers={"Authorization": f"Bearer {token}"},
    )

    assert response.status_code == 401


# ============================================================
# EMAIL VERIFICATION SESSION
# ============================================================


def test_verify_email_otp_returns_complete_session(client, db):
    user = User(
        id=uuid4(),
        full_name="Unverified Farmer",
        mobile="9" + uuid4().hex[:9],
        email=f"pending-{uuid4().hex[:8]}@example.com",
        password_hash=hash_password(PASSWORD),
        is_active=False,
        is_email_verified=False,
    )
    db.add(user)
    db.commit()

    EmailVerificationChallengeRepository(db).create_challenge(
        str(user.id), "123456"
    )

    response = client.post(
        f"{BASE_URL}/verify-email-otp",
        json={"identifier": user.email, "otp": "123456"},
    )

    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["access_token"]
    assert data["refresh_token"]
    assert data["expires_in"] == 30 * 60

    refreshed = client.post(
        f"{BASE_URL}/refresh",
        json={"refresh_token": data["refresh_token"]},
    )
    assert refreshed.status_code == 200


# ============================================================
# ERROR CODES / FAMILY REVOCATION / CLEANUP
# ============================================================


def test_refresh_rejection_exposes_a_stable_auth_code(client, db):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]

    unknown = refresh(client, "y" * 64)
    assert unknown.status_code == 401
    assert unknown.json()["code"] == "refresh_token_invalid"

    assert refresh(client, token).status_code == 200
    replay = refresh(client, token)
    assert replay.status_code == 401
    assert replay.json()["code"] == "refresh_token_revoked"


def test_replay_revokes_the_family_even_though_the_endpoint_returns_401(
    client, db
):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]
    rotated = refresh(client, token).json()["data"]["refresh_token"]

    assert refresh(client, token).status_code == 401

    db.expire_all()
    family = db.query(RefreshToken).filter(RefreshToken.user_id == user.id).all()
    assert family, "expected stored tokens"
    assert all(row.revoked_at is not None for row in family)
    assert refresh(client, rotated).status_code == 401


def test_expired_token_code(client, db):
    user = create_verified_user(db)
    token = login(client, user)["refresh_token"]

    row = db.query(RefreshToken).one()
    row.expires_at = datetime.now(UTC) - timedelta(minutes=1)
    db.commit()

    response = refresh(client, token)
    assert response.status_code == 401
    assert response.json()["code"] == "refresh_token_expired"


def test_cleanup_removes_only_long_expired_rows(db):
    user = create_verified_user(db)
    db.add_all(
        [
            RefreshToken(
                user_id=user.id,
                token_hash="a" * 64,
                family_id=uuid4(),
                expires_at=datetime.now(UTC) - timedelta(days=30),
            ),
            RefreshToken(
                user_id=user.id,
                token_hash="b" * 64,
                family_id=uuid4(),
                expires_at=datetime.now(UTC) + timedelta(days=1),
            ),
        ]
    )
    db.commit()

    assert count_expired_refresh_tokens(db) == 1
    assert cleanup_refresh_tokens(db) == 1

    remaining = db.query(RefreshToken).all()
    assert len(remaining) == 1
    assert remaining[0].token_hash == "b" * 64
