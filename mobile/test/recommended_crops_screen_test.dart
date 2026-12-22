import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/crop_season_details_screen.dart';
import 'package:mobile/features/crops/presentation/screens/crop_create_screen.dart';
import 'package:mobile/features/crops/presentation/screens/recommended_crops_screen.dart';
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
  final List<DateTime?> requestedSowingDates = [];
  bool lastForceRefresh = false;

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

Widget buildResultsApp({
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
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: RecommendedCropsScreen(
        farm: testFarm(),
        sowingDate: DateTime(2026, 6, 12),
        provider: recommendationProvider,
        cropProvider: cropProvider,
      ),
    ),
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

Future<void> loadAndPump(
  WidgetTester tester, {
  required FakeCropRepository repository,
  DateTime? sowingDate,
}) async {
  final recommendationProvider = buildRecommendationProvider(repository);
  final cropProvider = buildCropProvider(cropRepository: repository);

  await recommendationProvider.loadRecommendations(
    'farm-1',
    plannedSowingDate: sowingDate ?? DateTime(2026, 6, 12),
  );

  await tester.pumpWidget(
    buildResultsApp(
      cropProvider: cropProvider,
      recommendationProvider: recommendationProvider,
    ),
  );

  await tester.pumpAndSettle();
}

Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders the premium header, farm banner and toolbar', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    expect(find.text('AI Recommended Crops'), findsOneWidget);
    expect(
      find.byKey(const Key('crop_recommendation_farm_banner')),
      findsOneWidget,
    );
    expect(find.text('Best crops for your farm'), findsOneWidget);
    expect(find.text('Planned sowing: 12 Jun 2026'), findsOneWidget);

    // Toolbar helper copy replaces the old duplicate heading.
    expect(
      find.text('Based on soil, water, season and local conditions.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('crop_recommendation_refresh_button')),
      findsOneWidget,
    );
  });

  testWidgets('renders real match scores, suitability and seasons from AI data', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    expect(find.text('Rice'), findsOneWidget);
    expect(find.text('Maize'), findsOneWidget);
    expect(find.text('Chickpea'), findsOneWidget);
    expect(find.text('Bengal gram'), findsOneWidget);

    // Real AI confidence, rendered as a match percentage — never fabricated.
    expect(find.text('95% Match'), findsOneWidget);
    expect(find.text('60% Match'), findsOneWidget);
    expect(find.text('40% Match'), findsOneWidget);

    expect(find.text('High suitability'), findsOneWidget);
    expect(find.text('Moderate suitability'), findsOneWidget);
    expect(find.text('Low suitability'), findsOneWidget);

    expect(find.text('Rabi'), findsNWidgets(2));
    expect(find.text('Kharif'), findsOneWidget);
    expect(find.text('Suitable for the current season and water conditions.'), findsOneWidget);

    expect(
      find.byKey(const Key('crop_recommendation_ai_info_card')),
      findsOneWidget,
    );
    expect(find.text('About these recommendations'), findsOneWidget);
  });

  testWidgets('Top Pick badge appears only on the highest-ranked card', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    expect(
      find.byKey(const Key('crop_recommendation_top_pick_0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('crop_recommendation_top_pick_1')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('crop_recommendation_top_pick_2')),
      findsNothing,
    );

    // Selecting a different card must not move the ranking badge.
    await tester.tap(find.byKey(const Key('crop_recommendation_card_1')));
    await tester.pump();

    expect(
      find.byKey(const Key('crop_recommendation_top_pick_0')),
      findsOneWidget,
    );
  });

  testWidgets('selecting a recommendation enables Continue with a two-line label', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    // Disabled without a selection, with the "Select a crop" hint.
    expect(find.text('Select a crop'), findsOneWidget);
    expect(find.text('Continue with'), findsNothing);
    expect(tester.widget<ElevatedButton>(continueButton).onPressed, isNull);

    expect(
      find.byIcon(Icons.radio_button_unchecked_rounded),
      findsNWidgets(3),
    );

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    // Two separate text widgets: "Continue with" + the crop name.
    expect(find.text('Continue with'), findsOneWidget);
    expect(
      find.descendant(of: continueButton, matching: find.text('Rice')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: continueButton, matching: find.text('Continue with')),
      findsOneWidget,
    );
    expect(tester.widget<ElevatedButton>(continueButton).onPressed, isNotNull);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    // Tapping again clears the selection.
    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    expect(find.text('Select a crop'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(continueButton).onPressed, isNull);
  });

  testWidgets('selecting another crop updates the Continue second line', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(find.byKey(const Key('crop_recommendation_card_1')));
    await tester.pump();

    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    expect(
      find.descendant(of: continueButton, matching: find.text('Maize')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: continueButton, matching: find.text('Rice')),
      findsNothing,
    );
  });

  testWidgets('Continue opens Crop Season Details with the selected recommendation', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('crop_recommendation_continue_button')));
    await tester.pumpAndSettle();

    // Correct destination screen opened.
    expect(find.text('Crop Season Details'), findsOneWidget);
    expect(find.byKey(const Key('crop_details_selected_crop_card')), findsOneWidget);

    // The actual recommendation data is carried over: the selected crop and
    // its sowing date are visible, and the recommended Rabi season is preserved.
    expect(find.text('Rice'), findsOneWidget);
    expect(find.text('Recommended for your farm'), findsOneWidget);
    expect(find.text('12 Jun 2026'), findsOneWidget);

    final seasonField = tester.widget<DropdownButtonFormField<dynamic>>(
      find.byKey(const Key('crop_details_season_field')),
    );

    expect(seasonField.initialValue.toString(), 'FarmingSeason.rabi');
  });

  testWidgets('rapid Continue taps do not open duplicate routes', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    await tester.tap(continueButton);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(continueButton, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.byType(CropSeasonDetailsScreen), findsOneWidget);

    // Back returns to results, not through a stack of duplicates.
    await systemBack(tester);

    expect(find.text('AI Recommended Crops'), findsOneWidget);

    // The button still works afterwards — one more push.
    await tester.tap(find.byKey(const Key('crop_recommendation_continue_button')));
    await tester.pumpAndSettle();

    expect(find.byType(CropSeasonDetailsScreen), findsOneWidget);
  });

  testWidgets('back from Details preserves the selection', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('crop_recommendation_continue_button')));
    await tester.pumpAndSettle();

    await systemBack(tester);

    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    expect(find.text('AI Recommended Crops'), findsOneWidget);
    expect(
      find.descendant(of: continueButton, matching: find.text('Rice')),
      findsOneWidget,
    );
  });

  testWidgets('manual entry opens CropCreateScreen without a selection', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(
      find.byKey(const Key('crop_recommendation_manual_button')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CropCreateScreen), findsOneWidget);
    expect(find.text('Add Crop Manually'), findsOneWidget);
    expect(find.text('Enter your crop details'), findsOneWidget);
    // The farm is carried into manual entry.
    expect(find.text('North Field'), findsOneWidget);
  });

  testWidgets('manual entry works from the recommendation error state', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendationError: Exception('Recommendations are unavailable.'),
    );

    await loadAndPump(tester, repository: repository);

    expect(find.byKey(const Key('crop_recommendation_error')), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('crop_recommendation_error_manual_button')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CropCreateScreen), findsOneWidget);
    expect(find.text('Add Crop Manually'), findsOneWidget);
    expect(find.text('Select a crop'), findsNothing);
  });

  testWidgets('re-recommend re-requests with the same farm and date', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    expect(repository.recommendationFarmIds, ['farm-1']);
    expect(repository.requestedSowingDates.last, DateTime(2026, 6, 12));

    await tester.tap(
      find.byKey(const Key('crop_recommendation_refresh_button')),
    );
    await tester.pumpAndSettle();

    expect(repository.recommendationFarmIds, ['farm-1', 'farm-1']);
    expect(repository.requestedSowingDates.last, DateTime(2026, 6, 12));
    expect(find.text('Rice'), findsOneWidget);
  });

  testWidgets('failed refresh keeps previous recommendations and offers retry', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    repository.recommendationError = Exception('Refresh failed.');

    await tester.tap(
      find.byKey(const Key('crop_recommendation_refresh_button')),
    );
    await tester.pumpAndSettle();

    // Re-recommend opens the dedicated refresh screen, which shows a
    // friendly error card (the previous recommendations stay in the
    // provider, untouched).
    expect(find.text("Couldn't refresh recommendations"), findsOneWidget);
    expect(find.byKey(const Key('recommendation_refresh_retry')), findsOneWidget);

    // Back to Recommendations keeps the previous list.
    await tester.tap(find.byKey(const Key('recommendation_refresh_back')));
    await tester.pumpAndSettle();

    expect(find.text('AI Recommended Crops'), findsOneWidget);
    expect(find.text('Rice'), findsOneWidget);

    // A second failing refresh, retried after recovery: Try Again succeeds
    // from the error card and pops back with the fresh list.
    repository.recommendationError = Exception('Refresh failed.');

    await tester.tap(find.byKey(const Key('crop_recommendation_refresh_button')));
    await tester.pumpAndSettle();

    repository.recommendationError = null;
    await tester.tap(find.byKey(const Key('recommendation_refresh_retry')));
    await tester.pumpAndSettle();

    expect(find.byType(RecommendedCropsScreen), findsOneWidget);
    expect(find.text('Rice'), findsOneWidget);
  });

  testWidgets('selection clears when the chosen crop disappears after refresh', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    expect(
      find.descendant(of: continueButton, matching: find.text('Rice')),
      findsOneWidget,
    );

    repository.recommendations = {
      'farm-1': CropRecommendationModel(
        farmId: 'farm-1',
        recommendedSowingDate: DateTime(2026, 8, 20),
        recommendedCrops: [
          RecommendedCropModel(
            cropName: 'Maize',
            confidence: 60,
            season: 'Kharif',
            reason: 'Good alternative for the available conditions.',
          ),
        ],
      ),
    };

    await tester.tap(
      find.byKey(const Key('crop_recommendation_refresh_button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rice'), findsNothing);
    expect(find.text('Select a crop'), findsOneWidget);
    expect(tester.widget<ElevatedButton>(continueButton).onPressed, isNull);
  });

  testWidgets('long crop names wrap in the Continue button without clipping', (
    tester,
  ) async {
    setPhoneSize(tester, size: const Size(320, 900));

    const longName =
        'Black Gram Urad Long Variety Name That Wraps Across Lines';

    final repository = FakeCropRepository(
      recommendations: {
        'farm-1': CropRecommendationModel(
          farmId: 'farm-1',
          recommendedSowingDate: DateTime(2026, 8, 20),
          recommendedCrops: [
            RecommendedCropModel(
              cropName: longName,
              confidence: 88,
              season: 'Rabi',
              reason: 'Well-suited for Rabi season and good soil.',
            ),
          ],
        ),
      },
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    expect(
      find.descendant(of: continueButton, matching: find.text(longName)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('crop thumbnails resolve real photo assets by alias', (
    tester,
  ) async {
    setPhoneSize(tester);

    Future<String?> assetNameFor(String cropName) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CropThumbnail(cropName: cropName, size: 84),
          ),
        ),
      );
      await tester.pump();

      final image = tester.widget<Image>(
        find.descendant(
          of: find.byType(CropThumbnail),
          matching: find.byKey(const Key('crop_thumbnail_image')),
        ),
      );
      final provider = image.image;

      return provider is AssetImage ? provider.assetName : null;
    }

    expect(await assetNameFor('Chickpea'), 'assets/crops/chickpea.webp');
    expect(await assetNameFor('Bengal gram'), 'assets/crops/chickpea.webp');
    expect(await assetNameFor('Chana'), 'assets/crops/chickpea.webp');
    expect(await assetNameFor('Coriander'), 'assets/crops/coriander.webp');
    expect(await assetNameFor('Cilantro'), 'assets/crops/coriander.webp');
    expect(await assetNameFor('Dhania'), 'assets/crops/coriander.webp');
    expect(await assetNameFor('Sunflower'), 'assets/crops/sunflower.webp');
    expect(await assetNameFor('Surajmukhi'), 'assets/crops/sunflower.webp');
    expect(await assetNameFor('Blackgram'), 'assets/crops/blackgram.webp');
    expect(await assetNameFor('Black Gram'), 'assets/crops/blackgram.webp');
    expect(await assetNameFor('Urad'), 'assets/crops/blackgram.webp');
    expect(await assetNameFor('Wheat'), 'assets/crops/wheat.webp');
    expect(await assetNameFor('Rice'), 'assets/crops/rice.webp');
    expect(await assetNameFor('Paddy'), 'assets/crops/rice.webp');
    expect(await assetNameFor('Maize'), 'assets/crops/maize.webp');
    expect(await assetNameFor('Corn'), 'assets/crops/maize.webp');
    expect(await assetNameFor('Groundnut'), 'assets/crops/groundnut.webp');
    expect(await assetNameFor('Peanut'), 'assets/crops/groundnut.webp');
    expect(await assetNameFor('Sugarcane'), 'assets/crops/sugarcane.webp');
    expect(await assetNameFor('Sugar cane'), 'assets/crops/sugarcane.webp');
    expect(await assetNameFor('Tomato'), 'assets/crops/tomato.webp');
    expect(await assetNameFor('Cotton'), 'assets/crops/cotton.webp');
    expect(await assetNameFor('Banana'), 'assets/crops/banana.webp');
    expect(await assetNameFor('Chili'), 'assets/crops/chili.webp');
    expect(await assetNameFor('Chilli'), 'assets/crops/chili.webp');
    expect(await assetNameFor('Unknown Crop'), 'assets/crops/generic.webp');
  });

  testWidgets('the bottom action bar is visible and tappable over a scrollable body', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    // The bar is a real Scaffold bottomNavigationBar: it stays on screen.
    final manualButton = find.byKey(
      const Key('crop_recommendation_manual_button'),
    );
    final continueButton = find.byKey(
      const Key('crop_recommendation_continue_button'),
    );

    expect(tester.getRect(manualButton).bottom, lessThan(1100));
    expect(tester.getRect(continueButton).bottom, lessThan(1100));

    // The scrollable body is not covering the bar: scrolling the list does
    // not change the bar position.
    final barTopBefore = tester.getTopLeft(manualButton).dy;

    await tester.drag(
      find.byKey(const Key('recommended_crops_scroll')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(manualButton).dy, barTopBefore);

    // Both buttons are hit-testable at the bottom of the screen.
    await tester.tap(manualButton);
    await tester.pumpAndSettle();

    expect(find.byType(CropCreateScreen), findsOneWidget);

    await systemBack(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
    await tester.pump();

    await tester.tap(continueButton);
    await tester.pumpAndSettle();

    expect(find.byType(CropSeasonDetailsScreen), findsOneWidget);
  });

  testWidgets('action bar works with Android bottom navigation insets', (
    tester,
  ) async {
    setPhoneSize(tester);

    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(() => tester.view.resetViewPadding());

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    await tester.tap(
      find.byKey(const Key('crop_recommendation_manual_button')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CropCreateScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text scales keep both labels readable and unclipped', (
    tester,
  ) async {
    for (final scale in [1.0, 1.3, 1.5]) {
      setPhoneSize(tester, size: const Size(360, 900));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final repository = FakeCropRepository(
        recommendations: {'farm-1': recommendationFor('farm-1')},
      );

      await loadAndPump(tester, repository: repository);

      await tester.tap(find.byKey(const Key('crop_recommendation_card_0')));
      await tester.pump();

      final continueButton = find.byKey(
        const Key('crop_recommendation_continue_button'),
      );

      expect(find.text('Enter Crop Manually'), findsOneWidget);
      expect(find.text('Continue with'), findsOneWidget);
      expect(
        find.descendant(of: continueButton, matching: find.text('Rice')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('small screens stack the action buttons without overflow', (
    tester,
  ) async {
    setPhoneSize(tester, size: const Size(320, 568));

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('crop_recommendation_manual_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('crop_recommendation_continue_button')),
      findsOneWidget,
    );
    expect(find.text('Select a crop'), findsOneWidget);
  });

  testWidgets('renders at 412 dp without overflow', (tester) async {
    setPhoneSize(tester, size: const Size(412, 900));

    final repository = FakeCropRepository(
      recommendations: {'farm-1': recommendationFor('farm-1')},
    );

    await loadAndPump(tester, repository: repository);

    expect(tester.takeException(), isNull);
    expect(find.text('Rice'), findsOneWidget);
    expect(find.text('Select a crop'), findsOneWidget);
  });
}
