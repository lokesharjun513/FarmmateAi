"""Registration of the administration portal on the FastAPI app."""

from __future__ import annotations

from fastapi import FastAPI, Request
from fastapi.responses import RedirectResponse
from starlette.datastructures import MutableHeaders
from starlette.staticfiles import StaticFiles

from app.admin.auth import (
    AdminCsrfError,
    AdminForbidden,
    AdminLoginRequired,
    AdminMfaSetupRequired,
)
from app.admin.exceptions import AdminNotFound
from app.admin.security import safe_next_url
from app.admin.templating import STATIC_DIR, render
from app.core.config import settings

# ============================================================
# SECURITY HEADERS
# ============================================================

_CSP = (
    "default-src 'self'; "
    "img-src 'self' data:; "
    "style-src 'self'; "
    "script-src 'self'; "
    "font-src 'self'; "
    "connect-src 'self'; "
    "object-src 'none'; "
    "base-uri 'none'; "
    "form-action 'self'; "
    "frame-ancestors 'none'"
)


class AdminSecurityHeadersMiddleware:
    """Adds hardening headers to every response under the admin path.

    Implemented as pure ASGI middleware so streamed CSV exports are not
    buffered.
    """

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or not scope["path"].startswith(
            settings.ADMIN_BASE_PATH
        ):
            await self.app(scope, receive, send)
            return

        async def send_with_headers(message):
            if message["type"] == "http.response.start":
                headers = MutableHeaders(scope=message)
                headers.setdefault("X-Frame-Options", "DENY")
                headers.setdefault("X-Content-Type-Options", "nosniff")
                headers.setdefault("Referrer-Policy", "no-referrer")
                headers.setdefault("Content-Security-Policy", _CSP)
                headers.setdefault(
                    "Permissions-Policy",
                    "camera=(), microphone=(), geolocation=()",
                )
                headers.setdefault(
                    "Cache-Control",
                    "no-store, no-cache, must-revalidate, max-age=0",
                )
                headers.setdefault("Pragma", "no-cache")
                headers.setdefault("Expires", "0")
                if settings.is_production and settings.admin_cookie_secure:
                    headers.setdefault(
                        "Strict-Transport-Security",
                        "max-age=31536000; includeSubDomains",
                    )
            await send(message)

        await self.app(scope, receive, send_with_headers)


# ============================================================
# EXCEPTION HANDLERS
# ============================================================


def _register_exception_handlers(app: FastAPI) -> None:
    @app.exception_handler(AdminLoginRequired)
    async def _login_required(request: Request, exc: AdminLoginRequired):
        next_url = safe_next_url(request.url.path)
        return RedirectResponse(
            f"{settings.ADMIN_BASE_PATH}/login?next={next_url}",
            status_code=303,
        )

    @app.exception_handler(AdminMfaSetupRequired)
    async def _mfa_setup(request: Request, exc: AdminMfaSetupRequired):
        return RedirectResponse(
            f"{settings.ADMIN_BASE_PATH}/security",
            status_code=303,
        )

    @app.exception_handler(AdminForbidden)
    async def _forbidden(request: Request, exc: AdminForbidden):
        return render(
            request,
            "error.html",
            status_code=403,
            error_title="Access denied",
            error_message=(
                "Your administrator account does not have permission for "
                "this action."
            ),
        )

    @app.exception_handler(AdminCsrfError)
    async def _csrf(request: Request, exc: AdminCsrfError):
        return render(
            request,
            "error.html",
            status_code=400,
            error_title="Form expired",
            error_message=(
                "The security token was missing or invalid. Go back, "
                "reload the page and try again."
            ),
        )

    @app.exception_handler(AdminNotFound)
    async def _not_found(request: Request, exc: AdminNotFound):
        return render(
            request,
            "error.html",
            status_code=404,
            error_title="Not found",
            error_message="The requested record does not exist.",
        )


# ============================================================
# MOUNT
# ============================================================


def mount_admin(app: FastAPI) -> None:
    """Register the portal when ADMIN_ENABLED is true."""
    if not settings.ADMIN_ENABLED:
        return

    # Imported lazily so the farmer application never pays the import
    # cost (or template setup) when the portal is disabled.
    from app.admin import (
        ai_gateway_views,
        ai_playground_views,
        audit_views,
        routes,
        users,
    )

    base = settings.ADMIN_BASE_PATH

    app.include_router(routes.router, prefix=base)
    app.include_router(users.router, prefix=base)
    app.include_router(audit_views.router, prefix=base)
    app.include_router(ai_gateway_views.router, prefix=base)
    app.include_router(ai_playground_views.router, prefix=base)

    app.mount(
        f"{base}/static",
        StaticFiles(directory=str(STATIC_DIR)),
        name="admin-static",
    )

    _register_exception_handlers(app)
    app.add_middleware(AdminSecurityHeadersMiddleware)
