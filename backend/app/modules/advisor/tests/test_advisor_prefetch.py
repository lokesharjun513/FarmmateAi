"""Deterministic tests for the prefetched advisor path used by the dashboard."""

import asyncio
from datetime import date, timedelta
from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.modules.advisor.schemas import AdvicePriority, DailyAdvisorResponse
from app.modules.advisor.service import AdvisorService, _ADVISOR_TASKS
from app.shared.exceptions import ValidationError


class _FailIfCalledRepository:
    def __init__(self, method_names):
        self.calls = []
        for name in method_names:
            setattr(self, name, self._make(name))

    def _make(self, name):
        def _method(*args, **kwargs):
            self.calls.append((name, args, kwargs))
            raise AssertionError(f"unexpected repository call: {name}")

        return _method


class _RecordingRepositories:
    def __init__(self, *, farms=None, crop=None, activities=None):
        self.farms = farms or []
        self.crop = crop
        self.activities = activities or []
        self.calls = []

    def get_all_by_farmer(self, farmer_id):
        self.calls.append(("farms", farmer_id))
        return self.farms

    def get_active_by_farm(self, farm_id):
        self.calls.append(("crop", farm_id))
        return self.crop

    def get_today_activities(self, crop_id, today):
        self.calls.append(("activities", crop_id, today))
        return self.activities


class _WeatherStub:
    def __init__(self):
        self.calls = []

    async def get_current_weather(self, *, latitude, longitude, location):
        self.calls.append((latitude, longitude, location))
        return SimpleNamespace(
            data=SimpleNamespace(
                weather_condition="Clear Sky",
                temperature=32.5,
                humidity=70,
                rain_probability=20,
            )
        )


class _PlannerStub:
    def __init__(self):
        self.contexts = []

    async def generate_daily_advice(self, *, context):
        self.contexts.append(context)
        return DailyAdvisorResponse(
            summary="Normal farm activities are suitable today.",
            warnings=[],
            recommendations=["Check field moisture."],
            priority=AdvicePriority.LOW,
        )


def _farmer():
    return SimpleNamespace(id=uuid4())


def _farm(*, is_primary=True, latitude=14.4426, longitude=79.9865):
    return SimpleNamespace(
        id=uuid4(),
        is_primary=is_primary,
        latitude=latitude,
        longitude=longitude,
        village="Kavali",
        district="Nellore",
        soil_type="Clay Loam",
        timezone="Asia/Kolkata",
    )


def _crop(sowing_date=None):
    return SimpleNamespace(
        id=uuid4(),
        crop_name="Rice",
        crop_variety="BPT 5204",
        sowing_date=sowing_date or date(2026, 5, 1),
    )


def _activity(title="Irrigate field"):
    return SimpleNamespace(id=uuid4(), title=title)


def _raw_weather():
    return SimpleNamespace(
        weather_condition="Clear Sky",
        temperature=32.5,
        humidity=70,
        rain_probability=20,
    )


def _service(repos):
    service = AdvisorService(
        farm_repository=repos,
        crop_repository=repos,
        activity_repository=repos,
    )
    service.weather_service = _WeatherStub()
    service.planner = _PlannerStub()
    return service


@pytest.mark.asyncio
async def test_prefetched_uses_dashboard_context_without_repository_or_weather_calls():
    farmer = _farmer()
    non_primary = _farm(is_primary=False)
    primary = _farm(is_primary=True)
    crop = _crop()
    activities = [_activity("Irrigate field"), _activity("Apply fertilizer")]
    weather = _raw_weather()
    repos = _FailIfCalledRepository(
        [
            "get_all_by_farmer",
            "get_active_by_farm",
            "get_today_activities",
        ]
    )
    service = _service(repos)
    today = date(2026, 6, 15)

    result = await service.get_today_advice_prefetched(
        farmer,
        farms=[non_primary, primary],
        active_crop=crop,
        today=today,
        activities=activities,
        weather=weather,
    )

    assert result is None
    await asyncio.gather(*_ADVISOR_TASKS)
    result = await service.get_today_advice_prefetched(
        farmer, farms=[non_primary, primary], active_crop=crop, today=today,
        activities=activities, weather=weather,
    )
    assert repos.calls == []
    assert service.weather_service.calls == []
    assert result.summary == "Normal farm activities are suitable today."
    assert len(service.planner.contexts) == 1

    context = service.planner.contexts[0]
    assert context.crop_name == "Rice"
    assert context.crop_variety == "BPT 5204"
    assert context.crop_age_days == (today - crop.sowing_date).days
    assert context.soil_type == "Clay Loam"
    assert context.location == "Nellore"
    assert context.weather == "Clear Sky"
    assert context.temperature == 32.5
    assert context.humidity == 70
    assert context.rain_probability == 20
    assert context.today_activities == [
        "Irrigate field",
        "Apply fertilizer",
    ]


@pytest.mark.asyncio
async def test_prefetched_without_weather_does_not_block_dashboard():
    farmer = _farmer()
    farm = _farm()
    crop = _crop(sowing_date=date(2026, 5, 1))
    repos = _FailIfCalledRepository(
        [
            "get_all_by_farmer",
            "get_active_by_farm",
            "get_today_activities",
        ]
    )
    service = _service(repos)

    with pytest.raises(ValidationError, match="Weather unavailable"):
        await service.get_today_advice_prefetched(
            farmer, farms=[farm], active_crop=crop, today=date(2026, 6, 15),
            activities=[], weather=None,
        )
    assert repos.calls == []
    assert service.weather_service.calls == []


@pytest.mark.asyncio
async def test_local_dashboard_advice_without_weather_uses_current_tasks(db):
    from app.modules.activity.models import ActivityStatus

    repos = _FailIfCalledRepository([])
    repos.db = db
    service = _service(repos)
    day = date(2026, 6, 15)
    farm = _farm(latitude=None, longitude=None)
    farm.state = "Telangana"
    args = dict(farms=[farm], active_crop=_crop(), today=day, weather=None)

    pending = _activity(title="Inspect seedlings")
    pending.status = ActivityStatus.PENDING
    first = await service.get_today_advice_prefetched(
        _farmer(), activities=[pending], **args,
    )
    assert first.recommendations == ["Inspect seedlings"]
    assert "Live weather is unavailable" in first.summary
    assert any("No verified growth-stage guidance" in item for item in first.warnings)
    pending.status = ActivityStatus.COMPLETED
    second = await service.get_today_advice_prefetched(
        _farmer(), activities=[pending], **args,
    )
    assert second.recommendations == []
    assert "No outstanding tasks" in second.summary
    args["active_crop"] = None
    no_crop = await service.get_today_advice_prefetched(
        _farmer(), activities=[], **args,
    )
    assert "No active crop" in no_crop.summary
    assert service.weather_service.calls == []


@pytest.mark.asyncio
async def test_prefetched_falls_back_for_missing_repository_context(monkeypatch):
    monkeypatch.setattr(
        "app.modules.advisor.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )
    farmer = _farmer()
    farm = _farm()
    crop = _crop()
    activities = [_activity()]
    repos = _RecordingRepositories(
        farms=[farm],
        crop=crop,
        activities=activities,
    )
    service = _service(repos)
    today = date(2026, 6, 15)
    weather = _raw_weather()

    # Weather is provided but farms/activities are omitted: the method
    # falls back to the repository only for those missing collections.
    await service.get_today_advice_prefetched(
        farmer,
        active_crop=crop,
        today=today,
        weather=weather,
    )

    assert repos.calls == [
        ("farms", farmer.id),
        ("activities", crop.id, today),
    ]
    assert service.weather_service.calls == []


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("overrides", "message"),
    [
        (
            {"farms": []},
            "Farmer has no farms.",
        ),
        (
            {
                "farms": [
                    _farm(latitude=None, longitude=None),
                ]
            },
            "Farm location is required to generate daily advice.",
        ),
        (
            {"active_crop": None},
            "No active crop season found.",
        ),
        (
            {"today": None},
            "Farm timezone is not set.",
        ),
    ],
)
async def test_prefetched_preserves_validation_error_order(
    overrides, message
):
    farmer = _farmer()
    farm = _farm()
    crop = _crop()
    repos = _FailIfCalledRepository(
        [
            "get_all_by_farmer",
            "get_active_by_farm",
            "get_today_activities",
        ]
    )
    service = _service(repos)

    arguments = {
        "farms": [farm],
        "active_crop": crop,
        "today": date(2026, 6, 15),
        "activities": [],
        "weather": _raw_weather(),
    }
    arguments.update(overrides)

    with pytest.raises(ValidationError, match=message):
        await service.get_today_advice_prefetched(
            farmer,
            **arguments,
        )

    assert repos.calls == []
    assert service.weather_service.calls == []
    assert service.planner.contexts == []


@pytest.mark.asyncio
async def test_prefetched_timezone_still_raises_when_today_not_provided():
    farmer = _farmer()
    farm = _farm()
    crop = _crop()
    repos = _FailIfCalledRepository(
        [
            "get_all_by_farmer",
            "get_active_by_farm",
            "get_today_activities",
        ]
    )
    service = _service(repos)

    # Dashboard passes today=None when the farm timezone is unresolved;
    # prefetched mode must fail identically to the original path.
    with pytest.raises(ValidationError) as exc_info:
        await service.get_today_advice_prefetched(
            farmer,
            farms=[farm],
            active_crop=crop,
            today=None,
            activities=[],
            weather=None,
        )

    assert "Farm timezone is not set." in str(exc_info.value)
    assert repos.calls == []
    assert service.weather_service.calls == []
