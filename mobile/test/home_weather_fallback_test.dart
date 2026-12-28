import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:mobile/features/weather/providers/weather_carousel_provider.dart';

import 'home_dashboard_test.dart';

const _fallbackWeather = CurrentWeatherModel(
  location: 'Kandukur',
  latitude: 15.21542,
  longitude: 79.9039,
  temperature: 29,
  hasTemperature: true,
  feelsLike: 30.5,
  humidity: 87,
  windSpeed: 11.0,
  pressure: 1016,
  weatherCode: 80,
  weatherCondition: 'Light rain shower',
  rainProbability: 57,
  currentHourRainProbability: 57,
);

const _location = LocationData(
  latitude: 15.21542,
  longitude: 79.9039,
  locationName: 'Kandukur',
  village: 'Kandukur',
);

class _SettingsLocation extends FakeLocationService {
  _SettingsLocation() : super(_location);
  bool enabled = false;

  @override
  Future<DeviceLocationAccess> checkAccess() async =>
      enabled ? DeviceLocationAccess.granted : DeviceLocationAccess.denied;
}

void main() {
  test(
    'returning with access refreshes a denied device card only once',
    () async {
      final service = _SettingsLocation();
      final repository = FakeWeatherRepository(() async => _fallbackWeather);
      final provider = WeatherCarouselProvider(
        repository: repository,
        locationService: service,
      );
      addTearDown(provider.dispose);
      provider.setLocations(
        deviceCard: const [
          WeatherCarouselLocation(
            key: 'device',
            label: 'Here',
            isDeviceLocation: true,
          ),
        ],
        farmCards: const [],
      );
      await provider.resolveDeviceLocation(prompt: false);
      await provider.refreshAfterLocationGrant();
      expect(service.calls, 0);
      service.enabled = true;
      await provider.refreshAfterLocationGrant();
      await provider.refreshAfterLocationGrant();
      expect(service.calls, 1);
      expect(repository.calls, 1);
      expect(provider.cardData(0).status, WeatherCardStatus.success);
    },
  );

  testWidgets(
    'shows device-location weather when dashboard weather is unavailable',
    (tester) async {
      setPhoneSize(tester);

      final locationService = FakeLocationService(_location);
      final weatherRepository = FakeWeatherRepository(
        () async => _fallbackWeather,
      );

      final dashboardProvider = providerFor(
        testDashboard(weatherAvailable: false),
      );
      await dashboardProvider.refreshDashboard();

      // No farms: only the device card exists, so a fetch means the
      // device-location fallback path.
      await tester.pumpWidget(
        buildHomeApp(
          provider: dashboardProvider,
          farms: const [],
          weatherRepository: weatherRepository,
          locationService: locationService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Weather unavailable'), findsNothing);
      expect(find.text('29°C'), findsWidgets);
      expect(find.text('Light rain'), findsWidgets);
      expect(find.text('87%'), findsWidgets);
      expect(find.text('57%'), findsWidgets);

      // Exactly one device-location request fired.
      expect(locationService.calls, 1);
      expect(weatherRepository.calls, 1);
    },
  );

  testWidgets(
    'does not substitute daily rain probability when current-hour is missing',
    (tester) async {
      setPhoneSize(tester);

      final dailyOnlyWeather = CurrentWeatherModel.fromJson({
        'location': 'Kandukur',
        'latitude': _location.latitude,
        'longitude': _location.longitude,
        'temperature': 29,
        'wind_speed': 11,
        'weather_code': 80,
        'weather_condition': 'Light rain shower',
        'rain_probability': 57,
        'daily_rain_probability': 57,
        'current_hour_rain_probability': null,
      });
      final dashboardProvider = providerFor(
        testDashboard(weatherAvailable: false),
      );
      await dashboardProvider.refreshDashboard();

      await tester.pumpWidget(
        buildHomeApp(
          provider: dashboardProvider,
          farms: const [],
          weatherRepository: FakeWeatherRepository(() async => dailyOnlyWeather),
          locationService: FakeLocationService(_location),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('57%'), findsNothing);
    },
  );

  testWidgets('fallback weather is requested only once across rebuilds', (
    tester,
  ) async {
    setPhoneSize(tester);

    final locationService = FakeLocationService(_location);
    final weatherRepository = FakeWeatherRepository(
      () async => _fallbackWeather,
    );

    final dashboardProvider = providerFor(
      testDashboard(weatherAvailable: false),
    );
    await dashboardProvider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(
        provider: dashboardProvider,
        farms: const [],
        weatherRepository: weatherRepository,
        locationService: locationService,
      ),
    );
    await tester.pumpAndSettle();

    // Additional frames and scrolling must not fire duplicate requests.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await scrollTo(tester, find.text('Ask FarmMate AI'));

    expect(locationService.calls, 1);
    expect(weatherRepository.calls, 1);
  });

  testWidgets('failed fallback shows unavailable card; retry recovers', (
    tester,
  ) async {
    setPhoneSize(tester);

    var fail = true;

    final repository = FakeDashboardRepository(
      dashboard: testDashboard(weatherAvailable: false),
    );
    final dashboardProvider = DashboardProvider(repository: repository);
    addTearDown(dashboardProvider.dispose);
    await dashboardProvider.refreshDashboard();

    final locationService = FakeLocationService(_location);
    final weatherRepository = FakeWeatherRepository(() async {
      if (fail) {
        throw Exception('Weather service is temporarily unavailable.');
      }

      return _fallbackWeather;
    });

    await tester.pumpWidget(
      buildHomeApp(
        provider: dashboardProvider,
        farms: const [],
        weatherRepository: weatherRepository,
        locationService: locationService,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Weather unavailable'), findsWidgets);
    expect(find.text('29°C'), findsNothing);
    expect(weatherRepository.calls, 1);

    fail = false;
    final dashboardCallsBeforeRetry = repository.calls;

    await tester.tap(find.byKey(const Key('carousel_retry_button')).first);
    await tester.pumpAndSettle();

    expect(find.text('Weather unavailable'), findsNothing);
    expect(find.text('29°C'), findsWidgets);
    expect(weatherRepository.calls, 2);

    // Retrying the card does not fetch the dashboard again.
    expect(repository.calls, dashboardCallsBeforeRetry);
    // The device coordinates are already resolved, so retrying the card
    // reuses them instead of prompting for GPS again.
    expect(locationService.calls, 1);
  });

  test('keeps last observation when a later fetch fails', () async {
    var fail = false;

    final weatherRepository = FakeWeatherRepository(() async {
      if (fail) {
        throw Exception('Weather service is temporarily unavailable.');
      }

      return _fallbackWeather;
    });

    final provider = WeatherCarouselProvider(repository: weatherRepository);
    addTearDown(provider.dispose);

    const loc = WeatherCarouselLocation(
      key: 'device',
      latitude: 15.21542,
      longitude: 79.9039,
      label: 'Kandukur',
      isDeviceLocation: true,
    );
    provider.setLocations(deviceCard: const [], farmCards: const [loc]);

    await provider.load();
    expect(provider.cardData(0).status, WeatherCardStatus.success);

    fail = true;
    await provider.load();

    // The stale observation stays on the card instead of an error.
    final data = provider.cardData(0);
    expect(data.status, WeatherCardStatus.success);
    expect(data.weather?.temperature, 29);
  });

  testWidgets('carousel loads farm cards regardless of dashboard weather', (
    tester,
  ) async {
    setPhoneSize(tester);

    final locationService = FakeLocationService(_location);
    final weatherRepository = FakeWeatherRepository(
      () async => _fallbackWeather,
    );

    final dashboardProvider = providerFor(testDashboard());
    await dashboardProvider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(
        provider: dashboardProvider,
        farms: const [],
        weatherRepository: weatherRepository,
        locationService: locationService,
      ),
    );
    await tester.pumpAndSettle();

    // The device context is independent of the dashboard's weather
    // payload: with no farms it is the only carousel card and still loads
    // device weather even when dashboard weather is available.
    expect(locationService.calls, 1);
    expect(weatherRepository.calls, 1);
    expect(find.text('29°C'), findsWidgets);
  });

  // ------------------------------------------------------------
  // One farm + device: two logical cards, pagination dots, no
  // duplicate infinite-loop artifact.
  // ------------------------------------------------------------

  testWidgets('carousel renders farm and device contexts with pagination', (
    tester,
  ) async {
    setPhoneSize(tester);

    final weatherRepository = FakeWeatherRepository(
      () async => _fallbackWeather,
    );

    final dashboardProvider = providerFor(testDashboard());
    await dashboardProvider.refreshDashboard();

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');

    await tester.pumpWidget(
      buildHomeApp(
        provider: dashboardProvider,
        farms: [sampleFarm],
        weatherRepository: weatherRepository,
        locationService: FakeLocationService(_location),
      ),
    );
    await tester.pumpAndSettle();

    // Two contexts: farm first, then current location.
    expect(
      find.byKey(const Key('carousel_pagination_indicator')),
      findsOneWidget,
    );

    expect(find.text('North Field'), findsWidgets);

    await swipeWeatherCarousel(tester);

    expect(find.text('29°C').hitTestable(), findsOneWidget);
    expect(find.text('Light rain').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // ------------------------------------------------------------
  // Multi-context carousel: dots appear and swipes moves between
  // the farm card and the device-location card.
  // ------------------------------------------------------------

  testWidgets('multi-context carousel shows dots and swipes between contexts', (
    tester,
  ) async {
    setPhoneSize(tester);

    final weatherRepository = FakeWeatherRepository(
      () async => _fallbackWeather,
    );

    final dashboardProvider = providerFor(testDashboard());
    await dashboardProvider.refreshDashboard();

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');

    await tester.pumpWidget(
      buildHomeApp(
        provider: dashboardProvider,
        farms: [sampleFarm],
        weatherRepository: weatherRepository,
        locationService: FakeLocationService(_location),
      ),
    );
    await tester.pumpAndSettle();

    // Two weather contexts are available by swiping the carousel.
    expect(find.text('North Field'), findsWidgets);

    await swipeWeatherCarousel(tester);

    expect(find.text('Current Location'), findsWidgets);
    expect(find.text('29°C'), findsWidgets);

    await swipeWeatherCarousel(tester, forward: false);

    expect(find.text('North Field'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
