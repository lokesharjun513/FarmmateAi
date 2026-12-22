from datetime import date, timedelta
from types import SimpleNamespace
from uuid import uuid4

import pytest

import app.modules.schedule.service as schedule_service
from app.modules.activity.models import (
    Activity,
    ActivityChangeMethod,
    ActivityEvent,
    ActivityEventType,
    ActivityPriority,
    ActivitySkipReason,
    ActivitySource,
    ActivityStatus,
    ActivityType,
)
from app.modules.crop_season.models import (
    CropSeason,
    CropSeasonStatus,
    FarmingSeason,
)
from app.modules.crop_stage.models import (
    CropStage,
    CropStageStatus,
)
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User
from app.modules.schedule.models import ScheduleOperation
from app.modules.schedule.schemas import (
    ScheduleChangeItem,
)
from app.modules.schedule.service import (
    apply_bulk_reschedule,
    build_ai_proposal,
    build_crop_schedule,
    build_farm_task_summary,
    build_schedule_timeline,
    build_tasks_overview,
    complete_activity_record,
    confirm_ai_proposal,
    correct_activity_record,
    preview_bulk_reschedule,
    reopen_activity,
    reschedule_activity,
    reschedule_stage,
    restore_activity,
    skip_activity_record,
    start_stage_on,
)
from app.shared.exceptions import (
    FarmAccessDeniedError,
    ScheduleConflictError,
    ValidationError,
)
from app.shared.progress import calculate_activity_progress

FARM_TODAY = date(2026, 12, 19)


@pytest.fixture(autouse=True)
def fixed_farm_today(monkeypatch):
    monkeypatch.setattr(
        schedule_service,
        "farm_today",
        lambda farm: FARM_TODAY,
    )


# ============================================================
# BUILDERS
# ============================================================


def make_farmer(db):
    user = User(
        id=uuid4(),
        full_name="Schedule Farmer",
        mobile=f"{uuid4().hex[:10]}",
        email=f"{uuid4().hex[:10]}@test.com",
        password_hash="hash",
        is_active=True,
    )
    db.add(user)
    db.commit()

    farmer = Farmer(
        id=uuid4(),
        user_id=user.id,
        preferred_language="English",
        experience_years=3,
        profile_completion=100,
        onboarding_completed=True,
    )
    db.add(farmer)
    db.commit()
    db.refresh(farmer)

    return farmer


def make_farm(db, farmer):
    farm = Farm(
        id=uuid4(),
        farmer_id=farmer.id,
        farm_name="Schedule Farm",
        state="Andhra Pradesh",
        district="Nellore",
        mandal="Kavali",
        village="Test Village",
        latitude=14.9167,
        longitude=79.9944,
        timezone="Asia/Kolkata",
        land_area=5.0,
        land_unit="Acres",
        is_primary=True,
    )
    db.add(farm)
    db.commit()
    db.refresh(farm)

    return farm


def make_crop(
    db,
    farm,
    *,
    status=CropSeasonStatus.ACTIVE,
    sowing_date=FARM_TODAY - timedelta(days=30),
    name="Rice",
):
    crop = CropSeason(
        farm_id=farm.id,
        crop_name=name,
        crop_variety="BPT",
        land_area=1.0,
        land_unit="Acres",
        season=FarmingSeason.KHARIF,
        year=2026,
        sowing_date=sowing_date,
        expected_harvest_date=sowing_date + timedelta(days=120),
        status=status,
        is_active=status == CropSeasonStatus.ACTIVE,
    )
    db.add(crop)
    db.commit()
    db.refresh(crop)

    return crop


def make_stage(
    db,
    crop,
    *,
    order=1,
    status=CropStageStatus.PENDING,
    start_day=None,
    end_day=None,
    started_at=None,
):
    start_day = start_day or (order - 1) * 20 + 1
    end_day = end_day or start_day + 19

    stage = CropStage(
        crop_season_id=crop.id,
        name=f"Stage {order}",
        stage_order=order,
        start_day=start_day,
        end_day=end_day,
        status=status,
        started_at=started_at,
        completed_at=None,
    )
    db.add(stage)
    db.commit()
    db.refresh(stage)

    return stage


def make_activity(
    db,
    crop,
    *,
    stage=None,
    scheduled_date=FARM_TODAY,
    status=ActivityStatus.PENDING,
    priority=ActivityPriority.MEDIUM,
    activity_type=ActivityType.IRRIGATION,
    title="Irrigation",
):
    completed_date = None

    if status in (ActivityStatus.COMPLETED, ActivityStatus.SKIPPED):
        completed_date = FARM_TODAY

    activity = Activity(
        crop_season_id=crop.id,
        stage_id=stage.id if stage else None,
        activity_type=activity_type,
        title=title,
        description="Do the work.",
        scheduled_date=scheduled_date,
        original_scheduled_date=scheduled_date,
        completed_date=completed_date,
        status=status,
        priority=priority,
        source=ActivitySource.AI_PLANNED,
    )
    db.add(activity)
    db.commit()
    db.refresh(activity)

    return activity


def make_env(db):
    farmer = make_farmer(db)
    farm = make_farm(db, farmer)
    crop = make_crop(db, farm)

    return farmer, farm, crop


# ============================================================
# PROGRESS DEFINITION
# ============================================================


def make_progress_activity(status, scheduled):
    return SimpleNamespace(status=status, scheduled_date=scheduled)


def test_progress_empty_plan_has_no_percentage():
    progress = calculate_activity_progress([], FARM_TODAY)

    assert progress.total == 0
    assert progress.percentage is None
    assert progress.label == "No activities planned"


def test_progress_counts_completed_only_as_completion():
    activities = [
        make_progress_activity(ActivityStatus.COMPLETED, FARM_TODAY),
        make_progress_activity(ActivityStatus.SKIPPED, FARM_TODAY),
        make_progress_activity(
            ActivityStatus.PENDING, FARM_TODAY - timedelta(days=2)
        ),
        make_progress_activity(ActivityStatus.PENDING, FARM_TODAY),
        make_progress_activity(
            ActivityStatus.IN_PROGRESS, FARM_TODAY + timedelta(days=2)
        ),
    ]

    progress = calculate_activity_progress(activities, FARM_TODAY)

    assert progress.total == 5
    assert progress.completed == 1
    assert progress.skipped == 1
    assert progress.pending == 3
    assert progress.overdue == 1
    assert progress.today == 1
    assert progress.resolved == 2
    assert progress.percentage == 20


def test_progress_never_rounds_up_to_false_100():
    activities = [
        make_progress_activity(ActivityStatus.COMPLETED, FARM_TODAY)
        for _ in range(199)
    ] + [make_progress_activity(ActivityStatus.PENDING, FARM_TODAY)]

    progress = calculate_activity_progress(activities, FARM_TODAY)

    assert progress.percentage == 99


# ============================================================
# ACTIVITY RESCHEDULE
# ============================================================


def test_reschedule_preserves_original_and_bumps_revision(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop, scheduled_date=FARM_TODAY)

    result = reschedule_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        scheduled_date=FARM_TODAY + timedelta(days=3),
        expected_revision=0,
        client_operation_id="op-reschedule-0001",
    )

    db.refresh(activity)
    db.refresh(crop)

    assert activity.scheduled_date == FARM_TODAY + timedelta(days=3)
    assert activity.original_scheduled_date == FARM_TODAY
    assert crop.schedule_revision == 1
    assert result["schedule_revision"] == 1

    event = db.query(ActivityEvent).one()
    assert event.event_type == ActivityEventType.RESCHEDULED
    assert event.change_method == ActivityChangeMethod.MANUAL
    assert event.previous_scheduled_date == FARM_TODAY
    assert event.new_scheduled_date == FARM_TODAY + timedelta(days=3)


def test_reschedule_rejects_stale_revision(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    reschedule_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        scheduled_date=FARM_TODAY + timedelta(days=1),
        expected_revision=0,
        client_operation_id="op-stale-0001",
    )

    with pytest.raises(ScheduleConflictError):
        reschedule_activity(
            db,
            activity_id=activity.id,
            farmer=farmer,
            scheduled_date=FARM_TODAY + timedelta(days=2),
            expected_revision=0,
            client_operation_id="op-stale-0002",
        )


def test_reschedule_replay_is_idempotent(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    first = reschedule_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        scheduled_date=FARM_TODAY + timedelta(days=4),
        expected_revision=0,
        client_operation_id="op-replay-0001",
    )

    second = reschedule_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        scheduled_date=FARM_TODAY + timedelta(days=4),
        expected_revision=0,
        client_operation_id="op-replay-0001",
    )

    db.refresh(crop)

    assert first["schedule_revision"] == 1
    assert second["replayed"] is True
    assert crop.schedule_revision == 1
    assert db.query(ActivityEvent).count() == 1
    assert db.query(ScheduleOperation).count() == 1


def test_reschedule_replay_with_different_payload_is_rejected(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    reschedule_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        scheduled_date=FARM_TODAY + timedelta(days=1),
        expected_revision=0,
        client_operation_id="op-conflict-0001",
    )

    with pytest.raises(ScheduleConflictError):
        reschedule_activity(
            db,
            activity_id=activity.id,
            farmer=farmer,
            scheduled_date=FARM_TODAY + timedelta(days=2),
            expected_revision=1,
            client_operation_id="op-conflict-0001",
        )


def test_reschedule_rejects_resolved_activity(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop, status=ActivityStatus.COMPLETED)

    with pytest.raises(ValidationError):
        reschedule_activity(
            db,
            activity_id=activity.id,
            farmer=farmer,
            scheduled_date=FARM_TODAY + timedelta(days=1),
        )


def test_reschedule_rejects_cross_account(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    other_farmer = make_farmer(db)

    with pytest.raises(FarmAccessDeniedError):
        reschedule_activity(
            db,
            activity_id=activity.id,
            farmer=other_farmer,
            scheduled_date=FARM_TODAY + timedelta(days=1),
        )


# ============================================================
# COMPLETE / SKIP / RESTORE / REOPEN / CORRECT
# ============================================================


def test_complete_records_actual_historical_date(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(
        db,
        crop,
        scheduled_date=FARM_TODAY - timedelta(days=5),
    )

    historical = FARM_TODAY - timedelta(days=3)

    complete_activity_record(
        db,
        activity_id=activity.id,
        farmer=farmer,
        completed_date=historical,
        expected_revision=0,
        client_operation_id="op-complete-0001",
    )

    db.refresh(activity)

    assert activity.status == ActivityStatus.COMPLETED
    assert activity.completed_date == historical

    event = db.query(ActivityEvent).one()
    assert event.event_type == ActivityEventType.COMPLETED


def test_complete_rejects_future_date(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    with pytest.raises(ValidationError):
        complete_activity_record(
            db,
            activity_id=activity.id,
            farmer=farmer,
            completed_date=FARM_TODAY + timedelta(days=1),
        )


def test_skip_requires_reason_and_note_for_other(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    with pytest.raises(ValidationError):
        skip_activity_record(
            db,
            activity_id=activity.id,
            farmer=farmer,
            skip_reason=ActivitySkipReason.OTHER,
            skip_reason_note="ab",
        )

    skip_activity_record(
        db,
        activity_id=activity.id,
        farmer=farmer,
        skip_reason=ActivitySkipReason.OTHER,
        skip_reason_note="Heavy unseasonal rain flooded the field.",
    )

    db.refresh(activity)

    assert activity.status == ActivityStatus.SKIPPED
    assert activity.skip_reason == ActivitySkipReason.OTHER
    assert activity.completed_date == FARM_TODAY


def test_restore_skipped_keeps_history(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    skip_activity_record(
        db,
        activity_id=activity.id,
        farmer=farmer,
        skip_reason=ActivitySkipReason.RAIN_OR_WEATHER,
    )

    restore_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        expected_revision=1,
    )

    db.refresh(activity)

    assert activity.status == ActivityStatus.PENDING
    assert activity.completed_date is None
    assert activity.skip_reason is None

    events = db.query(ActivityEvent).all()

    by_type = {item.event_type: item for item in events}

    assert set(by_type) == {
        ActivityEventType.SKIPPED,
        ActivityEventType.RESTORED,
    }
    assert by_type[ActivityEventType.RESTORED].skip_reason == (
        "RAIN_OR_WEATHER"
    )


def test_reopen_completed_activity(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop, status=ActivityStatus.COMPLETED)

    reopen_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        note="Marked complete by mistake.",
    )

    db.refresh(activity)

    assert activity.status == ActivityStatus.PENDING
    assert activity.completed_date is None


def test_correct_resolved_record_is_audited(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop, status=ActivityStatus.COMPLETED)

    corrected = FARM_TODAY - timedelta(days=2)

    correct_activity_record(
        db,
        activity_id=activity.id,
        farmer=farmer,
        completed_date=corrected,
        note="Actual completion was two days earlier.",
    )

    db.refresh(activity)

    assert activity.completed_date == corrected

    event = db.query(ActivityEvent).one()
    assert event.event_type == ActivityEventType.CORRECTED
    assert event.previous_completed_date == FARM_TODAY
    assert event.new_completed_date == corrected


# ============================================================
# STAGE START
# ============================================================


def test_start_stage_early_records_actual_date_and_impact(db):
    farmer, farm, crop = make_env(db)

    stage_one = make_stage(db, crop, order=1)
    stage_two = make_stage(db, crop, order=2)

    future_activity = make_activity(
        db,
        crop,
        stage=stage_two,
        scheduled_date=FARM_TODAY + timedelta(days=20),
        title="Second stage irrigation",
    )

    result = start_stage_on(
        db,
        stage_id=stage_one.id,
        farmer=farmer,
        started_on=FARM_TODAY,
        expected_revision=0,
        client_operation_id="op-stage-early-0001",
    )

    db.refresh(stage_one)
    db.refresh(crop)

    assert stage_one.status == CropStageStatus.ACTIVE
    assert stage_one.started_at == FARM_TODAY
    assert result.shift_days == (FARM_TODAY - crop.sowing_date).days
    assert [item.activity_id for item in result.affected_activities] == [
        future_activity.id
    ]
    assert crop.schedule_revision == 1


def test_start_stage_late_returns_positive_shift(db):
    farmer, farm, crop = make_env(db)

    stage = make_stage(
        db,
        crop,
        order=1,
        start_day=1,
        end_day=10,
    )

    planned = crop.sowing_date

    late_date = planned + timedelta(days=16)

    result = start_stage_on(
        db,
        stage_id=stage.id,
        farmer=farmer,
        started_on=late_date,
    )

    assert result.shift_days == 16


def test_start_stage_rejects_out_of_order(db):
    farmer, farm, crop = make_env(db)

    make_stage(db, crop, order=1)
    stage_two = make_stage(db, crop, order=2)

    with pytest.raises(ValidationError):
        start_stage_on(
            db,
            stage_id=stage_two.id,
            farmer=farmer,
            started_on=FARM_TODAY,
        )


def test_start_stage_rejects_future_date(db):
    farmer, farm, crop = make_env(db)
    stage = make_stage(db, crop, order=1)

    with pytest.raises(ValidationError):
        start_stage_on(
            db,
            stage_id=stage.id,
            farmer=farmer,
            started_on=FARM_TODAY + timedelta(days=1),
        )


def test_reschedule_stage_sets_overrides(db):
    farmer, farm, crop = make_env(db)
    stage = make_stage(db, crop, order=1)

    new_start = FARM_TODAY + timedelta(days=3)

    reschedule_stage(
        db,
        stage_id=stage.id,
        farmer=farmer,
        planned_start_date=new_start,
        planned_end_date=new_start + timedelta(days=9),
        expected_revision=0,
    )

    db.refresh(stage)

    assert stage.planned_start_date == new_start
    assert stage.planned_end_date == new_start + timedelta(days=9)


def test_reschedule_completed_stage_rejected(db):
    farmer, farm, crop = make_env(db)

    stage = make_stage(
        db,
        crop,
        order=1,
        status=CropStageStatus.COMPLETED,
    )

    with pytest.raises(ValidationError):
        reschedule_stage(
            db,
            stage_id=stage.id,
            farmer=farmer,
            planned_start_date=FARM_TODAY,
        )


# ============================================================
# BULK PREVIEW / APPLY
# ============================================================


def test_bulk_preview_reports_unknown_and_resolved(db):
    farmer, farm, crop = make_env(db)

    open_activity = make_activity(db, crop, title="Open")
    resolved = make_activity(
        db,
        crop,
        status=ActivityStatus.COMPLETED,
        title="Done",
    )

    preview = preview_bulk_reschedule(
        db,
        crop_id=crop.id,
        farmer=farmer,
        changes=[
            ScheduleChangeItem(
                activity_id=open_activity.id,
                scheduled_date=FARM_TODAY + timedelta(days=2),
            ),
            ScheduleChangeItem(
                activity_id=resolved.id,
                scheduled_date=FARM_TODAY + timedelta(days=2),
            ),
            ScheduleChangeItem(
                activity_id=uuid4(),
                scheduled_date=FARM_TODAY + timedelta(days=2),
            ),
        ],
    )

    assert preview.schedule_revision == 0
    assert len(preview.blocking_errors) == 2
    assert any("does not belong" in item for item in preview.blocking_errors)
    assert any("already resolved" in item for item in preview.blocking_errors)


def test_bulk_apply_is_atomic_and_bumps_once(db):
    farmer, farm, crop = make_env(db)

    first = make_activity(db, crop, title="First")
    second = make_activity(db, crop, title="Second")

    result = apply_bulk_reschedule(
        db,
        crop_id=crop.id,
        farmer=farmer,
        changes=[
            ScheduleChangeItem(
                activity_id=first.id,
                scheduled_date=FARM_TODAY + timedelta(days=1),
            ),
            ScheduleChangeItem(
                activity_id=second.id,
                scheduled_date=FARM_TODAY + timedelta(days=2),
            ),
        ],
        expected_revision=0,
        client_operation_id="op-bulk-0001",
    )

    db.refresh(first)
    db.refresh(second)
    db.refresh(crop)

    assert result.applied_count == 2
    assert crop.schedule_revision == 1
    assert first.scheduled_date == FARM_TODAY + timedelta(days=1)
    assert second.scheduled_date == FARM_TODAY + timedelta(days=2)
    assert db.query(ActivityEvent).count() == 2


def test_bulk_apply_rejects_stale_revision_without_partial_changes(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    reschedule_activity(
        db,
        activity_id=activity.id,
        farmer=farmer,
        scheduled_date=FARM_TODAY + timedelta(days=1),
        expected_revision=0,
    )

    original = activity.scheduled_date

    with pytest.raises(ScheduleConflictError):
        apply_bulk_reschedule(
            db,
            crop_id=crop.id,
            farmer=farmer,
            changes=[
                ScheduleChangeItem(
                    activity_id=activity.id,
                    scheduled_date=FARM_TODAY + timedelta(days=8),
                )
            ],
            expected_revision=0,
            client_operation_id="op-bulk-stale-01",
        )

    db.refresh(activity)
    assert activity.scheduled_date == original


def test_bulk_apply_replay_returns_stored_result(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    first = apply_bulk_reschedule(
        db,
        crop_id=crop.id,
        farmer=farmer,
        changes=[
            ScheduleChangeItem(
                activity_id=activity.id,
                scheduled_date=FARM_TODAY + timedelta(days=3),
            )
        ],
        expected_revision=0,
        client_operation_id="op-bulk-replay-01",
    )

    second = apply_bulk_reschedule(
        db,
        crop_id=crop.id,
        farmer=farmer,
        changes=[
            ScheduleChangeItem(
                activity_id=activity.id,
                scheduled_date=FARM_TODAY + timedelta(days=3),
            )
        ],
        expected_revision=0,
        client_operation_id="op-bulk-replay-01",
    )

    db.refresh(crop)

    assert first.replayed is False
    assert second.replayed is True
    assert crop.schedule_revision == 1


# ============================================================
# AI PROPOSAL
# ============================================================


class FakeProvider:
    def __init__(self, response: str):
        self.response = response
        self.calls = []

    async def generate(self, **kwargs):
        self.calls.append(kwargs)
        return self.response


@pytest.mark.asyncio
async def test_ai_proposal_validates_and_returns_preview(db):
    farmer, farm, crop = make_env(db)
    stage = make_stage(db, crop, order=1, start_day=1, end_day=30)
    activity = make_activity(db, crop, stage=stage)

    proposed = FARM_TODAY + timedelta(days=2)

    provider = FakeProvider(
        '{"rationale": "Soil is dry", "changes": ['
        f'{{"activity_id": "{activity.id}", '
        f'"scheduled_date": "{proposed.isoformat()}"}}'
        + "]}"
    )

    proposal = await build_ai_proposal(
        db,
        crop_id=crop.id,
        farmer=farmer,
        provider=provider,
    )

    assert proposal.base_revision == 0
    assert proposal.changes[0].proposed_date == proposed
    assert proposal.rationale == "Soil is dry"
    assert len(provider.calls) == 1


@pytest.mark.asyncio
async def test_ai_proposal_rejects_unknown_activity(db):
    farmer, farm, crop = make_env(db)
    make_activity(db, crop)

    provider = FakeProvider(
        '{"rationale": "x", "changes": ['
        f'{{"activity_id": "{uuid4()}", '
        f'"scheduled_date": "{FARM_TODAY.isoformat()}"}}'
        + "]}"
    )

    with pytest.raises(ValidationError):
        await build_ai_proposal(
            db,
            crop_id=crop.id,
            farmer=farmer,
            provider=provider,
        )


@pytest.mark.asyncio
async def test_ai_proposal_rejects_completed_activity(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop, status=ActivityStatus.COMPLETED)

    provider = FakeProvider(
        '{"rationale": "x", "changes": ['
        f'{{"activity_id": "{activity.id}", '
        f'"scheduled_date": "{FARM_TODAY.isoformat()}"}}'
        + "]}"
    )

    with pytest.raises(ValidationError):
        await build_ai_proposal(
            db,
            crop_id=crop.id,
            farmer=farmer,
            provider=provider,
        )


@pytest.mark.asyncio
async def test_ai_proposal_rejects_duplicate_activities(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    provider = FakeProvider(
        '{"rationale": "x", "changes": ['
        f'{{"activity_id": "{activity.id}", '
        f'"scheduled_date": "{FARM_TODAY.isoformat()}"}},'
        f'{{"activity_id": "{activity.id}", '
        f'"scheduled_date": "{(FARM_TODAY + timedelta(days=1)).isoformat()}"}}'
        + "]}"
    )

    with pytest.raises(ValidationError):
        await build_ai_proposal(
            db,
            crop_id=crop.id,
            farmer=farmer,
            provider=provider,
        )


@pytest.mark.asyncio
async def test_ai_proposal_rejects_stage_dependency_violation(db):
    farmer, farm, crop = make_env(db)
    stage = make_stage(db, crop, order=1, start_day=30, end_day=50)
    activity = make_activity(db, crop, stage=stage)

    planned_start = crop.sowing_date + timedelta(days=29)

    provider = FakeProvider(
        '{"rationale": "x", "changes": ['
        f'{{"activity_id": "{activity.id}", '
        f'"scheduled_date": "{(planned_start - timedelta(days=5)).isoformat()}"}}'
        + "]}"
    )

    with pytest.raises(ValidationError):
        await build_ai_proposal(
            db,
            crop_id=crop.id,
            farmer=farmer,
            provider=provider,
        )


@pytest.mark.asyncio
async def test_ai_proposal_rejects_fabricated_fields(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    provider = FakeProvider(
        '{"rationale": "x", "changes": ['
        f'{{"activity_id": "{activity.id}", '
        f'"scheduled_date": "{FARM_TODAY.isoformat()}", '
        '"new_activity": "Spray pesticide"}]}'
    )

    with pytest.raises(ValidationError):
        await build_ai_proposal(
            db,
            crop_id=crop.id,
            farmer=farmer,
            provider=provider,
        )


def test_confirm_ai_proposal_rejects_stale_base_revision(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    with pytest.raises(ScheduleConflictError):
        confirm_ai_proposal(
            db,
            crop_id=crop.id,
            farmer=farmer,
            changes=[
                ScheduleChangeItem(
                    activity_id=activity.id,
                    scheduled_date=FARM_TODAY + timedelta(days=1),
                )
            ],
            base_revision=5,
            client_operation_id="op-ai-stale-01",
        )


def test_confirm_ai_proposal_applies_with_ai_method(db):
    farmer, farm, crop = make_env(db)
    activity = make_activity(db, crop)

    result = confirm_ai_proposal(
        db,
        crop_id=crop.id,
        farmer=farmer,
        changes=[
            ScheduleChangeItem(
                activity_id=activity.id,
                scheduled_date=FARM_TODAY + timedelta(days=2),
            )
        ],
        base_revision=0,
        client_operation_id="op-ai-confirm-01",
        rationale="Weather-driven adjustment",
    )

    assert result.applied_count == 1

    event = db.query(ActivityEvent).one()
    assert event.change_method == ActivityChangeMethod.AI


# ============================================================
# TASKS WORKSPACE READ MODELS
# ============================================================


def test_farm_summary_excludes_harvested_crop(db):
    farmer, farm, crop = make_env(db)

    make_activity(
        db,
        crop,
        status=ActivityStatus.COMPLETED,
        title="Done",
    )

    harvested = make_crop(
        db,
        farm,
        status=CropSeasonStatus.HARVESTED,
        name="Old Rice",
    )

    make_activity(
        db,
        harvested,
        status=ActivityStatus.PENDING,
        title="Old pending",
    )

    summary = build_farm_task_summary(db, farm=farm)

    assert [item.crop_name for item in summary.crops] == ["Rice"]
    assert summary.progress.total == 1
    assert summary.progress.completed == 1
    assert summary.progress.percentage == 100


def test_tasks_overview_empty_farm_has_no_misleading_percentage(db):
    farmer = make_farmer(db)

    make_farm(db, farmer)

    overview = build_tasks_overview(db, farmer=farmer)

    assert len(overview.farms) == 1
    assert overview.farms[0].progress.percentage is None
    assert overview.farms[0].progress.label == "No activities planned"
    assert overview.totals.percentage is None


def test_tasks_overview_multiple_crops_aggregate(db):
    farmer, farm, crop = make_env(db)

    make_activity(db, crop, status=ActivityStatus.COMPLETED)
    make_activity(db, crop, status=ActivityStatus.PENDING)

    second = make_crop(db, farm, name="Groundnut")

    make_activity(db, second, status=ActivityStatus.SKIPPED)
    make_activity(db, second, status=ActivityStatus.PENDING)

    overview = build_tasks_overview(db, farmer=farmer)

    assert overview.totals.total == 4
    assert overview.totals.completed == 1
    assert overview.totals.skipped == 1
    assert overview.totals.pending == 2
    assert overview.totals.percentage == 25


def test_farm_timeline_marks_today_and_overdue(db):
    farmer, farm, crop = make_env(db)

    make_activity(
        db,
        crop,
        scheduled_date=FARM_TODAY - timedelta(days=2),
        title="Overdue",
    )
    make_activity(db, crop, scheduled_date=FARM_TODAY, title="Today")
    make_activity(
        db,
        crop,
        scheduled_date=FARM_TODAY + timedelta(days=2),
        title="Upcoming",
    )

    timeline = build_schedule_timeline(db, farm=farm)

    by_title = {item.title: item for item in timeline.activities}

    assert by_title["Overdue"].is_overdue is True
    assert by_title["Overdue"].overdue_days == 2
    assert by_title["Today"].is_today is True
    assert by_title["Upcoming"].is_upcoming is True


def test_crop_schedule_exposes_stage_planned_dates(db):
    farmer, farm, crop = make_env(db)

    stage = make_stage(db, crop, order=1, start_day=5, end_day=15)

    schedule = build_crop_schedule(db, crop_id=crop.id, farmer=farmer)

    assert schedule.stages[0].id == stage.id
    assert schedule.stages[0].planned_start_date == (
        crop.sowing_date + timedelta(days=4)
    )
    assert schedule.stages[0].planned_end_date == (
        crop.sowing_date + timedelta(days=14)
    )
