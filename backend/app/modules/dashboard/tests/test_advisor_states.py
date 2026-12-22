"""Dashboard advisor state mapping (context gap vs provider failure)."""

import asyncio
from types import SimpleNamespace

import pytest

from app.modules.dashboard.service import DashboardService
from app.shared.exceptions import ValidationError


class FakeAdvisor:
    def __init__(self, error=None, advice=None):
        self.error = error
        self.advice = advice
        self.calls = 0

    async def get_today_advice_prefetched(self, farmer, **kwargs):
        self.calls += 1
        if self.error is not None:
            raise self.error
        return self.advice


def build_service(advisor):
    return DashboardService(
        farm_repository=None,
        crop_repository=None,
        crop_stage_repository=None,
        activity_repository=None,
        session_repository=None,
        weather_service=None,
        advisor_service=advisor,
    )


@pytest.mark.parametrize(
    "message,reason",
    [
        ("Farmer has no farms.", "no_farm"),
        ("No active crop season found.", "no_active_crop"),
        ("Farm location is required to generate daily advice.", "farm_location_required"),
        ("Farm timezone is not set.", "farm_timezone_required"),
        ("Something else broke.", "unavailable"),
    ],
)
def test_context_gap_reasons(message, reason):
    card = asyncio.run(
        build_service(FakeAdvisor(error=ValidationError(message)))._get_advisor(
            object(), farms=[]
        )
    )

    assert card.available is False
    assert card.reason == reason
    assert card.summary


def test_available_advice_has_no_reason():
    advice = SimpleNamespace(summary="Irrigate before noon.", priority="HIGH")

    card = asyncio.run(
        build_service(FakeAdvisor(advice=advice))._get_advisor(object(), farms=[])
    )

    assert card.available is True
    assert card.reason is None
    assert card.summary == "Irrigate before noon."


def test_unexpected_failure_is_generic():
    card = asyncio.run(
        build_service(FakeAdvisor(error=RuntimeError("provider down")))._get_advisor(
            object(), farms=[]
        )
    )

    assert card.available is False
    assert card.reason == "unavailable"
    assert "provider down" not in card.summary
