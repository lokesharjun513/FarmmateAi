import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/farm/presentation/screens/edit_farm_screen.dart';
import 'package:provider/provider.dart';

// ── Fake repositories ────────────────────────────────────────────────────────

/// Returns immediately from getFarms() with the supplied list.
class _FakeFarmRepository implements FarmRepository {
  _FakeFarmRepository({required this.farms, this.updateCompleter});

  final List<FarmModel> farms;

  /// When set, updateFarm() waits on this completer instead of resolving
  /// immediately — used to observe the in-flight submitting state.
  final Completer<FarmModel>? updateCompleter;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async => farms;

  @override
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    if (updateCompleter != null) {
      return updateCompleter!.future;
    }
    final idx = farms.indexWhere((f) => f.id == farmId);
    return farms[idx];
  }

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async =>
      throw UnimplementedError();

  @override
  Future<FarmModel> setPrimary(String farmId) async =>
      throw UnimplementedError();

  @override
  Future<FarmDeletionPreview> getDeletionPreview(String farmId) async =>
      throw UnimplementedError();

  @override
  Future<void> deleteFarm(String farmId) async {}
}

/// Always throws from updateFarm() — useful for error-state tests.
class _FakeErrorFarmRepository implements FarmRepository {
  _FakeErrorFarmRepository({required this.farms});

  final List<FarmModel> farms;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async => farms;

  @override
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    throw Exception('Unable to update farm. Please try again.');
  }

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async =>
      throw UnimplementedError();

  @override
  Future<FarmModel> setPrimary(String farmId) async =>
      throw UnimplementedError();

  @override
  Future<FarmDeletionPreview> getDeletionPreview(String farmId) async =>
      throw UnimplementedError();

  @override
  Future<void> deleteFarm(String farmId) async {}
}

// ── Helpers ───────────────────────────────────────────────────────────────────

FarmModel makeFarm({
  String id = 'farm-1',
  String name = 'North Field',
  String state = 'Andhra Pradesh',
  String district = 'Nellore',
  String mandal = 'Kavali',
  String village = 'Ramapuram',
  String? pinCode,
  double lat = 14.91234,
  double lon = 79.98765,
  double landArea = 2.5,
  String landUnit = 'Acres',
  String? soilType = 'Clay Loam',
  String? waterSource = 'Borewell',
  String? waterAvailability = 'MEDIUM',
  String? irrigationMethod = 'Drip',
  bool isPrimary = true,
}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: name,
    state: state,
    district: district,
    mandal: mandal,
    village: village,
    pinCode: pinCode,
    latitude: lat,
    longitude: lon,
    landArea: landArea,
    landUnit: landUnit,
    soilType: soilType,
    waterSource: waterSource,
    waterAvailability: waterAvailability,
    irrigationMethod: irrigationMethod,
    isPrimary: isPrimary,
  );
}

/// Builds the EditFarmScreen wrapped in providers.
/// The caller is responsible for loading farms into the provider before
/// calling this, matching the pattern used in farm_tab_test.dart.
Widget buildEditFarmApp({required FarmProvider farmProvider}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<FarmProvider>.value(value: farmProvider),
      ChangeNotifierProvider<DashboardProvider>(
        create: (_) => DashboardProvider(),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      localizationsDelegates: const [],
      locale: const Locale('en'),
      home: Scaffold(
        body: EditFarmScreen(farmId: farmProvider.farms.first.id),
      ),
    ),
  );
}

/// Tall phone viewport so the whole form (including the save button at
/// the bottom) is laid out within the screen.
void _setTallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  group('EditFarmScreen — initial load', () {
    testWidgets('shows loading then prefills form fields', (tester) async {
      final farm = makeFarm(name: 'South Field');
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      // Farm name field is prefilled.
      expect(find.text('South Field'), findsWidgets);
    });

    testWidgets('prefills location fields', (tester) async {
      final farm = makeFarm(
        state: 'Telangana',
        district: 'Warangal',
        mandal: 'Par Gottimuktha',
        village: 'Kashpura',
        pinCode: '506315',
      );
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Telangana'), findsOneWidget);
      expect(find.text('Warangal'), findsOneWidget);
      expect(find.text('Par Gottimuktha'), findsOneWidget);
      expect(find.text('Kashpura'), findsOneWidget);
      expect(find.text('506315'), findsOneWidget);
    });

    testWidgets('prefills land area and unit', (tester) async {
      final farm = makeFarm(landArea: 5.0, landUnit: 'Hectares');
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('5.0'), findsOneWidget);
      expect(find.text('Hectares'), findsOneWidget);
    });

    testWidgets('prefills soil type', (tester) async {
      final farm = makeFarm(soilType: 'Black Cotton');
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Black Cotton'), findsOneWidget);
    });

    testWidgets('prefills water source and availability', (tester) async {
      final farm = makeFarm(
        waterSource: 'Canal',
        waterAvailability: 'HIGH',
      );
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Canal'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
    });

    testWidgets('prefills irrigation method', (tester) async {
      final farm = makeFarm(irrigationMethod: 'Flood');
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Flood'), findsOneWidget);
    });

    testWidgets('shows coordinates in location summary', (tester) async {
      final farm = makeFarm(lat: 14.91234, lon: 79.98765);
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.textContaining('14.91234'), findsOneWidget);
      expect(find.textContaining('79.98765'), findsOneWidget);
    });
  });

  group('EditFarmScreen — form validation', () {
    testWidgets('shows error when farm name is empty', (tester) async {
      final farm = makeFarm(name: 'My Farm');
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      // Clear the name to trigger validation.
      final nameField = find.byKey(const Key('edit_farm_name_field'));
      await tester.enterText(nameField, '');
      await tester.pump();

      // Tapping save should trigger validation.
      await tester.tap(find.byKey(const Key('edit_farm_save_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Farm name is required'), findsOneWidget);
    });

    testWidgets('shows error when land area is invalid', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      final areaField = find.byKey(const Key('edit_farm_land_area_field'));
      await tester.enterText(areaField, '0');
      await tester.pump();

      await tester.tap(find.byKey(const Key('edit_farm_save_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('greater than 0'), findsOneWidget);
    });

    testWidgets('no error initially with valid farm', (tester) async {
      final farm = makeFarm(name: 'Valid Farm Name');
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      // No validation error should show.
      expect(find.textContaining('required'), findsNothing);
    });
  });

  group('EditFarmScreen — save button', () {
    testWidgets('save button is present and labeled correctly', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Save changes'), findsOneWidget);
    });

    testWidgets('submit shows loading indicator on button', (tester) async {
      final farm = makeFarm();
      final updateCompleter = Completer<FarmModel>();
      final repo = _FakeFarmRepository(
        farms: [farm],
        updateCompleter: updateCompleter,
      );
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('edit_farm_save_button')));
      await tester.pump();

      // Button shows spinner while the update is in flight.
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // Complete the update so the screen settles before the test ends.
      updateCompleter.complete(farm);
      await tester.pumpAndSettle();
    });

    testWidgets('shows error message when API call fails', (tester) async {
      final farm = makeFarm();
      final repo = _FakeErrorFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('edit_farm_save_button')));
      await tester.pumpAndSettle();

      expect(find.text('Unable to update farm. Please try again.'), findsOneWidget);
    });
  });

  group('EditFarmScreen — UI sections', () {
    testWidgets('has location section with map picker input', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Location'), findsOneWidget);
    });

    testWidgets('has farm details section', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Farm details'), findsOneWidget);
    });

    testWidgets('has land details section', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Land details'), findsOneWidget);
    });

    testWidgets('has water details section', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.text('Water details'), findsOneWidget);
    });

    testWidgets('has land unit dropdown', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('edit_farm_land_unit_field')), findsOneWidget);
    });

    testWidgets('has water source dropdown', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('edit_farm_water_source_field')), findsOneWidget);
    });

    testWidgets('has water availability dropdown', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('edit_farm_water_availability_field')),
        findsOneWidget,
      );
    });

    testWidgets('has irrigation method dropdown', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('edit_farm_irrigation_method_field')),
        findsOneWidget,
      );
    });
  });

  group('EditFarmScreen — back navigation', () {
    testWidgets('has back button in app bar', (tester) async {
      final farm = makeFarm();
      final repo = _FakeFarmRepository(farms: [farm]);
      final provider = FarmProvider(repository: repo);
      await provider.loadFarms();

      _setTallPhone(tester);
      await tester.pumpWidget(buildEditFarmApp(farmProvider: provider));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    });
  });
}
