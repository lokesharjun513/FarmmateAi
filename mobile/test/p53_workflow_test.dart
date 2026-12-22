import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';

import 'fake_task_services.dart';
import 'home_dashboard_test.dart' as home;

class _Schedule extends FakeTaskRepository {
  int confirmations = 0;

  @override
  Future<AIProposalModel> proposeAiSchedule(
    String cropId, {
    String? triggerActivityId,
    String? observation,
  }) async => AIProposalModel.fromJson({
    'crop_season_id': cropId,
    'base_revision': 9,
    'changes': [
      for (final id in ['change', 'blocked', 'unchanged'])
        {
          'activity_id': id,
          'applicable': id != 'blocked',
          'changed': id != 'unchanged',
          'proposed_date': '2026-12-25',
        },
    ],
  });

  @override
  Future<ScheduleMutationResultModel> confirmAiSchedule(
    String cropId, {
    required List<ScheduleChangeInput> changes,
    required int baseRevision,
    required String operationId,
    String? rationale,
  }) async {
    confirmations++;
    expect(operationId, isNotEmpty);
    expect(baseRevision, 9);
    expect(changes.single.activityId, 'change');
    expect(changes.single.scheduledDate, DateTime(2026, 12, 25));
    return ScheduleMutationResultModel(
      cropSeasonId: cropId,
      scheduleRevision: 10,
    );
  }
}

void main() {
  test(
    'only confirmation invalidates Home and submits applicable dates',
    () async {
      final repo = _Schedule();
      var changes = 0;
      final tasks = TaskProvider(
        repository: repo,
        offlineStore: FakeTaskOfflineStore(),
        onScheduleChanged: () => changes++,
      );
      addTearDown(tasks.dispose);
      await tasks.bindAccount('fixture');
      final preview = await tasks.proposeAiSchedule('crop-1');
      expect(repo.confirmations, 0);
      expect(changes, 0);
      expect(await tasks.confirmAiSchedule(preview!), isTrue);
      expect(repo.confirmations, 1);
      expect(changes, 1);
      expect(tasks.aiProposal, isNull);
    },
  );

  test('skip stays optimistic while paused and syncs once on resume', () async {
    final repo = FakeTaskRepository();
    final tasks = TaskProvider(
      repository: repo,
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(tasks.dispose);
    await tasks.bindAccount('fixture');
    await tasks.loadFarm('farm-1');
    tasks.setForeground(false);
    await tasks.skipActivity(activityFixture(), reason: TaskSkipReason.other);
    expect(tasks.timeline!.activities.single.isSkipped, isTrue);
    expect(repo.skipCalls, 0);
    tasks.setForeground(true);
    tasks.setForeground(true);
    await Future<void>.delayed(Duration.zero);
    expect(repo.skipCalls, 1);
    expect(tasks.pendingCount, 0);
  });

  for (final lang in ['en', 'te', 'hi']) {
    testWidgets('Home $lang with system dark and larger text', (tester) async {
      home.setPhoneSize(tester, size: const Size(390, 844));
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final provider = home.providerFor(home.testDashboard());
      await provider.loadDashboard();
      await tester.pumpWidget(
        home.buildHomeApp(
          provider: provider,
          locale: Locale(lang),
          textScale: 1.25,
          theme: FarmMateTheme.light,
          darkTheme: FarmMateTheme.dark,
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(
        find.byKey(const Key('home_dashboard_scroll')),
      );
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(Localizations.localeOf(context).languageCode, lang);
      expect(find.byKey(const Key('home_weather_carousel')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
