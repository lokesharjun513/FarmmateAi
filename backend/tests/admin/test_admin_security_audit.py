"""Independent security audit tests for the administration portal.

These tests enumerate the real registered routes instead of trusting a
hand-written list, so a new unprotected page or mutation fails the suite.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest
from fastapi.security import HTTPAuthorizationCredentials

from app.core.auth import get_current_user
from app.core.config import settings
from app.main import app
from app.modules.identity.jwt import create_access_token
from app.modules.identity.models import User


def _admin_paths() -> dict[str, dict]:
    paths = {
        path: operations
        for path, operations in app.openapi()["paths"].items()
        if path.startswith("/admin")
    }
    assert paths, "admin routes are not registered"
    return paths


def _concrete(path: str, user_id) -> str:
    return path.replace("{user_id}", str(user_id))


def _seed_user(db, **overrides) -> User:
    values = {
        "full_name": "Security Farmer",
        "mobile": "9876544444",
        "email": "security@example.com",
        "password_hash": "x",
        "is_active": True,
        "is_email_verified": True,
    }
    values.update(overrides)
    user = User(**values)
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


# ============================================================
# Route authorization
# ============================================================


def test_every_admin_route_requires_permission(
    client, make_admin, login, db
):
    user = _seed_user(db)
    make_admin(
        email="noperm@example.com",
        permissions=[],
        role_name="No Permissions",
    )
    login("noperm@example.com")

    public_get = {"/admin/login"}
    # Self-service account security: any authenticated admin manages their
    # own MFA/password here, so it is intentionally not permission-gated.
    self_service_get = {"/admin/security"}
    # Pre-authentication login-flow endpoints: they authenticate via the
    # login CSRF cookie / MFA-pending cookie, not an admin session.
    public_post = {"/admin/login", "/admin/login/mfa"}
    # Self-service MFA mutations validate their own form/password/TOTP;
    # without CSRF or payload they answer 400, never 200/303.
    self_service_post = {
        "/admin/security/mfa/confirm",
        "/admin/security/mfa/disable",
        "/admin/security/mfa/recovery-codes",
    }

    for path, operations in _admin_paths().items():
        concrete = _concrete(path, user.id)
        if (
            "get" in operations
            and path not in public_get
            and path not in self_service_get
        ):
            response = client.get(concrete, follow_redirects=False)
            assert response.status_code == 403, (path, response.status_code)

        if "post" in operations and path not in public_post:
            response = client.post(
                concrete, data={}, follow_redirects=False
            )
            # Permission dependencies run before CSRF for privileged
            # mutations; logout has no permission beyond authentication.
            expected = (
                {400}
                if path == "/admin/logout" or path in self_service_post
                else {403}
            )
            assert response.status_code in expected, (
                path,
                response.status_code,
            )


def test_every_admin_mutation_requires_csrf(
    client, super_admin, login, db
):
    user = _seed_user(db)
    login(super_admin.email)

    checked = 0
    for path, operations in _admin_paths().items():
        if "post" not in operations:
            continue
        response = client.post(
            _concrete(path, user.id), data={}, follow_redirects=False
        )
        assert response.status_code == 400, (path, response.status_code)
        checked += 1
    assert checked >= 10


def test_admin_session_cannot_impersonate_farmer(
    client, super_admin, login, db
):
    login(super_admin.email)
    response = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": "Bearer invalid"},
        follow_redirects=False,
    )
    assert response.status_code in (401, 403)


# ============================================================
# Response hardening
# ============================================================


@pytest.mark.parametrize("path", ["/admin/login", "/admin/users"])
def test_admin_responses_prevent_caching_and_hardening_headers(
    client, super_admin, login, path
):
    if path != "/admin/login":
        login(super_admin.email)
    response = client.get(path)
    assert response.status_code == 200

    assert "no-store" in response.headers["cache-control"]
    assert response.headers["pragma"] == "no-cache"
    assert response.headers["x-frame-options"] == "DENY"
    assert response.headers["x-content-type-options"] == "nosniff"
    assert response.headers["referrer-policy"] == "no-referrer"
    csp = response.headers["content-security-policy"]
    assert "frame-ancestors 'none'" in csp
    assert "script-src 'self'" in csp


def test_farmer_api_is_not_affected_by_admin_headers(client):
    response = client.get("/health")
    assert response.status_code == 200
    assert "content-security-policy" not in response.headers


# ============================================================
# Production cookie policy
# ============================================================


def _production_settings(**overrides):
    from app.core.config import Settings

    values = {
        "APP_ENV": "production",
        "DATABASE_URL": "postgresql+psycopg://u:p@localhost:5432/db",
        "JWT_SECRET_KEY": "pytest-production-jwt-secret-0123456789abcdef",
        "AI_API_URL": "https://ai.example/v1",
        "AI_API_KEY": "key",
        "AI_MODEL": "model",
        "NOMINATIM_BASE_URL": "https://nominatim.example",
        "NOMINATIM_USER_AGENT": "FarmMateAI/1.0 (+https://farmmate.in)",
        "NOMINATIM_MIN_INTERVAL_SECONDS": "1.0",
        "EMAIL_PROVIDER": "disabled",
        "ADMIN_ENABLED": "true",
        "ADMIN_SESSION_SECRET": "x" * 48,
        "ADMIN_REPORTING_TIMEZONE": "Asia/Kolkata",
    }
    values.update(overrides)
    return Settings(**values)


def test_production_admin_cookie_is_secure_by_default():
    settings = _production_settings()
    assert settings.admin_cookie_secure is True


def test_production_rejects_insecure_cookie_override():
    with pytest.raises(ValueError, match="ADMIN_COOKIE_SECURE"):
        _production_settings(ADMIN_COOKIE_SECURE="false")


def test_admin_enabled_requires_secret():
    with pytest.raises(ValueError, match="ADMIN_SESSION_SECRET"):
        _production_settings(ADMIN_SESSION_SECRET="")


def test_admin_secret_must_differ_from_jwt_secret():
    with pytest.raises(ValueError, match="differ"):
        _production_settings(
            JWT_SECRET_KEY="shared" * 8, ADMIN_SESSION_SECRET="shared" * 8
        )


def test_development_allows_http_cookie():
    settings = _production_settings(
        APP_ENV="development",
        ADMIN_COOKIE_SECURE=None,
    )
    assert settings.admin_cookie_secure is False


# ============================================================
# Revocation precision
# ============================================================


def _token(user_id, iat: datetime) -> str:
    return create_access_token(
        str(user_id),
        payload={
            "sub": str(user_id),
            "type": "access",
            "iat": iat,
            "iat_ts": iat.timestamp(),
            "exp": datetime.now(timezone.utc) + timedelta(minutes=5),
            "jti": str(uuid4()),
        },
    )


def _authorize(db, user, token):
    credentials = HTTPAuthorizationCredentials(
        scheme="Bearer", credentials=token
    )
    return get_current_user(credentials=credentials, db=db)


def test_auth_revoked_at_rejects_same_second_token(db):
    from fastapi import HTTPException

    # Anchor in the past: PyJWT rejects a future-dated iat (python-jose did
    # not), and real tokens are never issued in the future.
    now = (datetime.now(timezone.utc) - timedelta(seconds=5)).replace(
        microsecond=500000
    )
    user = _seed_user(
        db,
        auth_revoked_at=now,
    )
    # Issued earlier within the same wall-clock second.
    older = _token(user.id, now - timedelta(microseconds=400000))
    with pytest.raises(HTTPException):
        _authorize(db, user, older)

    # Issued after the revocation instant.
    newer = _token(user.id, now + timedelta(seconds=1))
    assert _authorize(db, user, newer).id == user.id


def test_legacy_token_without_iat_ts_uses_iat_for_revocation(db):
    from fastapi import HTTPException

    now = datetime.now(timezone.utc).replace(microsecond=0)
    user = _seed_user(db, auth_revoked_at=now + timedelta(seconds=1))

    with pytest.raises(HTTPException):
        _authorize(
            db,
            user,
            create_access_token(
                str(user.id),
                payload={"iat": now - timedelta(seconds=10)},
            ),
        )


def test_revoked_token_without_any_timestamp_is_rejected(db):
    from fastapi import HTTPException
    import jwt as pyjwt

    user = _seed_user(db, auth_revoked_at=datetime.now(timezone.utc))
    token = pyjwt.encode(
        {
            "sub": str(user.id),
            "type": "access",
            "exp": datetime.now(timezone.utc) + timedelta(minutes=5),
            "jti": str(uuid4()),
        },
        settings.JWT_SECRET_KEY,
        algorithm=settings.JWT_ALGORITHM,
    )
    with pytest.raises(HTTPException):
        _authorize(db, user, token)


# ============================================================
# Suspension across protected farmer endpoints
# ============================================================


@pytest.mark.parametrize(
    "path",
    [
        "/api/v1/auth/me",
        "/api/v1/farms",
        "/api/v1/notifications",
    ],
)
def test_suspended_user_jwt_is_rejected_on_protected_endpoints(client, db, path):
    user = _seed_user(
        db, is_suspended=True, suspension_reason="Abuse"
    )
    token = create_access_token(str(user.id))
    response = client.get(
        path,
        headers={"Authorization": f"Bearer {token}"},
        follow_redirects=False,
    )
    assert response.status_code == 401, (path, response.status_code)
