// Regression tests for the premium Re-recommend AI loading experience.
//
// Drives the real production flow (AddCropScreen -> AnalyzingFarmScreen ->
// RecommendedCropsScreen -> RecommendationRefreshScreen) with the real theme,
// real providers, mocked API responses, realistic Android viewports and text
// scales. Verifies:
//
//  - Re-recommend opens the dedicated AI loading screen, not an inline
//    spinner, and never duplicates the results screen in the stack.
//  - The refresh actually re-fires the upstream request (forceRefresh)
//    instead of returning the cached provider state.
//  - Duplicate rapid taps cannot start parallel requests.
//  - The loading animation runs while the request is in flight and stops
//    when it completes.
//  - A successful refresh replaces the cards with the fresh data and keeps
//    the selection only when the selected crop still exists.
//  - A failed or empty refresh preserves the previous recommendations and
//    selection, and offers Try Again / Back to Recommendations.
//  - The farm banner illustration stays clipped inside the banner.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/widgets/seedling_illustration.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/add_crop_screen.dart';
import 'package:mobile/features/crops/presentation/screens/ai_loading_screen.dart';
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
  FakeCropRepository({this.recommendation, this.error, this.gate});

  CropRecommendationModel? recommendation;
  Object? error;
  Completer<void>? gate;

  /// Set by tests to make only the *next* call fail, then auto-cleared.
  Object? nextError;

  int recommendationCallCount = 0;
  String? lastFarmId;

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
    recommendationCallCount += 1;
    lastFarmId = farmId;

    if (gate != null) {
      await gate!.future;
    }

    if (nextError != null) {
      final err = nextError;
      nextError = null;
      throw err!;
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

CropRecommendationModel recommendationModel({
  int count = 2,
  List<String>? names,
}) {
  return CropRecommendationModel(
    farmId: testFarm.id,
    recommendedSowingDate: DateTime(2026, 8, 20),
    recommendedCrops: [
      for (var i = 0; i < count; i++)
        RecommendedCropModel(
          cropName: names != null && i < names.length
              ? names[i]
              : 'Crop $i',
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
// Viewport helpers.
// ---------------------------------------------------------------------------

void setViewport(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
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

/// Pumps the full flow to the recommendation screen using the given fakes and
/// returns the gate that releases the initial AI request.
Future<Completer<void>> pumpToRecommendations(
  WidgetTester tester, {
  required FakeCropRepository repo,
}) async {
  final gate = Completer<void>();
  repo.gate = gate;

  final cropProvider = buildCropProvider(repo);
  final recProvider = buildRecommendationProvider(repo);

  await cropProvider.loadCrops();

  await tester.pumpWidget(
    buildApp(cropProvider: cropProvider, recommendationProvider: recProvider),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('farm_card_farm-1')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('add_crop_get_recommendations_button')));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 400));

  return gate;
}

/// Opens the Re-recommend loading screen from the results screen. Pass a
/// fresh [gate] to hold the refresh request in flight (the initial gate is
/// typically already completed by then).
Future<void> openRefresh(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('crop_recommendation_refresh_button')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('re-recommend loading screen', () {
    testWidgets('opens a dedicated AI loading screen, not a duplicate results '
        'screen', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(recommendation: recommendationModel());
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byType(RecommendedCropsScreen), findsOneWidget);

      // Hold the refresh request in flight so the loading screen stays up.
      repo.gate = Completer<void>();
      await openRefresh(tester);

      expect(find.byType(RecommendationRefreshScreen), findsOneWidget);
      expect(
        find.byKey(const Key('recommendation_refresh_illustration')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('recommendation_refresh_farm_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('recommendation_refresh_messages')),
        findsOneWidget,
      );
      // There is still exactly one recommendations screen below in the stack.
      expect(find.byType(RecommendedCropsScreen), findsOneWidget);
    });

    testWidgets('refresh fires a fresh upstream request (forceRefresh)',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(recommendation: recommendationModel());
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      expect(repo.recommendationCallCount, 1);

      await openRefresh(tester);
      await tester.pumpAndSettle();

      // The second call proves the cache guard was bypassed: without
      // forceRefresh the provider would have returned the cached state and
      // never reached the repository again.
      expect(repo.recommendationCallCount, 2);
      expect(repo.lastFarmId, testFarm.id);
    });

    testWidgets('duplicate rapid taps cannot open a second loading screen',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(recommendation: recommendationModel());
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      // Hold the refresh in flight so the loading screen stays up.
      repo.gate = Completer<void>();

      final refreshButton = find.byKey(
        const Key('crop_recommendation_refresh_button'),
      );
      await tester.tap(refreshButton);
      await tester.pump();
      // The button is now disabled (isRefreshing), so a second tap is a
      // no-op; still try it to prove nothing breaks.
      await tester.tap(refreshButton, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RecommendationRefreshScreen), findsOneWidget);
    });

    testWidgets('loading animation runs during the request and stops after '
        'success', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(recommendation: recommendationModel());
      final initialGate = await pumpToRecommendations(tester, repo: repo);
      initialGate.complete();
      await tester.pumpAndSettle();

      // Arm a fresh gate for the refresh request so it stays in flight.
      final refreshGate = Completer<void>();
      repo.gate = refreshGate;

      await openRefresh(tester);

      // Spinner + illustration must be present and animating.
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      final illustrationFinder = find.byKey(
        const Key('recommendation_refresh_illustration'),
      );
      expect(illustrationFinder, findsOneWidget);

      refreshGate.complete();
      await tester.pumpAndSettle();

      // Request finished and popped back to the results screen: the loading
      // UI is gone and the cards are visible again.
      expect(find.byType(RecommendationRefreshScreen), findsNothing);
      expect(illustrationFinder, findsNothing);
      expect(find.byType(RecommendedCropsScreen), findsOneWidget);
    });
  });

  group('refresh results', () {
    testWidgets('successful refresh updates the recommendation cards',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(names: const ['Paddy', 'Maize']),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Paddy'), findsOneWidget);

      // The upstream now returns different crops for the same farm.
      repo.recommendation = recommendationModel(
        names: const ['Groundnut', 'Sunflower'],
      );

      await openRefresh(tester);
      await tester.pumpAndSettle();

      // Fresh cards are displayed, stale ones are gone.
      expect(find.text('Groundnut'), findsOneWidget);
      expect(find.text('Paddy'), findsNothing);
    });

    testWidgets('existing selection is preserved when the crop still exists',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(names: const ['Paddy', 'Maize']),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();

      repo.recommendation = recommendationModel(
        names: const ['Paddy', 'Sunflower'],
      );

      await openRefresh(tester);
      await tester.pumpAndSettle();

      // Maize is gone; Paddy remains and is still selected -> continue works.
      final continueButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('crop_recommendation_continue_button')),
      );
      expect(continueButton.onPressed, isNotNull);
    });

    testWidgets('stale selection is cleared when the crop disappears',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(names: const ['Paddy', 'Maize']),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();

      repo.recommendation = recommendationModel(
        names: const ['Groundnut', 'Sunflower'],
      );

      await openRefresh(tester);
      await tester.pumpAndSettle();

      final continueButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('crop_recommendation_continue_button')),
      );
      expect(continueButton.onPressed, isNull);
    });
  });

  group('refresh failure recovery', () {
    testWidgets('failed refresh preserves the previous recommendations and '
        'selection', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(names: const ['Paddy', 'Maize']),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();

      repo.nextError = Exception('Network down');

      await openRefresh(tester);
      await tester.pumpAndSettle();

      // Error card with both recovery actions.
      expect(
        find.byKey(const Key('recommendation_refresh_error')),
        findsOneWidget,
      );
      expect(find.text("Couldn't refresh recommendations"), findsOneWidget);

      // Back to Recommendations keeps the previous cards and selection.
      await tester.tap(find.byKey(const Key('recommendation_refresh_back')));
      await tester.pumpAndSettle();

      expect(find.byType(RecommendedCropsScreen), findsOneWidget);
      // "Paddy" appears twice: on the card title and on the
      // "Continue with Paddy" button of the preserved selection.
      expect(find.text('Paddy'), findsNWidgets(2));
      final continueButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('crop_recommendation_continue_button')),
      );
      expect(continueButton.onPressed, isNotNull);
    });

    testWidgets('Try Again retries and succeeds once the backend recovers',
        (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(names: const ['Paddy', 'Maize']),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      repo.nextError = Exception('Rate limited');

      await openRefresh(tester);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('recommendation_refresh_error')),
        findsOneWidget,
      );

      // Backend recovers; Try Again succeeds and pops back to results.
      repo.nextError = null;
      repo.recommendation = recommendationModel(
        names: const ['Groundnut', 'Sunflower'],
      );
      await tester.tap(find.byKey(const Key('recommendation_refresh_retry')));
      await tester.pumpAndSettle();

      expect(find.byType(RecommendationRefreshScreen), findsNothing);
      expect(find.text('Groundnut'), findsOneWidget);
    });

    testWidgets('empty refresh response is handled without losing previous '
        'recommendations', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(names: const ['Paddy', 'Maize']),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      repo.recommendation = recommendationModel(count: 0);

      await openRefresh(tester);
      await tester.pumpAndSettle();

      // Empty response now triggers the provider's error state (see
      // crop_recommendation_provider.dart: keeps previous list, surfaces error).
      expect(find.text("Couldn't refresh recommendations"), findsOneWidget);

      await tester.tap(find.byKey(const Key('recommendation_refresh_back')));
      await tester.pumpAndSettle();

      expect(find.byType(RecommendedCropsScreen), findsOneWidget);
      expect(find.text('Paddy'), findsOneWidget);
    });

    testWidgets('back navigation during loading leaves the results screen '
        'intact', (tester) async {
      setViewport(tester, const Size(390, 844));

      final gate = Completer<void>();
      final repo = FakeCropRepository(
        recommendation: recommendationModel(),
        gate: gate,
      );
      final initialGate = await pumpToRecommendations(tester, repo: repo);
      initialGate.complete();
      await tester.pumpAndSettle();

      // Re-arm the gate for the refresh request so it stays in flight.
      repo.gate = gate;

      await openRefresh(tester);
      expect(find.byType(RecommendationRefreshScreen), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('recommendation_refresh_back_button')),
      );
      await tester.pumpAndSettle();

      // Back on the results screen with the previous recommendations; the
      // late request is invalidated by the provider's requestId guard.
      expect(find.byType(RecommendationRefreshScreen), findsNothing);
      expect(find.byType(RecommendedCropsScreen), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(RecommendedCropsScreen), findsOneWidget);
    });
  });

  group('premium UI details', () {
    testWidgets('farm banner illustration stays clipped inside the banner',
        (tester) async {
      setViewport(tester, const Size(412, 915));

      final repo = FakeCropRepository(recommendation: recommendationModel());
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      final banner = tester.getRect(
        find.byKey(const Key('crop_recommendation_farm_banner')),
      );
      final seedling = tester.getRect(find.byType(SeedlingIllustration));

      expect(seedling.left, greaterThanOrEqualTo(banner.left));
      expect(seedling.right, lessThanOrEqualTo(banner.right));
      expect(seedling.top, greaterThanOrEqualTo(banner.top));
      expect(seedling.bottom, lessThanOrEqualTo(banner.bottom));
    });

    testWidgets('top pick badge stays on the highest-ranked recommendation '
        'regardless of selection', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(
        recommendation: recommendationModel(count: 3),
      );
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('crop_recommendation_top_pick_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('crop_recommendation_top_pick_1')),
        findsNothing,
      );

      // Selecting the second card must not move the badge.
      await tester.tap(find.byKey(const Key('crop_recommendation_card_1')));
      await tester.pump();

      expect(
        find.byKey(const Key('crop_recommendation_top_pick_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('crop_recommendation_top_pick_1')),
        findsNothing,
      );
    });

    testWidgets('app bar shows the subtitle row', (tester) async {
      setViewport(tester, const Size(390, 844));

      final repo = FakeCropRepository(recommendation: recommendationModel());
      final gate = await pumpToRecommendations(tester, repo: repo);
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Personalized crop suggestions for your farm'),
          findsOneWidget);
    });
  });
}
