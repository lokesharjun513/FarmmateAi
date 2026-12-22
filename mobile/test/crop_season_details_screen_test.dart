import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_plan_models.dart';
import 'package:mobile/features/crops/data/models/crop_recommendation_model.dart';
import 'package:mobile/features/crops/data/models/crop_season_create_input.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/crop_season_details_screen.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:provider/provider.dart';

class FakeFarmRepository extends FarmRepository {
  FakeFarmRepository(this.farms);

  final List<FarmModel> farms;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async =>
      List<FarmModel>.of(farms);
}

class FakeCropRepository extends CropRepository {
  Object? createError;

  int createCalls = 0;
  Completer<void>? createGate;

  CropSeasonCreateInput? lastInput;

  @override
  Future<List<CropSeasonModel>> getCropSeasons(
    String farmId, {
    bool forceRefresh = false,
  }) async => const [];

  @override
  Future<CropSeasonModel> createCropSeason({
    required String farmId,
    required CropSeasonCreateInput input,
  }) async {
    createCalls += 1;
    lastInput = input;

    final gate = createGate;

    if (gate != null) {
      await gate.future;
    }

    if (createError != null) {
      throw createError!;
    }

    return CropSeasonModel(
      id: 'crop-1',
      farmId: farmId,
      cropName: input.cropName.trim(),
      cropVariety: input.cropVariety,
      season: input.season,
      year: input.year,
      sowingDate: input.sowingDate,
      expectedHarvestDate: input.expectedHarvestDate,
      harvestedDate: null,
      landArea: input.landArea,
      landUnit: input.landUnit,
      status: CropSeasonStatus.planned,
      isActive: false,
      notes: input.notes,
      cancellationReason: null,
    );
  }

  @override
  Future<CropPlanSummary> generateCropPlan({
    required String cropSeasonId,
    required String state,
    required String district,
    required String village,
    String? soilType,
  }) async {
    return CropPlanSummary(
      cropSeasonId: cropSeasonId,
      cropName: 'Rice',
      cropVariety: null,
      season: FarmingSeason.kharif,
      estimatedDurationDays: 100,
      stagesCreated: 1,
      activitiesCreated: 0,
    );
  }

  @override
  Future<List<CropStageModel>> getCropStages(
    String cropSeasonId, {
    bool forceRefresh = false,
  }) async {
    return [
      CropStageModel(
        id: 'stage-1',
        cropSeasonId: cropSeasonId,
        name: 'Land preparation',
        description: 'Prepare the field before sowing.',
        stageOrder: 1,
        startDay: 1,
        endDay: 10,
        status: CropStageStatus.pending,
        startedAt: null,
        completedAt: null,
      ),
    ];
  }

  @override
  Future<List<CropActivityModel>> getCropActivities(String cropSeasonId) async {
    return const [];
  }
}

FarmModel testFarm() {
  return const FarmModel(
    id: 'farm-1',
    farmerId: 'farmer-1',
    farmName: 'North Field',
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

RecommendedCropModel testRecommendation({
  String name = 'Rice',
  String? season = 'Rabi',
  int confidence = 95,
}) {
  return RecommendedCropModel(
    cropName: name,
    confidence: confidence,
    season: season,
    reason: 'Suitable for the current season and water conditions.',
  );
}

CropProvider buildProvider(FakeCropRepository repository) {
  final provider = CropProvider(
    repository: repository,
    farmRepository: FakeFarmRepository([testFarm()]),
  );

  addTearDown(provider.dispose);

  return provider;
}

Widget buildScreen(
  CropProvider provider, {
  RecommendedCropModel? recommendation,
  DateTime? sowingDate,
}) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: CropSeasonDetailsScreen(
        farm: testFarm(),
        recommendation: recommendation ?? testRecommendation(),
        sowingDate: sowingDate ?? DateTime(2026, 12, 6),
        provider: provider,
      ),
    ),
  );
}

Future<void> tapSubmit(WidgetTester tester) async {
  final button = find.byKey(const Key('crop_details_submit_button'));

  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> pickDay(WidgetTester tester, String day) async {
  await tester.pumpAndSettle();
  await tester.tap(find.text(day).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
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

void main() {
  testWidgets('renders the summary card with the selected recommendation', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(
      buildScreen(
        provider,
        recommendation: testRecommendation(name: 'Chickpea', season: 'Rabi'),
        sowingDate: DateTime(2026, 12, 6),
      ),
    );

    expect(find.text('Crop Season Details'), findsOneWidget);
    expect(find.text('Review and edit your crop plan'), findsOneWidget);
    expect(
      find.byKey(const Key('crop_details_selected_crop_card')),
      findsOneWidget,
    );
    expect(find.text('Chickpea'), findsOneWidget);
    expect(find.text('Rabi 2026'), findsOneWidget);
    expect(find.text('Recommended for your farm'), findsOneWidget);

    // Farm area prefills the land field.
    final landAreaField = tester.widget<TextFormField>(
      find.byKey(const Key('crop_details_land_area_field')),
    );

    expect(landAreaField.controller?.text, '2.5');
  });

  testWidgets('Rabi on 6 Dec 2026 is preserved and shows no mismatch warning', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(
      buildScreen(
        provider,
        recommendation: testRecommendation(season: 'Rabi'),
        sowingDate: DateTime(2026, 12, 6),
      ),
    );

    final seasonField = tester.widget<DropdownButtonFormField<FarmingSeason>>(
      find.byKey(const Key('crop_details_season_field')),
    );

    expect(seasonField.initialValue, FarmingSeason.rabi);
    expect(
      find.byKey(const Key('crop_details_season_mismatch_warning')),
      findsNothing,
    );
    expect(find.text('6 Dec 2026'), findsOneWidget);
  });

  testWidgets('a date-derived season conflict shows a warning but keeps the recommendation', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    // Rabi is recommended but the sowing date is August → Kharif typical.
    await tester.pumpWidget(
      buildScreen(
        provider,
        recommendation: testRecommendation(season: 'Rabi'),
        sowingDate: DateTime(2026, 8, 15),
      ),
    );

    expect(
      find.byKey(const Key('crop_details_season_mismatch_warning')),
      findsOneWidget,
    );
    expect(find.textContaining('Kharif is typical for this date'), findsOneWidget);
    expect(find.textContaining('Keep Rabi'), findsOneWidget);

    final seasonField = tester.widget<DropdownButtonFormField<FarmingSeason>>(
      find.byKey(const Key('crop_details_season_field')),
    );

    expect(seasonField.initialValue, FarmingSeason.rabi);
  });

  testWidgets('moving sowing past the expected harvest clears the harvest date', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));

    // Set an expected harvest on the 20th of the current sowing month.
    await tester.tap(
      find.byKey(const Key('crop_details_expected_harvest_row')),
    );
    await pickDay(tester, '20');

    expect(find.text('20 Dec 2026'), findsOneWidget);

    // Move sowing to the 25th — after the harvest date.
    await tester.tap(
      find.byKey(const Key('crop_details_sowing_date_row')),
    );
    await pickDay(tester, '25');

    expect(find.text('25 Dec 2026'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
  });

  testWidgets('land area above the farm area is rejected', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));

    await tester.enterText(
      find.byKey(const Key('crop_details_land_area_field')),
      '3',
    );
    await tester.pump();

    await tapSubmit(tester);

    expect(
      find.text('This is more than the farm area of 2.5 Acres'),
      findsOneWidget,
    );
    expect(repository.createCalls, 0);
  });

  testWidgets('non-positive or empty land area is rejected', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));

    await tester.enterText(
      find.byKey(const Key('crop_details_land_area_field')),
      '0',
    );
    await tester.pump();
    await tapSubmit(tester);

    expect(find.text('Enter a land area greater than 0'), findsOneWidget);
    expect(repository.createCalls, 0);
  });

  testWidgets('notes field shows a live character counter', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));

    expect(find.text('0/1000'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('crop_details_notes_field')),
      'Keep soil moist for the first two weeks.',
    );
    await tester.pump();

    expect(find.text('40/1000'), findsOneWidget);
  });

  testWidgets('duplicate submit taps create only one crop', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository()..createGate = Completer<void>();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));

    final button = find.byKey(const Key('crop_details_submit_button'));

    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.tap(button, warnIfMissed: false);
    await tester.pump();

    expect(repository.createCalls, 1);

    repository.createGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('successful creation navigates to Screen 06 with the right input', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(
      buildScreen(
        provider,
        recommendation: testRecommendation(name: 'Rice', season: 'Rabi'),
        sowingDate: DateTime(2026, 12, 6),
      ),
    );

    await tapSubmit(tester);

    // Screen 06 is showing and the plan completes.
    expect(find.byKey(const Key('crop_plan_scroll')), findsOneWidget);

    expect(repository.createCalls, 1);
    expect(repository.lastInput?.cropName, 'Rice');
    expect(repository.lastInput?.season, FarmingSeason.rabi);
    expect(repository.lastInput?.year, 2026);
    expect(repository.lastInput?.sowingDate, DateTime(2026, 12, 6));
    expect(repository.lastInput?.landArea, 2.5);
    expect(repository.lastInput?.landUnit, 'Acres');
  });

  testWidgets('small screens render without overflow', (tester) async {
    setPhoneSize(tester, size: const Size(320, 568));

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('crop_details_scroll')), findsOneWidget);
  });
}
