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
}
