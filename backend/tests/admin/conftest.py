"""Fixtures for administration portal tests (isolated in-memory SQLite)."""

from __future__ import annotations

import re

import pytest
from sqlalchemy import create_engine, event
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

import app.database.models
from app.admin.models import (
    AdminPermission,
    AdminRole,
    AdminRolePermission,
    AdminUser,
    AdminUserRole,
)
from app.admin.permissions import ALL_PERMISSIONS, ensure_rbac_seed
from app.database.base import Base
from app.database.session import get_db
from app.main import app
from app.modules.identity.security import hash_password

ADMIN_PASSWORD = "Adm1n!TestPassword"


@pytest.fixture
def engine():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )

    @event.listens_for(engine, "connect")
    def _enable_foreign_keys(dbapi_connection, record):
        cursor = dbapi_connection.cursor()
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.close()

    Base.metadata.create_all(engine)
    try:
        yield engine
    finally:
        Base.metadata.drop_all(engine)
        engine.dispose()


@pytest.fixture
def session_factory(engine):
    return sessionmaker(
        bind=engine,
        expire_on_commit=False,
        autoflush=False,
    )


@pytest.fixture
def db(session_factory) -> Session:
    session = session_factory()
    try:
        yield session
    finally:
        session.rollback()
        session.close()


@pytest.fixture
def client(session_factory):
    def override_get_db():
        session = session_factory()
        try:
            yield session
        finally:
            session.close()

    app.dependency_overrides[get_db] = override_get_db
    from fastapi.testclient import TestClient

    with TestClient(app) as test_client:
        yield test_client
    app.dependency_overrides.clear()


# ============================================================
# Administrator factories
# ============================================================


def _create_admin(
    db: Session,
    *,
    email: str,
    password: str = ADMIN_PASSWORD,
    active: bool = True,
    permissions: list[str] | None = None,
    role_name: str = "Super Admin",
) -> AdminUser:
    super_role = ensure_rbac_seed(db)

    if permissions is None:
        role = super_role
    else:
        role = AdminRole(name=role_name, description="test role")
        db.add(role)
        db.flush()
        for code in permissions:
            permission = db.query(AdminPermission).filter_by(code=code).one()
            db.add(
                AdminRolePermission(
                    role_id=role.id, permission_id=permission.id
                )
            )

    admin = AdminUser(
        full_name="Test Administrator",
        email=email.lower(),
        password_hash=hash_password(password),
        is_active=active,
    )
    db.add(admin)
    db.flush()
    db.add(AdminUserRole(admin_user_id=admin.id, role_id=role.id))
    db.commit()
    db.refresh(admin)
    return admin


@pytest.fixture
def super_admin(db) -> AdminUser:
    return _create_admin(db, email="super@example.com")


@pytest.fixture
def make_admin(db):
    def factory(**kwargs):
        return _create_admin(db, **kwargs)

    return factory


# ============================================================
# Login helpers
# ============================================================


def extract_csrf(html: str) -> str:
    match = re.search(r'name="csrf_token" value="([^"]+)"', html)
    assert match, "csrf token not found"
    return match.group(1)


@pytest.fixture
def login(client):
    def _login(email: str, password: str = ADMIN_PASSWORD, next_url: str = "/admin"):
        page = client.get("/admin/login")
        csrf = extract_csrf(page.text)
        return client.post(
            "/admin/login",
            data={
                "csrf_token": csrf,
                "email": email,
                "password": password,
                "next": next_url,
            },
            follow_redirects=False,
        )

    return _login


@pytest.fixture
def csrf_from_page(client):
    def _csrf(path: str) -> str:
        response = client.get(path)
        assert response.status_code == 200, response.text
        return extract_csrf(response.text)

    return _csrf


__all__ = (
    "ADMIN_PASSWORD",
    "ALL_PERMISSIONS",
    "extract_csrf",
)
