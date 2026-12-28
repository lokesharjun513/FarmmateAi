import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';

void main() {
  test('missing temperature is marked unavailable instead of zero', () {
    final weather = CurrentWeatherModel.fromJson({
      'location': 'Kavali',
      'latitude': 14.9,
      'longitude': 79.9,
      'wind_speed': 8,
      'weather_code': 0,
      'weather_condition': 'Clear',
    });

    expect(weather.hasTemperature, isFalse);
    expect(weather.temperature, 0);
  });

  test('valid temperature is available', () {
    final weather = CurrentWeatherModel.fromJson({
      'location': 'Kavali',
      'latitude': 14.9,
      'longitude': 79.9,
      'temperature': 31.5,
      'wind_speed': 8,
      'weather_code': 0,
      'weather_condition': 'Clear',
    });

    expect(weather.hasTemperature, isTrue);
    expect(weather.temperature, 31.5);
  });

  test('missing weather_code is not conflated with clear sky (code 0)', () {
    final weather = CurrentWeatherModel.fromJson({
      'location': 'Kavali',
      'latitude': 14.9,
      'longitude': 79.9,
      'wind_speed': 8,
      'weather_condition': 'Rain showers',
    });

    expect(weather.weatherCode, CurrentWeatherModel.weatherCodeMissing);
    expect(weather.weatherCode, isNot(0));
  });

  test('parses extended metrics and forecasts, skipping malformed rows', () {
    final weather = CurrentWeatherModel.fromJson({
      'location': 'Kavali',
      'latitude': 14.9,
      'longitude': 79.9,
      'temperature': 31.5,
      'wind_speed': 8,
      'wind_direction': 'NE',
      'daily_high': 34.5,
      'daily_low': 22.1,
      'weather_code': 2,
      'weather_condition': 'Partly cloudy',
      'hourly_forecast': [
        {
          'time': '2026-11-23T09:00:00+05:30',
          'temperature': 30,
          'weather_code': 0,
          'weather_condition': 'Sunny',
          'rain_probability': 25,
        },
        {'time': 'bad', 'temperature': 1},
      ],
      'daily_forecast': [
        {
          'date': '2026-11-23',
          'min_temperature': 22.1,
          'max_temperature': 34.5,
          'weather_condition': 'Patchy rain',
          'rain_probability': 40,
          'weather_code': 61,
          'rainfall_mm': 3.2,
        },
        {'date': '2026-11-24'},
      ],
    });

    expect(weather.windDirection, 'NE');
    expect(weather.dailyHigh, 34.5);
    expect(weather.dailyLow, 22.1);

    expect(weather.hourlyForecast, hasLength(1));
    expect(weather.hourlyForecast.single.temperature, 30);
    expect(weather.hourlyForecast.single.rainProbability, 25);

    expect(weather.dailyForecast, hasLength(1));
    expect(weather.dailyForecast.single.maxTemperature, 34.5);
    expect(weather.dailyForecast.single.rainfallMm, 3.2);
  });

  test('missing forecasts default to empty lists', () {
    final weather = CurrentWeatherModel.fromJson({
      'location': 'Kavali',
      'latitude': 14.9,
      'longitude': 79.9,
      'wind_speed': 8,
      'weather_code': 0,
      'weather_condition': 'Clear',
    });

    expect(weather.hourlyForecast, isEmpty);
    expect(weather.dailyForecast, isEmpty);
  });

  test(
    'parses current-hour and daily probability separately, including zero',
    () {
      final weather = CurrentWeatherModel.fromJson({
        'location': 'Kavali',
        'latitude': 14.9,
        'longitude': 79.9,
        'temperature': 31,
        'wind_speed': 8,
        'weather_code': 0,
        'weather_condition': 'Clear',
        'rain_probability': 17,
        'daily_rain_probability': 17,
        'current_hour_rain_probability': 0,
      });

      expect(weather.currentHourRainProbability, 0);
      expect(weather.dailyRainProbability, 17);
      expect(weather.rainProbability, 17);
    },
  );

  test(
    'legacy rain_probability remains daily and missing hour stays unavailable',
    () {
      final weather = CurrentWeatherModel.fromJson({
        'location': 'Kavali',
        'latitude': 14.9,
        'longitude': 79.9,
        'temperature': 31,
        'wind_speed': 8,
        'weather_code': 0,
        'weather_condition': 'Clear',
        'rain_probability': 17,
      });

      expect(weather.currentHourRainProbability, isNull);
      expect(weather.dailyRainProbability, 17);
      expect(weather.rainProbability, 17);
    },
  );

  test('parses complete current, hourly, daily and astronomy metrics', () {
    final weather = CurrentWeatherModel.fromJson({
      'location': 'Farm label',
      'latitude': 15.22704,
      'longitude': 79.87483,
      'provider_location': 'Pokur, Andhra Pradesh, India',
      'provider_latitude': 15.23,
      'provider_longitude': 79.87,
      'provider_region': 'Andhra Pradesh',
      'provider_country': 'India',
      'temperature': 24.2,
      'feels_like': 27.3,
      'humidity': 88,
      'wind_speed': 8.6,
      'wind_gust': 14.5,
      'wind_direction': 'E',
      'wind_degree': 99,
      'pressure': 1016,
      'visibility': 10,
      'cloud_cover': 2,
      'uv_index': 0,
      'dew_point': 22,
      'heat_index': 26.5,
      'wind_chill': 24.2,
      'precipitation': 0,
      'moonrise': '2026-12-28T22:07:00+05:30',
      'moonset': '2026-12-28T10:01:00+05:30',
      'moon_phase': 'Waning Gibbous',
      'moon_illumination': 72,
      'hourly_forecast': [
        {
          'time': '2026-12-28T23:00:00+05:30',
          'temperature': 24,
          'weather_condition': 'Clear',
          'rain_probability': 12,
          'rainfall_mm': 0,
          'humidity': 88,
          'wind_speed': 8.6,
          'wind_gust': 14.5,
          'wind_direction': 'E',
          'wind_degree': 99,
        },
      ],
      'daily_forecast': [
        {
          'date': '2026-12-28T00:00:00+05:30',
          'min_temperature': 22.8,
          'max_temperature': 29.2,
          'average_temperature': 25.6,
          'weather_condition': 'Clear',
          'rain_probability': 17,
          'rainfall_mm': 0.11,
          'average_humidity': 73,
          'will_it_rain': false,
          'sunrise': '2026-12-28T06:35:00+05:30',
          'sunset': '2026-12-28T17:49:00+05:30',
          'moon_phase': 'Waning Gibbous',
          'moon_illumination': 72,
        },
        {
          'date': '2026-12-29T00:00:00+05:30',
          'min_temperature': 23.4,
          'max_temperature': 29,
          'average_temperature': 25.8,
          'weather_condition': 'Rain',
          'rain_probability': 68,
          'rainfall_mm': 1.99,
        },
        {
          'date': '2026-12-30T00:00:00+05:30',
          'min_temperature': 23.5,
          'max_temperature': 29.5,
          'average_temperature': 26.2,
          'weather_condition': 'Rain',
          'rain_probability': 54,
          'rainfall_mm': 0.82,
        },
      ],
    });

    expect(weather.latitude, 15.22704);
    expect(weather.longitude, 79.87483);
    expect(weather.providerLatitude, 15.23);
    expect(weather.providerLongitude, 79.87);
    expect(weather.providerRegion, 'Andhra Pradesh');
    expect(weather.providerCountry, 'India');
    expect(weather.windGust, 14.5);
    expect(weather.windDegree, 99);
    expect(weather.cloudCover, 2);
    expect(weather.dewPoint, 22);
    expect(weather.heatIndex, 26.5);
    expect(weather.windChill, 24.2);
    expect(weather.hourlyForecast.single.rainfallMm, 0);
    expect(weather.hourlyForecast.single.windDegree, 99);
    expect(weather.dailyForecast, hasLength(3));
    expect(weather.dailyForecast.first.averageTemperature, 25.6);
    expect(weather.dailyForecast.first.averageHumidity, 73);
    expect(weather.dailyForecast.first.willItRain, false);
    expect(weather.dailyForecast.last.rainfallMm, 0.82);
    expect(weather.moonPhase, 'Waning Gibbous');
    expect(weather.moonIllumination, 72);
  });
}
