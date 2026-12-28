import math
from dataclasses import dataclass
from datetime import datetime, timezone
from time import monotonic
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from app.modules.weather.cache import (
    WeatherCache,
    build_weather_cache_key,
    default_weather_cache,
)
from app.modules.weather.provider import (
    WEATHERAPI_TO_WMO,
    WeatherProvider,
)
from app.modules.weather.location_provider import LocationProvider
from app.modules.weather.schemas import (
    CurrentWeatherResponse,
    ForecastDay,
    HourlyForecast,
    WeatherRecommendationResponse,
)


@dataclass(frozen=True)
class WeatherResult:
    """
    Result of a current-weather lookup.

    ``stale`` is True when the response was rebuilt from the last
    successful observation because the upstream fetch failed.
    """

    data: CurrentWeatherResponse
    stale: bool = False


# Minimum wall-clock spacing between forced (cache-bypassing)
# refreshes for the same coordinates. Guards the upstream provider
# against refresh spamming while still allowing genuine refresh taps.
_REFRESH_MIN_INTERVAL_SECONDS = 30.0

# Module-level (services are created per request) — keyed by the
# rounded-coordinate cache key.
_last_forced_refresh: dict[str, float] = {}


class WeatherService:

    def __init__(
        self,
        weather_provider: WeatherProvider | None = None,
        location_provider: LocationProvider | None = None,
        cache: WeatherCache | None = None,
    ):
        self.weather_provider = (
            weather_provider or WeatherProvider()
        )

        self.location_provider = (
            location_provider or LocationProvider()
        )

        # Shared across all WeatherService instances (services are
        # created per request), so cached weather survives requests.
        self.cache = cache or default_weather_cache

    async def get_current_weather(
        self,
        latitude: float,
        longitude: float,
        location: str | None = None,
        bypass_cache: bool = False,
    ) -> WeatherResult:
        if (
            isinstance(latitude, bool)
            or not isinstance(latitude, (int, float))
            or not -90 <= latitude <= 90
            or not math.isfinite(latitude)
            or isinstance(longitude, bool)
            or not isinstance(longitude, (int, float))
            or not -180 <= longitude <= 180
            or not math.isfinite(longitude)
        ):
            raise ValueError("Valid finite latitude and longitude are required.")

        key = build_weather_cache_key(latitude, longitude)

        force = False
        if bypass_cache:
            now = monotonic()
            last = _last_forced_refresh.get(key)
            if last is None or now - last >= _REFRESH_MIN_INTERVAL_SECONDS:
                _last_forced_refresh[key] = now
                force = True

        result = await self.cache.get_or_fetch(
            key,
            lambda: self._fetch_and_build(
                latitude=latitude,
                longitude=longitude,
                location=location,
            ),
            force=force,
        )

        # The cache is coordinate-keyed and may have been populated by a
        # different farm/device. Never hand one caller another caller's
        # exact coordinates or a farm-specific label:
        # - coordinates are rounded to the cache-key precision (~11 m),
        # - a caller-supplied label always wins,
        # - a cached label is not reused for callers that supplied none.
        data = result.data
        now = datetime.now(timezone.utc)
        current_hour_rain_probability, daily_rain_probability = (
            self._select_current_rain_probabilities(
                data.hourly_forecast,
                data.daily_forecast,
                data.timezone,
                now,
            )
        )

        caller_label = (
            location.strip()
            if location
            and location.strip()
            and location.strip() not in ("Current Location", "Unknown Location")
            else None
        )
        if caller_label is None:
            if result.cached:
                resolved_label = "Current Location"
            else:
                resolved_label = data.location
        else:
            resolved_label = caller_label

        data = data.model_copy(
            update={
                "location": resolved_label,
                "latitude": float(latitude),
                "longitude": float(longitude),
                "current_hour_rain_probability": current_hour_rain_probability,
                "daily_rain_probability": daily_rain_probability,
                "rain_probability": (
                    daily_rain_probability
                    if daily_rain_probability is not None
                    else data.rain_probability
                ),
            }
        )

        return WeatherResult(
            data=data,
            stale=result.stale,
        )

    async def _fetch_and_build(
        self,
        *,
        latitude: float,
        longitude: float,
        location: str | None,
    ) -> CurrentWeatherResponse:

        # Stamp fetch time once so the payload can distinguish the
        # provider's observation time (last_updated) from when the
        # data was actually retrieved.
        fetched_at = datetime.now(timezone.utc)

        # Check provider availability first. Without weather there is no
        # reason to send the coordinates to the reverse geocoder.
        weather_data = await self.weather_provider.get_current_weather(
            latitude=latitude,
            longitude=longitude,
        )

        # ------------------------------------------------------
        # 1. Resolve actual location
        # ------------------------------------------------------

        # Prefer the caller-supplied location (e.g. the farm's saved
        # village/district) — it reflects where the user actually is
        # and keeps the shown location consistent with the farm
        # record. Only fall back to Nominatim reverse geocoding when
        # the caller gave nothing usable.
        if location and location.strip() and location.strip() not in (
            "Current Location",
            "Unknown Location",
        ):
            resolved_location = location.strip()
        else:
            resolved_location = await self.location_provider.get_location_name(
                latitude=latitude,
                longitude=longitude,
            )

        current = weather_data.get("current", {})
        condition = current.get("condition") or {}

        forecast = weather_data.get("forecast", {})
        forecastday = forecast.get("forecastday") or []
        first_day = forecastday[0] if forecastday else {}
        day = first_day.get("day") or {}
        astro = first_day.get("astro") or {}
        api_location = weather_data.get("location") or {}

        # ------------------------------------------------------
        # 3. Location
        # ------------------------------------------------------

        # Preserve the existing location-name behavior (reverse
        # geocoding via Nominatim). Only when that lookup degraded
        # to the "Current Location" placeholder do we use the
        # provider's own place name instead.
        if resolved_location == "Current Location":
            api_name = api_location.get("name")

            if isinstance(api_name, str) and api_name.strip():
                resolved_location = api_name.strip()

        # ------------------------------------------------------
        # 4. Current conditions (units match the existing contract:
        #    C, C, %, km/h, hPa, km, uv index, mm)
        # ------------------------------------------------------

        temperature = float(current["temp_c"])
        wind_speed = float(current["wind_kph"])

        api_code = condition.get("code")
        weather_code = int(
            WEATHERAPI_TO_WMO.get(api_code, api_code)
        )

        weather_condition = condition["text"].strip()

        # ------------------------------------------------------
        # 5. Sunrise / sunset (timezone-aware ISO 8601)
        # ------------------------------------------------------

        # WeatherAPI returns astro times as "hh:mm AM/PM" strings in
        # the location's timezone (location.tz_id, IANA). Combine with
        # the forecast date to build an aware datetime; if any piece
        # is missing or unparseable, serve None rather than guessing.
        sunrise = self._parse_astro_time(
            first_day.get("date"),
            astro.get("sunrise"),
            api_location.get("tz_id"),
        )

        sunset = self._parse_astro_time(
            first_day.get("date"),
            astro.get("sunset"),
            api_location.get("tz_id"),
        )
        moonrise = self._parse_astro_time(
            first_day.get("date"),
            astro.get("moonrise"),
            api_location.get("tz_id"),
        )
        moonset = self._parse_astro_time(
            first_day.get("date"),
            astro.get("moonset"),
            api_location.get("tz_id"),
        )

        # ------------------------------------------------------
        # 6. Provider location + last updated (WeatherAPI fields)
        # ------------------------------------------------------

        provider_location = self._build_provider_location(api_location)

        last_updated = self._parse_last_updated(
            current.get("last_updated"),
            api_location.get("tz_id"),
        )

        # ------------------------------------------------------
        # 7. Forecasts (hourly + daily), when the provider returns
        #    them. The request asks for WEATHER_FORECAST_DAYS days.
        # ------------------------------------------------------

        tz_id = api_location.get("tz_id")

        hourly_forecast = self._parse_hourly_forecast(
            forecastday,
            tz_id,
        )

        daily_forecast = self._parse_daily_forecast(
            forecastday,
            tz_id,
        )

        daily_high = self._opt_float(day.get("maxtemp_c"))
        daily_low = self._opt_float(day.get("mintemp_c"))

        wind_direction = current.get("wind_dir")

        if not isinstance(wind_direction, str) or not wind_direction.strip():
            wind_direction = None

        # ------------------------------------------------------
        # 8. Return response
        # ------------------------------------------------------

        return CurrentWeatherResponse(
            location=resolved_location,
            provider_location=provider_location,
            provider_latitude=self._opt_float(api_location.get("lat")),
            provider_longitude=self._opt_float(api_location.get("lon")),
            provider_region=self._opt_text(api_location.get("region")),
            provider_country=self._opt_text(api_location.get("country")),
            timezone=tz_id
            if isinstance(tz_id, str)
            and tz_id.strip()
            else None,
            last_updated=last_updated,
            fetched_at=fetched_at,
            latitude=latitude,
            longitude=longitude,
            temperature=temperature,
            feels_like=self._opt_float(current.get("feelslike_c")),
            humidity=self._opt_int(current.get("humidity")),
            wind_speed=wind_speed,
            wind_gust=self._opt_float(current.get("gust_kph")),
            wind_direction=wind_direction,
            wind_degree=self._opt_int(current.get("wind_degree")),
            pressure=self._opt_float(current.get("pressure_mb")),
            visibility=self._opt_float(current.get("vis_km")),
            uv_index=self._opt_float(current.get("uv")),
            cloud_cover=self._opt_int(current.get("cloud")),
            dew_point=self._opt_float(current.get("dewpoint_c")),
            heat_index=self._opt_float(current.get("heatindex_c")),
            wind_chill=self._opt_float(current.get("windchill_c")),
            precipitation=self._opt_float(current.get("precip_mm")),
            weather_code=weather_code,
            weather_condition=weather_condition,
            rain_probability=self._opt_int(
                day.get("daily_chance_of_rain")
            ),
            daily_rain_probability=self._opt_int(
                day.get("daily_chance_of_rain")
            ),
            daily_high=daily_high,
            daily_low=daily_low,
            sunrise=sunrise,
            sunset=sunset,
            moonrise=moonrise,
            moonset=moonset,
            moon_phase=self._opt_text(astro.get("moon_phase")),
            moon_illumination=self._opt_int(astro.get("moon_illumination")),
            hourly_forecast=hourly_forecast,
            daily_forecast=daily_forecast,
        )

    @staticmethod
    def _farm_local_now(
        tz_id: str | None,
        now: datetime | None = None,
    ) -> datetime | None:
        if not tz_id:
            return None

        try:
            tz = ZoneInfo(str(tz_id))
        except (TypeError, ValueError, ZoneInfoNotFoundError):
            return None

        current = now or datetime.now(timezone.utc)
        if current.tzinfo is None:
            current = current.replace(tzinfo=tz)
        return current.astimezone(tz)

    @classmethod
    def _select_current_rain_probabilities(
        cls,
        hourly_forecast: list[HourlyForecast],
        daily_forecast: list[ForecastDay],
        tz_id: str | None,
        now: datetime | None = None,
    ) -> tuple[int | None, int | None]:
        local_now = cls._farm_local_now(tz_id, now)
        if local_now is None:
            return None, None
        tz = local_now.tzinfo

        def to_farm_local(value: datetime) -> datetime:
            if value.tzinfo is None:
                value = value.replace(tzinfo=tz)
            return value.astimezone(tz)

        current_hour_probability = next(
            (
                hour.rain_probability
                for hour in hourly_forecast
                if to_farm_local(hour.time).date() == local_now.date()
                and to_farm_local(hour.time).hour == local_now.hour
            ),
            None,
        )
        daily_probability = next(
            (
                day.rain_probability
                for day in daily_forecast
                if to_farm_local(day.date).date() == local_now.date()
            ),
            None,
        )

        return current_hour_probability, daily_probability

    @classmethod
    def _parse_hourly_forecast(
        cls,
        forecastday: list,
        tz_id: str | None,
    ) -> list[HourlyForecast]:

        if not tz_id:
            return []

        parsed: list[HourlyForecast] = []

        for day_entry in forecastday:
            if not isinstance(day_entry, dict):
                continue

            hours = day_entry.get("hour")

            if not isinstance(hours, list):
                continue

            for hour in hours:
                if not isinstance(hour, dict):
                    continue

                local_time = cls._parse_local_datetime(
                    hour.get("time"),
                    tz_id,
                )

                temperature = cls._opt_float(hour.get("temp_c"))

                condition = hour.get("condition") or {}

                if not isinstance(condition, dict):
                    condition = {}

                api_code = condition.get("code")

                if local_time is None or temperature is None:
                    continue

                weather_code = (
                    int(WEATHERAPI_TO_WMO.get(api_code, api_code))
                    if isinstance(api_code, int)
                    else None
                )

                text = condition.get("text")

                parsed.append(
                    HourlyForecast(
                        time=local_time,
                        temperature=temperature,
                        weather_code=weather_code,
                        weather_condition=(
                            text.strip()
                            if isinstance(text, str) and text.strip()
                            else "Unknown"
                        ),
                        rain_probability=cls._opt_int(
                            hour.get("chance_of_rain")
                        ),
                        rainfall_mm=cls._opt_float(hour.get("precip_mm")),
                        humidity=cls._opt_int(hour.get("humidity")),
                        wind_speed=cls._opt_float(hour.get("wind_kph")),
                        wind_gust=cls._opt_float(hour.get("gust_kph")),
                        wind_direction=cls._opt_text(hour.get("wind_dir")),
                        wind_degree=cls._opt_int(hour.get("wind_degree")),
                    )
                )

        return parsed

    @classmethod
    def _parse_daily_forecast(
        cls,
        forecastday: list,
        tz_id: str | None,
    ) -> list[ForecastDay]:

        if not tz_id:
            return []

        parsed: list[ForecastDay] = []

        for day_entry in forecastday:
            if not isinstance(day_entry, dict):
                continue

            local_date = cls._parse_local_datetime(
                day_entry.get("date"),
                tz_id,
            )

            day = day_entry.get("day") or {}

            if not isinstance(day, dict):
                day = {}

            max_temperature = cls._opt_float(day.get("maxtemp_c"))
            min_temperature = cls._opt_float(day.get("mintemp_c"))

            if (
                local_date is None
                or (max_temperature is None and min_temperature is None)
            ):
                continue

            condition = day.get("condition") or {}

            if not isinstance(condition, dict):
                condition = {}
            astro = day_entry.get("astro") or {}
            if not isinstance(astro, dict):
                astro = {}

            api_code = condition.get("code")

            weather_code = (
                int(WEATHERAPI_TO_WMO.get(api_code, api_code))
                if isinstance(api_code, int)
                else None
            )

            text = condition.get("text")

            parsed.append(
                ForecastDay(
                    date=local_date,
                    min_temperature=min_temperature,
                    max_temperature=max_temperature,
                    weather_condition=(
                        text.strip()
                        if isinstance(text, str) and text.strip()
                        else "Unknown"
                    ),
                    rain_probability=cls._opt_int(
                        day.get("daily_chance_of_rain")
                    ),
                    weather_code=weather_code,
                    rainfall_mm=cls._opt_float(
                        day.get("totalprecip_mm")
                    ),
                    average_temperature=cls._opt_float(day.get("avgtemp_c")),
                    average_humidity=cls._opt_int(day.get("avghumidity")),
                    will_it_rain=(
                        None
                        if cls._opt_int(day.get("daily_will_it_rain")) is None
                        else bool(cls._opt_int(day.get("daily_will_it_rain")))
                    ),
                    sunrise=cls._parse_astro_time(
                        day_entry.get("date"),
                        astro.get("sunrise"),
                        tz_id,
                    ),
                    sunset=cls._parse_astro_time(
                        day_entry.get("date"),
                        astro.get("sunset"),
                        tz_id,
                    ),
                    moonrise=cls._parse_astro_time(
                        day_entry.get("date"),
                        astro.get("moonrise"),
                        tz_id,
                    ),
                    moonset=cls._parse_astro_time(
                        day_entry.get("date"),
                        astro.get("moonset"),
                        tz_id,
                    ),
                    moon_phase=cls._opt_text(astro.get("moon_phase")),
                    moon_illumination=cls._opt_int(
                        astro.get("moon_illumination")
                    ),
                )
            )

        return parsed

    @staticmethod
    def _parse_local_datetime(
        value,
        tz_id: str,
    ):
        if not value or not tz_id:
            return None

        try:
            tz = ZoneInfo(str(tz_id))
        except (TypeError, ValueError, ZoneInfoNotFoundError):
            return None

        text = str(value).strip()

        for fmt in ("%Y-%m-%d %H:%M", "%Y-%m-%d"):
            try:
                naive = datetime.strptime(text, fmt)
            except ValueError:
                continue

            return datetime(
                naive.year,
                naive.month,
                naive.day,
                naive.hour,
                naive.minute,
                tzinfo=tz,
            )

        return None

    @staticmethod
    def _opt_float(value) -> float | None:
        if isinstance(value, (int, float)) and not isinstance(value, bool):
            return float(value)
        return None

    @staticmethod
    def _opt_int(value) -> int | None:
        if isinstance(value, (int, float)) and not isinstance(value, bool):
            return int(round(float(value)))
        if isinstance(value, str):
            try:
                return int(round(float(value.strip())))
            except ValueError:
                pass
        return None

    @staticmethod
    def _opt_text(value) -> str | None:
        if isinstance(value, str) and value.strip():
            return value.strip()
        return None

    @staticmethod
    def _build_provider_location(api_location: dict) -> str | None:
        """Compose the provider's own place name (name, region, country)."""
        if not api_location:
            return None

        parts = []
        for key in ("name", "region", "country"):
            value = api_location.get(key)
            if isinstance(value, str) and value.strip():
                parts.append(value.strip())

        return ", ".join(parts) if parts else None

    @staticmethod
    def _parse_last_updated(
        last_updated: str | None,
        tz_id: str | None,
    ) -> datetime | None:
        """Parse WeatherAPI's 'YYYY-MM-DD HH:MM' last_updated into an aware
        datetime using the location's IANA timezone; None if missing."""
        if not last_updated or not tz_id:
            return None

        try:
            naive = datetime.strptime(
                str(last_updated).strip(),
                "%Y-%m-%d %H:%M",
            )
            tz = ZoneInfo(str(tz_id))
        except (TypeError, ValueError, ZoneInfoNotFoundError):
            return None

        # Explicitly construct a timezone-aware datetime so Pydantic always
        # serialises it with the correct UTC offset (e.g. +05:30 for IST).
        return datetime(
            naive.year,
            naive.month,
            naive.day,
            naive.hour,
            naive.minute,
            tzinfo=tz,
        )

    @staticmethod
    def _parse_astro_time(
        date_str: str | None,
        time_str: str | None,
        tz_id: str | None,
    ) -> datetime | None:

        if not date_str or not time_str or not tz_id:
            return None

        try:
            parsed_date = datetime.strptime(
                str(date_str),
                "%Y-%m-%d",
            )

            parsed_time = datetime.strptime(
                str(time_str).strip(),
                "%I:%M %p",
            )

            tz = ZoneInfo(str(tz_id))
        except (TypeError, ValueError, ZoneInfoNotFoundError):
            return None

        # Explicitly construct a timezone-aware datetime so Pydantic always
        # serialises it with the correct UTC offset. datetime.combine()
        # does NOT produce a truly aware datetime from a naive time, so we
        # build the aware datetime directly using ZoneInfo.
        return datetime(
            parsed_date.year,
            parsed_date.month,
            parsed_date.day,
            parsed_time.hour,
            parsed_time.minute,
            tzinfo=tz,
        )

    async def get_weather_recommendation(
        self,
        latitude: float,
        longitude: float,
        location: str | None = None,
    ) -> WeatherRecommendationResponse:

        weather = (await self.get_current_weather(
            latitude=latitude,
            longitude=longitude,
            location=location,
        )).data

        # Basic recommendation for now.
        # We can make this AI/farming-specific later.

        if (
            weather.rain_probability is not None
            and weather.rain_probability >= 70
        ):
            return WeatherRecommendationResponse(
                recommendation=(
                    "Rain is likely today. "
                    "Consider avoiding irrigation and "
                    "plan field activities accordingly."
                ),
                priority="high",
            )

        if weather.temperature >= 35:
            return WeatherRecommendationResponse(
                recommendation=(
                    "High temperature expected. "
                    "Check crop moisture and avoid heavy "
                    "field work during peak afternoon heat."
                ),
                priority="medium",
            )

        return WeatherRecommendationResponse(
            recommendation=(
                "Weather conditions look suitable for "
                "normal farm activities today."
            ),
            priority="low",
        )
