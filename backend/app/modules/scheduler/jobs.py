"""
Scheduler bootstrap (Phase 05/06).

Replaces the old global APScheduler 6 AM cron. The persistent
dispatcher polls PostgreSQL (the source of truth) every
``SCHEDULER_INTERVAL_SECONDS``; APScheduler is no longer used for
agricultural job state or dispatch.

Safety guard: the dispatcher never starts in the local test
environment (``APP_ENV=test``), under pytest (``APP_ENV=testing``),
or in local development (``APP_ENV=development`` unless
``SCHEDULER_ENABLED=true``). The scheduler only runs in production.
"""

import logging

from app.core.config import settings
from app.modules.scheduler.dispatcher import Dispatcher

logger = logging.getLogger(__name__)

_dispatcher: Dispatcher | None = None


def start_scheduler() -> None:
    """Start the persistent dispatcher loop (idempotent)."""
    global _dispatcher

    # Never run background jobs against the shared application database
    # in local development or test environments. The scheduler only runs
    # in production when SCHEDULER_ENABLED=true.
    if (
        settings.is_local_test
        or settings.APP_ENV in ("testing", "development")
        or not settings.SCHEDULER_ENABLED
    ):
        logger.info(
            "Scheduler disabled in environment %s (SCHEDULER_ENABLED=%s).",
            settings.APP_ENV,
            settings.SCHEDULER_ENABLED,
        )
        return

    if _dispatcher is not None and _dispatcher.running:
        return

    _dispatcher = Dispatcher(settings=settings)
    _dispatcher.start()
    logger.info("Persistent scheduler dispatcher started.")


def stop_scheduler() -> None:
    """Stop the persistent dispatcher loop (idempotent)."""
    global _dispatcher

    if _dispatcher is not None:
        _dispatcher.stop()
        _dispatcher = None
        logger.info("Persistent scheduler dispatcher stopped.")
