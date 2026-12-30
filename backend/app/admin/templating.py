"""Jinja2 environment for the administration portal."""

from __future__ import annotations

from pathlib import Path
from urllib.parse import urlencode

from fastapi import Request
from fastapi.responses import HTMLResponse
from starlette.templating import Jinja2Templates

from app.admin.audit import action_label
from app.admin.schemas import (
    ACCOUNT_STATUS_FILTERS,
    ONBOARDING_FILTERS,
    PAGE_SIZES,
    SORTABLE_USER_COLUMNS,
    VERIFICATION_FILTERS,
    account_status_label,
    onboarding_label,
    verification_label,
)
from app.admin.timeutils import (
    format_reporting,
    format_reporting_date,
    reporting_timezone,
)
from app.core.config import settings

TEMPLATES_DIR = Path(__file__).resolve().parent / "templates"
STATIC_DIR = Path(__file__).resolve().parent / "static"

templates = Jinja2Templates(directory=str(TEMPLATES_DIR))

# Fixed notice codes -> (css class, message). Arbitrary query text is
# never rendered, so redirects cannot reflect attacker-controlled HTML.
NOTICES: dict[str, tuple[str, str]] = {
    "user_updated": ("success", "User updated."),
    "user_created": ("success", "User created."),
    "user_suspended": ("success", "Account suspended."),
    "user_enabled": ("success", "Suspension lifted."),
    "sessions_revoked": ("success", "Authentication tokens revoked."),
    "password_recovery": ("success", "Password recovery email queued."),
    "verification_resent": ("success", "Verification email queued."),
    "user_deleted": ("success", "User permanently deleted."),
    "export_ready": ("success", "Export generated."),
    "no_email": ("warning", "No email was sent. See the details below."),
    "already_verified": ("info", "The email address is already verified."),
    "cooldown": ("warning", "Resend cooldown is still active."),
    "already_suspended": ("info", "The account is already suspended."),
    "not_suspended": ("info", "The account is not suspended."),
    "ai_gateway_cooldown": ("warning", "A discovery refresh was requested recently; please wait before retrying."),
    "ai_gateway_discovery_queued": ("success", "Model inventory refresh queued."),
    "ai_gateway_benchmark_queued": ("success", "Bounded benchmark queued."),
    "ai_gateway_model_updated": ("success", "Model eligibility updated."),
    "ai_gateway_provider_updated": ("success", "Provider approval updated."),
    "ai_gateway_circuit_reset": ("success", "Provider circuit breaker reset."),
    "ai_gateway_connectivity_ok": (
        "success",
        "Provider endpoint reachable. No approval or inventory changes were made.",
    ),
    "ai_gateway_connectivity_failed": (
        "warning",
        "Provider endpoint check failed. No approval or inventory changes were made.",
    ),
    "ai_gateway_connectivity_unconfigured": (
        "warning",
        "Provider credentials or endpoint configuration are missing.",
    ),
    "ai_gateway_connectivity_cooldown": (
        "warning",
        "A connectivity check was requested recently; please wait before retrying.",
    ),
    "ai_gateway_reload_queued": (
        "success",
        "Provider configuration reloaded; metadata discovery queued.",
    ),
    "ai_gateway_reload_failed": (
        "warning",
        "Provider configuration could not be reloaded; check environment variable names.",
    ),
}


def _current_admin(request: Request):
    return getattr(request.state, "admin", None)


def _notice(request: Request):
    code = request.query_params.get("notice")
    if not code:
        return None
    return NOTICES.get(code)


templates.env.globals.update(
    {
        "base_path": settings.ADMIN_BASE_PATH,
        "app_name": settings.APP_NAME,
        "reporting_tz": settings.ADMIN_REPORTING_TIMEZONE,
        "account_status_label": account_status_label,
        "verification_label": verification_label,
        "onboarding_label": onboarding_label,
        "action_label": action_label,
        "page_sizes": PAGE_SIZES,
        "verification_filters": VERIFICATION_FILTERS,
        "account_status_filters": ACCOUNT_STATUS_FILTERS,
        "onboarding_filters": ONBOARDING_FILTERS,
        "sortable_user_columns": SORTABLE_USER_COLUMNS,
        "notice_for": _notice,
        "current_admin": _current_admin,
        "reporting_zone": reporting_timezone,
    }
)

templates.env.filters["dt"] = format_reporting
templates.env.filters["date"] = format_reporting_date
templates.env.filters["urlencode"] = urlencode


def render(
    request: Request,
    template_name: str,
    *,
    status_code: int = 200,
    active_nav: str = "",
    **context,
) -> HTMLResponse:
    """Render a template with the common portal context."""
    principal = _current_admin(request)
    base_context = {
        "request": request,
        "active_nav": active_nav,
        "admin": principal.admin_user if principal is not None else None,
        "permissions": principal.permissions if principal is not None else set(),
        "csrf_token": principal.csrf_token if principal is not None else "",
    }
    base_context.update(context)
    return templates.TemplateResponse(
        request,
        template_name,
        base_context,
        status_code=status_code,
    )
