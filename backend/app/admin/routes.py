"""Authentication and top-level routes for the administration portal."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from fastapi.responses import RedirectResponse
from sqlalchemy.orm import Session

from app.admin.auth import (
    clear_login_csrf_cookie,
    clear_mfa_pending_cookie,
    clear_session_cookie,
    get_admin_context,
    logout,
    require_permission,
    set_login_csrf_cookie,
    set_mfa_pending_cookie,
    set_session_cookie,
    verify_csrf,
    verify_login_csrf,
)
from app.admin.dashboard import load_dashboard
from app.admin.mfa import (
    MFA_PENDING_COOKIE_NAME,
    create_mfa_pending_token,
    verify_mfa_pending_token,
)
from app.admin.repositories import AdminRecoveryCodeRepository
from app.admin.schemas import AdminPrincipal
from app.admin.security import (
    SESSION_COOKIE_NAME,
    client_ip,
    new_csrf_token,
    safe_next_url,
)
from app.admin.services import (
    ServiceError,
    authenticate_admin,
    begin_mfa_enrollment,
    complete_mfa_login,
    confirm_mfa_enrollment,
    disable_mfa,
    regenerate_recovery_codes,
    resolve_admin_session,
)
from app.admin.templating import render
from app.core.config import settings
from app.database.session import get_db

router = APIRouter()


def _request_id(request: Request) -> str | None:
    return getattr(request.state, "request_id", None)


# ============================================================
# LOGIN / LOGOUT
# ============================================================


def _login_response(
    request: Request,
    *,
    error: str | None,
    status_code: int = 401,
    email: str = "",
    next_url: str | None = None,
    mfa_mode: bool = False,
):
    fresh_csrf = new_csrf_token()
    response = render(
        request,
        "login.html",
        status_code=status_code,
        csrf_token=fresh_csrf,
        next_url=next_url or settings.ADMIN_BASE_PATH,
        email=email[:255],
        error=error,
        mfa_mode=mfa_mode,
    )
    set_login_csrf_cookie(response, fresh_csrf)
    return response


@router.get("/login")
def login_page(
    request: Request,
    db: Session = Depends(get_db),
):
    raw_token = request.cookies.get(SESSION_COOKIE_NAME)
    if raw_token and resolve_admin_session(db, raw_token) is not None:
        return RedirectResponse(settings.ADMIN_BASE_PATH, status_code=303)

    csrf_token = new_csrf_token()
    response = render(
        request,
        "login.html",
        csrf_token=csrf_token,
        next_url=safe_next_url(request.query_params.get("next")),
        email="",
        error=None,
        mfa_mode=False,
    )
    set_login_csrf_cookie(response, csrf_token)
    return response


@router.post("/login")
async def login_submit(
    request: Request,
    db: Session = Depends(get_db),
):
    form = await request.form()
    csrf_token = form.get("csrf_token")
    email = str(form.get("email") or "").strip()
    password = str(form.get("password") or "")
    next_url = safe_next_url(str(form.get("next") or ""))

    if not verify_login_csrf(request, csrf_token if isinstance(csrf_token, str) else None):
        return _login_response(
            request,
            error="Your sign-in form expired. Please try again.",
            status_code=400,
            email=email,
            next_url=next_url,
        )

    if not email or not password or len(password) > 128:
        return _login_response(
            request,
            error="Invalid email or password.",
            email=email,
            next_url=next_url,
        )

    outcome = authenticate_admin(
        db,
        email=email,
        password=password,
        ip=client_ip(request),
        user_agent=request.headers.get("user-agent"),
        request_id=_request_id(request),
    )

    if outcome.mfa_required and outcome.admin is not None:
        pending_token = create_mfa_pending_token(
            outcome.admin.id, settings.admin_session_secret
        )
        response = _login_response(
            request,
            error=None,
            status_code=200,
            email=email,
            next_url=next_url,
            mfa_mode=True,
        )
        set_mfa_pending_cookie(response, pending_token)
        return response

    if not outcome.success or outcome.raw_token is None:
        return _login_response(
            request,
            error=outcome.message,
            status_code=429 if outcome.rate_limited else 401,
            email=email,
            next_url=next_url,
        )

    response = RedirectResponse(next_url, status_code=303)
    set_session_cookie(response, outcome.raw_token, outcome.expires_at)
    clear_login_csrf_cookie(response)
    return response


@router.post("/login/mfa")
async def login_mfa_submit(
    request: Request,
    db: Session = Depends(get_db),
):
    form = await request.form()
    csrf_token = form.get("csrf_token")
    code = str(form.get("code") or "").strip()
    next_url = safe_next_url(str(form.get("next") or ""))

    if not verify_login_csrf(request, csrf_token if isinstance(csrf_token, str) else None):
        return _login_response(
            request,
            error="Your sign-in form expired. Please try again.",
            status_code=400,
            next_url=next_url,
            mfa_mode=True,
        )

    admin_id = verify_mfa_pending_token(
        request.cookies.get(MFA_PENDING_COOKIE_NAME),
        settings.admin_session_secret,
    )
    if admin_id is None:
        response = _login_response(
            request,
            error="Your sign-in session expired. Please sign in again.",
            status_code=401,
            next_url=next_url,
        )
        clear_mfa_pending_cookie(response)
        return response

    outcome = complete_mfa_login(
        db,
        admin_id=admin_id,
        code=code,
        ip=client_ip(request),
        user_agent=request.headers.get("user-agent"),
        request_id=_request_id(request),
    )

    if not outcome.success or outcome.raw_token is None:
        return _login_response(
            request,
            error=outcome.message,
            status_code=429 if outcome.rate_limited else 401,
            next_url=next_url,
            mfa_mode=True,
        )

    response = RedirectResponse(next_url, status_code=303)
    set_session_cookie(response, outcome.raw_token, outcome.expires_at)
    clear_login_csrf_cookie(response)
    clear_mfa_pending_cookie(response)
    return response


# ============================================================
# ADMINISTRATOR SECURITY / MFA
# ============================================================


def _security_page(
    request: Request,
    db: Session,
    principal: AdminPrincipal,
    *,
    status_code: int = 200,
    error: str | None = None,
    status_notice: str | None = None,
    recovery_codes: list[str] | None = None,
):
    enrollment = begin_mfa_enrollment(db, principal.admin_user)
    remaining = AdminRecoveryCodeRepository(db).count_remaining(
        principal.admin_user.id
    )
    return render(
        request,
        "security.html",
        status_code=status_code,
        active_nav="security",
        enrollment=enrollment,
        recovery_codes=recovery_codes,
        recovery_codes_remaining=remaining,
        error=error,
        status_notice=status_notice,
    )


@router.get("/security")
def security_page(
    request: Request,
    principal: AdminPrincipal = Depends(get_admin_context),
    db: Session = Depends(get_db),
):
    return _security_page(request, db, principal)


@router.post("/security/mfa/confirm")
def security_mfa_confirm(
    request: Request,
    principal: AdminPrincipal = Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    code = str(request.state.form.get("code") or "")
    try:
        codes = confirm_mfa_enrollment(
            db,
            principal.admin_user,
            code=code,
            request_id=_request_id(request),
        )
    except ServiceError as exc:
        return _security_page(
            request,
            db,
            principal,
            status_code=400,
            error=exc.message,
        )
    return _security_page(
        request,
        db,
        principal,
        status_notice="Multi-factor authentication is now enabled.",
        recovery_codes=codes,
    )


@router.post("/security/mfa/disable")
def security_mfa_disable(
    request: Request,
    principal: AdminPrincipal = Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    password = str(request.state.form.get("password") or "")
    code = str(request.state.form.get("code") or "")
    try:
        disable_mfa(
            db,
            principal.admin_user,
            password=password,
            code=code,
            request_id=_request_id(request),
        )
    except ServiceError as exc:
        return _security_page(
            request,
            db,
            principal,
            status_code=400,
            error=exc.message,
        )
    return _security_page(
        request,
        db,
        principal,
        status_notice="Multi-factor authentication has been disabled.",
    )


@router.post("/security/mfa/recovery-codes")
def security_mfa_regenerate_recovery_codes(
    request: Request,
    principal: AdminPrincipal = Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    password = str(request.state.form.get("password") or "")
    code = str(request.state.form.get("code") or "")
    try:
        codes = regenerate_recovery_codes(
            db,
            principal.admin_user,
            password=password,
            code=code,
            request_id=_request_id(request),
        )
    except ServiceError as exc:
        return _security_page(
            request,
            db,
            principal,
            status_code=400,
            error=exc.message,
        )
    return _security_page(
        request,
        db,
        principal,
        status_notice="New recovery codes generated. Old codes no longer work.",
        recovery_codes=codes,
    )


@router.post("/logout")
async def logout_submit(
    request: Request,
    principal: AdminPrincipal = Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    logout(db, principal, _request_id(request))
    response = RedirectResponse(
        f"{settings.ADMIN_BASE_PATH}/login", status_code=303
    )
    clear_session_cookie(response)
    return response


# ============================================================
# ROOT / DASHBOARD
# ============================================================


@router.get("")
def dashboard_root(
    request: Request,
    principal: AdminPrincipal = Depends(require_permission("dashboard.view")),
    db: Session = Depends(get_db),
):
    return _render_dashboard(request, db)


@router.get("/")
def dashboard_slash(
    request: Request,
    principal: AdminPrincipal = Depends(require_permission("dashboard.view")),
    db: Session = Depends(get_db),
):
    return _render_dashboard(request, db)


@router.get("/dashboard")
def dashboard_page(
    request: Request,
    principal: AdminPrincipal = Depends(require_permission("dashboard.view")),
    db: Session = Depends(get_db),
):
    return _render_dashboard(request, db)


def _render_dashboard(request: Request, db: Session):
    data = load_dashboard(db)
    return render(
        request,
        "dashboard.html",
        active_nav="dashboard",
        data=data,
    )
