"""Pydantic contracts for schedule and activity lifecycle operations."""

from __future__ import annotations

from datetime import date, datetime
from typing import Literal
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    field_validator,
    model_validator,
)

from app.modules.activity.models import (
    ActivityChangeMethod,
    ActivityEventType,
    ActivityPriority,
    ActivitySkipReason,
    ActivityStatus,
    ActivityType,
)

# ============================================================
# SHARED
# ============================================================


class ActivityProgressSchema(BaseModel):

    total: int = 0

    completed: int = 0

    skipped: int = 0

    pending: int = 0

    overdue: int = 0

    today: int = 0

    resolved: int = 0

    percentage: int | None = None

    label: str = "No activities planned"


class ScheduleChangeItem(BaseModel):

    model_config = ConfigDict(extra="forbid")

    activity_id: UUID

    scheduled_date: date

    @field_validator("scheduled_date")
    @classmethod
    def validate_date(cls, value: date) -> date:
        # Calendar dates only; reject absurd years so a client bug
        # cannot write 0001-01-01 into the plan.
        if value.year < 2000 or value.year > 2100:
            raise ValueError("Scheduled date must be between 2000 and 2100.")
        return value


class OperationFields(BaseModel):

    model_config = ConfigDict(extra="forbid")

    expected_revision: int | None = Field(default=None, ge=0)

    client_operation_id: str | None = Field(
        default=None,
        min_length=8,
        max_length=64,
    )


# ============================================================
# ACTIVITY MUTATIONS
# ============================================================


class ActivityRescheduleRequest(OperationFields):

    scheduled_date: date

    note: str | None = Field(default=None, max_length=500)


class ActivityCompleteRequest(OperationFields):

    # Actual historical completion date. Defaults to the farm-local
    # today when omitted.
    completed_date: date | None = None

    note: str | None = Field(default=None, max_length=500)


class ActivitySkipRequest(OperationFields):

    skip_reason: ActivitySkipReason

    skip_reason_note: str | None = Field(default=None, max_length=500)

    @model_validator(mode="after")
    def validate_other_reason(self) -> ActivitySkipRequest:
        if self.skip_reason == ActivitySkipReason.OTHER:
            note = (self.skip_reason_note or "").strip()
            if len(note) < 3:
                raise ValueError(
                    "A short explanation is required when the skip reason is OTHER."
                )
        return self


class ActivityLifecycleRequest(OperationFields):

    note: str | None = Field(default=None, max_length=500)


class ActivityCorrectRequest(OperationFields):

    completed_date: date | None = None

    note: str = Field(min_length=3, max_length=500)


class ActivityReminderRequest(OperationFields):

    reminder_hour: int | None = Field(default=None, ge=0, le=23)

    reminder_minute: int | None = Field(default=None, ge=0, le=59)


# ============================================================
# STAGE MUTATIONS
# ============================================================


class StageStartRequest(OperationFields):

    # Farm-local date the stage actually started. Defaults to the
    # farm-local today when omitted.
    started_on: date | None = None


class StageRescheduleRequest(OperationFields):

    planned_start_date: date

    planned_end_date: date | None = None

    @model_validator(mode="after")
    def validate_window(self) -> StageRescheduleRequest:
        if (
            self.planned_end_date is not None
            and self.planned_end_date < self.planned_start_date
        ):
            raise ValueError(
                "planned_end_date cannot be before planned_start_date."
            )
        return self


# ============================================================
# BULK SCHEDULE
# ============================================================


class BulkPreviewRequest(BaseModel):

    model_config = ConfigDict(extra="forbid")

    changes: list[ScheduleChangeItem] = Field(min_length=1, max_length=100)

    @field_validator("changes")
    @classmethod
    def validate_unique(
        cls, value: list[ScheduleChangeItem]
    ) -> list[ScheduleChangeItem]:
        ids = [change.activity_id for change in value]
        if len(ids) != len(set(ids)):
            raise ValueError("Each activity may appear only once.")
        return value


class BulkApplyRequest(BulkPreviewRequest):

    expected_revision: int = Field(ge=0)

    client_operation_id: str = Field(min_length=8, max_length=64)

    note: str | None = Field(default=None, max_length=500)


# ============================================================
# AI PROPOSAL
# ============================================================


class AIProposalRequest(BaseModel):

    model_config = ConfigDict(extra="forbid")

    trigger_activity_id: UUID | None = None

    observation: str | None = Field(default=None, max_length=500)


class AIProposalConfirmRequest(BaseModel):

    model_config = ConfigDict(extra="forbid")

    changes: list[ScheduleChangeItem] = Field(min_length=1, max_length=100)

    base_revision: int = Field(ge=0)

    client_operation_id: str = Field(min_length=8, max_length=64)

    rationale: str | None = Field(default=None, max_length=500)

    @field_validator("changes")
    @classmethod
    def validate_unique(
        cls, value: list[ScheduleChangeItem]
    ) -> list[ScheduleChangeItem]:
        ids = [change.activity_id for change in value]
        if len(ids) != len(set(ids)):
            raise ValueError("Each activity may appear only once.")
        return value


# ============================================================
# PREVIEW / APPLY RESPONSES
# ============================================================


class ScheduleChangePreview(BaseModel):

    activity_id: UUID

    title: str

    stage_id: UUID | None = None

    stage_name: str | None = None

    importance: ActivityPriority

    status: ActivityStatus

    previous_date: date

    proposed_date: date

    changed: bool

    applicable: bool

    warnings: list[str] = Field(default_factory=list)


class HarvestEstimatePreview(BaseModel):

    affected: bool = False

    previous_estimate: date | None = None

    proposed_estimate: date | None = None


class BulkPreviewResponse(BaseModel):

    crop_season_id: UUID

    schedule_revision: int

    changes: list[ScheduleChangePreview]

    harvest_estimate: HarvestEstimatePreview

    blocking_errors: list[str] = Field(default_factory=list)

    warnings: list[str] = Field(default_factory=list)

    @property
    def is_valid(self) -> bool:
        return not self.blocking_errors


class BulkApplyResponse(BaseModel):

    crop_season_id: UUID

    schedule_revision: int

    applied_count: int

    changes: list[ScheduleChangePreview]

    harvest_estimate: HarvestEstimatePreview

    client_operation_id: str | None = None

    replayed: bool = False


class AIProposalResponse(BaseModel):

    crop_season_id: UUID

    base_revision: int

    changes: list[ScheduleChangePreview]

    harvest_estimate: HarvestEstimatePreview

    rationale: str | None = None

    warnings: list[str] = Field(default_factory=list)

    provider: str = "farmmate-ai"


# ============================================================
# ACTIVITY HISTORY
# ============================================================


class ActivityEventResponse(BaseModel):

    model_config = ConfigDict(from_attributes=True)

    id: UUID

    activity_id: UUID

    event_type: ActivityEventType

    change_method: ActivityChangeMethod

    previous_status: ActivityStatus | None

    new_status: ActivityStatus | None

    previous_scheduled_date: date | None

    new_scheduled_date: date | None

    previous_completed_date: date | None

    new_completed_date: date | None

    skip_reason: ActivitySkipReason | None

    schedule_revision: int | None

    note: str | None

    created_at: datetime | None = None


# ============================================================
# FARM TASKS WORKSPACE
# ============================================================


class FarmActivityItem(BaseModel):

    id: UUID

    crop_season_id: UUID

    crop_name: str

    crop_variety: str | None = None

    stage_id: UUID | None = None

    stage_name: str | None = None

    activity_type: ActivityType

    title: str

    description: str | None = None

    notes: str | None = None

    priority: ActivityPriority

    status: ActivityStatus

    scheduled_date: date

    original_scheduled_date: date | None = None

    completed_date: date | None = None

    actual_start_date: date | None = None

    skip_reason: ActivitySkipReason | None = None

    skip_reason_note: str | None = None

    is_today: bool = False

    is_overdue: bool = False

    is_upcoming: bool = False

    overdue_days: int = 0

    crop_status: str

    crop_schedule_revision: int = 0

    estimated_duration_minutes: int | None = None

    reminder_hour: int | None = None

    reminder_minute: int | None = None

    updated_at: datetime | None = None


class CropTaskSummary(BaseModel):

    crop_season_id: UUID

    crop_name: str

    crop_variety: str | None = None

    status: str

    is_active: bool

    stage_id: UUID | None = None

    stage_name: str | None = None

    progress: ActivityProgressSchema


class FarmTaskSummary(BaseModel):

    farm_id: UUID

    farm_name: str

    location_label: str | None = None

    land_area: float | None = None

    land_unit: str | None = None

    is_primary: bool = False

    timezone: str | None = None

    farm_today: date | None = None

    timezone_resolved: bool = True

    crops: list[CropTaskSummary] = Field(default_factory=list)

    progress: ActivityProgressSchema = Field(
        default_factory=ActivityProgressSchema
    )


class TasksOverviewResponse(BaseModel):

    farms: list[FarmTaskSummary]

    totals: ActivityProgressSchema


# ============================================================
# SCHEDULE EDITOR PAYLOAD
# ============================================================


class CropScheduleStage(BaseModel):

    id: UUID

    name: str

    stage_order: int

    status: str

    start_day: int

    end_day: int

    planned_start_date: date | None = None

    planned_end_date: date | None = None

    started_at: date | None = None

    completed_at: date | None = None


class CropScheduleResponse(BaseModel):

    crop_season_id: UUID

    crop_name: str

    crop_variety: str | None = None

    status: str

    sowing_date: date

    expected_harvest_date: date | None = None

    schedule_revision: int

    farm_today: date | None = None

    timezone_resolved: bool = True

    stages: list[CropScheduleStage] = Field(default_factory=list)

    activities: list[FarmActivityItem] = Field(default_factory=list)

    progress: ActivityProgressSchema = Field(
        default_factory=ActivityProgressSchema
    )


class ScheduleTimelineResponse(BaseModel):

    farm_id: UUID

    farm_today: date | None = None

    timezone_resolved: bool = True

    activities: list[FarmActivityItem] = Field(default_factory=list)


# ============================================================
# SIMPLE OPERATION RESULT
# ============================================================


class ScheduleMutationResponse(BaseModel):

    crop_season_id: UUID

    schedule_revision: int

    affected_activity_ids: list[UUID] = Field(default_factory=list)

    replayed: bool = False

    message: str = "Schedule updated."


class StageImpactActivity(BaseModel):

    activity_id: UUID

    title: str

    stage_id: UUID | None = None

    stage_name: str | None = None

    scheduled_date: date

    importance: ActivityPriority


class StageStartResponse(BaseModel):

    stage: CropScheduleStage

    schedule_revision: int

    shift_days: int = 0

    affected_activities: list[StageImpactActivity] = Field(
        default_factory=list
    )


ChangeMethodLiteral = Literal["MANUAL", "AI", "SYSTEM"]
