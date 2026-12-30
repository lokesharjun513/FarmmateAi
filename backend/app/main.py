from contextlib import asynccontextmanager
import asyncio
import logging

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text
from starlette.middleware.trustedhost import TrustedHostMiddleware

from app.admin.setup import mount_admin
from app.api.v1.router import api_router
from app.core.config import settings
from app.core.exception_handlers import register_exception_handlers
from app.core.logging import (
    SafeAccessFormatter,
    install_log_privacy_filters,
)
from app.core.middleware import (
    RequestLoggingMiddleware,
    RequestSizeLimitMiddleware,
)
from app.core.startup_banner import log_startup_banner
from app.database.session import engine

from app.modules.scheduler.jobs import (
    start_scheduler,
    stop_scheduler,
)

logger = logging.getLogger(__name__)


# ---------------------------------------------------------------------------
# Uvicorn access log sanitization.
# Configure the access logger to use SafeAccessFormatter so sensitive
# query parameters (mobile, email, OTP, tokens, coordinates, etc.) are
# redacted from Uvicorn's own access logs.
# ---------------------------------------------------------------------------


def _configure_uvicorn_access_logging() -> None:
    """Attach the privacy filter and SafeAccessFormatter to Uvicorn.

    Called at import and again from startup: depending on whether Uvicorn
    loads the app before or after configuring logging, the first call may
    be overwritten.
    """
    install_log_privacy_filters()
    access_logger = logging.getLogger("uvicorn.access")
    for handler in access_logger.handlers:
        handler.setFormatter(SafeAccessFormatter())


_configure_uvicorn_access_logging()


@asynccontextmanager
async def lifespan(app: FastAPI):

    # Uvicorn has fully configured logging by now; re-apply privacy.
    _configure_uvicorn_access_logging()

    start_scheduler()

    # AI gateway: bounded background discovery (no-op unless enabled
    # for this environment). Never blocks startup.
    from app.modules.ai_gateway.lifecycle import (
        start_gateway_background,
        stop_gateway_background,
    )
    from app.modules.ai_gateway.service import get_gateway

    gateway = get_gateway()
    start_gateway_background(gateway)

    # Bounded metadata-only discovery on startup for configured providers.
    # Never runs in test/testing environments and never triggers inference.
    if settings.ai_discovery_startup_enabled and gateway.providers:
        try:
            await asyncio.wait_for(gateway.discover(due_only=True), timeout=30.0)
        except Exception:  # noqa: BLE001 - startup must never fail on upstream issues
            logger.warning("ai_gateway startup discovery skipped or failed")

    try:
        await log_startup_banner(engine)
        yield

    finally:
        await stop_gateway_background()
        from app.modules.advisor.service import stop_advisor_tasks
        await stop_advisor_tasks()
        await gateway.aclose()
        stop_scheduler()


app = FastAPI(
    title=settings.APP_NAME,
    version=settings.APP_VERSION,
    description="AI-powered personal farming assistant backend.",
    lifespan=lifespan,
    # Interactive API docs are a development aid. They stay closed in
    # production so the full route/schema inventory is not public.
    docs_url=None if settings.is_production else "/docs",
    redoc_url=None if settings.is_production else "/redoc",
    openapi_url=None if settings.is_production else "/openapi.json",
)

# Host header validation (only when an explicit allow-list is set).
if settings.trusted_hosts_list:
    app.add_middleware(
        TrustedHostMiddleware,
        allowed_hosts=settings.trusted_hosts_list,
    )

# CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins_list,
    allow_origin_regex=(
        r"http://(localhost|127\.0\.0\.1):\d+"
        if (settings.is_development or settings.is_local_test)
        else None
    ),
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

register_exception_handlers(app)

app.add_middleware(RequestLoggingMiddleware)

# Outermost middleware: reject oversized request bodies before any
# parsing or validation work happens.
app.add_middleware(
    RequestSizeLimitMiddleware,
    max_bytes=settings.MAX_REQUEST_BODY_BYTES,
)

app.include_router(api_router)

# Administration portal (served by this same FastAPI service).
# Registers nothing unless ADMIN_ENABLED is true.
mount_admin(app)


@app.get("/")
async def root():
    return {
        "status": "healthy",
        "application": settings.APP_NAME,
        "version": settings.APP_VERSION,
    }


@app.get("/health")
async def health():
    """
    Lightweight liveness check. Does not depend on external services
    (AI, weather, database). Returns immediately if the process is running.
    """
    return {
        "status": "healthy",
        "application": settings.APP_NAME,
        "version": settings.APP_VERSION,
    }


@app.get("/health/ready")
async def health_ready():
    """
    Database readiness check. Verifies the application can connect to
    the configured database within a bounded time. Returns 503 when the
    database is unavailable. Does not expose sensitive configuration.
    """
    try:
        # SQLAlchemy's synchronous driver must not block the event loop:
        # a slow database must leave liveness and the timeout responsive.
        def _check_db() -> None:
            with engine.connect() as conn:
                conn.execute(text("SELECT 1"))

        await asyncio.wait_for(asyncio.to_thread(_check_db), timeout=5.0)
        return {
            "status": "ready",
            "database": "connected",
        }
    except Exception:
        return JSONResponse(
            status_code=503,
            content={
                "status": "not_ready",
                "database": "disconnected",
            },
        )
