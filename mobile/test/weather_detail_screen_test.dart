// Widget tests for the Weather Details screen: source labeling and
// timezone-aware sunrise/sunset rendering.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';
import 'package:mobile/features/weather/presentation/screens/weather_detail_screen.dart';

class _FakeWeatherRepository extends WeatherRepository {
  _FakeWeatherRepository(this._handler);

  final CurrentWeatherModel Function() _handler;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    return _handler();
  }
}

class _FakeLocationService extends LocationService {
  @override
  Future<LocationData?> getCurrentLocation() async {
    return const LocationData(
      latitude: 14.85,
      longitude: 79.55,
      locationName: 'Vasili, Atmakur, Nellore',
      village: 'Vasili',
    );
  }
}

void main() {
  testWidgets('shows the location source and timezone-correct sun times', (
    tester,
  ) async {
    // Sunrise/sunset are sent by the backend with an IST offset
    // (+05:30). Dart's DateTime.parse normalizes offset-bearing
    // strings to UTC, so the model holds 00:52Z and 13:01Z. The
    // screen renders each instant in the observation location's IANA
    // timezone (`weather.timezone` = "Asia/Kolkata"), so the expected
    // strings are the IST wall-clock times 6:22 AM / 6:31 PM — the
    // same on any device, including a UTC test environment or a
    // device in another country. The daylight duration is
    // zone-agnostic and always 12h 9m.
    final sunrise = DateTime.parse('2026-12-03T06:22:00+05:30');
    final sunset = DateTime.parse('2026-12-03T18:31:00+05:30');

    final provider = WeatherProvider(
      weatherRepository: _FakeWeatherRepository(
        () => CurrentWeatherModel(
          location: 'Vasili',
          latitude: 14.85,
          longitude: 79.55,
          timezone: 'Asia/Kolkata',
          temperature: 28,
          hasTemperature: true,
          feelsLike: 30,
          humidity: 65,
          windSpeed: 11,
          pressure: 1009,
          weatherCode: 0,
          weatherCondition: 'Sunny',
          rainProbability: 5,
          sunrise: sunrise,
          sunset: sunset,
          lastUpdated: DateTime.parse('2026-12-03T10:15:00+05:30'),
        ),
      ),
      locationService: _FakeLocationService(),
    );
    addTearDown(provider.dispose);

    await provider.loadCurrentWeather();

    await tester.pumpWidget(
      ChangeNotifierProvider<WeatherProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const WeatherDetailScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Footer identifies the device-location source with the fetched time.
    expect(find.textContaining('Current Location · Fetched'), findsOneWidget);

    // Scroll the sun section into view.
    final scrollable = find.byType(CustomScrollView);
    await tester.drag(scrollable, const Offset(0, -800));
    await tester.pumpAndSettle();

    // Sun times render in the observation's IANA timezone
    // (Asia/Kolkata), not the device's local zone: an IST sunrise
    // (06:22+05:30) shows as 6:22 AM even on a UTC device. The
    // daylight duration is the offset-agnostic invariant.
    expect(find.text('Sun & Daylight'), findsOneWidget);
    // Each time appears in its card item and in the timeline row.
    expect(find.text('6:22 AM'), findsNWidgets(2));
    expect(find.text('6:31 PM'), findsNWidgets(2));
    expect(find.text('12h 9m daylight'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('renders hourly and daily forecasts when provided', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 1200)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });
    final provider = WeatherProvider(
      weatherRepository: _FakeWeatherRepository(
        () => CurrentWeatherModel(
          location: 'Vasili',
          latitude: 14.85,
          longitude: 79.55,
          timezone: 'Asia/Kolkata',
          temperature: 28,
          hasTemperature: true,
          feelsLike: null,
          humidity: 65,
          windSpeed: 11,
          windDirection: 'NE',
          pressure: 1009,
          precipitation: 0.4,
          dailyHigh: 31,
          dailyLow: 21,
          weatherCode: 0,
          weatherCondition: 'Sunny',
          rainProbability: 5,
          sunrise: DateTime.parse('2026-12-03T06:22:00+05:30'),
          sunset: DateTime.parse('2026-12-03T18:31:00+05:30'),
          lastUpdated: DateTime.parse('2026-12-03T10:15:00+05:30'),
          hourlyForecast: [
            HourlyForecastModel(
              time: DateTime.parse('2026-12-03T09:00:00+05:30'),
              temperature: 27,
              weatherCode: 0,
              weatherCondition: 'Sunny',
              rainProbability: 5,
            ),
            HourlyForecastModel(
              time: DateTime.parse('2026-12-03T10:00:00+05:30'),
              temperature: 28,
              weatherCode: 2,
              weatherCondition: 'Partly cloudy',
              rainProbability: 10,
            ),
          ],
          dailyForecast: List.generate(
            7,
            (index) => DailyForecastModel(
              date: DateTime(2026, 12, 3 + index),
              minTemperature: 21 + index % 2,
              maxTemperature: 31 + index % 3,
              weatherCondition: index == 1 ? 'Partly cloudy' : 'Sunny',
              rainProbability: 5 + index,
              weatherCode: index == 1 ? 2 : 0,
              rainfallMm: index == 1 ? 0.4 : 0,
            ),
          ),
        ),
      ),
      locationService: _FakeLocationService(),
    );
    addTearDown(provider.dispose);

    await provider.loadCurrentWeather();

    await tester.pumpWidget(
      ChangeNotifierProvider<WeatherProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const WeatherDetailScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;

    await tester.scrollUntilVisible(
      find.text('Hourly forecast'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('weather_wind_compass')), findsOneWidget);
    expect(find.byKey(const Key('weather_hourly_forecast')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Daily forecast'),
      300,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('21° / 31°'), findsWidgets);
    expect(find.text('Fri'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile(
        '../../docs/screenshots/Premium_Dashboard_Redesign/forecast_390x1200.png',
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
