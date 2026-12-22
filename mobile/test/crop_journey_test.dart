import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/crops/data/models/crop_journey_summary.dart';
import 'package:mobile/features/crops/data/models/crop_plan_models.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/crop_detail_screen.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/presentation/screens/activity_details_screen.dart';
import 'package:provider/provider.dart';

import 'crop_detail_screen_test.dart' as fixtures;
import 'fake_task_services.dart';

CropActivityModel activity(String id, String status) =>
    CropActivityModel.fromJson({
      'id': id,
      'crop_season_id': 'crop-1',
      'stage_id': 'stage-1',
      'title': id,
      'activity_type': 'IRRIGATION',
      'scheduled_date': '2026-06-12',
      'completed_date': status == 'COMPLETED' ? '2026-06-13' : null,
      'status': status,
      'priority': 'MEDIUM',
      'skip_reason': status == 'SKIPPED' ? 'RAIN_OR_WEATHER' : null,
      'skip_reason_note': status == 'SKIPPED' ? 'Heavy rain' : null,
    });

void main() {
  testWidgets('harvested history opens activity details read-only', (
    tester,
  ) async {
    final provider = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<TaskProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: ActivityDetailsScreen(
            activity: activityFixture(status: TaskActivityStatus.completed),
            readOnly: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mark as completed'), findsNothing);
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Skip'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('journey opens exact existing activity details and returns', (
    tester,
  ) async {
    fixtures.setPhoneSize(tester);
    final cropProvider = fixtures.buildProvider(
      fixtures.FakeCropRepository(
        stages: [fixtures.testStage()],
        activities: [fixtures.testActivity()],
      ),
    );
    final tasks = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(tasks.dispose);
    await tasks.bindAccount('qa');
    await tasks.loadFarm('farm-1');
    await tester.pumpWidget(
      ChangeNotifierProvider<TaskProvider>.value(
        value: tasks,
        child: fixtures.buildApp(cropProvider),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('crop_activity_activity-1'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ActivityDetailsScreen>(find.byType(ActivityDetailsScreen))
          .activity
          .id,
      'activity-1',
    );
    await tester.tap(find.byKey(const Key('activity_details_back')));
    await tester.pumpAndSettle();
    expect(find.byType(CropDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('zero activities have finite zero completion', () {
    final summary = CropJourneySummary([]);
    expect(summary.total, 0);
    expect(summary.remaining, 0);
    expect(summary.percentage, 0);
  });

  test('skipped is resolved but never completed or remaining', () {
    final summary = CropJourneySummary([
      activity('done', 'COMPLETED'),
      activity('skip', 'SKIPPED'),
      activity('pending', 'PENDING'),
      activity('started', 'IN_PROGRESS'),
    ]);
    expect(summary.total, 4);
    expect(summary.completed, 1);
    expect(summary.skipped, 1);
    expect(summary.remaining, 2);
    expect(summary.percentage, 25);
  });

  test('all completed gives exactly 100 percent', () {
    expect(CropJourneySummary([activity('done', 'COMPLETED')]).percentage, 100);
  });

  test('current stage requires authoritative active crop and stage', () {
    final stage = fixtures.testStage();
    expect(
      CropJourneySummary.currentStage(fixtures.testCrop(), [stage]),
      same(stage),
    );
    expect(CropJourneySummary.currentStage(fixtures.testCrop(), []), isNull);
    for (final status in [
      CropSeasonStatus.planned,
      CropSeasonStatus.harvested,
      CropSeasonStatus.cancelled,
    ]) {
      expect(
        CropJourneySummary.currentStage(fixtures.testCrop(status: status), [
          stage,
        ]),
        isNull,
      );
    }
    final completed = CropStageModel.fromJson({
      'id': 'stage-1',
      'crop_season_id': 'crop-1',
      'name': 'Past',
      'stage_order': 1,
      'start_day': 1,
      'end_day': 10,
      'status': 'COMPLETED',
    });
    expect(
      CropJourneySummary.currentStage(fixtures.testCrop(), [completed]),
      isNull,
    );
  });

  test(
    'navigation intent uses exact identifiers and clears across accounts',
    () async {
      final tasks = TaskProvider(
        repository: FakeTaskRepository(),
        offlineStore: FakeTaskOfflineStore(),
      );
      addTearDown(tasks.dispose);
      await tasks.bindAccount('a');
      tasks.openCropTasks(farmId: 'farm-2', cropId: 'same-name-season-9');
      expect(tasks.cropTaskDestination, (
        farmId: 'farm-2',
        cropId: 'same-name-season-9',
      ));
      await tasks.bindAccount('b');
      expect(tasks.cropTaskDestination, isNull);
    },
  );

  for (final locale in ['en', 'te', 'hi']) {
    for (final mode in ThemeMode.values) {
      testWidgets('journey small screen large text $locale ${mode.name}', (
        tester,
      ) async {
        tester.view
          ..physicalSize = const Size(360, 800)
          ..devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final provider = fixtures.buildProvider(
          fixtures.FakeCropRepository(
            stages: [fixtures.testStage()],
            activities: [
              activity('Completed irrigation', 'COMPLETED'),
              activity('Skipped irrigation', 'SKIPPED'),
              activity('Pending irrigation', 'PENDING'),
            ],
          ),
        );
        await tester.pumpWidget(
          ChangeNotifierProvider<CropProvider>.value(
            value: provider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: FarmMateTheme.dark,
              themeMode: mode,
              locale: Locale(locale),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(1.8)),
                child: child!,
              ),
              home: CropDetailScreen(
                farm: fixtures.testFarm(),
                crop: fixtures.testCrop(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(ListView), const Offset(0, -1100));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final overview = find.byKey(const Key('crop_activities_overview'));
        await tester.scrollUntilVisible(
          overview,
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(overview);
        await tester.pumpAndSettle();
        final filter = find.byKey(const Key('journey_filter_completed'));
        await tester.ensureVisible(filter);
        await tester.pumpAndSettle();
        await tester.tap(filter);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: overview,
            matching: find.text('Completed irrigation'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: overview,
            matching: find.text('Pending irrigation'),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
