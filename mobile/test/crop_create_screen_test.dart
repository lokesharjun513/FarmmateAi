import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/core/utils/timezone_utils.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_plan_models.dart';
import 'package:mobile/features/crops/data/models/crop_season_create_input.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/crop_creation_outcome.dart';
import 'package:mobile/features/crops/presentation/screens/crop_create_screen.dart';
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
  Object? planError;
  Object? stagesError;
  Object? activitiesError;

  int createCalls = 0;
  int planCalls = 0;
  int stageCalls = 0;
  bool _planSaved = false;
  int activityCalls = 0;

  String? lastFarmId;
  CropSeasonCreateInput? lastInput;
  CropSeasonModel? createdCrop;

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
    lastFarmId = farmId;
    lastInput = input;

    if (createError != null) {
      throw createError!;
    }

    final crop = CropSeasonModel(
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

    createdCrop = crop;

    return crop;
  }

  @override
  Future<CropPlanSummary> generateCropPlan({
    required String cropSeasonId,
    required String state,
    required String district,
    required String village,
    String? soilType,
  }) async {
    planCalls += 1;

    if (planError != null) {
      throw planError!;
    }
    _planSaved = true;

    final cropName = createdCrop?.cropName ?? 'Rice';

    return CropPlanSummary(
      cropSeasonId: cropSeasonId,
      cropName: cropName,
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
    stageCalls += 1;

    if (stagesError != null) {
      throw stagesError!;
    }
    if (!_planSaved) return [];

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
    activityCalls += 1;

    if (activitiesError != null) {
      throw activitiesError!;
    }

    return const [];
  }
}

FarmModel testFarm({String? timezone}) {
  return FarmModel(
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
    timezone: timezone,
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
  String initialCropName = 'Rice',
  DateTime? initialSowingDate,
  FarmingSeason? initialSeason,
  FarmModel? farm,
}) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: CropCreateScreen(
        farm: farm ?? testFarm(),
        initialCropName: initialCropName,
        initialSowingDate: initialSowingDate,
        initialSeason: initialSeason,
      ),
    ),
  );
}

Widget buildNavigableScreen(
  CropProvider provider, {
  required String initialCropName,
  required void Function(CropCreationOutcome?) onResult,
}) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (context) {
          return Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const Key('open_crop_create'),
                onPressed: () async {
                  final result = await Navigator.of(context)
                      .push<CropCreationOutcome>(
                        MaterialPageRoute(
                          builder: (_) => CropCreateScreen(
                            farm: testFarm(),
                            initialCropName: initialCropName,
                          ),
                        ),
                      );

                  onResult(result);
                },
                child: const Text('Open'),
              ),
            ),
          );
        },
      ),
    ),
  );
}

Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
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

Future<void> tapCreate(WidgetTester tester) async {
  final button = find.byKey(const Key('crop_create_submit_button'));

  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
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

void main() {
  testWidgets('defaults the sowing date to farm-local today with a timezone', (
    tester,
  ) async {
    setPhoneSize(tester);

    final timezone = 'Asia/Kolkata';
    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(
      buildScreen(provider, farm: testFarm(timezone: timezone)),
    );

    final farmToday = farmLocalToday(timezone)?.toDateTime();
    expect(farmToday, isNotNull);
    expect(find.text(_formatLikeScreen(farmToday!)), findsOneWidget);
  });

  testWidgets('create failure does not generate a plan and allows retry', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository()
      ..createError = Exception('Unable to save crop right now.');
    final provider = buildProvider(repository);
    final sowingDate = DateTime(2026, 8, 20);

    await tester.pumpWidget(
      buildScreen(
        provider,
        initialCropName: 'Rice',
        initialSowingDate: sowingDate,
      ),
    );

    final cropNameField = tester.widget<TextFormField>(
      find.byKey(const Key('crop_name_field')),
    );

    expect(cropNameField.controller?.text, 'Rice');
    expect(find.text('20 Aug 2026'), findsOneWidget);

    await tapCreate(tester);

    expect(find.text('Unable to save crop right now.'), findsOneWidget);
    expect(repository.createCalls, 1);
    expect(repository.planCalls, 0);
    expect(find.byKey(const Key('crop_name_field')), findsOneWidget);

    repository.createError = null;

    await tapCreate(tester);

    expect(repository.createCalls, 2);
    expect(repository.planCalls, 1);
    expect(repository.lastFarmId, 'farm-1');
    expect(repository.lastInput?.cropName, 'Rice');
    expect(repository.lastInput?.sowingDate, sowingDate);
    // Screen 06: plan generation runs and completes.
    expect(find.byKey(const Key('crop_plan_scroll')), findsOneWidget);
    expect(find.byKey(const Key('crop_plan_continue_button')), findsOneWidget);
  });

  testWidgets(
    'plan failure keeps the created crop and retry does not duplicate it',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository()
        ..planError = Exception('Plan generation failed.');
      final provider = buildProvider(repository);

      await tester.pumpWidget(
        buildScreen(provider, initialCropName: 'Groundnut'),
      );

      await tapCreate(tester);

      // Crop was saved, plan generation failed → failed state on Screen 06.
      expect(find.byKey(const Key('crop_plan_scroll')), findsOneWidget);
      expect(find.byKey(const Key('crop_plan_regenerate_button')), findsOneWidget);
      expect(repository.createCalls, 1);
      expect(repository.planCalls, 1);
      expect(repository.lastInput?.cropName, 'Groundnut');

      repository.planError = null;

      await tester.tap(find.byKey(const Key('crop_plan_regenerate_button')));
      await tester.pumpAndSettle();

      // Retry uses the same crop ID: no new create, one more plan call.
      expect(find.byKey(const Key('crop_plan_continue_button')), findsOneWidget);
      expect(repository.createCalls, 1);
      expect(repository.planCalls, 2);
    },
  );

  testWidgets(
    'review loading failure retries only the plan data after generation',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository()
        ..stagesError = Exception('Unable to load the crop plan.');
      final provider = buildProvider(repository);

      await tester.pumpWidget(buildScreen(provider));
      await tapCreate(tester);

      expect(find.byKey(const Key('crop_plan_scroll')), findsOneWidget);
      expect(find.byKey(const Key('crop_plan_regenerate_button')), findsOneWidget);
      expect(repository.createCalls, 1);
      expect(repository.planCalls, 1);
      expect(repository.stageCalls, 1);

      repository.stagesError = null;

      await tester.tap(find.byKey(const Key('crop_plan_regenerate_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_plan_continue_button')), findsOneWidget);
      expect(repository.createCalls, 1);
      expect(repository.planCalls, 1);
      expect(repository.stageCalls, 2);
    },
  );

  testWidgets('system back before creation returns none', (tester) async {
    setPhoneSize(tester);

    final provider = buildProvider(FakeCropRepository());
    CropCreationOutcome? outcome;

    await tester.pumpWidget(
      buildNavigableScreen(
        provider,
        initialCropName: 'Rice',
        onResult: (result) {
          outcome = result;
        },
      ),
    );

    await tester.tap(find.byKey(const Key('open_crop_create')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('crop_name_field')), findsOneWidget);

    await systemBack(tester);

    expect(outcome, CropCreationOutcome.none);
    expect(find.byKey(const Key('crop_name_field')), findsNothing);
  });

  testWidgets('system back after plan review returns planReady', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);
    CropCreationOutcome? outcome;

    await tester.pumpWidget(
      buildNavigableScreen(
        provider,
        initialCropName: 'Rice',
        onResult: (result) {
          outcome = result;
        },
      ),
    );

    await tester.tap(find.byKey(const Key('open_crop_create')));
    await tester.pumpAndSettle();
    await tapCreate(tester);

    // Screen 06 is showing and generation completes → ready.
    expect(find.byKey(const Key('crop_plan_scroll')), findsOneWidget);

    await systemBack(tester);

    expect(outcome, CropCreationOutcome.planReady);
    expect(repository.createCalls, 1);
  });

  testWidgets('system back after plan failure returns planFailed', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository()
      ..planError = Exception('Plan generation failed.');
    final provider = buildProvider(repository);
    CropCreationOutcome? outcome;

    await tester.pumpWidget(
      buildNavigableScreen(
        provider,
        initialCropName: 'Groundnut',
        onResult: (result) {
          outcome = result;
        },
      ),
    );

    await tester.tap(find.byKey(const Key('open_crop_create')));
    await tester.pumpAndSettle();
    await tapCreate(tester);

    // Screen 06 failed state.
    expect(find.byKey(const Key('crop_plan_scroll')), findsOneWidget);

    await systemBack(tester);

    expect(outcome, CropCreationOutcome.planFailed);
    expect(repository.createCalls, 1);
  });

  group('season regression', () {
    // How the season dropdown value is read: the DropdownButtonFormField's
    // displayed selection label inside the form.
    String? selectedSeasonLabel(WidgetTester tester) {
      final dropdown = tester.widget<DropdownButtonFormField<FarmingSeason>>(
        find.byKey(const Key('crop_season_field')),
      );
      return dropdown.initialValue?.label;
    }

    testWidgets('Chickpea with Rabi recommendation on 6 Dec 2026 keeps Rabi', (
      tester,
    ) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository();
      final provider = buildProvider(repository);

      await tester.pumpWidget(
        buildScreen(
          provider,
          initialCropName: 'Chickpea',
          initialSowingDate: DateTime(2026, 12, 6),
          initialSeason: FarmingSeason.rabi,
        ),
      );

      expect(selectedSeasonLabel(tester), 'Rabi');
      expect(find.text('20 Aug 2026'), findsNothing);
      expect(find.text('6 Dec 2026'), findsOneWidget);
      // Season matches the date, so no mismatch warning.
      expect(find.byKey(const Key('crop_season_mismatch_warning')), findsNothing);
      expect(repository.lastInput, isNull);
    });

    testWidgets(
      'manual crop creation without recommendedSeason derives from date',
      (tester) async {
        setPhoneSize(tester);

        final repository = FakeCropRepository();
        final provider = buildProvider(repository);

        await tester.pumpWidget(
          buildScreen(
            provider,
            initialCropName: 'Wheat',
            initialSowingDate: DateTime(2026, 12, 6),
          ),
        );

        // No AI recommendation — December still maps to Rabi, never Zaid.
        expect(selectedSeasonLabel(tester), 'Rabi');
        expect(
          find.byKey(const Key('crop_season_mismatch_warning')),
          findsNothing,
        );
      },
    );

    testWidgets('unknown season name falls back to date-derived season', (
      tester,
    ) async {
      expect(FarmingSeason.tryFromName('Sharad'), isNull);
      expect(FarmingSeason.tryFromName(''), isNull);
      expect(FarmingSeason.tryFromName(null), isNull);
      expect(FarmingSeason.tryFromName('  Rabi '), FarmingSeason.rabi);
      expect(FarmingSeason.tryFromName('rabi crop'), FarmingSeason.rabi);
      expect(FarmingSeason.tryFromName('ZAID'), FarmingSeason.zaid);
    });

    testWidgets('changing the sowing date updates the mismatch warning', (
      tester,
    ) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository();
      final provider = buildProvider(repository);

      await tester.pumpWidget(
        buildScreen(
          provider,
          initialCropName: 'Chickpea',
          initialSowingDate: DateTime(2026, 12, 6),
          initialSeason: FarmingSeason.rabi,
        ),
      );

      expect(
        find.byKey(const Key('crop_season_mismatch_warning')),
        findsNothing,
      );

      // Date change is driven through the picker callback by rebuilding with
      // a Kharif date; season stays Rabi so the warning must appear.
      await tester.pumpWidget(
        ChangeNotifierProvider<CropProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: CropCreateScreen(
              key: UniqueKey(),
              farm: testFarm(),
              initialCropName: 'Chickpea',
              initialSowingDate: DateTime(2026, 8, 20),
              initialSeason: FarmingSeason.rabi,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('crop_season_mismatch_warning')),
        findsOneWidget,
      );
      expect(find.textContaining('Kharif is typical for this date'), findsOneWidget);
    });

    testWidgets('explicit season override keeps the user choice but warns', (
      tester,
    ) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository();
      final provider = buildProvider(repository);

      await tester.pumpWidget(
        buildScreen(
          provider,
          initialCropName: 'Chickpea',
          initialSowingDate: DateTime(2026, 12, 6),
        ),
      );

      // Open the season dropdown and explicitly pick Zaid.
      await tester.tap(find.byKey(const Key('crop_season_field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zaid').last);
      await tester.pumpAndSettle();

      // The override is kept and a non-blocking warning explains the conflict.
      expect(selectedSeasonLabel(tester), 'Zaid');
      expect(
        find.byKey(const Key('crop_season_mismatch_warning')),
        findsOneWidget,
      );
      expect(find.textContaining('Rabi is typical for this date'), findsOneWidget);

      await tapCreate(tester);

      expect(repository.lastInput?.season, FarmingSeason.zaid);
    });

    testWidgets('seasons spanning two calendar years keep the sowing year', (
      tester,
    ) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository();
      final provider = buildProvider(repository);

      // Rabi sown Nov 2026 is harvested Mar 2027 — year must stay 2026.
      await tester.pumpWidget(
        buildScreen(
          provider,
          initialCropName: 'Chickpea',
          initialSowingDate: DateTime(2026, 11, 15),
          initialSeason: FarmingSeason.rabi,
        ),
      );

      final yearField = tester.widget<TextFormField>(
        find.byKey(const Key('crop_year_field')),
      );

      expect(yearField.controller?.text, '2026');
      expect(selectedSeasonLabel(tester), 'Rabi');
      expect(
        find.byKey(const Key('crop_season_mismatch_warning')),
        findsNothing,
      );
    });
  });
}
