import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/core/utils/timezone_utils.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/add_crop_screen.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/crops/providers/crop_recommendation_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:provider/provider.dart';

class FakeFarmRepository extends FarmRepository {
  FakeFarmRepository({this.farms = const [], this.error, this.gate});

  List<FarmModel> farms;
  Object? error;
  Completer<void>? gate;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async {
    if (gate != null) {
      await gate!.future;
    }

    if (error != null) {
      throw error!;
    }

    return List<FarmModel>.of(farms);
  }
}

class FakeCropRepository extends CropRepository {
  FakeCropRepository({
    Map<String, CropRecommendationModel>? recommendations,
    this.recommendationError,
    Map<String, Completer<void>>? recommendationGates,
  }) : recommendations = recommendations ?? {},
       recommendationGates = recommendationGates ?? {};

  Map<String, CropRecommendationModel> recommendations;
  Object? recommendationError;
  Map<String, Completer<void>> recommendationGates;
  final List<String> recommendationFarmIds = [];
  final List<DateTime?> requestedSowingDates = [];

  @override
  Future<List<CropSeasonModel>> getCropSeasons(
    String farmId, {
    bool forceRefresh = false,
  }) async =>
      const [];

  @override
  Future<CropRecommendationModel> getCropRecommendations(
    String farmId, {
    DateTime? sowingDate,
    bool forceRefresh = false,
  }) async {
    recommendationFarmIds.add(farmId);
    requestedSowingDates.add(sowingDate);

    final gate = recommendationGates[farmId];

    if (gate != null) {
      await gate.future;
    }

    if (recommendationError != null) {
      throw recommendationError!;
    }

    final result = recommendations[farmId];

    if (result == null) {
      throw Exception('No recommendation fixture for $farmId.');
    }

    return result;
  }
}

FarmModel testFarm({
  String id = 'farm-1',
  String name = 'North Field',
  String village = 'Ramapuram',
  String? pinCode,
  bool isPrimary = true,
  String? timezone,
}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: name,
    state: 'Andhra Pradesh',
    district: 'Nellore',
    mandal: 'Kavali',
    village: village,
    pinCode: pinCode,
    latitude: null,
    longitude: null,
    timezone: timezone,
    landArea: 2.5,
    landUnit: 'Acres',
    soilType: 'Clay',
    waterSource: 'Borewell',
    waterAvailability: 'HIGH',
    irrigationMethod: 'Drip',
    isPrimary: isPrimary,
  );
}

CropRecommendationModel recommendationFor(
  String farmId, {
  required String firstCrop,
  String? secondCrop,
}) {
  return CropRecommendationModel(
    farmId: farmId,
    recommendedSowingDate: DateTime(2026, 8, 20),
    recommendedCrops: [
      RecommendedCropModel(
        cropName: firstCrop,
        confidence: 95,
        reason: 'Suitable for the current season and water conditions.',
      ),
      if (secondCrop != null)
        RecommendedCropModel(
          cropName: secondCrop,
          confidence: 60,
          reason: 'Good alternative for the available conditions.',
        ),
    ],
  );
}

Widget buildApp({
  required CropProvider cropProvider,
  required CropRecommendationProvider recommendationProvider,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<CropProvider>.value(value: cropProvider),
      ChangeNotifierProvider<CropRecommendationProvider>.value(
        value: recommendationProvider,
      ),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: const AddCropScreen()),
  );
}

void setPhoneSize(WidgetTester tester, {Size size = const Size(390, 1100)}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

CropProvider buildCropProvider({
  required FakeFarmRepository farmRepository,
  FakeCropRepository? cropRepository,
}) {
  final provider = CropProvider(
    repository: cropRepository ?? FakeCropRepository(),
    farmRepository: farmRepository,
  );

  addTearDown(provider.dispose);

  return provider;
}

CropRecommendationProvider buildRecommendationProvider(FakeCropRepository repository) {
  final provider = CropRecommendationProvider(repository: repository);

  addTearDown(provider.dispose);

  return provider;
}

ElevatedButton getRecommendationsButton(WidgetTester tester) {
  return tester.widget<ElevatedButton>(
    find.byKey(const Key('add_crop_get_recommendations_button')),
  );
}

String todayLabel() {
  final today = DateTime.now();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  return '${today.day} ${months[today.month - 1]} ${today.year}';
}

/// The display label for the farm-local today of [timezone] — mirrors the
/// screen's `_formatDate` (day month year, no zero padding).
String farmLocalTodayLabel(String timezone) {
  final date = farmLocalToday(timezone)?.toDateTime();
  expect(date, isNotNull);
  return _formatLikeScreen(date!);
}

String _formatLikeScreen(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

Future<void> selectFarm(WidgetTester tester, String farmId) async {
  await tester.tap(find.byKey(Key('farm_card_$farmId')));
  await tester.pump();
}

void main() {
  testWidgets('single farm is selectable and no request starts on select', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmRepository = FakeFarmRepository(farms: [testFarm()]);
    final repository = FakeCropRepository(
      recommendations: {
        'farm-1': recommendationFor('farm-1', firstCrop: 'Rice'),
      },
    );
    final cropProvider = buildCropProvider(farmRepository: farmRepository);
    final recommendationProvider = buildRecommendationProvider(repository);

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    // Button disabled until a farm is chosen.
    expect(getRecommendationsButton(tester).onPressed, isNull);
    expect(find.byKey(const Key('farm_card_farm-1')), findsOneWidget);

    await selectFarm(tester, 'farm-1');

    expect(getRecommendationsButton(tester).onPressed, isNotNull);
    expect(
      find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh'),
      findsOneWidget,
    );
    // Choosing a farm must NOT auto-start an AI request.
    expect(repository.recommendationFarmIds, isEmpty);
  });

  testWidgets('multi-farm: selection switches and address updates', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmRepository = FakeFarmRepository(
      farms: [
        testFarm(),
        testFarm(
          id: 'farm-2',
          name: 'South Field',
          village: 'Pedda Cherlopalle',
          isPrimary: false,
        ),
      ],
    );
    final cropProvider = buildCropProvider(farmRepository: farmRepository);
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(find.byKey(const Key('farm_card_farm-1')), findsOneWidget);
    expect(find.byKey(const Key('farm_card_farm-2')), findsOneWidget);

    await selectFarm(tester, 'farm-1');
    expect(
      find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh'),
      findsOneWidget,
    );

    await selectFarm(tester, 'farm-2');
    expect(
      find.text('Pedda Cherlopalle, Kavali, Nellore, Andhra Pradesh'),
      findsOneWidget,
    );
    // The previous farm's address is gone.
    expect(find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh'), findsNothing);
  });

  testWidgets('farm card shows details: name, location, area and soil', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: [testFarm()]),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(find.text('North Field'), findsOneWidget);
    expect(find.text('Ramapuram · Kavali'), findsOneWidget);
    expect(find.text('2.5 Acres'), findsOneWidget);
    expect(find.text('Clay'), findsOneWidget);
  });

  testWidgets('complete address includes pincode when present', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(
        farms: [testFarm(pinCode: '524001')],
      ),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');

    expect(
      find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh, PIN 524001'),
      findsOneWidget,
    );
  });

  testWidgets('no-farm state offers a compact add-farm action', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: const []),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(find.byKey(const Key('add_crop_no_farms')), findsOneWidget);
    expect(getRecommendationsButton(tester).onPressed, isNull);

    await tester.tap(find.byKey(const Key('add_crop_add_farm_button')));
    await tester.pumpAndSettle();

    expect(find.text('Add farm'), findsOneWidget);
  });

  testWidgets('shows a farm loading skeleton, then cards after load', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final farmRepository = FakeFarmRepository(
      farms: [testFarm()],
      gate: gate,
    );
    final cropProvider = buildCropProvider(farmRepository: farmRepository);
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    final loading = cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(
      find.byKey(const Key('add_crop_farms_loading')),
      findsOneWidget,
    );

    gate.complete();
    await loading;
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('add_crop_farms_loading')),
      findsNothing,
    );
    expect(find.byKey(const Key('farm_card_farm-1')), findsOneWidget);
  });

  testWidgets('shows a farm load error with retry', (tester) async {
    setPhoneSize(tester);

    final farmRepository = FakeFarmRepository(
      error: Exception('Unable to load farms.'),
    );
    final cropProvider = buildCropProvider(farmRepository: farmRepository);
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(
      find.byKey(const Key('add_crop_farms_error')),
      findsOneWidget,
    );

    farmRepository
      ..error = null
      ..farms = [testFarm()];

    await tester.tap(
      find.byKey(const Key('add_crop_farms_retry_button')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('add_crop_farms_error')),
      findsNothing,
    );
    expect(find.byKey(const Key('farm_card_farm-1')), findsOneWidget);
  });

  testWidgets('defaults to today and lets the user open the date picker', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: [testFarm()]),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(find.text(todayLabel()), findsOneWidget);

    await tester.tap(find.byKey(const Key('add_crop_sowing_date_button')));
    await tester.pumpAndSettle();

    expect(find.text('Select sowing date'), findsOneWidget);

    // Cancel leaves today's date unchanged.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text(todayLabel()), findsOneWidget);
  });

  testWidgets('changing the date updates the planned sowing date row', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: [testFarm()]),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await tester.tap(find.byKey(const Key('add_crop_sowing_date_button')));
    await tester.pumpAndSettle();

    // Pick the 15th of the current month.
    await tester.tap(find.text('15').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final expected = '15 ${months[now.month - 1]} ${now.year}';

    expect(find.text(expected), findsOneWidget);
  });

  testWidgets('Get AI Recommendations opens analyzing and starts exactly one request', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {
        'farm-1': recommendationFor('farm-1', firstCrop: 'Rice'),
      },
      recommendationGates: {'farm-1': gate},
    );
    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: [testFarm()]),
      cropRepository: repository,
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');
    await tester.tap(
      find.byKey(const Key('add_crop_get_recommendations_button')),
    );
    // pumpAndSettle would hang while the gated request keeps the loading
    // spinner animating. Advance past the route transition instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Screen 03 is showing, request in flight, still only one request started.
    expect(find.byKey(const Key('analyzing_scroll')), findsOneWidget);
    expect(
      find.text('FarmMate AI is analyzing your farm...'),
      findsOneWidget,
    );
    expect(repository.recommendationFarmIds, ['farm-1']);
    expect(repository.requestedSowingDates.last, isNotNull);

    gate.complete();
    await tester.pumpAndSettle();

    // Success lands on the existing AI Recommended Crops screen.
    expect(find.text('AI Recommended Crops'), findsOneWidget);
    expect(find.text('Rice'), findsOneWidget);
    // Still exactly one request.
    expect(repository.recommendationFarmIds.length, 1);
  });

  testWidgets('back from analyzing preserves farm selection and date', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {
        'farm-1': recommendationFor('farm-1', firstCrop: 'Rice'),
      },
      recommendationGates: {'farm-1': gate},
    );
    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: [testFarm()]),
      cropRepository: repository,
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');
    await tester.tap(
      find.byKey(const Key('add_crop_get_recommendations_button')),
    );
    // pumpAndSettle would hang while the gated request keeps the loading
    // spinner animating. Advance past the route transition instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('analyzing_scroll')), findsOneWidget);

    await tester.tap(find.byKey(const Key('analyzing_back_button')));
    await tester.pumpAndSettle();

    // Back on Screen 02: farm still selected (address visible), date intact.
    expect(find.byKey(const Key('add_crop_scroll')), findsOneWidget);
    expect(
      find.text('Ramapuram, Kavali, Nellore, Andhra Pradesh'),
      findsOneWidget,
    );
    expect(find.text(todayLabel()), findsOneWidget);
    expect(getRecommendationsButton(tester).onPressed, isNotNull);

    // The pending request was invalidated: no late navigation, no results.
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('add_crop_scroll')), findsOneWidget);
    expect(find.text('AI Recommended Crops'), findsNothing);
  });

  testWidgets('long farm names and addresses render without overflow', (
    tester,
  ) async {
    setPhoneSize(tester, size: const Size(360, 900));

    final longName = 'Very Long Farm Name For Testing Ellipsis Behaviour'.padRight(
      60,
      'X',
    );
    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(
        farms: [
          testFarm(
            name: longName,
            village: 'An Extremely Long Village Name That Should Not Overflow',
            pinCode: '524001',
          ),
        ],
      ),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('farm_card_farm-1')), findsOneWidget);
    expect(find.textContaining('PIN 524001'), findsOneWidget);
  });

  testWidgets('small screens render without overflow', (tester) async {
    setPhoneSize(tester, size: const Size(320, 568));

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(
        farms: [testFarm(), testFarm(id: 'farm-2', name: 'South Field')],
      ),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('farm_card_farm-1')), findsOneWidget);
    expect(find.text(todayLabel()), findsOneWidget);
  });

  testWidgets('selecting a farm with a timezone defaults to farm-local today', (
    tester,
  ) async {
    setPhoneSize(tester);

    final timezone = 'Asia/Kolkata';
    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(
        farms: [testFarm(timezone: timezone)],
      ),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    // Before selecting a farm the default is device today.
    expect(find.text(todayLabel()), findsOneWidget);

    await selectFarm(tester, 'farm-1');

    // The displayed date is now farm-local today (it may equal the device
    // date when both fall on the same calendar day).
    expect(find.text(farmLocalTodayLabel(timezone)), findsOneWidget);
  });

  testWidgets('selecting a farm without a timezone keeps device today', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(farms: [testFarm()]),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');

    expect(find.text(todayLabel()), findsOneWidget);
  });

  testWidgets('switching farms updates the default to each farm-local today', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(
        farms: [
          testFarm(timezone: 'Asia/Kolkata'),
          testFarm(
            id: 'farm-2',
            name: 'South Field',
            village: 'Pedda Cherlopalle',
            isPrimary: false,
            timezone: 'America/New_York',
          ),
        ],
      ),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');
    expect(find.text(farmLocalTodayLabel('Asia/Kolkata')), findsOneWidget);

    await selectFarm(tester, 'farm-2');
    expect(
      find.text(farmLocalTodayLabel('America/New_York')),
      findsOneWidget,
    );
  });

  testWidgets('a manually picked date survives later farm selection', (
    tester,
  ) async {
    setPhoneSize(tester);

    final cropProvider = buildCropProvider(
      farmRepository: FakeFarmRepository(
        farms: [
          testFarm(timezone: 'Asia/Kolkata'),
          testFarm(
            id: 'farm-2',
            name: 'South Field',
            village: 'Pedda Cherlopalle',
            isPrimary: false,
            timezone: 'America/New_York',
          ),
        ],
      ),
    );
    final recommendationProvider = buildRecommendationProvider(
      FakeCropRepository(),
    );

    await cropProvider.loadCrops();
    await tester.pumpWidget(
      buildApp(
        cropProvider: cropProvider,
        recommendationProvider: recommendationProvider,
      ),
    );

    await selectFarm(tester, 'farm-1');

    // Pick the 15th of the current month.
    await tester.tap(find.byKey(const Key('add_crop_sowing_date_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final expected = _formatLikeScreen(DateTime(now.year, now.month, 15));
    expect(find.text(expected), findsOneWidget);

    // Selecting another farm must not overwrite the manual pick.
    await selectFarm(tester, 'farm-2');
    expect(find.text(expected), findsOneWidget);
  });
}
