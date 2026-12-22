from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.core.auth import get_current_user
from app.database.session import get_db

from app.modules.identity.models import User


BASE_URL = "/api/v1/auth"


# ============================================================
# HELPERS
# ============================================================


def create_user(
    db,
    *,
    full_name="Test Farmer",
    mobile="9876543210",
    email="test@example.com",
    password_hash="hashed-password",
    is_active=True,
):

    user = User(
        id=uuid4(),
        full_name=full_name,
        mobile=mobile,
        email=email,
        password_hash=password_hash,
        is_active=is_active,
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

    client = TestClient(app)

    yield client

    app.dependency_overrides.clear()


@pytest.fixture
def authenticated_client(db):

    user = create_user(
        db,
        password_hash="unused",
    )

    def override_db():
        yield db

    def override_current_user():
        return user

    app.dependency_overrides[get_db] = override_db

    app.dependency_overrides[
        get_current_user
    ] = override_current_user

    client = TestClient(app)

    yield client, user

    app.dependency_overrides.clear()


# ============================================================
# REGISTER
# ============================================================


def test_register(client):

    response = client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    assert response.status_code == 200

    body = response.json()

    assert body["success"] is True
    assert body["message"] == (
        "Account created. Please verify your email to activate your account."
    )

    assert body["data"]["full_name"] == "Test Farmer"
    assert body["data"]["mobile"] == "9876543210"
    assert body["data"]["email"] == "test@example.com"
    assert body["data"]["is_active"] is False
    assert body["data"]["is_email_verified"] is False

    assert "password" not in body["data"]
    assert "password_hash" not in body["data"]


def test_register_duplicate_email(client):

    first = client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "First User",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    assert first.status_code == 200

    second = client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Second User",
            "mobile": "9999999999",
            "email": "TEST@EXAMPLE.COM",
            "password": "password123",
        },
    )

    assert second.status_code == 409


def test_register_duplicate_mobile(client):

    first = client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "First User",
            "mobile": "9876543210",
            "email": "first@example.com",
            "password": "password123",
        },
    )

    assert first.status_code == 200

    second = client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Second User",
            "mobile": "9876543210",
            "email": "second@example.com",
            "password": "password123",
        },
    )

    assert second.status_code == 409


def test_register_invalid_request(client):

    response = client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "A",
            "mobile": "123",
            "email": "invalid",
            "password": "123",
        },
    )

    assert response.status_code == 422


# ============================================================
# LOGIN
# ============================================================


def test_login_with_email_requires_verification(client):

    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "test@example.com",
            "password": "password123",
        },
    )

    assert response.status_code == 200

    body = response.json()

    assert body["success"] is True
    assert body["data"]["verification_required"] is True
    assert body["data"]["access_token"] == ""


def test_login_with_mobile_requires_verification(client):

    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "9876543210",
            "password": "password123",
        },
    )

    assert response.status_code == 200

    body = response.json()

    assert body["data"]["verification_required"] is True
    assert body["data"]["access_token"] == ""


def test_login_verified_user_with_email(client, db):

    # Register a user
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    # Manually verify the user in the database (simulating completed
    # email verification flow)
    from app.modules.identity.repository import UserRepository

    repo = UserRepository(db)
    user = repo.get_by_email("test@example.com")
    user.is_email_verified = True
    user.is_active = True
    db.commit()

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "test@example.com",
            "password": "password123",
        },
    )

    assert response.status_code == 200

    body = response.json()

    assert body["success"] is True
    assert body["message"] == "Login successful."
    assert body["data"]["access_token"]
    assert body["data"]["token_type"] == "bearer"
    assert body["data"]["verification_required"] is False


def test_login_verified_user_with_mobile(client, db):

    # Register a user
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    # Manually verify the user in the database
    from app.modules.identity.repository import UserRepository

    repo = UserRepository(db)
    user = repo.get_by_email("test@example.com")
    user.is_email_verified = True
    user.is_active = True
    db.commit()

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "9876543210",
            "password": "password123",
        },
    )

    assert response.status_code == 200

    body = response.json()

    assert body["success"] is True
    assert body["message"] == "Login successful."
    assert body["data"]["access_token"]
    assert body["data"]["token_type"] == "bearer"
    assert body["data"]["verification_required"] is False


def test_verify_email_otp_failure_codes(client, db, monkeypatch):
    monkeypatch.setattr(
        "app.modules.identity.email_verification_service.generate_otp",
        lambda: "123456",
    )
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    wrong = client.post(
        f"{BASE_URL}/verify-email-otp",
        json={"email": "test@example.com", "otp": "000000"},
    )
    assert wrong.status_code == 400
    assert wrong.json()["detail"] == "Invalid or expired verification code."
    assert wrong.json()["code"] == "otp_incorrect"

    unknown = client.post(
        f"{BASE_URL}/verify-email-otp",
        json={"email": "nobody@example.com", "otp": "123456"},
    )
    assert unknown.status_code == 400
    assert unknown.json()["detail"] == "Invalid or expired verification code."
    assert unknown.json()["code"] == "otp_not_requested"


def test_verify_email_otp_endpoint(client, db, monkeypatch):
    """Test verify-email-otp endpoint via API."""

    # Monkeypatch generate_otp to return a known value BEFORE registration
    monkeypatch.setattr(
        "app.modules.identity.email_verification_service.generate_otp",
        lambda: "123456",
    )

    # Register a user (inactive, unverified)
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    # Verify the OTP
    response = client.post(
        f"{BASE_URL}/verify-email-otp",
        json={"email": "test@example.com", "otp": "123456"},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["message"] == (
        "Email verified successfully. You are now signed in."
    )
    assert body["data"]["user_id"] is not None
    assert body["data"]["email"] == "test@example.com"
    assert body["data"]["access_token"]
    assert body["data"]["token_type"] == "bearer"

    # Verify the user is now active
    from app.modules.identity.repository import UserRepository

    repo = UserRepository(db)
    user = repo.get_by_email("test@example.com")
    assert user.is_active is True
    assert user.is_email_verified is True


def test_resend_email_otp_endpoint(client, db, monkeypatch):
    """Test resend-email-otp endpoint via API."""

    # Register a user
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    # Activate the user but keep email unverified so resend cooldown applies
    from app.modules.identity.repository import UserRepository

    repo = UserRepository(db)
    user = repo.get_by_email("test@example.com")
    user.is_active = True
    db.commit()

    # Monkeypatch generate_otp to return a known value
    monkeypatch.setattr(
        "app.modules.identity.email_verification_service.generate_otp",
        lambda: "123456",
    )

    # Set resend_cooldown_until to the past so resend will work
    from app.modules.identity.email_verification_repository import (
        EmailVerificationChallengeRepository,
    )

    challenge = EmailVerificationChallengeRepository(db).get_active_challenge(
        str(user.id)
    )
    if challenge:
        challenge.resend_cooldown_until = datetime.now(timezone.utc) - timedelta(
            seconds=1
        )
        db.commit()

    # First resend should succeed
    response = client.post(
        f"{BASE_URL}/resend-email-otp",
        json={"email": "test@example.com"},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["status"] == "sent"

    # Second resend immediately is silently rate-limited: the response
    # must stay identical so unauthenticated callers cannot probe accounts.
    response2 = client.post(
        f"{BASE_URL}/resend-email-otp",
        json={"email": "test@example.com"},
    )

    assert response2.status_code == 200
    body2 = response2.json()
    assert body2["message"] == body["message"]
    assert body2["data"] == body["data"]

def test_forgot_password_by_mobile(client, db):

    # Register a user
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    # Manually verify the user (simulating completed email verification)
    from app.modules.identity.repository import UserRepository

    repo = UserRepository(db)
    user = repo.get_by_email("test@example.com")
    user.is_email_verified = True
    user.is_active = True
    db.commit()

    # Forgot password using mobile number (should resolve to same account)
    response = client.post(
        f"{BASE_URL}/forgot-password",
        json={"identifier": "9876543210"},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["status"] == "sent"
    assert "reset code will be sent" in body["message"]

    # Challenge should exist for the user
    from app.modules.password_reset.repository import (
        PasswordResetChallengeRepository,
    )

    challenge = PasswordResetChallengeRepository(db).get_active_challenge(
        str(user.id)
    )
    assert challenge is not None


def test_forgot_password_mobile_retrieves_registered_email(client, db):

    # Register a user
    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "registered@example.com",
            "password": "password123",
        },
    )

    # Manually verify the user (simulating completed email verification)
    from app.modules.identity.repository import UserRepository

    repo = UserRepository(db)
    user = repo.get_by_email("registered@example.com")
    user.is_email_verified = True
    user.is_active = True
    db.commit()

    # Forgot password using mobile number (should resolve to same account)
    response = client.post(
        f"{BASE_URL}/forgot-password",
        json={"identifier": "9876543210"},
    )

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert "sent" in body["message"].lower()

    # Challenge should exist and be linked to the user
    from app.modules.password_reset.repository import (
        PasswordResetChallengeRepository,
    )

    challenge = PasswordResetChallengeRepository(db).get_active_challenge(
        str(user.id)
    )
    assert challenge is not None


def test_login_wrong_password(client):

    client.post(
        f"{BASE_URL}/register",
        json={
            "full_name": "Test Farmer",
            "mobile": "9876543210",
            "email": "test@example.com",
            "password": "password123",
        },
    )

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "test@example.com",
            "password": "wrong-password",
        },
    )

    assert response.status_code == 401


def test_login_unknown_user(client):

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "missing@example.com",
            "password": "password123",
        },
    )

    assert response.status_code == 401


def test_login_invalid_request(client):

    response = client.post(
        f"{BASE_URL}/login",
        json={
            "identifier": "",
            "password": "",
        },
    )

    assert response.status_code == 422


# ============================================================
# ME
# ============================================================


def test_get_me(
    authenticated_client,
):

    client, user = authenticated_client

    response = client.get(
        f"{BASE_URL}/me",
    )

    assert response.status_code == 200

    body = response.json()

    assert body["success"] is True
    assert body["message"] == (
        "User retrieved successfully."
    )

    assert body["data"]["id"] == str(user.id)
    assert body["data"]["full_name"] == user.full_name
    assert body["data"]["mobile"] == user.mobile
    assert body["data"]["email"] == user.email
    assert body["data"]["is_active"] is True


def test_get_me_requires_authentication(
    client,
):

    response = client.get(
        f"{BASE_URL}/me",
    )

    assert response.status_code == 401


def test_get_me_does_not_expose_password(
    authenticated_client,
):

    client, _ = authenticated_client

    response = client.get(
        f"{BASE_URL}/me",
    )

    body = response.json()

    assert "password" not in body["data"]
    assert "password_hash" not in body["data"]