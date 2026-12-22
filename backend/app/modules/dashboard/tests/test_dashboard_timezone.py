"""
Unit tests for dashboard timezone-aware greeting.
"""

from datetime import datetime, timezone, timedelta

from app.modules.dashboard.service import DashboardService


class _FakeDateTime:
    """Freeze-aware datetime stand-in for greeting tests."""

    fixed: datetime | None = None

    @classmethod
    def now(cls, tz=None):
        if cls.fixed is None:
            return datetime.now(tz)
        if tz is not None:
            return cls.fixed.astimezone(tz)
        return cls.fixed


def _freeze_utc_hour(hour: int) -> datetime:
    return datetime(2026, 6, 15, hour, 0, 0, tzinfo=timezone.utc)


def test_greeting_morning_ist(monkeypatch):
    # 06:00 UTC = 11:30 IST → still morning in India.
    monkeypatch.setattr(
        "app.modules.dashboard.service.datetime", _FakeDateTime
    )
    _FakeDateTime.fixed = _freeze_utc_hour(6)

    assert DashboardService.get_greeting("Asia/Kolkata") == "Good Morning"


def test_greeting_afternoon_utc(monkeypatch):
    # 06:00 UTC = 06:00 UTC → morning in UTC.
    monkeypatch.setattr(
        "app.modules.dashboard.service.datetime", _FakeDateTime
    )
    _FakeDateTime.fixed = _freeze_utc_hour(6)

    assert DashboardService.get_greeting("UTC") == "Good Morning"


def test_greeting_evening_ist_but_morning_ny(monkeypatch):
    # 18:00 UTC = 23:30 IST → evening in India, but 14:00 in
    # New York → afternoon.
    monkeypatch.setattr(
        "app.modules.dashboard.service.datetime", _FakeDateTime
    )
    _FakeDateTime.fixed = _freeze_utc_hour(18)

    assert DashboardService.get_greeting("Asia/Kolkata") == "Good Evening"
    assert DashboardService.get_greeting("America/New_York") == "Good Afternoon"


def test_greeting_neutral_on_bad_tz(monkeypatch):
    monkeypatch.setattr(
        "app.modules.dashboard.service.datetime", _FakeDateTime
    )
    _FakeDateTime.fixed = _freeze_utc_hour(6)

    # Invalid IANA string must not raise and must never fall back to a
    # server-local greeting.
    assert DashboardService.get_greeting("Not/A_Zone") == "Hello"


def test_greeting_neutral_when_timezone_missing():
    assert DashboardService.get_greeting(None) == "Hello"


class _FakeFarm:
    """Minimal stand-in for a farm object (timezone use only)."""

    def __init__(self, timezone: str | None):
        self.timezone = timezone


def test_timezone_resolution_uses_gps_not_farm(monkeypatch):
    # A user in India (GPS fix) with a primary farm in New York must
    # get the GPS geographical timezone — never the farm's.
    def fake_resolve(latitude, longitude):
        assert latitude == 28.61
        assert longitude == 77.21
        return "Asia/Kolkata"

    monkeypatch.setattr(
        "app.modules.dashboard.service.resolve_timezone", fake_resolve
    )

    farm = _FakeFarm(timezone="America/New_York")
    assert (
        DashboardService._resolve_request_timezone(28.61, 77.21, farm)
        == "Asia/Kolkata"
    )


def test_timezone_resolution_denied_gps_returns_none():
    # GPS permission denied → no coordinates → None. The farm's
    # timezone must never be substituted.
    farm = _FakeFarm(timezone="America/New_York")
    assert DashboardService._resolve_request_timezone(None, None, farm) is None


def test_timezone_resolution_failure_returns_none(monkeypatch):
    # Location resolution failure (e.g. open ocean) → None.
    monkeypatch.setattr(
        "app.modules.dashboard.service.resolve_timezone",
        lambda latitude, longitude: None,
    )

    farm = _FakeFarm(timezone="Asia/Kolkata")
    assert (
        DashboardService._resolve_request_timezone(-40.5, -160.0, farm)
        is None
    )
