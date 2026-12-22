import pytest

from app.core.nominatim import get_nominatim_rate_limiter
from app.modules.locations.service import LocationsService
from app.modules.weather.location_provider import LocationProvider


class FakeResponse:
    status_code = 200

    def raise_for_status(self) -> None:
        pass

    def json(self):
        return {
            "address": {
                "state": "Andhra Pradesh",
                "state_district": "Nellore",
                "village": "Vasili",
                "postcode": "524308",
            },
            "lat": "14.45",
            "lon": "79.98",
        }


class FakeClient:
    def __init__(self) -> None:
        self.calls: list[dict] = []

    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, tb):
        pass

    async def get(self, url, *, params=None, headers=None):
        self.calls.append({"url": url, "params": params, "headers": headers})
        return FakeResponse()


class RecordingLimiter:
    def __init__(self) -> None:
        self.waits = 0

    async def wait(self) -> None:
        self.waits += 1


def test_locations_and_weather_use_the_shared_default_limiter():
    assert (
        LocationsService()._rate_limiter
        is get_nominatim_rate_limiter()
    )
    assert (
        LocationProvider()._rate_limiter
        is get_nominatim_rate_limiter()
    )


@pytest.mark.asyncio
async def test_consumers_use_configured_url_headers_limiter_and_cache(
    monkeypatch,
):
    client = FakeClient()
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: client,
    )
    monkeypatch.setattr(
        "app.modules.weather.location_provider.httpx.AsyncClient",
        lambda timeout: client,
    )

    limiter = RecordingLimiter()
    user_agent = "FarmMateAI/1.0 (+https://farmmate.in)"
    base_url = "https://geo.example.test/"

    service = LocationsService(
        rate_limiter=limiter,
        base_url=base_url,
        user_agent=user_agent,
    )
    first = await service.reverse_geocode(14.45, 79.98)
    second = await service.reverse_geocode(14.45, 79.98)

    provider = LocationProvider(
        rate_limiter=limiter,
        base_url=base_url,
        user_agent=user_agent,
    )
    name = await provider.get_location_name(14.45, 79.98)
    again = await provider.get_location_name(14.45, 79.98)

    assert first.location_name == second.location_name
    assert name == again == "Vasili, Nellore, Andhra Pradesh"

    # Both caches served the repeat calls; only one upstream call each.
    assert len(client.calls) == 2
    assert limiter.waits == 2

    for call in client.calls:
        assert call["url"] == "https://geo.example.test/reverse"
        assert call["headers"] == {
            "User-Agent": user_agent,
            "Accept": "application/json",
        }
