from datetime import datetime

from pydantic import BaseModel, ConfigDict


class HourlyForecast(BaseModel):
    """One provider hour, already in the location's local timezone."""

    time: datetime
    temperature: float
    weather_code: int | None = None
    weather_condition: str
    rain_probability: int | None = None
    rainfall_mm: float | None = None
    humidity: int | None = None
    wind_speed: float | None = None
    wind_gust: float | None = None
    wind_direction: str | None = None
    wind_degree: int | None = None


class ForecastDay(BaseModel):
    date: datetime
    min_temperature: float | None
    max_temperature: float | None
    weather_condition: str
    rain_probability: int | None = None
    weather_code: int | None = None
    rainfall_mm: float | None = None
    average_temperature: float | None = None
    average_humidity: int | None = None
    will_it_rain: bool | None = None
    sunrise: datetime | None = None
    sunset: datetime | None = None
    moonrise: datetime | None = None
    moonset: datetime | None = None
    moon_phase: str | None = None
    moon_illumination: int | None = None


class ForecastResponse(BaseModel):
    days: list[ForecastDay]


class CurrentWeatherResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    # Human-readable label of the requested location (reverse
    # geocoded + the provider's own place name).
    location: str

    latitude: float
    longitude: float

    # Place name reported by the weather provider itself
    # (e.g. WeatherAPI.com's nearest settlement). This is the
    # actual location the provider served weather for.
    provider_location: str | None = None
    provider_latitude: float | None = None
    provider_longitude: float | None = None
    provider_region: str | None = None
    provider_country: str | None = None

    # IANA timezone of the weather observation point (e.g.
    # "Asia/Kolkata"). Clients use it to render sunrise/sunset and
    # last-updated in the location's own wall-clock time, even when
    # the device is in another timezone.
    timezone: str | None = None

    # When the provider last observed the conditions (ISO 8601).
    last_updated: datetime | None = None

    # When this payload was fetched from the upstream provider (UTC).
    # Distinct from last_updated: the provider's observation may be
    # minutes older than the fetch itself.
    fetched_at: datetime | None = None

    temperature: float
    feels_like: float | None = None

    humidity: int | None = None

    wind_speed: float
    wind_gust: float | None = None

    # Compass direction reported by the provider (e.g. "NE").
    wind_direction: str | None = None
    wind_degree: int | None = None

    pressure: float | None = None

    visibility: float | None = None

    uv_index: float | None = None
    cloud_cover: int | None = None
    dew_point: float | None = None
    heat_index: float | None = None
    wind_chill: float | None = None

    precipitation: float | None = None

    weather_code: int

    weather_condition: str

    # Legacy clients read rain_probability as today's daily chance.
    rain_probability: int | None = None
    daily_rain_probability: int | None = None
    current_hour_rain_probability: int | None = None

    # Today's provider min/max, when reported.
    daily_high: float | None = None
    daily_low: float | None = None

    sunrise: datetime | None = None

    sunset: datetime | None = None
    moonrise: datetime | None = None
    moonset: datetime | None = None
    moon_phase: str | None = None
    moon_illumination: int | None = None

    # Empty lists when the provider/plan does not return forecasts.
    hourly_forecast: list[HourlyForecast] = []
    daily_forecast: list[ForecastDay] = []


class WeatherRecommendationResponse(BaseModel):
    recommendation: str
    priority: str
