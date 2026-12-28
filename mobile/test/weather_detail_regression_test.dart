import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/presentation/screens/weather_detail_screen.dart';
import 'package:mobile/features/weather/weather_detail_context.dart';
import 'package:mobile/features/weather/widgets/weather_widgets.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';

// Minimal mock service for the provider requirement
class MockLocationService {
  Future<String?> getCurrentLocationName() async => 'Ramapuram';
}

CurrentWeatherModel _weather({
  double temperature = 28,
  String location = 'Ramapuram, Kavali, Nellore, Andhra Pradesh, India',
  String? timezone = 'Asia/Kolkata',
  DateTime? sunrise,
  DateTime? sunset,
  int? humidity = 65,
  int? rainProbability = 5,
  double? pressure = 1009,
  double? uvIndex = 6,
  double? visibility = 10,
  DateTime? fetchedAt,
}) {
  return CurrentWeatherModel(
    location: location,
    latitude: 14.6,
    longitude: 79.6,
    providerLocation: 'Ramapuram',
    timezone: timezone,
    temperature: temperature,
    hasTemperature: true,
    feelsLike: 30,
    humidity: humidity,
    windSpeed: 11,
    pressure: pressure,
    visibility: visibility,
    uvIndex: uvIndex,
    weatherCode: 1000,
    weatherCondition: 'Sunny',
    rainProbability: rainProbability,
    sunrise: sunrise ?? DateTime.utc(2026, 12, 8, 1, 6),
    sunset: sunset ?? DateTime.utc(2026, 12, 8, 12, 45),
    lastUpdated: DateTime.utc(2026, 12, 8, 0, 55),
    fetchedAt: fetchedAt ?? DateTime.utc(2026, 12, 8, 0, 56),
  );
}

class _FakeWeatherRepository extends WeatherRepository {
  _FakeWeatherRepository({
    this._onLoad,
    this.onRefresh,
  });

  final CurrentWeatherModel Function()? _onLoad;
  Future<(CurrentWeatherModel, bool)> Function(double lat, double lon, String loc)? onRefresh;
  bool refreshBypassedCache = false;
  int loadCalls = 0;
  int refreshCalls = 0;
  @override
  Future<CurrentWeatherModel> getCurrentWeather({required double latitude, required double longitude, required String location}) async {
    loadCalls++;
    return _onLoad?.call() ?? _weather();
  }
  @override
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({required double latitude, required double longitude, required String location, bool forceRefresh = false}) async {
    refreshCalls++;
    refreshBypassedCache = forceRefresh;
    return onRefresh != null ? onRefresh!(latitude, longitude, location) : (_weather(), false);
  }
}

class _PendingWeatherRepository extends WeatherRepository {
  final requests = <Completer<CurrentWeatherModel>>[];
  final refreshes = <Completer<(CurrentWeatherModel, bool)>>[];

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    final request = Completer<CurrentWeatherModel>();
    requests.add(request);
    return request.future;
  }

  @override
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
    bool forceRefresh = false,
  }) {
    final refresh = Completer<(CurrentWeatherModel, bool)>();
    refreshes.add(refresh);
    return refresh.future;
  }
}

Future<_FakeWeatherRepository> _pumpDetail(WidgetTester tester, {_FakeWeatherRepository? repository, WeatherDetailContext? context, WeatherDetailSource source = WeatherDetailSource.farm, String? farmName}) async {
  final repo = repository ?? _FakeWeatherRepository();
  final ctx = context ?? WeatherDetailContext(latitude: 14.6, longitude: 79.6, label: 'Ramapuram, Kavali, Nellore, Andhra Pradesh', source: source, farmName: farmName);
  await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: ChangeNotifierProvider(create: (_) => WeatherProvider(weatherRepository: repo), child: WeatherDetailScreen(initialContext: ctx, repository: repo))));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  group('timezone formatting matrix', () {
    // UTC instants rendered in the observation's IANA timezone â€” the
    // same contract the dashboard carousel uses.
    testWidgets('Asia/Kolkata converts UTC 01:06Z -> 6:36 AM IST', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: DateTime.utc(2026, 12, 8, 1, 6), sunset: DateTime.utc(2026, 12, 8, 12, 45), timezone: 'Asia/Kolkata')));
      expect(find.text('6:36 AM'), findsNWidgets(2));
      expect(find.text('6:15 PM'), findsNWidgets(2));
      expect(find.text('11h 39m daylight'), findsOneWidget);
    });

    testWidgets('America/New_York winter (EST) UTC 13:00Z -> 8:00 AM', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: DateTime.utc(2026, 12, 8, 13, 0), sunset: DateTime.utc(2026, 12, 8, 22, 30), timezone: 'America/New_York')));
      expect(find.text('8:00 AM'), findsNWidgets(2));
      expect(find.text('5:30 PM'), findsNWidgets(2));
    });

    testWidgets('America/New_York summer (EDT, DST) UTC 11:00Z -> 7:00 AM', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: DateTime.utc(2026, 7, 8, 11, 0), sunset: DateTime.utc(2026, 7, 8, 23, 30), timezone: 'America/New_York')));
      expect(find.text('7:00 AM'), findsNWidgets(2));
      expect(find.text('7:30 PM'), findsNWidgets(2));
    });

    testWidgets('Europe/London winter (GMT) UTC 07:30Z -> 7:30 AM', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: DateTime.utc(2026, 12, 8, 7, 30), sunset: DateTime.utc(2026, 12, 8, 15, 45), timezone: 'Europe/London')));
      expect(find.text('7:30 AM'), findsNWidgets(2));
      expect(find.text('3:45 PM'), findsNWidgets(2));
    });

    testWidgets('Australia/Sydney (AEDT) UTC 20:00Z -> next day 7:00 AM', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: DateTime.utc(2026, 12, 8, 20, 0), sunset: DateTime.utc(2026, 12, 9, 8, 30), timezone: 'Australia/Sydney')));
      expect(find.text('7:00 AM'), findsNWidgets(2));
      expect(find.text('7:30 PM'), findsNWidgets(2));
    });

    testWidgets('midnight boundary: UTC 18:30Z -> 12:00 AM IST', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: DateTime.utc(2026, 12, 8, 18, 30), sunset: DateTime.utc(2026, 12, 9, 6, 45), timezone: 'Asia/Kolkata')));
      expect(find.text('12:00 AM'), findsNWidgets(2));
      expect(find.text('12:15 PM'), findsNWidgets(2));
    });
  });

  group('weather details screen', () {
    testWidgets('shows actual farm name and short address in header', (tester) async {
      await _pumpDetail(tester, farmName: 'North Field', source: WeatherDetailSource.farm);
      expect(find.text('North Field'), findsOneWidget);
      expect(find.text('Ramapuram, Nellore'), findsOneWidget);
    });

    testWidgets('GPS card shows Current Location label and resolved name', (tester) async {
      await _pumpDetail(tester, source: WeatherDetailSource.device);
      expect(find.textContaining('Current Location'), findsOneWidget);
      expect(find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh'), findsOneWidget);
    });

    testWidgets('farm and GPS sources are independent', (tester) async {
      await _pumpDetail(tester, source: WeatherDetailSource.farm);
      expect(find.textContaining('Farm Weather'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      await _pumpDetail(tester, source: WeatherDetailSource.device);
      expect(find.textContaining('Current Location'), findsOneWidget);
      expect(find.text('Farm Weather'), findsNothing);
    });

    testWidgets('missing measurements render as unavailable, never zero', (tester) async {
      final repository = _FakeWeatherRepository(
        onLoad: () => _weather(
          humidity: null,
          rainProbability: null,
          pressure: null,
          uvIndex: null,
          visibility: null,
        ),
      );
      await _pumpDetail(tester, repository: repository);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('0%'), findsNothing);
      expect(find.text('0 km'), findsNothing);
    });

    testWidgets('every weather section renders exactly once in tall viewport', (tester) async {
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await _pumpDetail(tester);

      expect(find.text('Weather Details'), findsOneWidget);
      expect(find.textContaining('Farm Weather'), findsOneWidget);
      expect(find.text('Technical details'), findsOneWidget);
      expect(find.text('Sun & Daylight'), findsOneWidget);
      expect(find.text('Humidity'), findsOneWidget);
      expect(find.text('Wind'), findsOneWidget);
      expect(find.text('Atmospheric conditions'), findsOneWidget);
      expect(find.text('Temperature details'), findsOneWidget);
      expect(find.text('Moon & astronomy'), findsOneWidget);
      expect(find.text('This hour'), findsOneWidget);
      expect(find.text('Today'), findsWidgets);
      expect(find.text('Precipitation'), findsOneWidget);
      expect(find.text('Pressure'), findsOneWidget);
      expect(find.text('UV Index'), findsOneWidget);
      expect(find.text('Visibility'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('technical section expands to requested coordinates and provider info', (tester) async {
      await _pumpDetail(tester);

      // The technical section lives below the fold in the default
      // 800x600 test viewport; scroll it into view first (tap does not
      // auto-scroll).
      await tester.ensureVisible(find.byKey(const Key('weather_detail_technical')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('weather_detail_technical')));
      await tester.pumpAndSettle();

      expect(find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh'), findsOneWidget);
      expect(find.text('Requested farm coordinates'), findsOneWidget);
      expect(find.text('WeatherAPI resolved location'), findsOneWidget);
      expect(find.text('14.6°, 79.6°'), findsOneWidget);
      expect(find.text('Asia/Kolkata'), findsOneWidget);
    });

    testWidgets('stale farm request cannot clear the active farm loading state', (
      tester,
    ) async {
      final repository = _PendingWeatherRepository();
      WeatherDetailContext contextFor(double latitude, String name) =>
          WeatherDetailContext(
            latitude: latitude,
            longitude: 79.6,
            label: name,
            source: WeatherDetailSource.farm,
            farmName: name,
          );
      Widget detail(WeatherDetailContext context) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: WeatherDetailScreen(
          initialContext: context,
          repository: repository,
        ),
      );

      await tester.pumpWidget(detail(contextFor(14.6, 'Farm A')));
      await tester.pump();
      await tester.pumpWidget(detail(contextFor(13.75, 'Farm B')));
      await tester.pump();
      expect(repository.requests, hasLength(2));

      IconButton refreshButton() => tester.widget<IconButton>(
        find.byKey(const Key('weather_detail_refresh')),
      );
      expect(refreshButton().onPressed, isNull);

      repository.requests[0].complete(_weather(temperature: 28));
      await tester.pump();
      expect(refreshButton().onPressed, isNull);
      expect(find.text('28°'), findsNothing);

      repository.requests[1].complete(_weather(temperature: 31));
      await tester.pumpAndSettle();
      expect(find.text('31°'), findsWidgets);
    });

    testWidgets('switching farms stops a superseded refresh animation', (
      tester,
    ) async {
      final repository = _PendingWeatherRepository();
      WeatherDetailContext contextFor(double latitude, String name) =>
          WeatherDetailContext(
            latitude: latitude,
            longitude: 79.6,
            label: name,
            source: WeatherDetailSource.farm,
            farmName: name,
          );
      Widget detail(WeatherDetailContext context) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: WeatherDetailScreen(
          initialContext: context,
          repository: repository,
        ),
      );

      await tester.pumpWidget(detail(contextFor(14.6, 'Farm A')));
      await tester.pump();
      repository.requests[0].complete(_weather(temperature: 28));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('weather_detail_refresh')));
      await tester.pump();
      expect(repository.refreshes, hasLength(1));
      expect(
        tester
            .widget<RotationTransition>(
              find.descendant(
                of: find.byKey(const Key('weather_detail_refresh')),
                matching: find.byType(RotationTransition),
              ),
            )
            .turns
            .isAnimating,
        isTrue,
      );

      await tester.pumpWidget(detail(contextFor(13.75, 'Farm B')));
      await tester.pump();
      expect(repository.requests, hasLength(2));
      expect(
        tester
            .widget<RotationTransition>(
              find.descendant(
                of: find.byKey(const Key('weather_detail_refresh')),
                matching: find.byType(RotationTransition),
              ),
            )
            .turns
            .isAnimating,
        isFalse,
      );

      repository.refreshes[0].complete((_weather(temperature: 35), false));
      await tester.pump();
      expect(find.text('35°'), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('weather_detail_refresh')),
            )
            .onPressed,
        isNull,
      );

      repository.requests[1].complete(_weather(temperature: 31));
      await tester.pumpAndSettle();
      expect(find.text('31°'), findsWidgets);
    });

    testWidgets('daylight progress labels before, during and after', (tester) async {
      final now = DateTime.now().toUtc();

      // Before sunrise: sunrise later today, sunset later still.
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: now.add(const Duration(hours: 2)), sunset: now.add(const Duration(hours: 10)), timezone: 'Etc/UTC')));
      expect(find.textContaining('Sun rises at'), findsOneWidget);

      // During daylight.
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: now.subtract(const Duration(hours: 2)), sunset: now.add(const Duration(hours: 6)), timezone: 'Etc/UTC')));
      expect(find.textContaining('until sunset'), findsOneWidget);

      // After sunset.
      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: SunDaylightCard(sunrise: now.subtract(const Duration(hours: 10)), sunset: now.subtract(const Duration(hours: 2)), timezone: 'Etc/UTC')));
      expect(find.text('Daylight ended'), findsOneWidget);
    });
  });

  group('refresh behavior', () {
    testWidgets('refresh bypasses cache and keeps previous data visible', (tester) async {
      final completer = Completer<(CurrentWeatherModel, bool)>();
      final repository = _FakeWeatherRepository(
        onLoad: () => _weather(temperature: 28),
        onRefresh: (lat, lon, loc) => completer.future,
      );

      await _pumpDetail(tester, repository: repository);
      expect(find.text('28°'), findsWidgets);

      await tester.tap(find.byKey(const Key('weather_detail_refresh')));
      await tester.pump();

      // Request in flight: previous data still visible, button disabled.
      expect(find.text('28°'), findsWidgets);
      expect(find.text('31°'), findsNothing);
      expect(tester.widget<IconButton>(find.byKey(const Key('weather_detail_refresh'))).onPressed, isNull);
      expect(repository.refreshBypassedCache, isTrue);

      completer.complete((_weather(temperature: 31), false));
      await tester.pumpAndSettle();

      expect(find.text('31°'), findsWidgets);
      expect(find.text('28°'), findsNothing);
      expect(repository.refreshCalls, 1);
      expect(repository.loadCalls, 1);
    });

    testWidgets('rate-limited refresh shows stale notice and does not push', (tester) async {
      var pushed = false;
      final repository = _FakeWeatherRepository(
        onRefresh: (lat, lon, loc) async => (_weather(), true),
      );
      final ctx = WeatherDetailContext(
        latitude: 14.6,
        longitude: 79.6,
        label: 'Ramapuram, Kavali, Nellore, Andhra Pradesh',
        source: WeatherDetailSource.farm,
        farmName: 'North Field',
        onWeatherUpdated: (_) => pushed = true,
      );

      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: WeatherDetailScreen(initialContext: ctx, repository: repository)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('weather_detail_refresh')));
      await tester.pumpAndSettle();

      expect(find.textContaining('showing last available'), findsOneWidget);
      expect(pushed, isFalse);
    });

    testWidgets('successful refresh pushes fresh data to dashboard callback', (tester) async {
      CurrentWeatherModel? pushed;
      final repository = _FakeWeatherRepository(
        onRefresh: (lat, lon, loc) async => (_weather(temperature: 35), false),
      );
      final ctx = WeatherDetailContext(
        latitude: 14.6,
        longitude: 79.6,
        label: 'Ramapuram, Kavali, Nellore, Andhra Pradesh',
        source: WeatherDetailSource.farm,
        farmName: 'North Field',
        onWeatherUpdated: (w) => pushed = w,
      );

      await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: WeatherDetailScreen(initialContext: ctx, repository: repository)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('weather_detail_refresh')));
      await tester.pumpAndSettle();

      expect(pushed, isNotNull);
      expect(pushed!.temperature, 35);
      expect(find.textContaining('showing last available'), findsNothing);
    });

    testWidgets('refresh failure keeps previous data and last fetch time', (tester) async {
      final repository = _FakeWeatherRepository(
        onLoad: () => _weather(temperature: 28),
        onRefresh: (lat, lon, loc) async {
          throw Exception('Upstream unavailable.');
        },
      );

      await _pumpDetail(tester, repository: repository);

      // Absolute fetch time from the initial payload.
      expect(find.textContaining('Fetched'), findsOneWidget);
      expect(find.textContaining('Fetched just now'), findsNothing);

      await tester.tap(find.byKey(const Key('weather_detail_refresh')));
      await tester.pumpAndSettle();

      // Previous data remains; failure is called out; fetch time is not
      // rewritten ("Fetched just now" must not appear).
      expect(find.text('28°'), findsWidgets);
      expect(find.textContaining('Refresh failed'), findsOneWidget);
      expect(find.textContaining('Fetched just now'), findsNothing);
    });

    testWidgets('initial load failure shows retry state', (tester) async {
      final repository = _FakeWeatherRepository(
        onLoad: () {
          throw Exception('Network error.');
        },
      );
      await _pumpDetail(tester, repository: repository);

      expect(find.text('No weather data'), findsOneWidget);
      expect(find.text('Network error.'), findsOneWidget);
      expect(find.byKey(const Key('weather_detail_load_button')), findsOneWidget);
    });
  });

  group('responsive matrix', () {
    const widths = [320, 360, 390, 412, 480];
    const scales = [1.0, 1.3, 1.5];

    for (final width in widths) {
      for (final scale in scales) {
        testWidgets('${width}dp at ${scale}x text scale has no overflow', (tester) async {
          tester.view.physicalSize = Size(width.toDouble(), 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: MediaQuery(data: MediaQueryData(size: Size(width.toDouble(), 844), textScaler: TextScaler.linear(scale)), child: WeatherDetailScreen(initialContext: WeatherDetailContext(latitude: 14.6, longitude: 79.6, label: 'Ramapuram, Kavali, Nellore, Andhra Pradesh', source: WeatherDetailSource.farm, farmName: 'North Field Agricultural Research Farm')))));

          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          // Scroll to the bottom to cover metrics + sun + footer.
          await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
