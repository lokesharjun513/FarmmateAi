"""Administrator authentication, session lifecycle and CSRF tests."""

from __future__ import annotations

from datetime import timedelta

import pytest
from sqlalchemy import select, update

from app.admin.models import AdminSession
from app.admin.security import hash_session_token
from app.admin.services import change_admin_password
from app.admin.timeutils import utcnow
from app.core.config import settings
from app.modules.identity.jwt import create_access_token
from app.modules.identity.models import User

from .conftest import ADMIN_PASSWORD, extract_csrf


def test_login_page_renders(client):
    response = client.get("/admin/login")
    assert response.status_code == 200
    assert "Sign in to Administration" in response.text
    assert "password" in response.text


def test_unauthenticated_access_redirects_to_login(client):
    for path in ("/admin", "/admin/dashboard", "/admin/users", "/admin/audit"):
        response = client.get(path, follow_redirects=False)
        assert response.status_code == 303
        assert response.headers["location"].startswith("/admin/login?next=")


def test_successful_login_creates_hashed_session(client, super_admin, db):
    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": "SUPER@example.com",
            "password": ADMIN_PASSWORD,
            "next": "/admin",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert response.headers["location"] == "/admin"

    raw_token = client.cookies.get("farmmate_admin_session")
    assert raw_token
    # Only the keyed hash is persisted.
    stored = db.scalars(select(AdminSession.token_hash)).all()
    assert stored
    assert raw_token not in stored
    assert hash_session_token(raw_token) in stored


def test_login_sets_hardened_cookie(client, super_admin):
    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": super_admin.email,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    cookie = response.headers["set-cookie"]
    assert "HttpOnly" in cookie
    assert "SameSite=strict" in cookie.lower() or "samesite=strict" in cookie.lower()
    assert "Path=/admin" in cookie


def test_wrong_password_is_generic(client, super_admin):
    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": super_admin.email,
            "password": "wrong-password",
        },
        follow_redirects=False,
    )
    assert response.status_code == 401
    assert "Invalid email or password" in response.text
    assert "farmmate_admin_session" not in client.cookies


def test_unknown_email_is_generic(client):
    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": "nobody@example.com",
            "password": "whatever",
        },
        follow_redirects=False,
    )
    assert response.status_code == 401
    assert "Invalid email or password" in response.text


def test_login_requires_csrf(client, super_admin):
    response = client.post(
        "/admin/login",
        data={"email": super_admin.email, "password": ADMIN_PASSWORD},
        follow_redirects=False,
    )
    assert response.status_code == 400
    assert "farmmate_admin_session" not in client.cookies


def test_inactive_admin_cannot_login(client, make_admin):
    make_admin(email="inactive@example.com", active=False)
    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": "inactive@example.com",
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 401
    assert "farmmate_admin_session" not in client.cookies


def test_login_rate_limit(client, super_admin):
    for attempt in range(settings.ADMIN_LOGIN_MAX_ATTEMPTS):
        page = client.get("/admin/login")
        csrf = extract_csrf(page.text)
        response = client.post(
            "/admin/login",
            data={
                "csrf_token": csrf,
                "email": super_admin.email,
                "password": f"bad-{attempt}",
            },
            follow_redirects=False,
        )
        assert response.status_code == 401

    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": super_admin.email,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 429
    assert "Too many sign-in attempts" in response.text


def test_open_redirect_is_rejected(client, super_admin):
    page = client.get("/admin/login?next=https://evil.example/phish")
    csrf = extract_csrf(page.text)
    response = client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": super_admin.email,
            "password": ADMIN_PASSWORD,
            "next": "https://evil.example/phish",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert response.headers["location"] == "/admin"


@pytest.mark.parametrize(
    "candidate",
    [
        "https://evil.example",
        "//evil.example",
        "/\\evil.example",
        "http://localhost/admin",
        "/other-path",
        "javascript:alert(1)",
    ],
)
def test_safe_next_url(candidate):
    from app.admin.security import safe_next_url

    assert safe_next_url(candidate) == "/admin"


def test_session_fixation_token_rotates(client, super_admin):
    def login_once():
        page = client.get("/admin/login")
        csrf = extract_csrf(page.text)
        response = client.post(
            "/admin/login",
            data={
                "csrf_token": csrf,
                "email": super_admin.email,
                "password": ADMIN_PASSWORD,
            },
            follow_redirects=False,
        )
        assert response.status_code == 303
        return client.cookies.get("farmmate_admin_session")

    first = login_once()
    # Logout through a fresh CSRF token taken from the dashboard.
    dashboard = client.get("/admin")
    csrf = extract_csrf(dashboard.text)
    logout = client.post(
        "/admin/logout",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert logout.status_code == 303
    assert client.cookies.get("farmmate_admin_session") in (None, "")

    second = login_once()
    assert first != second


def test_logout_requires_post_and_csrf(client, super_admin, login):
    login(super_admin.email)
    response = client.get("/admin/logout", follow_redirects=False)
    assert response.status_code in (405, 404)

    response = client.post("/admin/logout", data={}, follow_redirects=False)
    assert response.status_code == 400


def test_logout_revokes_session(client, super_admin, login, db):
    login(super_admin.email)
    dashboard = client.get("/admin")
    csrf = extract_csrf(dashboard.text)
    response = client.post(
        "/admin/logout", data={"csrf_token": csrf}, follow_redirects=False
    )
    assert response.status_code == 303

    db.expire_all()
    sessions = db.scalars(select(AdminSession)).all()
    assert sessions and all(s.revoked_at is not None for s in sessions)

    redirected = client.get("/admin", follow_redirects=False)
    assert redirected.status_code == 303


def test_expired_session_is_rejected(client, super_admin, login, db):
    login(super_admin.email)
    db.execute(
        update(AdminSession).values(expires_at=utcnow() - timedelta(minutes=1))
    )
    db.commit()
    response = client.get("/admin", follow_redirects=False)
    assert response.status_code == 303
    assert response.headers["location"].startswith("/admin/login")


def test_idle_session_is_rejected(client, super_admin, login, db):
    login(super_admin.email)
    db.execute(
        update(AdminSession).values(
            last_seen_at=utcnow()
            - timedelta(minutes=settings.ADMIN_SESSION_IDLE_MINUTES + 1)
        )
    )
    db.commit()
    response = client.get("/admin", follow_redirects=False)
    assert response.status_code == 303
    assert response.headers["location"].startswith("/admin/login")


def test_disabled_admin_loses_access_immediately(
    client, super_admin, login, db
):
    login(super_admin.email)
    assert client.get("/admin").status_code == 200

    db.execute(
        update(type(super_admin))
        .where(type(super_admin).id == super_admin.id)
        .values(is_active=False)
    )
    db.commit()

    response = client.get("/admin", follow_redirects=False)
    assert response.status_code == 303
    assert response.headers["location"].startswith("/admin/login")


def test_password_change_revokes_every_session(
    client, super_admin, login, db
):
    login(super_admin.email)
    assert client.get("/admin").status_code == 200

    change_admin_password(
        db,
        admin=super_admin,
        current_password=ADMIN_PASSWORD,
        new_password="N3w!AdminPassword",
        request_id="test-request",
    )

    response = client.get("/admin", follow_redirects=False)
    assert response.status_code == 303
    assert response.headers["location"].startswith("/admin/login")


def test_farmer_jwt_is_not_an_admin_credential(client, db):
    farmer = User(
        full_name="Farmer One",
        mobile="9876500001",
        email="farmer1@example.com",
        password_hash="x",
        is_active=True,
        is_email_verified=True,
    )
    db.add(farmer)
    db.commit()
    token = create_access_token(str(farmer.id))

    response = client.get(
        "/admin",
        headers={"Authorization": f"Bearer {token}"},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert response.headers["location"].startswith("/admin/login")


def test_admin_session_is_not_a_farmer_credential(client, super_admin, login, db):
    login(super_admin.email)
    response = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": "Bearer not-a-real-token"},
        follow_redirects=False,
    )
    assert response.status_code in (401, 403)


def test_no_admin_auto_creation_at_startup(db):
    from app.admin.models import AdminUser

    assert db.scalars(select(AdminUser)).all() == []


def test_login_does_not_leak_into_logs(client, super_admin, caplog):
    import logging

    caplog.set_level(logging.INFO)
    page = client.get("/admin/login")
    csrf = extract_csrf(page.text)
    client.post(
        "/admin/login",
        data={
            "csrf_token": csrf,
            "email": super_admin.email,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    combined = "\n".join(record.getMessage() for record in caplog.records)
    assert ADMIN_PASSWORD not in combined
