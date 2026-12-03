import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/dashboard/presentation/screens/main_shell_screen.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:provider/provider.dart';

import 'home_dashboard_test.dart'
    show FakeDashboardRepository, FakeLocationService, testDashboard;

/// Regression test for the runtime ProviderNotFoundError (`Could not
/// find the correct Provider FarmProvider above this MainShellScreen
/// Widget.`).
///
/// The shell used to capture its own widget BuildContext inside the
/// WeatherProvider `create:` closure. That context sits ABOVE the
/// shell's MultiProvider, so `context.read<FarmProvider>()` could never
/// resolve the FarmProvider the shell itself creates — throwing on the
/// first weather load (dashboard fallback or farm switch).
///
/// This test drives the REAL MainShellScreen and its real MultiProvider
/// hierarchy (no artificial FarmProvider wrapper around the shell). Only
/// the repositories are injected through the shell's injectable
/// constructor params.

const _farmA = FarmModel(
  id: 'farm-a',
  farmerId: 'farmer-1',
  farmName: 'North Field',
  state: 'Andhra Pradesh',
  district: 'Nellore',
  mandal: 'Kavali',
  village: 'Ramapuram',
  latitude: 14.61113,
  longitude: 79.67347,
  landArea: 2.5,
  landUnit: 'Acres',
  soilType: 'Clay',
  waterSource: 'Borewell',
  waterAvailability: 'Good',
  irrigationMethod: 'Drip',
  isPrimary: true,
);

const _farmB = FarmModel(
  id: 'farm-b',
  farmerId: 'farmer-1',
  farmName: 'South Field',
  state: 'Andhra Pradesh',
  district: 'Prakasam',
  mandal: 'Kandukur',
  village: 'Kandukur',
  latitude: 15.21542,
  longitude: 79.9039,
  landArea: 3.0,
  landUnit: 'Acres',
  soilType: 'Sandy',
  waterSource: 'Canal',
  waterAvailability: 'Seasonal',
  irrigationMethod: 'Flood',
  isPrimary: false,
);

const _weather = CurrentWeatherModel(
  location: 'Ramapuram',
  latitude: 14.61113,
  longitude: 79.67347,
  temperature: 31,
  hasTemperature: true,
  feelsLike: 33,
  humidity: 64,
  windSpeed: 8.0,
  pressure: 1012,
  weatherCode: 1000,
  weatherCondition: 'Sunny',
);

/// Farm repository with two farms; supports switching primary for the
/// farm-switch scenario.
class _MutableFarmRepository implements FarmRepository {
  _MutableFarmRepository(this.farms);

  List<FarmModel> farms;

  int getFarmsCalls = 0;

  @override
  Future<List<FarmModel>> getFarms() async {
    getFarmsCalls++;
    return List.of(farms);
  }

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async {
    throw UnimplementedError();
  }

  @override
  Future<FarmModel> setPrimary(String farmId) async {
    farms = [
      for (final farm in farms) farm.copyWith(isPrimary: farm.id == farmId),
    ];
    return farms.firstWhere((farm) => farm.id == farmId);
  }
}

/// Weather repository that records the coordinates of every request.
class _RecordingWeatherRepository extends WeatherRepository {
  _RecordingWeatherRepository();

  int calls = 0;
  double? lastLatitude;
  double? lastLongitude;
  String? lastLocation;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    calls++;
    lastLatitude = latitude;
    lastLongitude = longitude;
    lastLocation = location;
    return _weather;
  }
}

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

Widget _buildShell({
  required _MutableFarmRepository farmRepository,
  required _RecordingWeatherRepository weatherRepository,
  required FakeDashboardRepository dashboardRepository,
}) {
  final authProvider = AuthProvider(
    onboardingProvider: OnboardingProvider(
      repository: _FakeOnboardingRepository(),
    ),
  );
  addTearDown(authProvider.dispose);

  return ChangeNotifierProvider<AuthProvider>.value(
    value: authProvider,
    child: MaterialApp(
      home: MainShellScreen(
        dashboardRepository: dashboardRepository,
        farmRepository: farmRepository,
        weatherRepository: weatherRepository,
        locationService: FakeLocationService(null),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'fresh shell launch with unavailable dashboard weather loads farm weather '
    'without ProviderNotFoundError',
    (tester) async {
      tester.view
        ..physicalSize = const Size(390, 1200)
        ..devicePixelRatio = 1;
      addTearDown(() {
        tester.view
          ..resetPhysicalSize()
          ..resetDevicePixelRatio();
      });

      final dashboardRepository = FakeDashboardRepository(
        dashboard: testDashboard(weatherAvailable: false),
      );
      final farmRepository = _MutableFarmRepository([_farmA, _farmB]);
      final weatherRepository = _RecordingWeatherRepository();

      await tester.pumpWidget(
        _buildShell(
          farmRepository: farmRepository,
          weatherRepository: weatherRepository,
          dashboardRepository: dashboardRepository,
        ),
      );
      await tester.pumpAndSettle();

      // The dashboard fallback must have fired exactly once with the
      // primary farm's coordinates — and must NOT have thrown the
      // ProviderNotFoundError from the old captured-context resolver.
      expect(weatherRepository.calls, 1);
      expect(weatherRepository.lastLatitude, _farmA.latitude);
      expect(weatherRepository.lastLongitude, _farmA.longitude);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('repeated rebuilds do not trigger duplicate weather requests', (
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

    final dashboardRepository = FakeDashboardRepository(
      dashboard: testDashboard(weatherAvailable: false),
    );
    final farmRepository = _MutableFarmRepository([_farmA, _farmB]);
    final weatherRepository = _RecordingWeatherRepository();

    await tester.pumpWidget(
      _buildShell(
        farmRepository: farmRepository,
        weatherRepository: weatherRepository,
        dashboardRepository: dashboardRepository,
      ),
    );
    await tester.pumpAndSettle();

    expect(weatherRepository.calls, 1);

    // Extra frames, a second pump, and scrolling must not re-fire the
    // weather request.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(weatherRepository.calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'switching the primary farm refetches weather for new coordinates',
    (tester) async {
      tester.view
        ..physicalSize = const Size(390, 1200)
        ..devicePixelRatio = 1;
      addTearDown(() {
        tester.view
          ..resetPhysicalSize()
          ..resetDevicePixelRatio();
      });

      final dashboardRepository = FakeDashboardRepository(
        dashboard: testDashboard(weatherAvailable: false),
      );
      final farmRepository = _MutableFarmRepository([_farmA, _farmB]);
      final weatherRepository = _RecordingWeatherRepository();

      await tester.pumpWidget(
        _buildShell(
          farmRepository: farmRepository,
          weatherRepository: weatherRepository,
          dashboardRepository: dashboardRepository,
        ),
      );
      await tester.pumpAndSettle();

      expect(weatherRepository.calls, 1);
      expect(weatherRepository.lastLatitude, _farmA.latitude);

      // Go to the Farm tab, expand the second farm card, and make its
      // set-primary button visible before tapping.
      await tester.tap(find.text('Farm'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('farm_card_toggle_farm-b')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('farm_set_primary_farm-b')),
      );
      await tester.tap(find.byKey(const Key('farm_set_primary_farm-b')));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      expect(weatherRepository.calls, 2);
      expect(weatherRepository.lastLatitude, _farmB.latitude);
      expect(weatherRepository.lastLongitude, _farmB.longitude);
      expect(tester.takeException(), isNull);

      // Back to Home: no exception, no extra requests.
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      expect(weatherRepository.calls, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
