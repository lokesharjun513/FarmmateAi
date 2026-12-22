"""Dashboard aggregation across multiple farms, mixed units and tasks."""

from datetime import date
from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.modules.activity.models import ActivityStatus
from app.modules.dashboard.service import DashboardService


class _FarmRepository:
    def __init__(self, farms):
        self.farms = farms

    def get_all_by_farmer(self, farmer_id):
        return self.farms


class _CropRepository:
    def __init__(self, active_by_farm):
        self.active_by_farm = active_by_farm

    def get_active_by_farm(self, farm_id):
        return self.active_by_farm.get(farm_id)


class _CropStageRepository:
    def get_active_by_crop_season(self, crop_id):
        return None

    def get_first_pending_stage(self, crop_id):
        return None

    def get_next_stage(self, *, crop_season_id, current_stage_order):
        return None


class _ActivityRepository:
    def __init__(self, today_by_crop, all_by_crop):
        self.today_by_crop = today_by_crop
        self.all_by_crop = all_by_crop
        self.today_calls = []

    def get_today_activities(self, crop_id, today):
        self.today_calls.append((crop_id, today))
        return list(self.today_by_crop.get((crop_id, today), []))

    def get_all_by_crop_season(self, crop_id):
        return list(self.all_by_crop.get(crop_id, []))


class _SessionRepository:
    def get_active_session(self, farmer_id):
        return None


class _WeatherService:
    def __init__(self, result=None, error=None):
        self.result = result
        self.error = error
        self.calls = []

    async def get_current_weather(self, *, latitude, longitude, location):
        self.calls.append((latitude, longitude, location))

        if self.error is not None:
            raise self.error

        return SimpleNamespace(data=self.result)


class _AdvisorService:
    def __init__(self):
        self.calls = 0

    async def get_today_advice(self, farmer):
        self.calls += 1
        return SimpleNamespace(summary="Irrigate lightly.", priority="LOW")


def _farm(
    *,
    name="Farm",
    is_primary=False,
    timezone="Asia/Kolkata",
    land_area=1.0,
    land_unit="Acres",
    latitude=14.4,
    longitude=79.9,
):
    return SimpleNamespace(
        id=uuid4(),
        farm_name=name,
        village="Village",
        mandal="Mandal",
        district="District",
        state="Andhra Pradesh",
        latitude=latitude,
        longitude=longitude,
        timezone=timezone,
        soil_type="Clay",
        water_source="Borewell",
        water_availability="HIGH",
        irrigation_method="Drip",
        land_area=land_area,
        land_unit=land_unit,
        is_primary=is_primary,
    )


def _crop(name="Rice", status="ACTIVE", is_active=True):
    return SimpleNamespace(
        id=uuid4(),
        crop_name=name,
        crop_variety=None,
        season=SimpleNamespace(value="KHARIF"),
        year=2026,
        status=SimpleNamespace(value=status),
        is_active=is_active,
        sowing_date=date(2026, 5, 1),
        expected_harvest_date=date(2026, 9, 1),
        harvested_date=None,
        land_area=1.0,
        land_unit="Acres",
    )


def _activity(
    *,
    title="Task",
    status=ActivityStatus.PENDING,
    day=date(2026, 6, 15),
):
    return SimpleNamespace(
        id=uuid4(),
        title=title,
        description=None,
        activity_type=SimpleNamespace(value="IRRIGATION"),
        priority=SimpleNamespace(value="HIGH"),
        status=status,
        scheduled_date=day,
        completed_date=None,
        source=None,
    )


def _farmer():
    return SimpleNamespace(
        id=uuid4(),
        preferred_language="English",
        user=SimpleNamespace(full_name="Test Farmer"),
    )


def _service(
    *,
    farms,
    active_by_farm,
    today_by_crop=None,
    all_by_crop=None,
    weather_service=None,
    advisor_service=None,
):
    return DashboardService(
        farm_repository=_FarmRepository(farms),
        crop_repository=_CropRepository(active_by_farm),
        crop_stage_repository=_CropStageRepository(),
        activity_repository=_ActivityRepository(
            today_by_crop or {},
            all_by_crop or {},
        ),
        session_repository=_SessionRepository(),
        weather_service=weather_service or _WeatherService(),
        advisor_service=advisor_service or _AdvisorService(),
    )


@pytest.mark.asyncio
async def test_dashboard_with_no_farms(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )

    service = _service(farms=[], active_by_farm={})

    result = await service.get_dashboard(_farmer())

    assert result.farm is None
    assert result.farm_count == 0
    assert result.land_totals == []
    assert result.active_crop_count == 0
    assert result.active_crop is None
    assert result.activities == []
    assert result.stats.total_tasks == 0
    assert result.weather.is_available is False


@pytest.mark.asyncio
async def test_multiple_farms_keep_mixed_land_units_separate(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )

    first = _farm(name="First", land_area=2.5, land_unit="Acres")
    second = _farm(name="Second", land_area=1.0, land_unit="Hectares")

    service = _service(
        farms=[first, second],
        active_by_farm={},
    )

    result = await service.get_dashboard(_farmer())

    totals = {item.unit: item.total_area for item in result.land_totals}

    assert result.farm_count == 2
    assert totals == {"Acres": 2.5, "Hectares": 1.0}


@pytest.mark.asyncio
async def test_tasks_aggregate_across_farms_using_each_local_date(monkeypatch):
    local_dates = {
        "Asia/Kolkata": date(2026, 6, 15),
        "America/New_York": date(2026, 6, 14),
    }

    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: local_dates.get(farm.timezone),
    )

    first = _farm(name="India Farm", timezone="Asia/Kolkata", is_primary=True)
    second = _farm(name="New York Farm", timezone="America/New_York")

    first_crop = _crop("Rice")
    second_crop = _crop("Maize")

    activity_repository_today = {
        (first_crop.id, date(2026, 6, 15)): [
            _activity(title="India task", status=ActivityStatus.PENDING),
        ],
        (second_crop.id, date(2026, 6, 14)): [
            _activity(title="NY task", status=ActivityStatus.COMPLETED),
        ],
    }

    service = _service(
        farms=[first, second],
        active_by_farm={first.id: first_crop, second.id: second_crop},
        today_by_crop=activity_repository_today,
        all_by_crop={
            first_crop.id: [
                _activity(title="India task", status=ActivityStatus.PENDING),
                _activity(title="India skipped", status=ActivityStatus.SKIPPED),
            ],
            second_crop.id: [
                _activity(title="NY task", status=ActivityStatus.COMPLETED),
            ],
        },
    )

    result = await service.get_dashboard(_farmer())

    titles = {item.title for item in result.activities}
    assert titles == {"India task", "NY task"}

    farm_names = {item.farm_name for item in result.activities}
    assert farm_names == {"India Farm", "New York Farm"}

    assert result.stats.today_tasks == 2
    assert result.stats.today_pending_tasks == 1
    assert result.stats.today_completed_tasks == 1
    assert result.stats.skipped_tasks == 1
    assert result.stats.completed_tasks == 1

    # Skipped is never counted as completed.
    assert result.stats.completed_tasks != 2

    assert result.active_crop_count == 2


@pytest.mark.asyncio
async def test_active_crop_prefers_primary_farm(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )

    first = _farm(name="First", is_primary=False)
    second = _farm(name="Second", is_primary=True)

    first_crop = _crop("Rice")
    second_crop = _crop("Maize")

    service = _service(
        farms=[first, second],
        active_by_farm={first.id: first_crop, second.id: second_crop},
    )

    result = await service.get_dashboard(_farmer())

    assert result.active_crop is not None
    assert result.active_crop.crop_name == "Maize"


@pytest.mark.asyncio
async def test_unresolved_farm_timezone_does_not_crash_or_fabricate(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: None,
    )

    farm = _farm(timezone=None)
    crop = _crop()

    service = _service(
        farms=[farm],
        active_by_farm={farm.id: crop},
        today_by_crop={},
    )

    result = await service.get_dashboard(_farmer())

    assert result.active_crop_count == 1
    assert result.active_crop is None
    assert result.activities == []
    assert result.stats.total_tasks == 0


@pytest.mark.asyncio
async def test_weather_unavailable_without_coordinates(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )

    farm = _farm(latitude=None, longitude=None)

    service = _service(
        farms=[farm],
        active_by_farm={},
    )

    result = await service.get_dashboard(_farmer())

    assert result.weather.is_available is False
    assert result.weather.has_coordinates is False


@pytest.mark.asyncio
async def test_weather_provider_failure_degrades_to_unavailable(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )

    farm = _farm()
    weather_service = _WeatherService(error=RuntimeError("upstream down"))

    service = _service(
        farms=[farm],
        active_by_farm={},
        weather_service=weather_service,
    )

    result = await service.get_dashboard(_farmer())

    assert result.weather.is_available is False
    assert result.weather.has_coordinates is False
    assert weather_service.calls


@pytest.mark.asyncio
async def test_weather_card_uses_primary_farm_and_real_measurements(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.farm_today",
        lambda farm: date(2026, 6, 15),
    )

    farm = _farm(
        name="Primary",
        is_primary=True,
        latitude=14.1234,
        longitude=79.5678,
    )

    weather = SimpleNamespace(
        temperature=31.5,
        humidity=64,
        weather_condition="Partly cloudy",
        rain_probability=30,
        wind_speed=12.0,
        location="Village, District",
        provider_location="Provider Place",
        last_updated=None,
    )

    weather_service = _WeatherService(result=weather)

    service = _service(
        farms=[farm],
        active_by_farm={},
        weather_service=weather_service,
    )

    result = await service.get_dashboard(_farmer())

    assert result.weather.is_available is True
    assert result.weather.temperature == 31.5
    assert result.weather.humidity == 64
    assert result.weather.condition == "Partly cloudy"
    assert result.weather.rain_probability == 30

    assert weather_service.calls[0][:2] == (14.1234, 79.5678)
