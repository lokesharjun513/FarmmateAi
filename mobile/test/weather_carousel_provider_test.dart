import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/providers/weather_carousel_provider.dart';

CurrentWeatherModel _weather({
  required double latitude,
  required double longitude,
  double temperature = 30,
}) {
  return CurrentWeatherModel(
    location: 'Test Location',
    latitude: latitude,
    longitude: longitude,
    temperature: temperature,
    hasTemperature: true,
    feelsLike: temperature,
    humidity: 50,
    windSpeed: 5,
    pressure: 1000,
    weatherCode: 0,
    weatherCondition: 'Clear',
  );
}

class _FakeWeatherRepository extends WeatherRepository {
  _FakeWeatherRepository(this._handler);

  final Future<CurrentWeatherModel> Function(double latitude, double longitude)
  _handler;

  final List<String> calls = [];

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    calls.add('$latitude,$longitude');
    return _handler(latitude, longitude);
  }
}

WeatherCarouselLocation _farm({
  required String key,
  required double latitude,
  required double longitude,
}) {
  return WeatherCarouselLocation(
    key: key,
    latitude: latitude,
    longitude: longitude,
    label: key,
    farmName: key,
  );
}

void main() {
  test('each location keeps independent cached weather', () async {
    final repository = _FakeWeatherRepository(
      (latitude, longitude) async => _weather(
        latitude: latitude,
        longitude: longitude,
        temperature: latitude,
      ),
    );
    final provider = WeatherCarouselProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setLocations(
      deviceCard: const [],
      farmCards: const [
        WeatherCarouselLocation(
          key: 'a',
          latitude: 1,
          longitude: 1,
          label: 'A',
        ),
        WeatherCarouselLocation(
          key: 'b',
          latitude: 2,
          longitude: 2,
          label: 'B',
        ),
      ],
    );

    await provider.load();

    expect(provider.cardData(0).weather?.temperature, 1);
    expect(provider.cardData(1).weather?.temperature, 2);
    expect(repository.calls, ['1.0,1.0', '2.0,2.0']);
  });

  test(
    'same village farms request their own full-precision coordinates',
    () async {
      final repository = _FakeWeatherRepository(
        (latitude, longitude) async => _weather(
          latitude: latitude,
          longitude: longitude,
          temperature: latitude,
        ),
      );
      final provider = WeatherCarouselProvider(repository: repository);
      addTearDown(provider.dispose);

      provider.setLocations(
        deviceCard: const [],
        farmCards: const [
          WeatherCarouselLocation(
            key: 'farm-a',
            latitude: 14.44261,
            longitude: 79.98651,
            label: 'Same Village',
          ),
          WeatherCarouselLocation(
            key: 'farm-b',
            latitude: 14.44264,
            longitude: 79.98654,
            label: 'Same Village',
          ),
        ],
      );

      await provider.load();
      provider.setActiveIndex(1);

      expect(repository.calls, ['14.44261,79.98651', '14.44264,79.98654']);
      expect(provider.cardData(0).weather?.temperature, 14.44261);
      expect(provider.cardData(1).weather?.temperature, 14.44264);
    },
  );

  test('concurrent loads are deduplicated per location', () async {
    final completer = Completer<CurrentWeatherModel>();
    final repository = _FakeWeatherRepository(
      (latitude, longitude) => completer.future,
    );
    final provider = WeatherCarouselProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setLocations(
      deviceCard: const [],
      farmCards: [_farm(key: 'a', latitude: 1, longitude: 1)],
    );

    final first = provider.load();
    final second = provider.load();

    expect(repository.calls, ['1.0,1.0']);

    completer.complete(_weather(latitude: 1, longitude: 1));
    await Future.wait([first, second]);

    expect(repository.calls, ['1.0,1.0']);
  });

  test('editing coordinates invalidates that location cache', () async {
    final repository = _FakeWeatherRepository(
      (latitude, longitude) async => _weather(
        latitude: latitude,
        longitude: longitude,
      ),
    );
    final provider = WeatherCarouselProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setLocations(
      deviceCard: const [],
      farmCards: [_farm(key: 'a', latitude: 1, longitude: 1)],
    );
    await provider.load();
    expect(provider.cardData(0).status, WeatherCardStatus.success);

    provider.setLocations(
      deviceCard: const [],
      farmCards: [_farm(key: 'a', latitude: 5, longitude: 5)],
    );

    expect(provider.cardData(0).status, WeatherCardStatus.loading);

    await provider.load();
    expect(repository.calls, ['1.0,1.0', '5.0,5.0']);
  });

  test('invalid farm coordinates never trigger a weather request', () async {
    final repository = _FakeWeatherRepository(
      (latitude, longitude) async =>
          _weather(latitude: latitude, longitude: longitude),
    );
    final provider = WeatherCarouselProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setLocations(
      deviceCard: const [],
      farmCards: const [
        WeatherCarouselLocation(
          key: 'farm-a',
          latitude: double.nan,
          longitude: 79.9,
          label: 'Same Village',
        ),
      ],
    );
    await provider.load();

    expect(repository.calls, isEmpty);
    expect(provider.cardData(0).status, WeatherCardStatus.error);
    expect(
      provider.cardData(0).locationIssue,
      WeatherLocationIssue.missingCoordinates,
    );
  });

  test('removing a farm drops its cache', () async {
    final repository = _FakeWeatherRepository(
      (latitude, longitude) async => _weather(
        latitude: latitude,
        longitude: longitude,
      ),
    );
    final provider = WeatherCarouselProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setLocations(
      deviceCard: const [],
      farmCards: [_farm(key: 'a', latitude: 1, longitude: 1)],
    );
    await provider.load();

    provider.setLocations(deviceCard: const [], farmCards: const []);
    expect(provider.locations, isEmpty);

    provider.setLocations(
      deviceCard: const [],
      farmCards: [_farm(key: 'a', latitude: 1, longitude: 1)],
    );

    expect(provider.cardData(0).status, WeatherCardStatus.loading);
  });

  test('retry recovers a cached failure', () async {
    var fail = true;
    final repository = _FakeWeatherRepository((latitude, longitude) async {
      if (fail) throw Exception('unavailable');
      return _weather(latitude: latitude, longitude: longitude);
    });
    final provider = WeatherCarouselProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setLocations(
      deviceCard: const [],
      farmCards: [_farm(key: 'a', latitude: 1, longitude: 1)],
    );

    await provider.load();
    expect(provider.cardData(0).status, WeatherCardStatus.error);

    fail = false;
    await provider.retry(0);

    expect(provider.cardData(0).status, WeatherCardStatus.success);
  });
}
