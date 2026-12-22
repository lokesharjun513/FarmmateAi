import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/analyzing_farm_screen.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/crops/providers/crop_recommendation_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:provider/provider.dart';

class FakeFarmRepository extends FarmRepository {
  FakeFarmRepository({this.farms = const []});

  List<FarmModel> farms;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async =>
      List<FarmModel>.of(farms);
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

FarmModel testFarm({String id = 'farm-1'}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: 'North Field',
    state: 'Andhra Pradesh',
    district: 'Nellore',
    mandal: 'Kavali',
    village: 'Ramapuram',
    pinCode: '524001',
    latitude: null,
    longitude: null,
    landArea: 2.5,
    landUnit: 'Acres',
    soilType: 'Clay',
    waterSource: 'Borewell',
    waterAvailability: 'HIGH',
    irrigationMethod: 'Drip',
    isPrimary: true,
  );
}

CropRecommendationModel recommendationFor(String farmId) {
  return CropRecommendationModel(
    farmId: farmId,
    recommendedSowingDate: DateTime(2026, 8, 20),
    recommendedCrops: [
      RecommendedCropModel(
        cropName: 'Rice',
        confidence: 95,
        reason: 'Suitable for the current season and water conditions.',
      ),
      RecommendedCropModel(
        cropName: 'Maize',
        confidence: 60,
        reason: 'Good alternative for the available conditions.',
      ),
    ],
  );
}

CropProvider buildCropProvider({FakeCropRepository? cropRepository}) {
  final provider = CropProvider(
    repository: cropRepository ?? FakeCropRepository(),
    farmRepository: FakeFarmRepository(farms: [testFarm()]),
  );

  addTearDown(provider.dispose);

  return provider;
}

CropRecommendationProvider buildRecommendationProvider(FakeCropRepository repository) {
  final provider = CropRecommendationProvider(repository: repository);

  addTearDown(provider.dispose);

  return provider;
}

void setPhoneSize(WidgetTester tester, {Size size = const Size(390, 1000)}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

Widget buildAnalyzingApp({
  required CropProvider cropProvider,
  required CropRecommendationProvider recommendationProvider,
}) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: cropProvider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: AnalyzingFarmScreen(
        farm: testFarm(),
        sowingDate: DateTime(2026, 6, 12),
        provider: recommendationProvider,
        cropProvider: cropProvider,
      ),
    ),
  );
}

/// Host screen that pushes [AnalyzingFarmScreen] so back-navigation has a
/// real route beneath it.
Future<void> openAnalyzingFromHost(
  WidgetTester tester, {
  required CropProvider cropProvider,
  required CropRecommendationProvider recommendationProvider,
}) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<CropProvider>.value(
      value: cropProvider,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AnalyzingFarmScreen(
                      farm: testFarm(),
                      sowingDate: DateTime(2026, 6, 12),
                      provider: recommendationProvider,
                      cropProvider: cropProvider,
                    ),
                  ),
                ),
                child: const Text('open-analysis'),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open-analysis'));
  // pumpAndSettle would hang here: while the request is gated, the loading
  // spinner schedules frames forever. Advance past the route transition.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('renders the robot illustration and the loading state', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
      recommendationGates: {'farm-1': gate},
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    // The request starts in a post-frame callback; one extra pump renders
    // the loading phase.
    await tester.pump();

    expect(
      find.byKey(const Key('analyzing_robot_illustration')),
      findsOneWidget,
    );
    expect(
      find.text('FarmMate AI is analyzing your farm...'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Reviewing your location, soil, water'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(repository.recommendationFarmIds, ['farm-1']);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('summary card shows the fixed farm and planned sowing date', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
      recommendationGates: {'farm-1': gate},
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(find.byKey(const Key('analyzing_farm_summary')), findsOneWidget);
    expect(find.text('North Field'), findsOneWidget);
    expect(find.text('2.5 Acres'), findsOneWidget);
    expect(find.text('Clay'), findsOneWidget);
    expect(find.text('Planned sowing: 12 Jun 2026'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('success navigates to the AI Recommended Crops screen', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('AI Recommended Crops'), findsOneWidget);
    expect(find.text('Rice'), findsOneWidget);
    expect(find.text('Maize'), findsOneWidget);
    expect(repository.recommendationFarmIds, ['farm-1']);
  });

  testWidgets('failure keeps the premium layout with Try Again and manual entry', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendationError: Exception('Server error.'),
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.text("We couldn't analyze your farm right now."),
      findsOneWidget,
    );
    expect(find.byKey(const Key('analyzing_retry_button')), findsOneWidget);
    expect(
      find.byKey(const Key('analyzing_status_manual_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('analyzing_manual_entry_button')),
      findsOneWidget,
    );
    // The robot stays visible in the failure state.
    expect(
      find.byKey(const Key('analyzing_robot_illustration')),
      findsOneWidget,
    );
  });

  testWidgets('retry repeats the request and proceeds to results', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
      recommendationError: Exception('Server error.'),
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.text("We couldn't analyze your farm right now."),
      findsOneWidget,
    );

    repository.recommendationError = null;

    await tester.tap(find.byKey(const Key('analyzing_retry_button')));
    await tester.pumpAndSettle();

    expect(find.text('AI Recommended Crops'), findsOneWidget);
    expect(repository.recommendationFarmIds, ['farm-1', 'farm-1']);
  });

  testWidgets('empty recommendations show a retryable empty state', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {
        'farm-1': const CropRecommendationModel(
          farmId: 'farm-1',
          recommendedSowingDate: null,
          recommendedCrops: [],
        ),
      },
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byKey(const Key('analyzing_empty')), findsOneWidget);
    expect(find.text('No recommendations were returned'), findsOneWidget);
    expect(find.byKey(const Key('analyzing_retry_button')), findsOneWidget);
  });

  testWidgets('manual entry during loading cancels and cannot be interrupted', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
      recommendationGates: {'farm-1': gate},
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    // The request starts in a post-frame callback; one extra pump renders
    // the loading phase.
    await tester.pump();

    expect(
      find.text('FarmMate AI is analyzing your farm...'),
      findsOneWidget,
    );

    // The outlined manual button is usable while the request is in flight.
    await tester.tap(
      find.byKey(const Key('analyzing_manual_entry_button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Enter your crop details'), findsOneWidget);

    // The late response arrives: the manual flow must not be interrupted.
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Enter your crop details'), findsOneWidget);
    expect(find.text('AI Recommended Crops'), findsNothing);

    // Returning to analyzing shows the idle state, ready to retry.
    await tester.tap(
      find.byKey(const Key('crop_create_back_button')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('analyzing_idle')), findsOneWidget);
    expect(find.text('Analysis ready'), findsOneWidget);
  });

  testWidgets('back during loading returns and invalidates the request', (
    tester,
  ) async {
    setPhoneSize(tester);

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
      recommendationGates: {'farm-1': gate},
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await openAnalyzingFromHost(
      tester,
      cropProvider: buildCropProvider(cropRepository: repository),
      recommendationProvider: recommendationProvider,
    );

    expect(
      find.text('FarmMate AI is analyzing your farm...'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('analyzing_back_button')));
    await tester.pumpAndSettle();

    expect(find.text('open-analysis'), findsOneWidget);

    // The late response must not navigate or update state.
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('open-analysis'), findsOneWidget);
    expect(find.text('AI Recommended Crops'), findsNothing);
    expect(recommendationProvider.hasLoaded, isFalse);
    expect(recommendationProvider.recommendation, isNull);
  });

  testWidgets('small screens render without overflow', (tester) async {
    setPhoneSize(tester, size: const Size(320, 568));

    final gate = Completer<void>();
    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
      recommendationGates: {'farm-1': gate},
    );
    final recommendationProvider = buildRecommendationProvider(repository);

    await tester.pumpWidget(
      buildAnalyzingApp(
        cropProvider: buildCropProvider(cropRepository: repository),
        recommendationProvider: recommendationProvider,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('analyzing_robot_illustration')),
      findsOneWidget,
    );

    gate.complete();
    await tester.pumpAndSettle();
  });
}
