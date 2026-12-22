"""API for the farm-first Tasks workspace and dynamic crop scheduling."""

from datetime import date
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session

from app.core.dependencies import get_current_farmer
from app.database.session import get_db
from app.modules.activity.models import Activity, ActivityEvent
from app.modules.activity.repository import ActivityRepository
from app.modules.activity.schemas import ActivityResponse
from app.modules.crop_season.models import CropSeason
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.schedule import service
from app.modules.schedule.schemas import (
    ActivityCompleteRequest,
    ActivityCorrectRequest,
    ActivityEventResponse,
    ActivityLifecycleRequest,
    ActivityReminderRequest,
    ActivityRescheduleRequest,
    ActivitySkipRequest,
    AIProposalConfirmRequest,
    AIProposalRequest,
    AIProposalResponse,
    BulkApplyRequest,
    BulkApplyResponse,
    BulkPreviewRequest,
    BulkPreviewResponse,
    CropScheduleResponse,
    FarmActivityItem,
    FarmTaskSummary,
    ScheduleMutationResponse,
    ScheduleTimelineResponse,
    StageRescheduleRequest,
    StageStartRequest,
    StageStartResponse,
    TasksOverviewResponse,
)
from app.modules.weather.service import WeatherService
from app.shared.responses import ApiResponse

router = APIRouter(
    prefix="/schedule",
    tags=["Schedule"],
)


# ============================================================
# HELPERS
# ============================================================


def _get_farm(db: Session, farm_id: UUID, farmer: Farmer) -> Farm:
    farm = db.query(Farm).filter(Farm.id == farm_id).first()

    if farm is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Farm not found.",
        )

    if farm.farmer_id != farmer.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied.",
        )

    return farm


def _get_crop(db: Session, crop_id: UUID, farmer: Farmer) -> CropSeason:
    crop = db.query(CropSeason).filter(CropSeason.id == crop_id).first()

    if crop is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Crop season not found.",
        )

    if crop.farm is None or crop.farm.farmer_id != farmer.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied.",
        )

    return crop


def _get_activity(db: Session, activity_id: UUID, farmer: Farmer) -> Activity:
    activity = ActivityRepository(db).get_by_id(activity_id)

    if activity is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Activity not found.",
        )

    crop = activity.crop_season

    if crop is None or crop.farm is None or crop.farm.farmer_id != farmer.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied.",
        )

    return activity


def _mutation_response(result: dict) -> ScheduleMutationResponse:
    return ScheduleMutationResponse(
        crop_season_id=UUID(str(result["crop_season_id"])),
        schedule_revision=int(result["schedule_revision"]),
        affected_activity_ids=[
            UUID(str(item)) for item in result.get("affected_activity_ids", [])
        ],
        replayed=bool(result.get("replayed", False)),
        message=str(result.get("message", "Schedule updated.")),
    )


# ============================================================
# TASKS WORKSPACE
# ============================================================


@router.get(
    "/tasks",
    response_model=ApiResponse[TasksOverviewResponse],
)
def get_tasks_overview(
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    overview = service.build_tasks_overview(db, farmer=current_farmer)

    return ApiResponse(
        success=True,
        message="Tasks overview loaded successfully.",
        data=overview,
    )


@router.get(
    "/farms/{farm_id}/summary",
    response_model=ApiResponse[FarmTaskSummary],
)
def get_farm_summary(
    farm_id: UUID,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    farm = _get_farm(db, farm_id, current_farmer)

    summary = service.build_farm_task_summary(db, farm=farm)

    return ApiResponse(
        success=True,
        message="Farm task summary loaded successfully.",
        data=summary,
    )


@router.get(
    "/farms/{farm_id}/timeline",
    response_model=ApiResponse[ScheduleTimelineResponse],
)
def get_farm_timeline(
    farm_id: UUID,
    crop_season_id: UUID | None = Query(default=None),
    start_date: date | None = Query(default=None),
    end_date: date | None = Query(default=None),
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    farm = _get_farm(db, farm_id, current_farmer)

    if crop_season_id is not None:
        _get_crop(db, crop_season_id, current_farmer)

    if start_date is not None and end_date is not None and end_date < start_date:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="End date must be greater than or equal to start date.",
        )

    timeline = service.build_schedule_timeline(
        db,
        farm=farm,
        crop_id=crop_season_id,
        start_date=start_date,
        end_date=end_date,
    )

    return ApiResponse(
        success=True,
        message="Farm activity timeline loaded successfully.",
        data=timeline,
    )


@router.get(
    "/crops/{crop_id}",
    response_model=ApiResponse[CropScheduleResponse],
)
def get_crop_schedule(
    crop_id: UUID,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    schedule = service.build_crop_schedule(
        db,
        crop_id=crop_id,
        farmer=current_farmer,
    )

    return ApiResponse(
        success=True,
        message="Crop schedule loaded successfully.",
        data=schedule,
    )


# ============================================================
# ACTIVITY MUTATIONS
# ============================================================


@router.patch(
    "/activities/{activity_id}/reschedule",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def reschedule_activity_endpoint(
    activity_id: UUID,
    request: ActivityRescheduleRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    result = service.reschedule_activity(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        scheduled_date=request.scheduled_date,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
        note=request.note,
    )

    return ApiResponse(
        success=True,
        message="Activity rescheduled successfully.",
        data=_mutation_response(result),
    )


@router.patch(
    "/activities/{activity_id}/complete",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def complete_activity_endpoint(
    activity_id: UUID,
    request: ActivityCompleteRequest | None = None,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    request = request or ActivityCompleteRequest()

    result = service.complete_activity_record(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        completed_date=request.completed_date,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
        note=request.note,
    )

    return ApiResponse(
        success=True,
        message="Activity completed successfully.",
        data=_mutation_response(result),
    )


@router.patch(
    "/activities/{activity_id}/skip",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def skip_activity_endpoint(
    activity_id: UUID,
    request: ActivitySkipRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    result = service.skip_activity_record(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        skip_reason=request.skip_reason,
        skip_reason_note=request.skip_reason_note,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
    )

    return ApiResponse(
        success=True,
        message="Activity skipped successfully.",
        data=_mutation_response(result),
    )


@router.patch(
    "/activities/{activity_id}/restore",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def restore_activity_endpoint(
    activity_id: UUID,
    request: ActivityLifecycleRequest | None = None,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    request = request or ActivityLifecycleRequest()

    result = service.restore_activity(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
        note=request.note,
    )

    return ApiResponse(
        success=True,
        message="Activity restored successfully.",
        data=_mutation_response(result),
    )


@router.patch(
    "/activities/{activity_id}/reopen",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def reopen_activity_endpoint(
    activity_id: UUID,
    request: ActivityLifecycleRequest | None = None,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    request = request or ActivityLifecycleRequest()

    result = service.reopen_activity(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
        note=request.note,
    )

    return ApiResponse(
        success=True,
        message="Activity reopened successfully.",
        data=_mutation_response(result),
    )


@router.patch(
    "/activities/{activity_id}/correct",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def correct_activity_endpoint(
    activity_id: UUID,
    request: ActivityCorrectRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    result = service.correct_activity_record(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        completed_date=request.completed_date,
        note=request.note,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
    )

    return ApiResponse(
        success=True,
        message="Activity record corrected successfully.",
        data=_mutation_response(result),
    )


@router.patch(
    "/activities/{activity_id}/reminder",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def set_activity_reminder_endpoint(
    activity_id: UUID,
    request: ActivityReminderRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    _get_activity(db, activity_id, current_farmer)

    result = service.set_activity_reminder_time(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
        reminder_hour=request.reminder_hour,
        reminder_minute=request.reminder_minute,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
    )

    return ApiResponse(
        success=True,
        message="Activity reminder time updated successfully.",
        data=_mutation_response(result),
    )


@router.get(
    "/activities/{activity_id}/history",
    response_model=ApiResponse[list[ActivityEventResponse]],
)
def get_activity_history(
    activity_id: UUID,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    activity = _get_activity(db, activity_id, current_farmer)

    events = (
        db.query(ActivityEvent)
        .filter(ActivityEvent.activity_id == activity.id)
        .order_by(ActivityEvent.created_at.asc())
        .all()
    )

    return ApiResponse(
        success=True,
        message="Activity history loaded successfully.",
        data=[ActivityEventResponse.model_validate(item) for item in events],
    )


# ============================================================
# STAGE MUTATIONS
# ============================================================


@router.patch(
    "/stages/{stage_id}/start",
    response_model=ApiResponse[StageStartResponse],
)
def start_stage_endpoint(
    stage_id: UUID,
    request: StageStartRequest | None = None,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    request = request or StageStartRequest()

    result = service.start_stage_on(
        db,
        stage_id=stage_id,
        farmer=current_farmer,
        started_on=request.started_on,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
    )

    return ApiResponse(
        success=True,
        message="Crop stage started successfully.",
        data=result,
    )


@router.patch(
    "/stages/{stage_id}/reschedule",
    response_model=ApiResponse[ScheduleMutationResponse],
)
def reschedule_stage_endpoint(
    stage_id: UUID,
    request: StageRescheduleRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    result = service.reschedule_stage(
        db,
        stage_id=stage_id,
        farmer=current_farmer,
        planned_start_date=request.planned_start_date,
        planned_end_date=request.planned_end_date,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
    )

    return ApiResponse(
        success=True,
        message="Crop stage rescheduled successfully.",
        data=_mutation_response(result),
    )


# ============================================================
# BULK / AI SCHEDULE
# ============================================================


@router.post(
    "/crops/{crop_id}/preview",
    response_model=ApiResponse[BulkPreviewResponse],
)
def preview_bulk_schedule(
    crop_id: UUID,
    request: BulkPreviewRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    preview = service.preview_bulk_reschedule(
        db,
        crop_id=crop_id,
        farmer=current_farmer,
        changes=request.changes,
    )

    return ApiResponse(
        success=True,
        message="Schedule preview generated.",
        data=preview,
    )


@router.post(
    "/crops/{crop_id}/apply",
    response_model=ApiResponse[BulkApplyResponse],
)
def apply_bulk_schedule(
    crop_id: UUID,
    request: BulkApplyRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    result = service.apply_bulk_reschedule(
        db,
        crop_id=crop_id,
        farmer=current_farmer,
        changes=request.changes,
        expected_revision=request.expected_revision,
        client_operation_id=request.client_operation_id,
        note=request.note,
    )

    return ApiResponse(
        success=True,
        message="Schedule updated successfully.",
        data=result,
    )


@router.post(
    "/crops/{crop_id}/ai-proposal",
    response_model=ApiResponse[AIProposalResponse],
)
async def generate_ai_proposal(
    crop_id: UUID,
    request: AIProposalRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    crop = _get_crop(db, crop_id, current_farmer)

    weather_summary: str | None = None

    farm = crop.farm

    if (
        farm is not None
        and farm.latitude is not None
        and farm.longitude is not None
    ):
        try:
            weather = await WeatherService().get_current_weather(
                farm.latitude,
                farm.longitude,
                location=farm.farm_name,
            )

            data = weather.data

            weather_summary = (
                f"{data.condition}, {data.temperature}C, "
                f"humidity {data.humidity}%"
                + (
                    f", rain probability {data.rain_probability}%"
                    if getattr(data, "rain_probability", None) is not None
                    else ""
                )
                + (
                    f", wind {data.wind_speed} km/h"
                    if getattr(data, "wind_speed", None) is not None
                    else ""
                )
                + (" (stale)" if weather.stale else "")
            )
        except Exception:
            # Weather is optional context. AI scheduling must still work
            # when the provider is unavailable; nothing is fabricated.
            weather_summary = None

    proposal = await service.build_ai_proposal(
        db,
        crop_id=crop_id,
        farmer=current_farmer,
        trigger_activity_id=request.trigger_activity_id,
        observation=request.observation,
        weather_summary=weather_summary,
    )

    return ApiResponse(
        success=True,
        message="AI schedule proposal generated. Review before confirming.",
        data=proposal,
    )


@router.post(
    "/crops/{crop_id}/ai-proposal/confirm",
    response_model=ApiResponse[BulkApplyResponse],
)
def confirm_ai_proposal_endpoint(
    crop_id: UUID,
    request: AIProposalConfirmRequest,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    result = service.confirm_ai_proposal(
        db,
        crop_id=crop_id,
        farmer=current_farmer,
        changes=request.changes,
        base_revision=request.base_revision,
        client_operation_id=request.client_operation_id,
        rationale=request.rationale,
    )

    return ApiResponse(
        success=True,
        message="AI schedule proposal applied successfully.",
        data=result,
    )


# ============================================================
# LEGACY ACTIVITY RESPONSE (unchanged contract)
# ============================================================


@router.get(
    "/activities/{activity_id}",
    response_model=ApiResponse[FarmActivityItem],
)
def get_activity_schedule(
    activity_id: UUID,
    current_farmer: Farmer = Depends(get_current_farmer),
    db: Session = Depends(get_db),
):
    item = service.build_farm_activity_item(
        db,
        activity_id=activity_id,
        farmer=current_farmer,
    )

    return ApiResponse(
        success=True,
        message="Activity loaded successfully.",
        data=item,
    )
