from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.core.auth import get_current_user
from app.core.config import settings
from app.database.session import get_db

from app.modules.identity.models import User

from app.modules.activity.repository import ActivityRepository
from app.modules.chat.session_repository import SessionRepository
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.farm.repository import FarmRepository
from app.modules.farmer.repository import FarmerRepository
from app.modules.notifications.repository import NotificationRepository

from app.modules.scheduler.dispatcher import build_diagnostics_payload
from app.modules.scheduler.schemas import (
    SchedulerDiagnosticsResponse,
    SchedulerRunResponse,
)
from app.modules.scheduler.service import (
    SchedulerService,
)

from app.shared.responses import ApiResponse


router = APIRouter(
    prefix="/scheduler",
    tags=["Scheduler"],
)


def require_manual_scheduler_access(
    current_user: User = Depends(get_current_user),
) -> User:
    """Gate platform-wide scheduler operations.

    These endpoints act on every farm on the platform, so they are
    only available outside production (or when explicitly enabled).
    """
    if not settings.scheduler_manual_run_allowed:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Scheduler operations are not available.",
        )
    return current_user


@router.post(
    "/run",
    response_model=ApiResponse[SchedulerRunResponse],
)
async def run_scheduler(
    current_user: User = Depends(require_manual_scheduler_access),
    db: Session = Depends(get_db),
):
    """
    Execute all scheduled backend jobs.

    Future:
    - Restrict this endpoint to ADMIN users.
    - APScheduler/Cron can invoke the same service automatically.
    """

    service = SchedulerService(
        farm_repository=FarmRepository(db),
        farmer_repository=FarmerRepository(db),
        crop_repository=CropSeasonRepository(db),
        activity_repository=ActivityRepository(db),
        notification_repository=NotificationRepository(db),
        session_repository=SessionRepository(db),
    )

    result = await service.run()

    return ApiResponse(
        success=True,
        message="Scheduler executed successfully.",
        data=result,
    )


@router.get(
    "/diagnostics",
    response_model=ApiResponse[SchedulerDiagnosticsResponse],
)
async def scheduler_diagnostics(
    current_user: User = Depends(require_manual_scheduler_access),
    db: Session = Depends(get_db),
):
    """
    Operational diagnostics for the persistent scheduler.

    Returns aggregate counts only — no per-farm information is
    exposed. Useful for verifying that the dispatcher loop is
    alive and that executions are flowing.
    """

    payload = build_diagnostics_payload(db)

    return ApiResponse(
        success=True,
        message="Scheduler diagnostics.",
        data=payload,
    )