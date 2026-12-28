from datetime import datetime
from zoneinfo import ZoneInfo

import pytest

from app.modules.weather.cache import WeatherCache
from app.modules.weather.exceptions import WeatherUpstreamUnavailableError
from app.modules.weather.provider import WEATHERAPI_TO_WMO, WeatherProvider
from app.modules.weather.service import WeatherService
from app.modules.weather.schemas import (
    CurrentWeatherResponse,
    WeatherRecommendationResponse,
)


class MockWeatherProvider:

    def __init__(self, data):
        self.data = data
        self.called_with = None

    async def get_current_weather(
        self,
        latitude: float,
        longitude: float,
    ):
        self.called_with = (latitude, longitude)
        return self.data


class MockLocationProvider:

    def __init__(
        self,
        location="Nellore, Andhra Pradesh",
    ):
        self.location = location
        self.called_with = None

    async def get_location_name(
        self,
        latitude: float,
        longitude: float,
    ):
        self.called_with = (latitude, longitude)
        return self.location


@pytest.mark.asyncio
async def test_unconfigured_provider_never_geocodes_and_retry_can_recover():
    location = MockLocationProvider()
    service = WeatherService(
        weather_provider=WeatherProvider(api_key=""),
        location_provider=location,
        cache=WeatherCache(),
    )
    with pytest.raises(WeatherUpstreamUnavailableError, match="not configured"):
        await service.get_current_weather(14.4426, 79.9865)
    assert location.called_with is None

    service.weather_provider = MockWeatherProvider(make_payload())
    result = await service.get_current_weather(14.4426, 79.9865)
    assert result.data.temperature == 32.5
    assert location.called_with == (14.4426, 79.9865)


def make_payload(**overrides):
    """A complete, valid WeatherAPI.com forecast.json payload."""

    payload = {
        "location": {
            "name": "Nellore",
            "tz_id": "Asia/Kolkata",
        },
        "current": {
            "temp_c": 32.5,
            "feelslike_c": 35.0,
            "humidity": 70,
            "wind_kph": 12.0,
            "pressure_mb": 1008.0,
            "vis_km": 10.0,
            "uv": 8.0,
            "precip_mm": 0.0,
            "condition": {"code": 1000, "text": "Sunny"},
        },
        "forecast": {
            "forecastday": [
                {
                    "date": "2026-11-23",
                    "day": {"daily_chance_of_rain": 20},
                    "astro": {
                        "sunrise": "06:35 AM",
                        "sunset": "05:42 PM",
                    },
                }
            ]
        },
    }

    payload.update(overrides)
    return payload


# ============================================================
# get_current_weather()
# ============================================================


@pytest.mark.asyncio
async def test_get_current_weather_success():

    weather_provider = MockWeatherProvider(
        make_payload()
    )

    location_provider = MockLocationProvider()

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=location_provider,
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
    )).data

    assert isinstance(
        result,
        CurrentWeatherResponse,
    )

    # Location keeps the existing Nominatim-resolved name (the
    # WeatherAPI name is present in the payload but is not used).
    assert result.location == (
        "Nellore, Andhra Pradesh"
    )

    assert result.latitude == 14.4426
    assert result.longitude == 79.9865

    assert result.temperature == 32.5
    assert result.feels_like == 35.0
    assert result.humidity == 70

    assert result.wind_speed == 12.0
    assert result.pressure == 1008.0
    assert result.visibility == 10.0
    assert result.uv_index == 8.0
    assert result.precipitation == 0.0

    # WeatherAPI code 1000 (Clear) -> WMO 0.
    assert result.weather_code == 0
    assert result.weather_condition == "Sunny"

    assert result.rain_probability == 20

    # Timezone field is populated from WeatherAPI's tz_id so that
    # clients can render timestamps in the observation location's
    # own wall-clock time.
    assert result.timezone == "Asia/Kolkata"

    # Sunrise/sunset are parsed in the provider's location timezone.
    tz = ZoneInfo("Asia/Kolkata")

    assert result.sunrise == datetime(
        2026,
        11,
        23,
        6,
        35,
        tzinfo=tz,
    )

    assert result.sunset == datetime(
        2026,
        11,
        23,
        17,
        42,
        tzinfo=tz,
    )


@pytest.mark.asyncio
async def test_get_current_weather_uses_payload_timezone():

    weather_provider = MockWeatherProvider(
        make_payload(
            location={
                "name": "New York",
                "tz_id": "America/New_York",
            }
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=40.7,
        longitude=-74.0,
    )).data

    tz = ZoneInfo("America/New_York")

    assert result.sunrise == datetime(
        2026,
        11,
        23,
        6,
        35,
        tzinfo=tz,
    )

    assert result.sunset == datetime(
        2026,
        11,
        23,
        17,
        42,
        tzinfo=tz,
    )


@pytest.mark.asyncio
async def test_get_current_weather_calls_providers_with_coordinates():

    weather_provider = MockWeatherProvider(
        make_payload()
    )

    location_provider = MockLocationProvider()

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=location_provider,
        cache=WeatherCache(),
    )

    await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
    )

    assert weather_provider.called_with == (
        14.4426,
        79.9865,
    )

    assert location_provider.called_with == (
        14.4426,
        79.9865,
    )


@pytest.mark.asyncio
async def test_same_village_farms_fetch_independent_coordinates():
    class TrackingWeatherProvider:
        def __init__(self):
            self.calls = []

        async def get_current_weather(self, latitude, longitude):
            self.calls.append((latitude, longitude))
            return make_payload()

    provider = TrackingWeatherProvider()
    service = WeatherService(
        weather_provider=provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    await service.get_current_weather(
        14.44261, 79.98651, location="Same Village"
    )
    await service.get_current_weather(
        14.44264, 79.98654, location="Same Village"
    )

    assert provider.calls == [
        (14.44261, 79.98651),
        (14.44264, 79.98654),
    ]


@pytest.mark.asyncio
async def test_get_current_weather_prefers_caller_location():
    """A caller-supplied location (e.g. the farm's saved village/district)
    wins over the reverse-geocoded name."""

    weather_provider = MockWeatherProvider(
        make_payload()
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
        location="Peddavadugur, Kurnool",
    )).data

    assert result.location == "Peddavadugur, Kurnool"

    # The reverse-geocoder is not even consulted when the caller
    # supplies a location.
    assert service.location_provider.called_with is None


@pytest.mark.asyncio
async def test_get_current_weather_ignores_placeholder_location():
    """Placeholder labels (mobile fallbacks) still fall back to
    reverse geocoding."""

    weather_provider = MockWeatherProvider(
        make_payload()
    )

    location_provider = MockLocationProvider()

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=location_provider,
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
        location="Current Location",
    )).data

    assert result.location == "Nellore, Andhra Pradesh"
    assert location_provider.called_with == (14.4426, 79.9865)


@pytest.mark.asyncio
async def test_get_current_weather_uses_provider_name_when_geocode_degraded():

    weather_provider = MockWeatherProvider(
        make_payload()
    )

    location_provider = MockLocationProvider(
        location="Current Location"
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=location_provider,
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
    )).data

    assert result.location == "Nellore"


@pytest.mark.asyncio
async def test_get_current_weather_missing_optionals_become_none():

    # Only the required fields are present; every optional
    # measurement is missing and must map to None (never zero).
    weather_provider = MockWeatherProvider(
        make_payload(
            current={
                "temp_c": 30.0,
                "wind_kph": 10.0,
                "condition": {
                    "code": 1003,
                    "text": "Partly cloudy",
                },
            },
            forecast={
                "forecastday": [
                    {"date": "2026-11-23"}
                ]
            },
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.0,
        longitude=79.0,
    )).data

    assert result.temperature == 30.0
    assert result.wind_speed == 10.0
    assert result.weather_code == 2
    assert result.weather_condition == "Partly cloudy"

    assert result.feels_like is None
    assert result.humidity is None
    assert result.pressure is None
    assert result.visibility is None
    assert result.uv_index is None
    assert result.precipitation is None
    assert result.rain_probability is None
    assert result.sunrise is None
    assert result.sunset is None


@pytest.mark.asyncio
async def test_get_current_weather_unparseable_astro_returns_none():

    weather_provider = MockWeatherProvider(
        make_payload(
            forecast={
                "forecastday": [
                    {
                        "date": "2026-11-23",
                        "day": {"daily_chance_of_rain": 10},
                        "astro": {
                            "sunrise": "not-a-time",
                            "sunset": "05:42 PM",
                        },
                    }
                ]
            }
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.0,
        longitude=79.0,
    )).data

    # Unparseable sunrise -> None; the valid sunset is still parsed.
    assert result.sunrise is None
    assert result.sunset == datetime(
        2026,
        11,
        23,
        17,
        42,
        tzinfo=ZoneInfo("Asia/Kolkata"),
    )


# ============================================================
# WeatherAPI -> WMO code conversion
# ============================================================


@pytest.mark.parametrize(
    "api_code,expected_wmo",
    [
        (1000, 0),   # Clear -> Clear Sky
        (1003, 2),   # Partly cloudy -> Partly Cloudy
        (1006, 3),   # Cloudy -> Overcast
        (1030, 45),  # Mist -> Fog
        (1063, 61),  # Patchy rain possible -> Slight Rain
        (1066, 71),  # Patchy snow possible -> Slight Snow
        (1087, 95),  # Thundery outbreaks possible -> Thunderstorm
        (1183, 61),  # Light rain -> Slight Rain
        (1195, 65),  # Heavy rain -> Heavy Rain
        (1243, 81),  # Moderate/heavy rain shower -> Moderate Rain Showers
        (1276, 95),  # Moderate/heavy rain with thunder -> Thunderstorm
    ],
)
@pytest.mark.asyncio
async def test_weather_code_mapping(api_code, expected_wmo):

    weather_provider = MockWeatherProvider(
        make_payload(
            current={
                "temp_c": 30.0,
                "wind_kph": 10.0,
                "condition": {
                    "code": api_code,
                    "text": "Some condition",
                },
            }
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.0,
        longitude=79.0,
    )).data

    assert result.weather_code == expected_wmo


@pytest.mark.asyncio
async def test_unknown_weather_code_passes_through():

    weather_provider = MockWeatherProvider(
        make_payload(
            current={
                "temp_c": 30.0,
                "wind_kph": 10.0,
                "condition": {
                    "code": 9999,
                    "text": "Mystery weather",
                },
            }
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.0,
        longitude=79.0,
    )).data

    assert result.weather_code == 9999


def test_weatherapi_to_wmo_table_has_known_codes():
    # Spot-check the conversion table contents.
    assert WEATHERAPI_TO_WMO[1000] == 0
    assert WEATHERAPI_TO_WMO[1003] == 2
    assert WEATHERAPI_TO_WMO[1066] == 71
    assert WEATHERAPI_TO_WMO[1276] == 95


# ============================================================
# get_weather_recommendation()
# ============================================================


@pytest.mark.asyncio
async def test_get_weather_recommendation_heavy_rain():

    weather_provider = MockWeatherProvider(
        make_payload(
            current={
                "temp_c": 30.0,
                "wind_kph": 10.0,
                "condition": {"code": 1003, "text": "Partly cloudy"},
            },
            forecast={
                "forecastday": [
                    {
                        "date": "2026-11-23",
                        "day": {"daily_chance_of_rain": 80},
                    }
                ]
            },
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = await service.get_weather_recommendation(
        latitude=14.0,
        longitude=79.0,
    )

    assert isinstance(
        result,
        WeatherRecommendationResponse,
    )

    assert result.priority == "high"

    assert (
        "Rain is likely"
        in result.recommendation
    )


@pytest.mark.asyncio
async def test_get_weather_recommendation_high_temperature():

    weather_provider = MockWeatherProvider(
        make_payload(
            current={
                "temp_c": 38.0,
                "wind_kph": 10.0,
                "condition": {"code": 1000, "text": "Sunny"},
            },
            forecast={
                "forecastday": [
                    {
                        "date": "2026-11-23",
                        "day": {"daily_chance_of_rain": 10},
                    }
                ]
            },
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = await service.get_weather_recommendation(
        latitude=14.0,
        longitude=79.0,
    )

    assert result.priority == "medium"

    assert (
        "High temperature"
        in result.recommendation
    )


@pytest.mark.asyncio
async def test_get_weather_recommendation_normal_weather():

    weather_provider = MockWeatherProvider(
        make_payload(
            current={
                "temp_c": 30.0,
                "wind_kph": 10.0,
                "condition": {"code": 1000, "text": "Sunny"},
            },
            forecast={
                "forecastday": [
                    {
                        "date": "2026-11-23",
                        "day": {"daily_chance_of_rain": 10},
                    }
                ]
            },
        )
    )

    service = WeatherService(
        weather_provider=weather_provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = await service.get_weather_recommendation(
        latitude=14.0,
        longitude=79.0,
    )

    assert result.priority == "low"

    assert (
        "suitable"
        in result.recommendation
    )


# ============================================================
# FORECASTS / EXTENDED MEASUREMENTS
# ============================================================


def make_rich_payload():
    payload = make_payload()

    payload["current"]["wind_dir"] = "NE"

    first_day = payload["forecast"]["forecastday"][0]
    first_day["date"] = "2026-11-23"
    first_day["day"] = {
        "daily_chance_of_rain": 40,
        "maxtemp_c": 34.5,
        "mintemp_c": 22.1,
        "avgtemp_c": 28.3,
        "avghumidity": 73.0,
        "daily_will_it_rain": 1,
        "totalprecip_mm": 3.2,
        "condition": {"code": 1063, "text": "Patchy rain possible"},
    }
    first_day["astro"].update({
        "sunrise": "06:35 AM",
        "sunset": "05:49 PM",
        "moonrise": "10:07 PM",
        "moonset": "10:01 AM",
        "moon_phase": "Waning Gibbous",
        "moon_illumination": "72",
    })
    payload["location"].update({
        "lat": 15.22704,
        "lon": 79.87483,
        "region": "Andhra Pradesh",
        "country": "India",
    })
    payload["current"].update({
        "gust_kph": 14.5,
        "wind_degree": 99,
        "cloud": 2,
        "dewpoint_c": 22.0,
        "heatindex_c": 26.5,
        "windchill_c": 24.2,
    })
    first_day["hour"] = [
        {
            "time": "2026-11-23 09:00",
            "temp_c": 30.0,
            "chance_of_rain": 25,
            "precip_mm": 0.0,
            "humidity": 70,
            "wind_kph": 7.2,
            "gust_kph": 11.0,
            "wind_dir": "E",
            "wind_degree": 99,
            "condition": {"code": 1000, "text": "Sunny"},
        },
        {
            "time": "2026-11-23 10:00",
            "temp_c": 31.0,
            "chance_of_rain": 35,
            "condition": {"code": 1183, "text": "Light rain"},
        },
        {
            # Malformed entries are skipped, never invented.
            "time": "not-a-date",
            "temp_c": 1,
        },
    ]

    return payload


@pytest.mark.asyncio
async def test_get_current_weather_parses_forecasts_and_extended_metrics():

    service = WeatherService(
        weather_provider=MockWeatherProvider(make_rich_payload()),
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
    )).data

    assert result.wind_direction == "NE"
    assert result.wind_gust == 14.5
    assert result.wind_degree == 99
    assert result.cloud_cover == 2
    assert result.dew_point == 22.0
    assert result.heat_index == 26.5
    assert result.wind_chill == 24.2
    assert result.provider_latitude == 15.22704
    assert result.provider_longitude == 79.87483
    assert result.latitude == 14.4426
    assert result.longitude == 79.9865
    assert result.provider_region == "Andhra Pradesh"
    assert result.provider_country == "India"
    assert result.daily_high == 34.5
    assert result.daily_low == 22.1

    assert len(result.hourly_forecast) == 2

    first_hour = result.hourly_forecast[0]
    assert first_hour.time.tzinfo is not None
    assert first_hour.time.hour == 9
    assert first_hour.temperature == 30.0
    assert first_hour.rain_probability == 25
    assert first_hour.rainfall_mm == 0
    assert first_hour.humidity == 70
    assert first_hour.wind_speed == 7.2
    assert first_hour.wind_gust == 11.0
    assert first_hour.wind_direction == "E"
    assert first_hour.wind_degree == 99
    assert first_hour.weather_code == 0
    assert first_hour.weather_condition == "Sunny"

    assert result.hourly_forecast[1].weather_code == 61

    assert len(result.daily_forecast) == 1

    day = result.daily_forecast[0]
    assert day.max_temperature == 34.5
    assert day.min_temperature == 22.1
    assert day.rain_probability == 40
    assert day.rainfall_mm == 3.2
    assert day.average_temperature == 28.3
    assert day.average_humidity == 73
    assert day.will_it_rain is True
    assert day.sunrise.hour == 6
    assert day.sunset.hour == 17
    assert day.moonrise.hour == 22
    assert day.moonset.hour == 10
    assert day.moon_phase == "Waning Gibbous"
    assert day.moon_illumination == 72
    assert day.weather_code == 61
    assert day.date.tzinfo is not None


@pytest.mark.asyncio
async def test_get_current_weather_handles_missing_forecast_gracefully():

    service = WeatherService(
        weather_provider=MockWeatherProvider(make_payload()),
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
    )).data

    assert result.hourly_forecast == []
    assert result.daily_forecast == []
    assert result.daily_high is None
    assert result.daily_low is None


@pytest.mark.asyncio
async def test_cached_weather_keeps_per_caller_location_label():

    service = WeatherService(
        weather_provider=MockWeatherProvider(make_payload()),
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    first = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
        location="Farm A Village",
    )).data

    second = (await service.get_current_weather(
        latitude=14.4426,
        longitude=79.9865,
        location="Farm B Village",
    )).data

    assert first.location == "Farm A Village"
    assert second.location == "Farm B Village"

    # Same coordinates -> one upstream response, two correct labels.
    assert first.temperature == second.temperature

@pytest.mark.asyncio
async def test_cached_weather_keeps_exact_coordinates_and_per_caller_label():

    service = WeatherService(
        weather_provider=MockWeatherProvider(make_payload()),
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    first = (await service.get_current_weather(
        latitude=14.91671,
        longitude=79.99441,
        location="Farmer A Farm",
    )).data

    second = (await service.get_current_weather(
        latitude=14.91674,
        longitude=79.99444,
    )).data

    assert first.location == "Farmer A Farm"
    # The cached entry must not hand caller B caller A's farm label.
    assert second.location != "Farmer A Farm"
    assert second.latitude == 14.91674
    assert second.longitude == 79.99444


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("latitude", "longitude"),
    [
        (None, 79.9),
        (float("nan"), 79.9),
        (float("inf"), 79.9),
        (91.0, 79.9),
        (14.4, -181.0),
        ("not-a-number", 79.9),
    ],
)
async def test_weather_rejects_invalid_coordinates(latitude, longitude):
    provider = MockWeatherProvider(make_payload())
    service = WeatherService(
        weather_provider=provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    with pytest.raises(ValueError, match="finite latitude and longitude"):
        await service.get_current_weather(latitude, longitude)

    assert provider.called_with is None


@pytest.mark.asyncio
async def test_zero_coordinates_are_valid_and_forwarded_unchanged():
    provider = MockWeatherProvider(make_payload())
    service = WeatherService(
        weather_provider=provider,
        location_provider=MockLocationProvider(),
        cache=WeatherCache(),
    )

    result = (await service.get_current_weather(0.0, 0.0)).data

    assert provider.called_with == (0.0, 0.0)
    assert result.latitude == 0.0
    assert result.longitude == 0.0
