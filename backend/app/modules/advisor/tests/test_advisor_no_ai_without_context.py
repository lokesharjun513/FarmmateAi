"""No AI request may be made when the crop context is missing."""

import asyncio
from types import SimpleNamespace

import pytest

from app.modules.advisor.service import AdvisorService
from app.shared.exceptions import ValidationError


class FakeFarmRepository:
    def __init__(self, farms):
        self.farms = farms

    def get_all_by_farmer(self, farmer_id):
        return self.farms


class FakeCropRepository:
    def get_active_by_farm(self, farm_id):
        return None


class FakeActivityRepository:
    def get_today_activities(self, crop_id, today):
        raise AssertionError("activities must not be queried without a crop")


class SpyPlanner:
    def __init__(self):
        self.calls = 0

    async def generate_daily_advice(self, context):
        self.calls += 1


def test_no_ai_request_without_active_crop():
    farm = SimpleNamespace(
        id="farm-1",
        is_primary=True,
        latitude=14.6,
        longitude=79.6,
        timezone="Asia/Kolkata",
    )
    service = AdvisorService(
        farm_repository=FakeFarmRepository([farm]),
        crop_repository=FakeCropRepository(),
        activity_repository=FakeActivityRepository(),
    )
    spy = SpyPlanner()
    service.planner = spy

    with pytest.raises(ValidationError):
        asyncio.run(service.get_today_advice(SimpleNamespace(id="farmer-1")))

    assert spy.calls == 0
