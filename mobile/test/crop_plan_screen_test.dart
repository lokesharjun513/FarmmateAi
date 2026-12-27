import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_plan_models.dart';
import 'package:mobile/features/crops/data/models/crop_season_create_input.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/crop_creation_outcome.dart';
import 'package:mobile/features/crops/presentation/screens/crop_plan_screen.dart';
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
  Object? planError;
  Object? stagesError;

  int createCalls = 0;
  int planCalls = 0;
  int stageCalls = 0;
  int activityCalls = 0;

  Completer<void>? planGate;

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
    planCalls += 1;

    final gate = planGate;

    if (gate != null) {
      await gate.future;
    }

    if (planError != null) {
      throw planError!;
    }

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
    stageCalls += 1;

    if (stagesError != null) {
      throw stagesError!;
    }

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

CropSeasonModel testCrop({String name = 'Rice'}) {
  return CropSeasonModel(
    id: 'crop-1',
    farmId: 'farm-1',
    cropName: name,
    cropVariety: null,
    season: FarmingSeason.rabi,
    year: 2026,
    sowingDate: DateTime(2026, 12, 6),
    expectedHarvestDate: null,
    harvestedDate: null,
    landArea: 2.5,
    landUnit: 'Acres',
    status: CropSeasonStatus.planned,
    isActive: false,
    notes: null,
    cancellationReason: null,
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

Widget buildScreen(CropProvider provider, {bool startWithGeneration = true}) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: CropPlanScreen(
        farm: testFarm(),
        crop: testCrop(),
        provider: provider,
        startWithGeneration: startWithGeneration,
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

void main() {
  testWidgets(
    'running state shows an indeterminate ring, no percentage, and a disabled continue',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository()..planGate = Completer<void>();
      final provider = buildProvider(repository);

      await tester.pumpWidget(buildScreen(provider));
      await tester.pump();
      await tester.pump();

      // Post-frame run has started and is gated on the generate future.
      expect(find.text('Creating your crop plan'), findsOneWidget);
      expect(find.textContaining('has been added'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // No fabricated percentage anywhere on the screen.
      expect(find.textContaining('%'), findsNothing);

      final continueButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('crop_plan_continue_button')),
      );

      expect(continueButton.onPressed, isNull);
      expect(find.text('Preparing your plan...'), findsOneWidget);
      expect(
        find.byKey(const Key('crop_plan_regenerate_button')),
        findsNothing,
      );

      repository.planGate!.complete();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('successful generation marks the plan ready with green checks', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));
    await tester.pumpAndSettle();

    expect(find.text('Your crop plan is ready'), findsOneWidget);
    expect(find.text('Generation complete'), findsOneWidget);
    expect(find.byKey(const Key('crop_plan_status_card')), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(5));
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final continueButton = tester.widget<ElevatedButton>(
      find.byKey(const Key('crop_plan_continue_button')),
    );

    expect(continueButton.onPressed, isNotNull);
    expect(find.text('Continue to Crops'), findsOneWidget);
    expect(repository.planCalls, 1);
    expect(repository.stageCalls, 1);
  });

  testWidgets(
    'retry recovers a saved plan after losing the generation response',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository()
        ..planError = Exception('Plan generation failed.');
      final provider = buildProvider(repository);

      await tester.pumpWidget(buildScreen(provider));
      await tester.pumpAndSettle();

      expect(find.text('Your crop has been saved'), findsOneWidget);
      expect(find.text('Plan generation failed.'), findsOneWidget);
      expect(
        find.textContaining("We couldn't prepare the crop plan right now"),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('crop_plan_regenerate_button')),
        findsOneWidget,
      );

      // The continue action is available even after a failed generation.
      final continueButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('crop_plan_continue_button')),
      );

      expect(continueButton.onPressed, isNotNull);

      repository.planError = null;

      await tester.tap(find.byKey(const Key('crop_plan_regenerate_button')));
      await tester.pumpAndSettle();

      expect(find.text('Your crop plan is ready'), findsOneWidget);
      expect(repository.createCalls, 0);
      expect(repository.planCalls, 1);
      // The server already has the plan even though the generation response failed.
      expect(repository.stageCalls, 1);
    },
  );

  testWidgets('regenerate after a load failure reuses the existing plan', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository()
      ..stagesError = Exception('Unable to load the crop plan.');
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('crop_plan_regenerate_button')),
      findsOneWidget,
    );
    expect(repository.planCalls, 1);
    expect(repository.stageCalls, 1);

    repository.stagesError = null;

    await tester.tap(find.byKey(const Key('crop_plan_regenerate_button')));
    await tester.pumpAndSettle();

    expect(find.text('Your crop plan is ready'), findsOneWidget);
    // The plan was already generated: only the load is retried.
    expect(repository.planCalls, 1);
    expect(repository.stageCalls, 2);
  });

  testWidgets(
    'startWithGeneration=false shows an existing ready plan without new calls',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository();
      final provider = buildProvider(repository);

      await provider.generateCropPlan(crop: testCrop(), farm: testFarm());
      await provider.loadCropPlan('crop-1');

      await tester.pumpWidget(
        buildScreen(provider, startWithGeneration: false),
      );

      expect(find.text('Your crop plan is ready'), findsOneWidget);
      expect(repository.planCalls, 1);
      expect(repository.stageCalls, 1);
    },
  );

  testWidgets(
    'startWithGeneration=false without a plan lands in the failed state',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeCropRepository();
      final provider = buildProvider(repository);

      await tester.pumpWidget(
        buildScreen(provider, startWithGeneration: false),
      );

      expect(find.text('Your crop has been saved'), findsOneWidget);
      expect(
        find.byKey(const Key('crop_plan_regenerate_button')),
        findsOneWidget,
      );
    },
  );

  testWidgets('back after ready pops planReady', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);
    CropCreationOutcome? outcome;

    await tester.pumpWidget(
      ChangeNotifierProvider<CropProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open_plan'),
                  onPressed: () async {
                    outcome = await Navigator.of(context)
                        .push<CropCreationOutcome>(
                          MaterialPageRoute(
                            builder: (_) => CropPlanScreen(
                              farm: testFarm(),
                              crop: testCrop(),
                              provider: provider,
                            ),
                          ),
                        );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_plan')));
    await tester.pumpAndSettle();

    expect(find.text('Your crop plan is ready'), findsOneWidget);

    await systemBack(tester);

    expect(outcome, CropCreationOutcome.planReady);
  });

  testWidgets('back after failure pops planFailed', (tester) async {
    setPhoneSize(tester);

    final repository = FakeCropRepository()
      ..planError = Exception('Plan generation failed.');
    final provider = buildProvider(repository);
    CropCreationOutcome? outcome;

    await tester.pumpWidget(
      ChangeNotifierProvider<CropProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const Key('open_plan'),
                  onPressed: () async {
                    outcome = await Navigator.of(context)
                        .push<CropCreationOutcome>(
                          MaterialPageRoute(
                            builder: (_) => CropPlanScreen(
                              farm: testFarm(),
                              crop: testCrop(),
                              provider: provider,
                            ),
                          ),
                        );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_plan')));
    await tester.pumpAndSettle();

    expect(find.text('Your crop has been saved'), findsOneWidget);

    await systemBack(tester);

    expect(outcome, CropCreationOutcome.planFailed);
  });

  testWidgets('small screens render without overflow', (tester) async {
    setPhoneSize(tester, size: const Size(320, 568));

    final repository = FakeCropRepository();
    final provider = buildProvider(repository);

    await tester.pumpWidget(buildScreen(provider));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
