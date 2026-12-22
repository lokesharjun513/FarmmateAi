import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/presentation/screens/farm_detail_screen.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:provider/provider.dart';

class _MockFarmRepository implements FarmRepository {
  _MockFarmRepository(this.farms);
  final List<FarmModel> farms;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async => farms;

  @override
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    return farms.firstWhere((f) => f.id == farmId);
  }

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async =>
      throw UnimplementedError();

  @override
  Future<FarmModel> setPrimary(String farmId) async => farms.first;

  @override
  Future<FarmDeletionPreview> getDeletionPreview(String farmId) async {
    return FarmDeletionPreview(
      farmId: farmId,
      farmName: 'Test Farm',
      cropSeasons: 0,
      activities: 0,
    );
  }

  @override
  Future<void> deleteFarm(String farmId) async {}
}

class _MockWeatherRepository implements WeatherRepository {
  @override
  bool get servedFromCache => false;

  @override
  DateTime? get cachedAt => null;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    return const CurrentWeatherModel(
      location: 'Test Location',
      latitude: 10.0,
      longitude: 20.0,
      temperature: 30.0,
      hasTemperature: true,
      windSpeed: 5.0,
      weatherCode: 1000,
      weatherCondition: 'Sunny',
    );
  }

  @override
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
    bool forceRefresh = false,
  }) async {
    return (
      const CurrentWeatherModel(
        location: 'Test Location',
        latitude: 10.0,
        longitude: 20.0,
        temperature: 30.0,
        hasTemperature: true,
        windSpeed: 5.0,
        weatherCode: 1000,
        weatherCondition: 'Sunny',
      ),
      false,
    );
  }
}

const _testFarm = FarmModel(
  id: '1',
  farmerId: 'f1',
  farmName: 'Green Valley Farm',
  state: 'Andhra Pradesh',
  district: 'Nellore',
  mandal: 'Kavali',
  village: 'Ramapuram',
  pinCode: '524201',
  latitude: 14.61113,
  longitude: 79.67347,
  landArea: 4.5,
  landUnit: 'Acres',
  soilType: 'Clay Loam',
  waterSource: 'Borewell',
  waterAvailability: 'Good',
  irrigationMethod: 'Drip',
  isPrimary: true,
);

void main() {
  testWidgets('FarmDetailScreen renders farm details and actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // Pre-load FarmProvider with farms before building the widget tree,
    // matching the farm_tab_test.dart pattern.
    final farmRepo = _MockFarmRepository([_testFarm]);
    final farmProvider = FarmProvider(repository: farmRepo);
    await farmProvider.loadFarms();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<FarmProvider>.value(value: farmProvider),
          ChangeNotifierProvider<CropProvider>(create: (_) => CropProvider()),
          ChangeNotifierProvider<DashboardProvider>(
            create: (_) => DashboardProvider(),
          ),
        ],
        child: MaterialApp(
          home: FarmDetailScreen(
            farmId: '1',
            weatherRepository: _MockWeatherRepository(),
          ),
        ),
      ),
    );

    // Let initState schedule _loadFarmData and the postFrameCallback run.
    await tester.pump();
    await tester.pumpAndSettle();

    // Verify farm details are rendered.
    expect(find.text('Green Valley Farm'), findsWidgets);
    expect(find.textContaining('524201'), findsOneWidget);
    expect(find.text('Clay Loam'), findsOneWidget);
    expect(find.text('Borewell'), findsOneWidget);

    // Verify edit and delete buttons.
    expect(find.byKey(const Key('farm_detail_edit_button')), findsOneWidget);
    expect(find.byKey(const Key('farm_detail_delete_button')), findsOneWidget);

    // Verify section headers.
    expect(find.text('Farm details'), findsOneWidget);
    expect(find.text('Farm weather'), findsOneWidget);
    expect(find.text('Crops'), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
  });
}
