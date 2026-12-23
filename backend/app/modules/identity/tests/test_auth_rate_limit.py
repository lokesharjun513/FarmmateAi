"""Regression tests for authentication abuse protection.

Verifies that repeated credential guesses against one identifier are
throttled with HTTP 429 instead of being evaluated indefinitely.
"""

import pytest
from fastapi.testclient import TestClient

from app.core.config import settings
from app.database.session import get_db
from app.main import app


BASE_URL = "/api/v1/auth"


@pytest.fixture
def client(db):
    def override_db():
        yield db

    app.dependency_overrides[get_db] = override_db
    client = TestClient(app)
    yield client
    app.dependency_overrides.clear()


def test_login_attempts_are_throttled_per_identifier(client):
    identifier = "bruteforce-target@example.com"
    payload = {"identifier": identifier, "password": "wrong-password"}

    for _ in range(settings.AUTH_LOGIN_MAX_ATTEMPTS):
        response = client.post(f"{BASE_URL}/login", json=payload)
        assert response.status_code == 401

    blocked = client.post(f"{BASE_URL}/login", json=payload)
    assert blocked.status_code == 429
    assert "Retry-After" in blocked.headers


def test_identifier_throttle_is_case_insensitive(client):
    limit = settings.AUTH_LOGIN_MAX_ATTEMPTS

    for _ in range(limit):
        client.post(
            f"{BASE_URL}/login",
            json={"identifier": "Case@Test.COM", "password": "x"},
        )

    response = client.post(
        f"{BASE_URL}/login",
        json={"identifier": "case@test.com", "password": "x"},
    )

    assert response.status_code == 429


def test_forgot_password_requests_are_throttled(client):
    identifier = "forgot-limit@example.com"

    for _ in range(settings.AUTH_EMAIL_MAX_REQUESTS):
        response = client.post(
            f"{BASE_URL}/forgot-password",
            json={"identifier": identifier},
        )
        assert response.status_code == 200

    blocked = client.post(
        f"{BASE_URL}/forgot-password",
        json={"identifier": identifier},
    )
    assert blocked.status_code == 429


def test_otp_verification_attempts_are_throttled(client):
    identifier = "otp-limit@example.com"
    payload = {"identifier": identifier, "otp": "000000"}

    for _ in range(settings.AUTH_OTP_MAX_ATTEMPTS):
        response = client.post(f"{BASE_URL}/verify-email-otp", json=payload)
        assert response.status_code == 400

    blocked = client.post(f"{BASE_URL}/verify-email-otp", json=payload)
    assert blocked.status_code == 429


def test_successful_login_clears_the_attempt_window(client, db, monkeypatch):
    from uuid import uuid4

    from app.modules.identity import router as identity_router
    from app.modules.identity.models import User

    calls = {"count": 0}

    user = User(
        id=uuid4(),
        full_name="Rate Limit Tester",
        mobile="9" + uuid4().hex[:9],
        email="clear@example.com",
        password_hash="hashed",
        is_active=True,
    )
    db.add(user)
    db.commit()
    session_user = user

    class Result:
        verification_required = False
        delivery_channel = None
        masked_email = None
        access_token = "token"
        user = session_user

    def fake_login(repository, identifier, password):
        calls["count"] += 1
        if password != "correct":
            from app.shared.exceptions import InvalidCredentialsError

            raise InvalidCredentialsError()
        return Result()

    monkeypatch.setattr(identity_router, "login_user", fake_login)

    for _ in range(settings.AUTH_LOGIN_MAX_ATTEMPTS - 1):
        client.post(
            f"{BASE_URL}/login",
            json={"identifier": "clear@example.com", "password": "wrong"},
        )

    ok = client.post(
        f"{BASE_URL}/login",
        json={"identifier": "clear@example.com", "password": "correct"},
    )
    assert ok.status_code == 200

    # Window was reset, so a new wrong attempt is evaluated (401), not 429.
    after = client.post(
        f"{BASE_URL}/login",
        json={"identifier": "clear@example.com", "password": "wrong"},
    )
    assert after.status_code == 401
