"""RBAC, CSRF and mass-assignment enforcement tests."""

from __future__ import annotations

from sqlalchemy import select

from app.admin.models import AdminAuditLog
from app.modules.identity.models import User

from .conftest import extract_csrf


def _seed_user(db, **overrides) -> User:
    values = {
        "full_name": "Farmer One",
        "mobile": "9876500001",
        "email": "farmer1@example.com",
        "password_hash": "original-hash",
        "is_active": True,
        "is_email_verified": True,
    }
    values.update(overrides)
    user = User(**values)
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


def test_admin_without_permissions_is_denied(client, make_admin, login):
    make_admin(
        email="limited@example.com",
        permissions=[],
        role_name="No Access",
    )
    login("limited@example.com")

    response = client.get("/admin")
    assert response.status_code == 403
    assert "Access denied" in response.text


def test_denied_action_is_audited(client, make_admin, login, db):
    make_admin(
        email="limited@example.com",
        permissions=["users.view"],
        role_name="User Viewer",
    )
    login("limited@example.com")

    response = client.get("/admin/audit")
    assert response.status_code == 403

    db.expire_all()
    denied = db.scalars(
        select(AdminAuditLog).where(AdminAuditLog.outcome == "DENIED")
    ).all()
    assert denied
    assert any(entry.target_entity_id == "audit.view" for entry in denied)


def test_users_view_permission_only(client, make_admin, login, db):
    user = _seed_user(db)
    make_admin(
        email="viewer@example.com",
        permissions=["users.view"],
        role_name="User Viewer",
    )
    login("viewer@example.com")

    assert client.get("/admin/users").status_code == 200
    assert client.get(f"/admin/users/{user.id}").status_code == 200
    assert client.get("/admin/users/new").status_code == 403
    assert client.get("/admin/users/export.csv").status_code == 403
    assert client.get("/admin/audit").status_code == 403


def test_post_action_denied_without_permission(
    client, make_admin, login, db
):
    user = _seed_user(db)
    make_admin(
        email="viewer@example.com",
        permissions=["users.view"],
        role_name="User Viewer",
    )
    login("viewer@example.com")

    page = client.get(f"/admin/users/{user.id}")
    csrf = extract_csrf(page.text)
    response = client.post(
        f"/admin/users/{user.id}/revoke-sessions",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 403


def test_missing_csrf_is_rejected(client, super_admin, login, db):
    user = _seed_user(db)
    login(super_admin.email)
    response = client.post(
        f"/admin/users/{user.id}/revoke-sessions",
        data={},
        follow_redirects=False,
    )
    assert response.status_code == 400
    assert "Form expired" in response.text


def test_csrf_token_from_other_session_is_rejected(
    client, super_admin, make_admin, login, db
):
    target = _seed_user(db)
    other = make_admin(
        email="other@example.com",
        permissions=["users.revoke_sessions"],
        role_name="Other Admin",
    )

    login(super_admin.email)
    stolen_csrf = extract_csrf(client.get("/admin").text)

    # Replace the session with a different administrator.
    dashboard = client.get("/admin")
    logout_csrf = extract_csrf(dashboard.text)
    client.post("/admin/logout", data={"csrf_token": logout_csrf})
    login(other.email)

    response = client.post(
        f"/admin/users/{target.id}/revoke-sessions",
        data={"csrf_token": stolen_csrf},
        follow_redirects=False,
    )
    assert response.status_code == 400


def test_mass_assignment_fields_are_ignored(
    client, super_admin, login, db
):
    user = _seed_user(db, is_email_verified=True, is_active=True)
    original_hash = user.password_hash
    login(super_admin.email)

    page = client.get(f"/admin/users/{user.id}/edit")
    csrf = extract_csrf(page.text)
    response = client.post(
        f"/admin/users/{user.id}/edit",
        data={
            "csrf_token": csrf,
            "full_name": "Farmer Renamed",
            "email": user.email,
            "mobile": user.mobile,
            "is_email_verified": "on",
            "is_active": "on",
            "is_suspended": "on",
            "password_hash": "attacker-controlled",
            "id": "00000000-0000-0000-0000-000000000000",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.full_name == "Farmer Renamed"
    assert refreshed.is_email_verified is True
    assert refreshed.is_active is True
    assert refreshed.is_suspended is False
    assert refreshed.password_hash == original_hash


def test_unauthenticated_post_redirects_to_login(client, db):
    user = _seed_user(db)
    response = client.post(
        f"/admin/users/{user.id}/revoke-sessions",
        data={"csrf_token": "anything"},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert response.headers["location"].startswith("/admin/login")


def test_portal_disabled_by_configuration_registers_nothing(monkeypatch):
    from fastapi import FastAPI

    from app.admin.setup import mount_admin
    from app.core.config import settings

    monkeypatch.setattr(settings, "ADMIN_ENABLED", False)

    disabled_app = FastAPI()
    mount_admin(disabled_app)

    assert [
        route
        for route in disabled_app.routes
        if getattr(route, "path", "").startswith("/admin")
    ] == []
    assert disabled_app.user_middleware == []


def test_reflected_query_values_are_escaped(client, super_admin, login):
    login(super_admin.email)
    payload = "<script>alert(1)</script>"
    response = client.get("/admin/users", params={"q": payload})
    assert response.status_code == 200
    assert payload not in response.text
    assert "&lt;script&gt;" in response.text
