import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/dashboard/presentation/screens/main_shell_screen.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';

import 'home_dashboard_test.dart'
    show FakeDashboardRepository, FakeLocationService, testDashboard;

class _FakeFarmRepo implements FarmRepository {
  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async => [
    const FarmModel(
      id: 'farm-a',
      farmerId: 'f1',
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
    ),
  ];

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async =>
      throw UnimplementedError();

  @override
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async =>
      throw UnimplementedError();

  @override
  Future<FarmModel> setPrimary(String farmId) async =>
      throw UnimplementedError();

  @override
  Future<FarmDeletionPreview> getDeletionPreview(String farmId) async =>
      throw UnimplementedError();

  @override
  Future<void> deleteFarm(String farmId) async => throw UnimplementedError();
}

class _FakeWeatherRepository extends WeatherRepository {
  int calls = 0;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    calls++;
    return CurrentWeatherModel(
      location: location,
      latitude: latitude,
      longitude: longitude,
      temperature: 31,
      hasTemperature: true,
      humidity: 64,
      windSpeed: 8.0,
      pressure: 1012,
      weatherCode: 1000,
      weatherCondition: 'Sunny',
    );
  }
}

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

/// Regression: the floating bottom-nav must never starve the Scaffold
/// body of height (a Center without heightFactor once consumed the whole
/// bottomNavigationBar slot, collapsing the scroll view to 0 and hiding
/// every dashboard section below the header).
void main() {
  const widths = <double>[320, 360, 390, 412, 430, 480];
  const scales = <double>[1.0, 1.3, 1.5];

  Future<void> pumpShell(
    WidgetTester tester,
    double width,
    double scale,
  ) async {
    tester.view
      ..physicalSize = Size(width, 1200)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
      tester.platformDispatcher.clearAllTestValues();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => AuthProvider(
              onboardingProvider: OnboardingProvider(
                repository: _FakeOnboardingRepository(),
              ),
            ),
          ),
        ],
        child: MaterialApp(
          home: MainShellScreen(
            dashboardRepository: FakeDashboardRepository(
              dashboard: testDashboard(weatherAvailable: false),
            ),
            farmRepository: _FakeFarmRepo(),
            cropRepository: CropRepository(),
            weatherRepository: _FakeWeatherRepository(),
            locationService: FakeLocationService(null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in widths) {
    for (final scale in scales) {
      testWidgets(
        'responsive matrix ${width.round()}dp at ${scale}x text scale '
        'has no overflow',
        (tester) async {
          await pumpShell(tester, width, scale);

          // Any RenderFlex overflow surfaces as an exception here.
          expect(tester.takeException(), isNull);

          // The body must not be starved of height: the home scroll
          // view exists and has real height, and the shell sections
          // within the first viewport are present.
          final scrollFinder = find.byKey(const Key('home_dashboard_scroll'));
          expect(scrollFinder, findsOneWidget);

          final renderBox =
              scrollFinder.evaluate().first.renderObject as RenderBox;
          expect(
            renderBox.size.height,
            greaterThan(300),
            reason: 'body height collapsed at ${width.round()}dp / ${scale}x',
          );

          expect(find.text('FarmMate AI'), findsWidgets);
          expect(
            find.byKey(const Key('quick_action_add_crop')),
            findsOneWidget,
          );

          // Bottom navigation labels stay visible. Profile moved out of
          // the bottom bar (P4.6): it is reached from the Home header.
          for (final label in ['Home', 'Farms', 'Ask AI', 'Crops', 'Tasks']) {
            expect(
              find.text(label),
              findsWidgets,
              reason: 'nav label $label missing at ${width.round()}dp',
            );
          }

          expect(
            find.byKey(const Key('home_profile_button')),
            findsOneWidget,
            reason: 'Profile access missing from the Home header',
          );
        },
      );
    }
  }
}
