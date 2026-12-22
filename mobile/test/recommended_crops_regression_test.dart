import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/analyzing_farm_screen.dart';
import 'package:mobile/features/crops/presentation/screens/crop_create_screen.dart';
import 'package:mobile/features/crops/presentation/screens/crop_season_details_screen.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/crops/providers/crop_recommendation_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';

/// Regression suite for the P0 Android bug: the bottom action bar rendered
/// full-screen (from the status bar to the navigation bar), hiding the app
/// bar and the recommendation body.
///
/// Root cause: `_BottomActionBar` used
/// `Row(crossAxisAlignment: CrossAxisAlignment.stretch)`. RenderFlex gives
/// stretch children TIGHT cross-axis constraints matching the incoming max
/// extent, and the Scaffold passes `fullWidthConstraints` (height = full
/// screen height) to the `bottomNavigationBar`. The buttons therefore got a
/// tight height of ~screen height, and the body was squeezed to ~0.
///
/// The tests below drive the real production flow — AnalyzingFarmScreen → (auto)
/// RecommendedCropsScreen — inside the real AppTheme, with realistic Android
/// insets, and assert geometry with `tester.getRect`:
///   - app bar has a visible nonzero rectangle
///   - body has a visible nonzero rectangle
///   - recommendation cards are laid out after a successful load
///   - each bottom button has a BOUNDED height (the regression)
///   - the bottom bar does not overlap the app bar
///   - the bottom bar does not consume the viewport
///   - both buttons are actually tappable
///   - loading / error / empty / success states render
///
/// These assertions fail against the broken implementation (buttons ~full
/// screen height) and pass after the fix.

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

  @override
  Future<List<CropSeasonModel>> getCropSeasons(
    String farmId, {
    bool forceRefresh = false,
  }) async => const [];

  @override
  Future<CropRecommendationModel> getCropRecommendations(
    String farmId, {
    DateTime? sowingDate,
    bool forceRefresh = false,
  }) async {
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

FarmModel testFarm({String id = 'farm-1', String name = 'North Field'}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: name,
    state: 'Andhra Pradesh',
    district: 'Nellore',
    mandal: 'Kavali',
    village: 'Ramapuram',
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
        season: 'Rabi',
        reason: 'Suitable for the current season and water conditions.',
      ),
      RecommendedCropModel(
        cropName: 'Maize',
        confidence: 60,
        season: 'Kharif',
        reason: 'Good alternative for the available conditions.',
      ),
      RecommendedCropModel(
        cropName: 'Chickpea',
        confidence: 40,
        season: 'Rabi',
        reason: 'Can be tried with careful irrigation planning.',
      ),
    ],
  );
}

/// Sets a physical viewport of [size] logical pixels (DPR 1) plus realistic
/// Android status bar / navigation bar insets (24 dp each).
void setAndroidViewport(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..viewPadding = const FakeViewPadding(top: 24, bottom: 24);

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio()
      ..resetViewPadding();
  });
}

/// Pumps the real production flow: AnalyzingFarmScreen starts the AI request
/// (exactly like "Get AI Recommendations"), auto-navigates to
/// RecommendedCropsScreen on success, and settles there.
Future<void> pumpFlowToResults(
  WidgetTester tester, {
  required FakeCropRepository repository,
  double textScale = 1.0,
}) async {
  final recommendationProvider = CropRecommendationProvider(repository: repository);
  final cropProvider = CropProvider(
    repository: repository,
    farmRepository: FakeFarmRepository(farms: [testFarm()]),
  );

  addTearDown(recommendationProvider.dispose);
  addTearDown(cropProvider.dispose);

  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: AnalyzingFarmScreen(
        farm: testFarm(),
        sowingDate: DateTime(2026, 6, 12),
        provider: recommendationProvider,
        cropProvider: cropProvider,
      ),
    ),
  );

  await tester.pumpAndSettle();

  expect(find.text('AI Recommended Crops'), findsOneWidget);
}

/// The core geometry assertions that FAIL against the broken implementation.
Future<void> verifyResultsGeometry(WidgetTester tester) async {
  final viewportHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;

  // 1. App bar has a visible nonzero rectangle.
  final appBarRect = tester.getRect(find.byType(AppBar));
  expect(appBarRect.width, greaterThan(100));
  expect(appBarRect.height, greaterThan(20));

  // 2. Body has a visible nonzero rectangle (the scrollable area).
  final bodyRect = tester.getRect(
    find.byKey(const Key('recommended_crops_scroll')),
  );
  expect(bodyRect.width, greaterThan(100));
  expect(bodyRect.height, greaterThan(300));

  // 3. Recommendation cards are actually laid out and visible.
  final cardFinder = find.byKey(const Key('crop_recommendation_card_0'));
  expect(cardFinder, findsOneWidget);
  final cardRect = tester.getRect(cardFinder);
  expect(cardRect.width, greaterThan(200));
  expect(cardRect.height, greaterThan(50));

  // 4. THE REGRESSION: each bottom button must be BOUNDED.
  final manualFinder = find.byKey(
    const Key('crop_recommendation_manual_button'),
  );
  final continueFinder = find.byKey(
    const Key('crop_recommendation_continue_button'),
  );

  final manualRect = tester.getRect(manualFinder);
  final continueRect = tester.getRect(continueFinder);

  // Bounded — never the whole screen. (Broken: ~viewport height.)
  expect(manualRect.height, lessThanOrEqualTo(140));
  expect(continueRect.height, lessThanOrEqualTo(140));
  // Still tall enough to be a tappable target.
  expect(manualRect.height, greaterThanOrEqualTo(40));
  expect(continueRect.height, greaterThanOrEqualTo(40));

  // 5. The bottom bar does not overlap the app bar.
  expect(manualRect.top, greaterThan(appBarRect.bottom));
  expect(continueRect.top, greaterThan(appBarRect.bottom));

  // 6. The bottom bar does not consume the viewport.
  expect(manualRect.bottom, lessThan(viewportHeight));
  expect(continueRect.bottom, lessThan(viewportHeight));

  // 7. Both enabled buttons respond to actual taps.
  await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
  await tester.pump();

  await tester.tap(continueFinder);
  await tester.pumpAndSettle();

  expect(find.byType(CropSeasonDetailsScreen), findsOneWidget);

  // Details screen uses a Keyed back button.
  await tester.tap(find.byKey(const Key('crop_details_back_button')));
  await tester.pumpAndSettle();

  await tester.tap(manualFinder);
  await tester.pumpAndSettle();

  expect(find.byType(CropCreateScreen), findsOneWidget);
}

void main() {
  group('P0 regression: bottom action bar must be bounded', () {
    for (final size in const [
      Size(320, 640),
      Size(360, 800),
      Size(390, 844),
      Size(412, 915),
    ]) {
      testWidgets('geometry at ${size.width}×${size.height} (text scale 1.0)', (
        tester,
      ) async {
        setAndroidViewport(tester, size: size);

        final repository = FakeCropRepository(
          recommendations: {'farm-1': recommendationFor('farm-1')},
        );

        await pumpFlowToResults(tester, repository: repository);
        await verifyResultsGeometry(tester);
      });
    }

    for (final scale in [1.3, 1.5]) {
      testWidgets('geometry at 390×844 with text scale $scale', (tester) async {
        setAndroidViewport(tester);

        final repository = FakeCropRepository(
          recommendations: {'farm-1': recommendationFor('farm-1')},
        );

        await pumpFlowToResults(tester, repository: repository, textScale: scale);

        // No layout overflow must be reported.
        expect(tester.takeException(), isNull);

        final manualRect = tester.getRect(
          find.byKey(const Key('crop_recommendation_manual_button')),
        );
        final continueRect = tester.getRect(
          find.byKey(const Key('crop_recommendation_continue_button')),
        );

        // Still bounded at large text scales.
        expect(manualRect.height, lessThanOrEqualTo(180));
        expect(continueRect.height, lessThanOrEqualTo(180));

        // Still not consuming the viewport.
        expect(manualRect.bottom, lessThan(844));
        expect(continueRect.bottom, lessThan(844));

        // Both labels still present.
        expect(find.text('Enter Crop Manually'), findsOneWidget);
        // No crop is selected in this flow, so the Continue button shows
        // its placeholder state (the two-line "Continue with" label only
        // appears after a card is selected).
        expect(find.text('Select a crop'), findsOneWidget);
      });
    }
  });

  group('flow states (analysing screen)', () {
    testWidgets('loading state renders while the AI request is running', (
      tester,
    ) async {
      setAndroidViewport(tester);

      final gate = Completer<void>();
      final repository = FakeCropRepository(
        recommendations: {'farm-1': recommendationFor('farm-1')},
        recommendationGates: {'farm-1': gate},
      );

      final recommendationProvider = CropRecommendationProvider(repository: repository);
      final cropProvider = CropProvider(
        repository: repository,
        farmRepository: FakeFarmRepository(farms: [testFarm()]),
      );

      addTearDown(recommendationProvider.dispose);
      addTearDown(cropProvider.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AnalyzingFarmScreen(
            farm: testFarm(),
            sowingDate: DateTime(2026, 6, 12),
            provider: recommendationProvider,
            cropProvider: cropProvider,
          ),
        ),
      );

      await tester.pump();

      expect(
        find.text('FarmMate AI is analyzing your farm...'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('analyzing_manual_entry_button')),
        findsOneWidget,
      );

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('AI Recommended Crops'), findsOneWidget);
    });

    testWidgets('error state offers Retry and manual entry', (tester) async {
      setAndroidViewport(tester);

      final repository = FakeCropRepository(
        recommendationError: Exception('Recommendations are unavailable.'),
        recommendations: {'farm-1': recommendationFor('farm-1')},
      );

      final recommendationProvider = CropRecommendationProvider(repository: repository);
      final cropProvider = CropProvider(
        repository: repository,
        farmRepository: FakeFarmRepository(farms: [testFarm()]),
      );

      addTearDown(recommendationProvider.dispose);
      addTearDown(cropProvider.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AnalyzingFarmScreen(
            farm: testFarm(),
            sowingDate: DateTime(2026, 6, 12),
            provider: recommendationProvider,
            cropProvider: cropProvider,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('analyzing_error')), findsOneWidget);
      expect(
        find.byKey(const Key('analyzing_retry_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('analyzing_status_manual_button')),
        findsOneWidget,
      );

      // Retry after clearing the error recovers into the results screen.
      repository.recommendationError = null;

      await tester.tap(find.byKey(const Key('analyzing_retry_button')));
      await tester.pumpAndSettle();

      expect(find.text('AI Recommended Crops'), findsOneWidget);
    });

    testWidgets('empty state explains and offers manual entry', (tester) async {
      setAndroidViewport(tester);

      final repository = FakeCropRepository(
        recommendations: {
          'farm-1': const CropRecommendationModel(
            farmId: 'farm-1',
            recommendedSowingDate: null,
            recommendedCrops: [],
          ),
        },
      );

      final recommendationProvider = CropRecommendationProvider(repository: repository);
      final cropProvider = CropProvider(
        repository: repository,
        farmRepository: FakeFarmRepository(farms: [testFarm()]),
      );

      addTearDown(recommendationProvider.dispose);
      addTearDown(cropProvider.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AnalyzingFarmScreen(
            farm: testFarm(),
            sowingDate: DateTime(2026, 6, 12),
            provider: recommendationProvider,
            cropProvider: cropProvider,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('analyzing_empty')), findsOneWidget);
      expect(find.text('No recommendations were returned'), findsOneWidget);
      expect(
        find.byKey(const Key('analyzing_status_manual_button')),
        findsOneWidget,
      );
    });

    testWidgets('Continue is disabled until a crop is selected', (tester) async {
      setAndroidViewport(tester);

      final repository = FakeCropRepository(
        recommendations: {'farm-1': recommendationFor('farm-1')},
      );

      await pumpFlowToResults(tester, repository: repository);

      final continueFinder = find.byKey(
        const Key('crop_recommendation_continue_button'),
      );

      expect(find.text('Select a crop'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(continueFinder).onPressed, isNull);

      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();

      expect(
        find.descendant(of: continueFinder, matching: find.text('Rice')),
        findsOneWidget,
      );
      expect(tester.widget<ElevatedButton>(continueFinder).onPressed, isNotNull);
    });
  });
}
