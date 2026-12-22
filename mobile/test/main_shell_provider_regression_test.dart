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
import 'package:mobile/features/weather/location_service.dart';
import 'package:provider/provider.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:mobile/features/tasks/presentation/screens/farm_tasks_screen.dart';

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

const _deviceLocation = LocationData(
  latitude: 14.61,
  longitude: 79.67,
  locationName: 'Device Location',
  village: 'Device Location',
);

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
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    return farms.firstWhere((farm) => farm.id == farmId);
  }

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async {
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

  @override
  Future<FarmDeletionPreview> getDeletionPreview(String farmId) async {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteFarm(String farmId) async {
    throw UnimplementedError();
  }
}

/// Weather repository that records the coordinates of every request.
class _RecordingWeatherRepository extends WeatherRepository {
  _RecordingWeatherRepository();

  int calls = 0;
  double? lastLatitude;
  double? lastLongitude;
  String? lastLocation;
  final List<String> log = [];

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
    log.add('$latitude,$longitude');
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
  LocationService? locationService,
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
        locationService: locationService ?? FakeLocationService(null),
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
          locationService: FakeLocationService(_deviceLocation),
        ),
      );
      await tester.pumpAndSettle();

      // The device weather context loads exactly once; the WeatherProvider
      // part of the shell must NOT have thrown the old captured-context
      // ProviderNotFoundError.
      expect(weatherRepository.calls, 1);
      expect(weatherRepository.log.toSet(), {
        '${_deviceLocation.latitude},${_deviceLocation.longitude}',
      });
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
        locationService: FakeLocationService(_deviceLocation),
      ),
    );
    await tester.pumpAndSettle();

    expect(weatherRepository.calls, 1);

    // Extra frames, a second pump, and scrolling must not re-fire the
    // weather requests.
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
          locationService: FakeLocationService(_deviceLocation),
        ),
      );
      await tester.pumpAndSettle();

      expect(weatherRepository.calls, 1);
      expect(weatherRepository.log.toSet(), {
        '${_deviceLocation.latitude},${_deviceLocation.longitude}',
      });

      // Go to the Farm tab, expand the second farm card, and make its
      // set-primary button visible before tapping.
      await tester.tap(find.text('Farms'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('farm_card_toggle_farm-b')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('farm_set_primary_farm-b')),
      );
      await tester.tap(find.byKey(const Key('farm_set_primary_farm-b')));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      // The primary switch triggers the shell's WeatherProvider reload
      // for the new primary farm (farmB); the device card keeps its
      // cached observation.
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

  testWidgets('crop task intent selects exact context in the existing tab', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildShell(
        farmRepository: _MutableFarmRepository([_farmA, _farmB]),
        weatherRepository: _RecordingWeatherRepository(),
        dashboardRepository: FakeDashboardRepository(
          dashboard: testDashboard(weatherAvailable: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(
      find.byKey(const Key('home_dashboard_scroll')),
    );
    final tasks = context.read<TaskProvider>();
    for (final farm in ['farm-a', 'farm-b']) {
      tasks.openCropTasks(farmId: farm, cropId: '$farm-season-rice');
      await tester.pumpAndSettle();
      final screen = tester.widget<FarmTasksScreen>(
        find.byType(FarmTasksScreen),
      );
      expect(screen.farmId, farm);
      expect(screen.initialCropId, '$farm-season-rice');
      expect(find.byType(MainShellScreen), findsOneWidget);
      expect(find.byKey(const Key('bottom_nav_tasks')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // Back leaves the crop context and returns to the tab it was opened from.
      expect(find.byType(FarmTasksScreen), findsNothing);
      expect(find.byKey(const Key('home_dashboard_scroll')), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('tasks destination is available and back returns to Home', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 1200)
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

    await tester.tap(find.byKey(const Key('bottom_nav_tasks')));
    await tester.pumpAndSettle();

    final before = farmRepository.getFarmsCalls;
    final weatherBefore = weatherRepository.calls;
    final dashboardBefore = dashboardRepository.calls;
    await tester.pump(const Duration(minutes: 11));
    expect(farmRepository.getFarmsCalls, before);
    expect(weatherRepository.calls, weatherBefore);
    expect(dashboardRepository.calls, dashboardBefore);

    expect(find.byKey(const Key('tasks_tab')), findsOneWidget);
    expect(find.text('My Farms'), findsOneWidget);

    // Android back from a secondary tab returns to Home instead of
    // closing the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home_dashboard_scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
