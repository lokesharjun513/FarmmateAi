"""Administrator authentication dependencies and cookie handling."""

from __future__ import annotations

from datetime import datetime

from fastapi import Depends, Request, Response
from sqlalchemy.orm import Session

from app.admin import audit
from app.admin.models import AdminSession
from app.admin.permissions import permissions_for_admin
from app.admin.repositories import AdminUserRepository
from app.admin.schemas import AdminPrincipal
from app.admin.security import (
    LOGIN_CSRF_COOKIE_NAME,
    SESSION_COOKIE_NAME,
    constant_time_equals,
    csrf_token_for_session,
)
from app.admin.services import logout_admin, resolve_admin_session
from app.core.config import settings
from app.database.session import get_db


# ============================================================
# CONTROL-FLOW EXCEPTIONS
# ============================================================


class AdminLoginRequired(Exception):
    """No valid administrator session; redirect to the login page."""


class AdminForbidden(Exception):
    """Authenticated administrator lacks the required permission."""


class AdminCsrfError(Exception):
    """Missing or invalid CSRF token on a state-changing request."""


class AdminMfaSetupRequired(Exception):
    """Deployment policy requires MFA and this administrator has not enrolled."""


# ============================================================
# COOKIES
# ============================================================


def _cookie_kwargs() -> dict:
    return {
        "httponly": True,
        "secure": settings.admin_cookie_secure,
        "samesite": "strict",
        "path": settings.ADMIN_BASE_PATH,
    }


def set_session_cookie(
    response: Response, raw_token: str, expires_at: datetime
) -> None:
    max_age = max(int((expires_at - datetime.now(expires_at.tzinfo)).total_seconds()), 60)
    response.set_cookie(
        SESSION_COOKIE_NAME,
        raw_token,
        max_age=max_age,
        **_cookie_kwargs(),
    )


def clear_session_cookie(response: Response) -> None:
    response.delete_cookie(SESSION_COOKIE_NAME, path=settings.ADMIN_BASE_PATH)


def set_login_csrf_cookie(response: Response, token: str) -> None:
    response.set_cookie(
        LOGIN_CSRF_COOKIE_NAME,
        token,
        max_age=600,
        **_cookie_kwargs(),
    )


def clear_login_csrf_cookie(response: Response) -> None:
    response.delete_cookie(
        LOGIN_CSRF_COOKIE_NAME, path=settings.ADMIN_BASE_PATH
    )


def set_mfa_pending_cookie(response: Response, token: str) -> None:
    from app.admin.mfa import MFA_PENDING_COOKIE_NAME, MFA_PENDING_TTL_SECONDS

    response.set_cookie(
        MFA_PENDING_COOKIE_NAME,
        token,
        max_age=MFA_PENDING_TTL_SECONDS,
        **_cookie_kwargs(),
    )


def clear_mfa_pending_cookie(response: Response) -> None:
    from app.admin.mfa import MFA_PENDING_COOKIE_NAME

    response.delete_cookie(
        MFA_PENDING_COOKIE_NAME, path=settings.ADMIN_BASE_PATH
    )


# ============================================================
# DEPENDENCIES
# ============================================================


def get_admin_context(
    request: Request,
    db: Session = Depends(get_db),
) -> AdminPrincipal:
    raw_token = request.cookies.get(SESSION_COOKIE_NAME)
    if not raw_token:
        raise AdminLoginRequired()

    resolved = resolve_admin_session(db, raw_token)
    if resolved is None:
        raise AdminLoginRequired()

    session_row, admin_user = resolved
    principal = AdminPrincipal(
        admin_user=admin_user,
        session=session_row,
        permissions=permissions_for_admin(db, admin_user),
        raw_session_token=raw_token,
        csrf_token=csrf_token_for_session(raw_token),
    )
    request.state.admin = principal

    # Opt-in deployment policy: when ADMIN_MFA_REQUIRED is true, an
    # administrator who has not enrolled can only reach the enrollment
    # page (or sign out).
    if (
        settings.ADMIN_MFA_REQUIRED
        and admin_user.totp_confirmed_at is None
        and not request.url.path.startswith(
            f"{settings.ADMIN_BASE_PATH}/security"
        )
        and request.url.path != f"{settings.ADMIN_BASE_PATH}/logout"
    ):
        raise AdminMfaSetupRequired()

    return principal


def require_permission(permission: str):
    """Dependency factory enforcing a permission server-side."""

    def dependency(
        request: Request,
        principal: AdminPrincipal = Depends(get_admin_context),
        db: Session = Depends(get_db),
    ) -> AdminPrincipal:
        if not principal.can(permission):
            audit.record_audit(
                db,
                action=audit.UNAUTHORIZED_ACTION,
                admin_user_id=principal.admin_user.id,
                admin_email=principal.admin_user.email,
                target_entity_type="permission",
                target_entity_id=permission,
                outcome=audit.OUTCOME_DENIED,
                request_id=getattr(request.state, "request_id", None),
            )
            db.commit()
            raise AdminForbidden()
        return principal

    return dependency


async def verify_csrf(
    request: Request,
    principal: AdminPrincipal = Depends(get_admin_context),
) -> AdminPrincipal:
    """Validate the per-session CSRF token on a state-changing request.

    The parsed form is cached on ``request.state.form`` for the route.
    """
    form = await request.form()
    request.state.form = form
    supplied = form.get("csrf_token")
    expected = csrf_token_for_session(principal.raw_session_token)
    if not constant_time_equals(
        supplied if isinstance(supplied, str) else None, expected
    ):
        raise AdminCsrfError()
    return principal


def verify_login_csrf(request: Request, form_token: str | None) -> bool:
    cookie_token = request.cookies.get(LOGIN_CSRF_COOKIE_NAME)
    return constant_time_equals(form_token, cookie_token)


def logout(
    db: Session,
    principal: AdminPrincipal,
    request_id: str | None,
) -> None:
    logout_admin(db, principal.session, request_id)


__all__ = (
    "AdminCsrfError",
    "AdminForbidden",
    "AdminLoginRequired",
    "AdminMfaSetupRequired",
    "clear_login_csrf_cookie",
    "clear_mfa_pending_cookie",
    "clear_session_cookie",
    "get_admin_context",
    "require_permission",
    "set_login_csrf_cookie",
    "set_mfa_pending_cookie",
    "set_session_cookie",
    "verify_csrf",
    "verify_login_csrf",
    "logout",
    "AdminSession",
    "AdminUserRepository",
)
