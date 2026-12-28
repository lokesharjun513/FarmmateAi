from datetime import datetime
from zoneinfo import ZoneInfo

import pytest

from app.modules.weather.schemas import ForecastDay, HourlyForecast
from app.modules.weather.service import WeatherService


def _hour(time: datetime, probability: int | None) -> HourlyForecast:
    return HourlyForecast(
        time=time,
        temperature=24,
        weather_code=0,
        weather_condition="Clear",
        rain_probability=probability,
    )


def _day(date: datetime, probability: int | None) -> ForecastDay:
    return ForecastDay(
        date=date,
        min_temperature=20,
        max_temperature=30,
        weather_condition="Clear",
        rain_probability=probability,
    )


def test_current_hour_and_daily_probabilities_are_separate():
    ist = ZoneInfo("Asia/Kolkata")
    hours = [
        _hour(datetime(2026, 12, 28, 23, tzinfo=ist), 12),
        _hour(datetime(2026, 12, 29, 0, tzinfo=ist), 68),
    ]
    days = [
        _day(datetime(2026, 12, 28, tzinfo=ist), 17),
        _day(datetime(2026, 12, 29, tzinfo=ist), 68),
    ]

    current_hour, daily = WeatherService._select_current_rain_probabilities(
        hours,
        days,
        "Asia/Kolkata",
        datetime(2026, 12, 28, 23, 15, tzinfo=ist),
    )

    assert current_hour == 12
    assert daily == 17


def test_current_rain_probability_rolls_over_at_local_midnight():
    ist = ZoneInfo("Asia/Kolkata")
    hours = [
        _hour(datetime(2026, 12, 28, 23, tzinfo=ist), 12),
        _hour(datetime(2026, 12, 29, 0, tzinfo=ist), 68),
    ]
    days = [
        _day(datetime(2026, 12, 28, tzinfo=ist), 17),
        _day(datetime(2026, 12, 29, tzinfo=ist), 68),
    ]

    current_hour, daily = WeatherService._select_current_rain_probabilities(
        hours,
        days,
        "Asia/Kolkata",
        datetime(2026, 12, 29, 0, 5, tzinfo=ist),
    )

    assert current_hour == 68
    assert daily == 68


def test_current_rain_probability_uses_farm_timezone_not_server_timezone():
    ist = ZoneInfo("Asia/Kolkata")
    hours = [
        _hour(datetime(2026, 12, 29, 0, tzinfo=ist), 68),
    ]
    days = [
        _day(datetime(2026, 12, 29, tzinfo=ist), 68),
    ]

    current_hour, daily = WeatherService._select_current_rain_probabilities(
        hours,
        days,
        "Asia/Kolkata",
        datetime(2026, 12, 28, 18, 35, tzinfo=ZoneInfo("UTC")),
    )

    assert current_hour == 68
    assert daily == 68


def test_zero_probability_is_preserved_and_missing_probability_stays_missing():
    ist = ZoneInfo("Asia/Kolkata")
    now = datetime(2026, 12, 28, 23, 15, tzinfo=ist)
    hour = _hour(datetime(2026, 12, 28, 23, tzinfo=ist), 0)
    day = _day(datetime(2026, 12, 28, tzinfo=ist), 17)

    current_hour, daily = WeatherService._select_current_rain_probabilities(
        [hour],
        [day],
        "Asia/Kolkata",
        now,
    )

    assert current_hour == 0
    assert daily == 17

    missing_hour, missing_daily = WeatherService._select_current_rain_probabilities(
        [_hour(datetime(2026, 12, 28, 22, tzinfo=ist), 10)],
        [day],
        "Asia/Kolkata",
        now,
    )
    assert missing_hour is None
    assert missing_daily == 17

    no_forecast_hour, no_forecast_daily = (
        WeatherService._select_current_rain_probabilities(
            [],
            [],
            "Asia/Kolkata",
            now,
        )
    )
    assert no_forecast_hour is None
    assert no_forecast_daily is None


@pytest.mark.parametrize("tz_id", [None, "Not/A-Timezone"])
def test_invalid_timezone_returns_unavailable_probabilities(tz_id):
    current_hour, daily = WeatherService._select_current_rain_probabilities(
        [],
        [],
        tz_id,
        datetime(2026, 12, 28, 23, 15, tzinfo=ZoneInfo("UTC")),
    )

    assert current_hour is None
    assert daily is None
