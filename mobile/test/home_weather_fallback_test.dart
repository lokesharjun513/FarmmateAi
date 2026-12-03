import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';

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
);

const _location = LocationData(
  latitude: 15.21542,
  longitude: 79.9039,
  locationName: 'Kandukur',
  village: 'Kandukur',
);

void main() {
  testWidgets(
    'shows device-location weather when dashboard weather is unavailable',
    (tester) async {
      setPhoneSize(tester);

      final locationService = FakeLocationService(_location);
      final weatherRepository = FakeWeatherRepository(
        () async => _fallbackWeather,
      );
      final weatherProvider = WeatherProvider(
        weatherRepository: weatherRepository,
        locationService: locationService,
      );

      final dashboardProvider = providerFor(
        testDashboard(weatherAvailable: false),
      );
      await dashboardProvider.refreshDashboard();

      await tester.pumpWidget(
        buildHomeApp(provider: dashboardProvider, weatherProvider: weatherProvider),
      );
      await tester.pumpAndSettle();

      expect(find.text('Weather unavailable'), findsNothing);
      expect(find.text('29°'), findsOneWidget);
      expect(find.text('Light rain shower'), findsOneWidget);
      expect(find.text('87%'), findsOneWidget);
      expect(find.text('57%'), findsOneWidget);

      // Exactly one fallback request fired.
      expect(locationService.calls, 1);
      expect(weatherRepository.calls, 1);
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
    final weatherProvider = WeatherProvider(
      weatherRepository: weatherRepository,
      locationService: locationService,
    );

    final dashboardProvider = providerFor(testDashboard(weatherAvailable: false));
    await dashboardProvider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(provider: dashboardProvider, weatherProvider: weatherProvider),
    );
    await tester.pumpAndSettle();

    // Additional frames and scrolling must not fire duplicate requests.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await scrollTo(tester, find.byKey(const Key('home_quick_refresh')));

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
    final weatherProvider = WeatherProvider(
      weatherRepository: weatherRepository,
      locationService: locationService,
    );

    await tester.pumpWidget(
      buildHomeApp(provider: dashboardProvider, weatherProvider: weatherProvider),
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('Weather unavailable'));

    expect(find.text('Weather unavailable'), findsOneWidget);
    expect(find.text('29°'), findsNothing);
    expect(weatherRepository.calls, 1);

    fail = false;

    await tester.tap(find.byKey(const Key('home_weather_refresh_button')));
    await tester.pumpAndSettle();

    expect(find.text('Weather unavailable'), findsNothing);
    expect(find.text('29°'), findsOneWidget);
    expect(weatherRepository.calls, 2);

    // The dashboard was not fetched again.
    expect(repository.calls, 1);
  });

  testWidgets('keeps last fallback observation when a later fetch fails', (
    tester,
  ) async {
    setPhoneSize(tester);

    var fail = false;

    final locationService = FakeLocationService(_location);
    final weatherRepository = FakeWeatherRepository(() async {
      if (fail) {
        throw Exception('Weather service is temporarily unavailable.');
      }

      return _fallbackWeather;
    });
    final weatherProvider = WeatherProvider(
      weatherRepository: weatherRepository,
      locationService: locationService,
    );

    final dashboardProvider = providerFor(testDashboard(weatherAvailable: false));
    await dashboardProvider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(provider: dashboardProvider, weatherProvider: weatherProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('29°'), findsOneWidget);

    fail = true;
    await weatherProvider.loadCurrentWeather();
    await tester.pumpAndSettle();

    // Stale observation stays on screen.
    expect(find.text('29°'), findsOneWidget);
    expect(find.text('Weather unavailable'), findsNothing);
  });

  testWidgets('dashboard weather wins when available; no fallback fetch', (
    tester,
  ) async {
    setPhoneSize(tester);

    final locationService = FakeLocationService(_location);
    final weatherRepository = FakeWeatherRepository(
      () async => _fallbackWeather,
    );
    final weatherProvider = WeatherProvider(
      weatherRepository: weatherRepository,
      locationService: locationService,
    );

    final dashboardProvider = providerFor(testDashboard());
    await dashboardProvider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(provider: dashboardProvider, weatherProvider: weatherProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('31°'), findsOneWidget);
    expect(find.text('Sunny'), findsOneWidget);
    expect(locationService.calls, 0);
    expect(weatherRepository.calls, 0);
  });
}
