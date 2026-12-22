// Regression test for the P0 recommendation-screen bug.
//
// The bug report: on Android, the "Enter Crop Manually" and "Select a crop"
// buttons in the bottom action bar of the AI recommendation screen stretched
// from the status bar to the navigation bar, hiding the app bar and body.
//
// This test drives the REAL production flow (AddCropScreen -> AnalyzingFarmScreen
// -> RecommendedCropsScreen) with the real app theme (AppTheme.lightTheme),
// the same provider wiring crops_tab uses, and mocked API responses. It then
// measures the actual rendered rectangles of the app bar, body, cards and
// bottom buttons across realistic Android viewports, text scales and system
// bar insets.
//
// It fails (buttons unbounded / overlapping) against the broken layout and
// passes after the fix.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/add_crop_screen.dart';
import 'package:mobile/features/crops/presentation/screens/analyzing_farm_screen.dart';
import 'package:mobile/features/crops/presentation/screens/crop_season_details_screen.dart';
import 'package:mobile/features/crops/presentation/screens/recommended_crops_screen.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/crops/providers/crop_recommendation_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:provider/provider.dart';

// ---------------------------------------------------------------------------
// Fakes (same shape as the providers expect in production).
// ---------------------------------------------------------------------------

class FakeFarmRepository extends FarmRepository {
  FakeFarmRepository({this.farms = const []});

  final List<FarmModel> farms;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async =>
      List.of(farms);

  @override
  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    throw UnimplementedError();
  }

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async {
    throw UnimplementedError();
  }

  @override
  Future<FarmModel> setPrimary(String farmId) async {
    throw UnimplementedError();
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

class FakeCropRepository extends CropRepository {
  FakeCropRepository({
    this.recommendation,
    this.error,
    this.gate,
  });

  CropRecommendationModel? recommendation;
  Object? error;
  Completer<void>? gate;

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
    if (gate != null) {
      await gate!.future;
    }

    if (error != null) {
      throw error!;
    }

    return recommendation!;
  }
}

const testFarm = FarmModel(
  id: 'farm-1',
  farmerId: 'farmer-1',
  farmName: 'North Field',
  state: 'Andhra Pradesh',
  district: 'Nellore',
  mandal: 'Kavali',
  village: 'Ramapuram',
  pinCode: '524137',
  latitude: 14.5,
  longitude: 79.9,
  timezone: 'Asia/Kolkata',
  landArea: 2.5,
  landUnit: 'Acres',
  soilType: 'Clay',
  waterSource: 'Borewell',
  waterAvailability: 'HIGH',
  irrigationMethod: 'Drip',
  isPrimary: true,
);

CropRecommendationModel recommendationModel({int count = 2}) {
  return CropRecommendationModel(
    farmId: testFarm.id,
    recommendedSowingDate: DateTime(2026, 8, 20),
    recommendedCrops: [
      for (var i = 0; i < count; i++)
        RecommendedCropModel(
          cropName: 'Crop $i',
          confidence: 95 - i * 10,
          reason: 'Suitable for the current season and water conditions.',
          season: 'Kharif',
        ),
    ],
  );
}

CropProvider buildCropProvider(FakeCropRepository cropRepository) {
  final provider = CropProvider(
    repository: cropRepository,
    farmRepository: FakeFarmRepository(farms: const [testFarm]),
  );

  addTearDown(provider.dispose);

  return provider;
}

CropRecommendationProvider buildRecommendationProvider(
  FakeCropRepository repository,
) {
  final provider = CropRecommendationProvider(repository: repository);

  addTearDown(provider.dispose);

  return provider;
}

/// Mirrors crops_tab._openCreateCrop: the two providers are provided above
/// AddCropScreen exactly like the production push does.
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

// ---------------------------------------------------------------------------
// Viewport / text scale / insets helpers.
// ---------------------------------------------------------------------------

void setViewport(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    // Realistic Android status bar + gesture navigation bar insets.
    ..padding = const FakeViewPadding(top: 24, bottom: 24)
    ..viewInsets = FakeViewPadding.zero;

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio()
      ..resetPadding()
      ..resetViewInsets();
  });
}

void setTextScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Pumps the full flow to the recommendation screen and returns the gate to
/// release the AI request (so the loading state can be asserted first).
Future<Completer<void>> pumpToRecommendations(WidgetTester tester) async {
  final gate = Completer<void>();
  final repo = FakeCropRepository(
    recommendation: recommendationModel(),
    gate: gate,
  );
  final cropProvider = buildCropProvider(repo);
  final recProvider = buildRecommendationProvider(repo);

  // Production mirrors crops_tab: the tab loads farms/crops before pushing
  // AddCropScreen, so the provider is preloaded here too.
  await cropProvider.loadCrops();

  await tester.pumpWidget(
    buildApp(cropProvider: cropProvider, recommendationProvider: recProvider),
  );
  await tester.pumpAndSettle();

  // AddCropScreen: select farm, then tap "Get AI Recommendations".
  await tester.tap(find.byKey(const Key('farm_card_farm-1')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('add_crop_get_recommendations_button')));
  // Route push: one frame builds the transition, one more settles it. A
  // pumpAndSettle would hang here because the analyzing spinner never
  // settles while the gate is closed.
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 400));

  return gate;
}

double viewportHeight(WidgetTester tester) => tester.view.physicalSize.height;

// ---------------------------------------------------------------------------
// Geometry assertions.
// ---------------------------------------------------------------------------

Rect rectOfKey(WidgetTester tester, String key) {
  return tester.getRect(find.byKey(Key(key)));
}

/// The heart of this test: the bottom buttons must be bounded, on-screen,
/// below the app bar, and must not consume the viewport.
void expectBottomBarSane(WidgetTester tester) {
  final vpHeight = viewportHeight(tester);

  final appBarRect = tester.getRect(find.byType(AppBar));
  final bodyRect = rectOfKey(tester, 'recommended_crops_scroll');

  final manualRect = rectOfKey(tester, 'crop_recommendation_manual_button');
  final continueRect = rectOfKey(tester, 'crop_recommendation_continue_button');

  // App bar and body are visible with nonzero rectangles.
  expect(appBarRect.size.height, greaterThan(0));
  expect(appBarRect.size.width, greaterThan(0));
  expect(bodyRect.size.height, greaterThan(0));
  expect(bodyRect.size.width, greaterThan(0));

  // Each bottom button has a bounded height: a full-height stretch would be
  // >= the viewport height (>= 640 at the smallest test viewport). Allow
  // generous growth for accessibility text, but a real bar is far smaller.
  for (final rect in [manualRect, continueRect]) {
    expect(rect.size.height, greaterThan(0), reason: 'button must render');
    expect(
      rect.size.height,
      lessThanOrEqualTo(260),
      reason: 'button height must be bounded, got ${rect.size.height}',
    );
    expect(rect.top, greaterThanOrEqualTo(0), reason: 'button inside viewport');
    expect(rect.bottom, lessThanOrEqualTo(vpHeight),
        reason: 'button inside viewport');
  }

  // The bottom bar does not overlap the app bar.
  final barTop = manualRect.top < continueRect.top
      ? manualRect.top
      : continueRect.top;
  expect(barTop, greaterThanOrEqualTo(appBarRect.bottom),
      reason: 'bottom bar must not overlap the app bar');

  // The bottom bar never consumes the whole viewport.
  final barBottom = manualRect.bottom > continueRect.bottom
      ? manualRect.bottom
      : continueRect.bottom;
  expect(barBottom - barTop, lessThan(vpHeight - appBarRect.height),
      reason: 'bottom bar must not consume the viewport');

}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // All five required viewport sizes with realistic insets.
  const sizes = [
    Size(320, 640),
    Size(360, 800),
    Size(390, 844),
    Size(412, 915),
    Size(480, 1024),
  ];
  const scales = [1.0, 1.3, 1.5];

  group('recommendation flow geometry (real theme, full flow)', () {
    for (final size in sizes) {
      for (final scale in scales) {
        testWidgets('${size.width}x${size.height} @ textScale $scale', (
          tester,
        ) async {
          setViewport(tester, size);
          setTextScale(tester, scale);

          final gate = await pumpToRecommendations(tester);

          // The AI analyzing screen is visible while the request runs.
          expect(find.byType(AnalyzingFarmScreen), findsOneWidget);
          expect(find.byKey(const Key('analyzing_scroll')), findsOneWidget);
          expect(find.byType(CircularProgressIndicator), findsWidgets);

          // Release the request -> results screen.
          gate.complete();
          await tester.pumpAndSettle();

          expect(find.byType(RecommendedCropsScreen), findsOneWidget);
          expect(
            find.byKey(const Key('crop_recommendation_card_0')),
            findsOneWidget,
            reason: 'recommendation cards visible after successful loading',
          );

          expectBottomBarSane(tester);
        });
      }
    }
  });

  group('bottom action bar buttons', () {
    testWidgets('continue is disabled until a crop is selected', (tester) async {
      setViewport(tester, const Size(390, 844));
      final gate = await pumpToRecommendations(tester);
      gate.complete();
      await tester.pumpAndSettle();

      ElevatedButton continueButton() => tester.widget<ElevatedButton>(
        find.byKey(const Key('crop_recommendation_continue_button')),
      );
      OutlinedButton manualButton() => tester.widget<OutlinedButton>(
        find.byKey(const Key('crop_recommendation_manual_button')),
      );

      // Initially: manual enabled, continue disabled.
      expect(continueButton().onPressed, isNull);
      expect(manualButton().onPressed, isNotNull);

      // Select the first recommendation -> continue becomes enabled.
      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();
      expect(continueButton().onPressed, isNotNull);

      // Deselect -> disabled again.
      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();
      expect(continueButton().onPressed, isNull);
    });

    testWidgets('manual entry button navigates to the manual create screen', (
      tester,
    ) async {
      setViewport(tester, const Size(390, 844));
      final gate = await pumpToRecommendations(tester);
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('crop_recommendation_manual_button')),
      );
      await tester.pumpAndSettle();

      // The manual create screen is pushed (CropCreateScreen's app bar title
      // is "Create Crop"... assert we left the recommendation screen).
      expect(find.byType(RecommendedCropsScreen), findsNothing);
    });

    testWidgets('continue navigates to crop season details after selection', (
      tester,
    ) async {
      setViewport(tester, const Size(390, 844));
      final gate = await pumpToRecommendations(tester);
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('crop_recommendation_continue_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CropSeasonDetailsScreen), findsOneWidget);
    });
  });

  group('recommendation states', () {
    testWidgets('error state renders with retry and recovers', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(error: Exception('Network down'));
      final cropProvider = buildCropProvider(repo);
      final recProvider = buildRecommendationProvider(repo);
      await cropProvider.loadCrops();

      await tester.pumpWidget(
        buildApp(cropProvider: cropProvider, recommendationProvider: recProvider),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('farm_card_farm-1')));
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('add_crop_get_recommendations_button')),
      );
      await tester.pumpAndSettle();

      // Understandable error + Retry.
      expect(find.byKey(const Key('analyzing_error')), findsOneWidget);
      expect(find.byKey(const Key('analyzing_retry_button')), findsOneWidget);

      // Retry after the backend recovers -> success flow.
      repo
        ..error = null
        ..recommendation = recommendationModel();
      await tester.tap(find.byKey(const Key('analyzing_retry_button')));
      await tester.pumpAndSettle();

      expect(find.byType(RecommendedCropsScreen), findsOneWidget);
      expectBottomBarSane(tester);
    });

    testWidgets('empty result state renders', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(recommendation: recommendationModel(count: 0));
      final cropProvider = buildCropProvider(repo);
      final recProvider = buildRecommendationProvider(repo);
      await cropProvider.loadCrops();

      await tester.pumpWidget(
        buildApp(cropProvider: cropProvider, recommendationProvider: recProvider),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('farm_card_farm-1')));
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('add_crop_get_recommendations_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('analyzing_empty')), findsOneWidget);
      expect(find.byKey(const Key('analyzing_status_manual_button')), findsOneWidget);
    });
  });
}
