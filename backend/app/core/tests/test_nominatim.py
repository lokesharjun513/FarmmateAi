import asyncio

import httpx
import pytest
from pydantic import ValidationError

from app.core.config import Settings
from app.core.nominatim import (
    NOMINATIM_ATTRIBUTION,
    NOMINATIM_SOURCE,
    NominatimRateLimiter,
    nominatim_get_json,
    nominatim_headers,
)


class FakeClock:
    def __init__(self, start: float = 100.0) -> None:
        self.now = start
        self.sleeps: list[float] = []

    def __call__(self) -> float:
        return self.now

    async def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds


class FakeResponse:
    def __init__(
        self,
        status_code: int = 200,
        *,
        data=None,
        headers: dict[str, str] | None = None,
    ) -> None:
        self.status_code = status_code
        self._data = data
        self.headers = headers or {}

    def raise_for_status(self) -> None:
        if self.status_code >= 400:
            raise httpx.HTTPStatusError(
                "error",
                request=httpx.Request("GET", "https://example.test"),
                response=httpx.Response(self.status_code),
            )

    def json(self):
        return self._data


class FakeClient:
    def __init__(self, responses: list[FakeResponse]) -> None:
        self.responses = list(responses)
        self.calls: list[dict] = []

    async def get(self, url, *, params=None, headers=None):
        self.calls.append({"url": url, "params": params, "headers": headers})
        if len(self.responses) > 1:
            return self.responses.pop(0)
        return self.responses[0]


def _production_settings(**overrides) -> Settings:
    values = {
        "_env_file": None,
        "APP_ENV": "production",
        "DATABASE_URL": "sqlite://",
        "JWT_SECRET_KEY": "pytest-production-jwt-secret-0123456789abcdef",
        "AI_API_URL": "https://ai.example.test/v1",
        "AI_API_KEY": "test-key",
        "AI_MODEL": "test-model",
        "EMAIL_PROVIDER": "disabled",
        "NOMINATIM_MIN_INTERVAL_SECONDS": 1.0,
    }
    values.update(overrides)
    return Settings(**values)


@pytest.mark.asyncio
async def test_rate_limiter_serializes_requests_with_minimum_spacing():
    clock = FakeClock()
    limiter = NominatimRateLimiter(
        min_interval_seconds=1.0,
        clock=clock,
        sleep=clock.sleep,
    )

    await asyncio.gather(*(limiter.wait() for _ in range(3)))

    assert clock.sleeps == pytest.approx([1.0, 1.0])
    assert clock.now == pytest.approx(102.0)


@pytest.mark.asyncio
async def test_rate_limiter_disabled_interval_does_not_sleep():
    clock = FakeClock()
    limiter = NominatimRateLimiter(
        min_interval_seconds=0.0,
        clock=clock,
        sleep=clock.sleep,
    )

    await limiter.wait()
    await limiter.wait()

    assert clock.sleeps == []


def test_nominatim_headers_include_contact_user_agent():
    headers = nominatim_headers("FarmMate/2.0 (ops@example.test)")

    assert headers == {
        "User-Agent": "FarmMate/2.0 (ops@example.test)",
        "Accept": "application/json",
    }
    assert NOMINATIM_ATTRIBUTION == "\u00a9 OpenStreetMap contributors"
    assert NOMINATIM_SOURCE == "OpenStreetMap Nominatim"


@pytest.mark.asyncio
async def test_nominatim_get_json_retries_429_and_respects_retry_after(
    monkeypatch,
):
    sleeps: list[float] = []

    async def fake_sleep(seconds: float) -> None:
        sleeps.append(seconds)

    monkeypatch.setattr("app.core.nominatim._default_sleep", fake_sleep)

    client = FakeClient(
        [
            FakeResponse(429, headers={"Retry-After": "2"}),
            FakeResponse(200, data=[{"ok": True}]),
        ]
    )
    limiter = NominatimRateLimiter(min_interval_seconds=0.0)

    data = await nominatim_get_json(
        client,
        "https://nominatim.example/search",
        params={"q": "test"},
        rate_limiter=limiter,
        max_retries=1,
    )

    assert data == [{"ok": True}]
    assert sleeps == [2.0]
    assert len(client.calls) == 2
    assert client.calls[0]["headers"]["User-Agent"]


@pytest.mark.asyncio
async def test_nominatim_get_json_gives_up_after_retries(monkeypatch):
    async def no_sleep(seconds: float) -> None:
        pass

    monkeypatch.setattr("app.core.nominatim._default_sleep", no_sleep)

    client = FakeClient([FakeResponse(503)])
    limiter = NominatimRateLimiter(min_interval_seconds=0.0)

    with pytest.raises(httpx.HTTPStatusError):
        await nominatim_get_json(
            client,
            "https://nominatim.example/search",
            params={"q": "test"},
            rate_limiter=limiter,
            max_retries=2,
        )

    assert len(client.calls) == 3


def test_production_nominatim_settings_accept_safe_defaults():
    config = _production_settings()

    assert config.NOMINATIM_BASE_URL == "https://nominatim.openstreetmap.org"
    assert "farmmate.in" in config.NOMINATIM_USER_AGENT
    assert config.NOMINATIM_MIN_INTERVAL_SECONDS == 1.0


@pytest.mark.parametrize(
    "overrides,message",
    [
        ({"NOMINATIM_BASE_URL": "http://nominatim.example"}, "https://"),
        (
            {"NOMINATIM_USER_AGENT": "FarmMateAI/1.0"},
            "contact URL or email",
        ),
        (
            {"NOMINATIM_MIN_INTERVAL_SECONDS": 0.25},
            "at least 1.0",
        ),
    ],
)
def test_production_nominatim_settings_reject_unsafe_config(
    overrides, message
):
    with pytest.raises(ValidationError) as exc_info:
        _production_settings(**overrides)

    assert message in str(exc_info.value)


def test_testing_environment_skips_nominatim_sleeps_by_default():
    config = Settings(
        _env_file=None,
        APP_ENV="testing",
        DATABASE_URL="sqlite://",
        JWT_SECRET_KEY="test-secret",
        AI_API_URL="https://ai.example.test/v1",
        AI_API_KEY="test-key",
        AI_MODEL="test-model",
    )

    assert config.NOMINATIM_MIN_INTERVAL_SECONDS == 0.0
    assert config.NOMINATIM_RETRY_BACKOFF_SECONDS == 0.0
