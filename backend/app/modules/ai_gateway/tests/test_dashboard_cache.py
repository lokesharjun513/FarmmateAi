"""Dashboard advisor cache: fresh serve, stale-while-revalidate,
context-change invalidation, unavailable-without-cache (spec 15)."""

import asyncio
from datetime import date
from types import SimpleNamespace

import pytest

from app.modules.advisor.schemas import AdvicePriority, DailyAdvisorResponse
from app.modules.advisor.service import AdvisorService, _clear_advisor_cache


def _weather(condition="Sunny", temperature=31.0):
    return SimpleNamespace(
        weather_condition=condition,
        temperature=temperature,
        humidity=60,
        rain_probability=10,
    )


def _farm_crop(farm_id="farm-1", crop_id="crop-1"):
    farm = SimpleNamespace(
        id=farm_id,
        village="V",
        district="D",
        soil_type="clay",
        latitude=16.0,
        longitude=80.0,
    )
    crop = SimpleNamespace(
        id=crop_id,
        crop_name="Paddy",
        crop_variety="Swarna",
        sowing_date=date(2026, 12, 1),
    )
    return farm, crop


class CountingPlanner:
    def __init__(self):
        self.calls = 0
        self.fail = False

    async def generate_daily_advice(self, context):
        self.calls += 1
        await asyncio.sleep(0)
        if self.fail:
            raise RuntimeError("provider down")
        return DailyAdvisorResponse(
            summary=f"advice-{self.calls}",
            warnings=[],
            recommendations=["irrigate"],
            priority=AdvicePriority.LOW,
        )


@pytest.fixture
def service():
    _clear_advisor_cache()
    svc = AdvisorService.__new__(AdvisorService)
    svc.planner = CountingPlanner()
    svc.weather_service = SimpleNamespace()
    yield svc
    _clear_advisor_cache()


async def _generate(svc, farmer="farmer-1", weather=None, activities=None):
    farm, crop = _farm_crop()
    return await svc._generate_for_farm(
        farmer_id=farmer,
        farm=farm,
        crop=crop,
        today=date(2026, 12, 24),
        activities=activities or [SimpleNamespace(title="Irrigate field")],
        weather=weather or _weather(),
    )


async def test_fresh_cache_avoids_regeneration(service):
    first = await _generate(service)
    second = await _generate(service)
    assert service.planner.calls == 1
    assert second.summary == first.summary
    assert second.is_stale is False
    assert second.generated_at


async def test_context_change_misses_cache(service):
    await _generate(service)
    changed = await _generate(service, weather=_weather(condition="Heavy rain"))
    assert service.planner.calls == 2
    assert changed.summary == "advice-2"


async def test_farmer_isolation(service):
    await _generate(service, farmer="farmer-1")
    await _generate(service, farmer="farmer-2")
    assert service.planner.calls == 2


async def test_stale_served_immediately_and_background_refresh(service, monkeypatch):
    import app.modules.advisor.service as module

    first = await _generate(service)
    # Age the entry into the stale window.
    key = next(iter(module._ADVISOR_CACHE))
    response, _, iso = module._ADVISOR_CACHE[key]
    import time

    module._ADVISOR_CACHE[key] = (response, time.monotonic() - 2000, iso)

    stale = await _generate(service)
    assert stale.is_stale is True
    assert stale.summary == first.summary
    # Background refresh completes asynchronously.
    for _ in range(20):
        await asyncio.sleep(0.01)
        refreshed = module._ADVISOR_CACHE[key][0]
        if refreshed.summary == "advice-2":
            break
    assert module._ADVISOR_CACHE[key][0].summary == "advice-2"
    assert service.planner.calls == 2


async def test_no_cache_and_provider_down_raises_unavailable(service):
    service.planner.fail = True
    with pytest.raises(RuntimeError):
        await _generate(service)


async def test_dashboard_cold_miss_is_nonblocking_and_coalesced(service):
    from app.modules.advisor.service import _ADVISOR_TASKS

    release = asyncio.Event()
    generate = service.planner.generate_daily_advice

    async def slow(context):
        await release.wait()
        return await generate(context)

    service.planner.generate_daily_advice = slow
    farm, crop = _farm_crop()

    async def dashboard():
        return await service.get_today_advice_prefetched(
            SimpleNamespace(id="owner"),
            farms=[farm],
            active_crop=crop,
            today=date(2026, 12, 24),
            activities=[],
            weather=_weather(),
        )

    farm.is_primary = True
    try:
        async with asyncio.timeout(0.2):
            assert await dashboard() is None
            assert await dashboard() is None
            assert len(_ADVISOR_TASKS) == 1
    finally:
        release.set()
        await asyncio.gather(*_ADVISOR_TASKS)
    assert (await dashboard()).summary == "advice-1"
