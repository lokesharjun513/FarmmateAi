import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';

class FakeTokenStorage extends TokenStorage {
  @override
  Future<String?> getToken() async => 'test-token';
}

class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(dynamic body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

WeatherRepository buildRepository(
  ResponseBody Function(RequestOptions options) handler, {
  void Function(RequestOptions options)? onRequest,
}) {
  final apiClient = ApiClient(tokenStorage: FakeTokenStorage());

  apiClient.dio.httpClientAdapter = FakeHttpAdapter((options) {
    onRequest?.call(options);
    return handler(options);
  });

  return WeatherRepository(apiClient: apiClient);
}

Future<CurrentWeatherModel> _currentWeather(WeatherRepository repository) {
  return repository.getCurrentWeather(
    latitude: 15.21542,
    longitude: 79.9039,
    location: 'Kandukur',
  );
}

void main() {
  test('parses the production envelope and builds the correct path', () async {
    RequestOptions? captured;

    final repository = buildRepository(
      (_) => jsonResponse({
        'success': true,
        'message': 'Weather retrieved successfully.',
        'data': {
          'location': 'Kandukur',
          'latitude': 15.21542,
          'longitude': 79.9039,
          'temperature': 25.8,
          'feels_like': 27.0,
          'humidity': 87,
          'wind_speed': 11.0,
          'pressure': 1016,
          'visibility': 8.0,
          'uv_index': 4.0,
          'precipitation': 0.0,
          'weather_code': 80,
          'weather_condition': 'Light rain shower',
          'rain_probability': 57,
          'sunrise': '2026-11-23T06:16:00+05:30',
          'sunset': '2026-11-23T17:37:00+05:30',
        },
      }),
      onRequest: (options) {
        captured = options;
      },
    );

    final weather = await repository.getCurrentWeather(
      latitude: 15.21542,
      longitude: 79.9039,
      location: 'Kandukur',
    );

    expect(captured!.path, '/weather/current');

    // The /api/v1 prefix is applied exactly once.
    final uri = captured!.uri.toString();
    expect(uri.split('/api/v1').length - 1, 1);
    expect(uri, contains('/api/v1/weather/current'));
    expect(captured!.queryParameters['latitude'], 15.21542);
    expect(captured!.queryParameters['longitude'], 79.9039);
    expect(captured!.queryParameters['location'], 'Kandukur');

    expect(weather.hasTemperature, isTrue);
    expect(weather.temperature, 25.8);
    expect(weather.humidity, 87);
    expect(weather.pressure, 1016.0);
    expect(weather.weatherCode, 80);
    expect(weather.weatherCondition, 'Light rain shower');
    expect(weather.rainProbability, 57);
    expect(weather.sunrise, isNotNull);
    expect(weather.sunset, isNotNull);
  });

  test('accepts integer measurements including zero', () async {
    final repository = buildRepository(
      (_) => jsonResponse({
        'success': true,
        'data': {
          'location': 'Kandukur',
          'latitude': 15.2,
          'longitude': 79.9,
          'temperature': 0,
          'humidity': 0,
          'wind_speed': 0,
          'weather_code': 0,
          'weather_condition': 'Clear Sky',
          'rain_probability': 0,
        },
      }),
    );

    final weather = await repository.getCurrentWeather(
      latitude: 15.2,
      longitude: 79.9,
      location: 'Kandukur',
    );

    expect(weather.hasTemperature, isTrue);
    expect(weather.temperature, 0);
    expect(weather.humidity, 0);
    expect(weather.rainProbability, 0);
    expect(weather.weatherCode, 0);
  });

  test('distinct nearby farm coordinates do not share a request key', () async {
    final requests = <RequestOptions>[];
    final repository = buildRepository(
      (_) => jsonResponse({
        'success': true,
        'data': {
          'location': 'Same Village',
          'latitude': 14.44261,
          'longitude': 79.98651,
          'temperature': 25,
          'weather_condition': 'Clear',
        },
      }),
      onRequest: requests.add,
    );

    await repository.getCurrentWeather(
      latitude: 14.44261,
      longitude: 79.98651,
      location: 'Same Village',
    );
    await repository.getCurrentWeather(
      latitude: 14.44264,
      longitude: 79.98654,
      location: 'Same Village',
    );

    expect(requests, hasLength(2));
    expect(requests[0].queryParameters['latitude'], 14.44261);
    expect(requests[0].queryParameters['longitude'], 79.98651);
    expect(requests[1].queryParameters['latitude'], 14.44264);
    expect(requests[1].queryParameters['longitude'], 79.98654);
  });

  test('manual refresh sends the same unrounded farm coordinates', () async {
    RequestOptions? request;
    final repository = buildRepository(
      (_) => jsonResponse({
        'success': true,
        'message': 'Current weather retrieved successfully.',
        'data': {
          'location': 'Farm display address',
          'latitude': 14.44261,
          'longitude': 79.98651,
          'temperature': 25,
          'weather_condition': 'Clear',
        },
      }),
      onRequest: (options) => request = options,
    );

    await repository.refreshCurrentWeather(
      latitude: 14.44261,
      longitude: 79.98651,
      location: 'Farm display address',
      forceRefresh: true,
    );

    expect(request!.queryParameters['latitude'], 14.44261);
    expect(request!.queryParameters['longitude'], 79.98651);
    expect(request!.queryParameters['bypass_cache'], isTrue);
  });

  test('rejects non-finite and out-of-range coordinates before HTTP', () async {
    var requestCount = 0;
    final repository = buildRepository((_) {
      requestCount++;
      return jsonResponse({'success': true, 'data': {}});
    });

    expect(
      () => repository.getCurrentWeather(
        latitude: double.nan,
        longitude: 79.9,
        location: 'Farm',
      ),
      throwsArgumentError,
    );
    expect(
      () => repository.refreshCurrentWeather(
        latitude: 14.4,
        longitude: 181,
        location: 'Farm',
      ),
      throwsArgumentError,
    );

    expect(requestCount, 0);
  });

  test('surfaces success=false messages', () async {
    final repository = buildRepository(
      (_) => jsonResponse({
        'success': false,
        'message': 'Weather service is temporarily unavailable.',
      }),
    );

    try {
      await _currentWeather(repository);
      fail('Expected an exception');
    } on Exception catch (e) {
      expect(e.toString(), contains('Weather service is temporarily unavailable.'));
    }
  });

  test('rejects a missing data envelope', () async {
    final repository = buildRepository(
      (_) => jsonResponse({'success': true}),
    );

    try {
      await _currentWeather(repository);
      fail('Expected an exception');
    } on Exception catch (e) {
      expect(e.toString(), contains('Weather data is unavailable.'));
    }
  });

  test('surfaces server error messages from http failures', () async {
    final repository = buildRepository(
      (_) => jsonResponse(
        {'success': false, 'message': 'Server error.'},
        statusCode: 500,
      ),
    );

    try {
      await _currentWeather(repository);
      fail('Expected an exception');
    } on Exception catch (e) {
      expect(e.toString(), contains('Server error.'));
    }
  });
}
