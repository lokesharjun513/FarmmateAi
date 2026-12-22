// Widget tests for the Weather Details screen's dynamic visual theme:
// gradient selection (condition × day/night), neutral loading skeleton,
// day/night hero icon, and reduced-motion behavior.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/presentation/screens/weather_detail_screen.dart';
import 'package:mobile/features/weather/presentation/weather_visual_theme.dart';
import 'package:mobile/features/weather/widgets/meteocons_weather_icon.dart';
import 'package:mobile/features/weather/widgets/weather_widgets.dart';
import 'package:mobile/features/weather/weather_detail_context.dart';

/// Returns the gradient colors currently painted by the screen's
/// background [AnimatedContainer].
List<Color> backgroundGradient(WidgetTester tester) {
  final animated = tester.widget<AnimatedContainer>(
    find.byKey(const Key('weather_gradient_background')),
  );
  final decoration = animated.decoration! as BoxDecoration;
  final gradient = decoration.gradient! as LinearGradient;
  return gradient.colors;
}

class _Repo extends WeatherRepository {
  _Repo(this._load);

  final Future<CurrentWeatherModel> Function() _load;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    return _load();
  }

  @override
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
    bool forceRefresh = false,
  }) {
    return _load().then((w) => (w, false));
  }
}

CurrentWeatherModel _weather({
  double temperature = 28,
  int weatherCode = 0,
  String condition = 'Sunny',
  DateTime? sunrise,
  DateTime? sunset,
  String? timezone = 'Asia/Kolkata',
  DateTime? fetchedAt,
}) {
  final now = DateTime.now().toUtc();
  return CurrentWeatherModel(
    location: 'Ramapuram, Kavali, Nellore, Andhra Pradesh, India',
    latitude: 14.6,
    longitude: 79.6,
    providerLocation: 'Ramapuram',
    timezone: timezone,
    temperature: temperature,
    hasTemperature: true,
    feelsLike: 30,
    humidity: 65,
    windSpeed: 11,
    pressure: 1009,
    visibility: 10,
    uvIndex: 6,
    weatherCode: weatherCode,
    weatherCondition: condition,
    rainProbability: 5,
    sunrise: sunrise ?? now.subtract(const Duration(hours: 5)),
    sunset: sunset ?? now.add(const Duration(hours: 5)),
    lastUpdated: now.subtract(const Duration(minutes: 5)),
    fetchedAt: fetchedAt ?? now.subtract(const Duration(minutes: 2)),
  );
}

const _ctx = WeatherDetailContext(
  latitude: 14.6,
  longitude: 79.6,
  label: 'Ramapuram, Kavali, Nellore, Andhra Pradesh',
  source: WeatherDetailSource.farm,
  farmName: 'North Field',
);

Future<void> _pump(
  WidgetTester tester,
  _Repo repo, {
  DateTime Function()? now,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.lightTheme,
    home: WeatherDetailScreen(
      initialContext: _ctx,
      repository: repo,
      now: now,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('dynamic visual theme', () {
    testWidgets('sunny farm weather at local noon uses the sunny-day palette',
        (tester) async {
      await _pump(tester, _Repo(() async => _weather()));
      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);
    });

    testWidgets('rain during the day uses the rain-day palette', (tester) async {
      await _pump(
        tester,
        _Repo(() async => _weather(weatherCode: 61, condition: 'Light rain')),
      );
      expect(backgroundGradient(tester), WeatherVisualTheme.rainDay.gradientColors);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is MeteoconsWeatherIcon && widget.slug == 'rain',
        ),
        findsWidgets,
      );
    });

    testWidgets('location-night phase (before sunrise) uses the clear-night '
        'palette and a moon icon', (tester) async {
      // 00:30Z = 06:00 IST, before the 01:06Z (06:36 IST) sunrise on the
      // same local calendar date. A fixed clock and solar pair avoid the
      // fixture crossing local midnight when the real clock is late evening.
      final now = DateTime.utc(2026, 12, 8, 0, 30);
      await _pump(
        tester,
        _Repo(
          () async => _weather(
            sunrise: DateTime.utc(2026, 12, 8, 1, 6),
            sunset: DateTime.utc(2026, 12, 8, 12, 45),
            fetchedAt: now.subtract(const Duration(minutes: 2)),
          ),
        ),
        now: () => now,
      );
      expect(backgroundGradient(tester), WeatherVisualTheme.clearNight.gradientColors);
      final clearNightIcons = find.byWidgetPredicate(
        (widget) =>
            widget is MeteoconsWeatherIcon && widget.slug == 'clear-night',
      );
      // The hero orb shows a moon, never a sun.
      expect(
        find.descendant(
          of: find.byType(WeatherHero),
          matching: clearNightIcons,
        ),
        findsOneWidget,
      );
    });

    testWidgets('thunderstorm at night uses the thunderstorm-night palette',
        (tester) async {
      final now = DateTime.utc(2026, 12, 8, 0, 30);
      await _pump(
        tester,
        _Repo(
          () async => _weather(
            weatherCode: 95,
            condition: 'Thunderstorm',
            sunrise: DateTime.utc(2026, 12, 8, 1, 6),
            sunset: DateTime.utc(2026, 12, 8, 12, 45),
            fetchedAt: now.subtract(const Duration(minutes: 2)),
          ),
        ),
        now: () => now,
      );
      expect(
        backgroundGradient(tester),
        WeatherVisualTheme.thunderstormNight.gradientColors,
      );
    });

    testWidgets('unknown condition resolves the neutral palette, never sunny',
        (tester) async {
      await _pump(
        tester,
        _Repo(() async => _weather(weatherCode: 1000, condition: 'Weird')),
      );
      expect(backgroundGradient(tester), WeatherVisualTheme.unknown.gradientColors);
    });
  });

  group('loading / skeleton state', () {
    testWidgets('while loading the neutral theme shows and no temperature is '
        'fabricated', (tester) async {
      final completer = Completer<CurrentWeatherModel>();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: WeatherDetailScreen(
          initialContext: _ctx,
          repository: _Repo(() => completer.future),
        ),
      ));
      await tester.pump();

      expect(backgroundGradient(tester), WeatherVisualTheme.unknown.gradientColors);
      expect(find.textContaining('°'), findsNothing);
      expect(find.byKey(const Key('weather_detail_refresh')), findsOneWidget);

      completer.complete(_weather());
      await tester.pumpAndSettle();

      expect(find.text('28°'), findsWidgets);
      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);
    });
  });

  group('reduced motion', () {
    testWidgets('screen builds and settles without exceptions when animations '
        'are disabled', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final base = MediaQueryData.fromView(tester.view);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: base.copyWith(disableAnimations: true),
          child: WeatherDetailScreen(initialContext: _ctx, repository: _Repo(() async => _weather())),
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);
    });
  });

  group('lifecycle & phase transitions', () {
    /// Creates a weather with sunrise/sunset in UTC for Kolkata (UTC+5:30).
    /// Sunrise 01:06Z = 06:36 IST, sunset 12:45Z = 18:15 IST.
    CurrentWeatherModel kolkataWeather({
      DateTime? sunrise,
      DateTime? sunset,
      DateTime? fetchedAt,
    }) {
      final now = DateTime.utc(2026, 12, 8, 7, 0); // 12:30 IST — midday
      return _weather(
        sunrise: sunrise ?? DateTime.utc(2026, 12, 8, 1, 6),
        sunset: sunset ?? DateTime.utc(2026, 12, 8, 12, 45),
        fetchedAt: fetchedAt ?? now.subtract(const Duration(minutes: 2)),
      );
    }

    Future<void> pumpWithClock(WidgetTester tester, _Repo repo,
        DateTime Function() clock) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: WeatherDetailScreen(
          initialContext: _ctx,
          repository: repo,
          now: clock,
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('automatic theme transition at sunrise', (tester) async {
      // Start before sunrise (night). Use a controllable clock so we can
      // advance time deterministically without real timers.
      var clock = DateTime.utc(2026, 12, 8, 0, 30); // 06:00 IST — before 06:36 sunrise
      final repo = _Repo(() async => kolkataWeather());

      await pumpWithClock(tester, repo, () => clock);

      // Before sunrise → clear night.
      expect(backgroundGradient(tester), WeatherVisualTheme.clearNight.gradientColors);

      // Advance clock to exact sunrise (01:06Z = 06:36 IST) and pump
      // past the scheduled boundary timer (00:30Z → 01:06Z = 36 min).
      clock = DateTime.utc(2026, 12, 8, 1, 6);
      await tester.pump(const Duration(minutes: 37));
      await tester.pumpAndSettle();

      // At sunrise → sunny day.
      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);
    });

    testWidgets('automatic theme transition at sunset', (tester) async {
      // Start at midday (day).
      var clock = DateTime.utc(2026, 12, 8, 7, 0); // 12:30 IST
      final repo = _Repo(() async => kolkataWeather());

      await pumpWithClock(tester, repo, () => clock);

      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);

      // Advance clock to exact sunset (12:45Z = 18:15 IST) and pump
      // past the scheduled boundary timer (07:00Z → 12:45Z = 5h45m).
      clock = DateTime.utc(2026, 12, 8, 12, 45);
      await tester.pump(const Duration(hours: 6));
      await tester.pumpAndSettle();

      // At sunset → clear night.
      expect(backgroundGradient(tester), WeatherVisualTheme.clearNight.gradientColors);
    });

    testWidgets('app background and resume re-resolves theme correctly', (tester) async {
      var clock = DateTime.utc(2026, 12, 8, 7, 0); // day
      final repo = _Repo(() async => kolkataWeather());

      await pumpWithClock(tester, repo, () => clock);

      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);

      // Simulate app going to background, time passes to night.
      clock = DateTime.utc(2026, 12, 8, 15, 0); // 20:30 IST — after sunset
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      // Simulate app resuming — should re-resolve to night.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(backgroundGradient(tester), WeatherVisualTheme.clearNight.gradientColors);
    });

    testWidgets('local midnight rollover invalidates stale solar data → neutral', (tester) async {
      // Weather fetched on Dec 8 with sunrise/sunset for Dec 8.
      // Clock starts at 23:00Z Dec 8 = 04:30 IST Dec 9 — next local day.
      var clock = DateTime.utc(2026, 12, 8, 23, 0);
      final repo = _Repo(() async => kolkataWeather());

      await pumpWithClock(tester, repo, () => clock);

      // Midday Dec 8 solar data does not match local calendar date Dec 9 → unknown.
      expect(backgroundGradient(tester), WeatherVisualTheme.unknown.gradientColors);

      // Advance past local midnight to 01:00Z Dec 9 = 06:30 IST Dec 9.
      clock = DateTime.utc(2026, 12, 9, 1, 0);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      // Still no fresh solar data for Dec 9 → unknown (neutral).
      expect(backgroundGradient(tester), WeatherVisualTheme.unknown.gradientColors);
    });

    testWidgets('timer cancelled when screen disposed', (tester) async {
      var clock = DateTime.utc(2026, 12, 8, 7, 0);
      final repo = _Repo(() async => kolkataWeather());

      await pumpWithClock(tester, repo, () => clock);

      // Dispose by navigating away (replace with empty container).
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Container(),
      ));
      await tester.pumpAndSettle();

      // No exception from timer firing after dispose — just ensure no crash.
      expect(tester.takeException(), isNull);
    });

    testWidgets('switching weather location updates theme for new timezone', (tester) async {
      // First location: Kolkata (UTC+5:30) — midday = day.
      var clock = DateTime.utc(2026, 12, 8, 7, 0); // 12:30 IST
      final kolkataRepo = _Repo(() async => kolkataWeather());

      await pumpWithClock(tester, kolkataRepo, () => clock);

      expect(backgroundGradient(tester), WeatherVisualTheme.sunnyDay.gradientColors);

      // Switch to New York (UTC-5 in Dec) with night-time sun data.
      // 7:00Z = 02:00 EST (night before 07:00 sunrise).
      final nyCtx = WeatherDetailContext(
        latitude: 40.71,
        longitude: -74.01,
        label: 'New York, NY, USA',
        source: WeatherDetailSource.farm,
        farmName: 'East Farm',
      );
      final nyWeather = _weather(
        timezone: 'America/New_York',
        sunrise: DateTime.utc(2026, 12, 8, 12, 0), // 07:00 EST
        sunset: DateTime.utc(2026, 12, 8, 22, 30), // 17:30 EST
        fetchedAt: DateTime.utc(2026, 12, 8, 6, 58),
      );
      final nyRepo = _Repo(() async => nyWeather);

      // Fresh key forces a new State — as when the user navigates from
      // one farm's weather card to another farm's screen.
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: WeatherDetailScreen(
          key: const ValueKey('ny_screen'),
          initialContext: nyCtx,
          repository: nyRepo,
          now: () => clock,
        ),
      ));
      await tester.pumpAndSettle();

      // 02:00 EST = night (before 07:00 sunrise).
      expect(backgroundGradient(tester), WeatherVisualTheme.clearNight.gradientColors);
    });
  });
}
