import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/presentation/screens/activity_details_screen.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';

import 'fake_task_services.dart';

class _UnavailableQueue extends TaskProvider {
  _UnavailableQueue()
    : super(
        repository: FakeTaskRepository(),
        offlineStore: FakeTaskOfflineStore(),
      );

  int attempts = 0;

  @override
  Future<bool> completeActivity(
    FarmActivityItemModel activity, {
    DateTime? completedDate,
  }) async {
    attempts++;
    throw Exception('Device storage unavailable');
  }
}

class _RevisionRepository extends FakeTaskRepository {
  int? reminderExpectedRevision;
  int? rescheduleExpectedRevision;
  DateTime? rescheduledDate;

  @override
  Future<ScheduleMutationResultModel> setActivityReminderTime({
    required String activityId,
    required int hour,
    required int minute,
    int? expectedRevision,
    String? operationId,
  }) async {
    reminderExpectedRevision = expectedRevision;
    timeline = timelineFixture(
      activities: [
        activityFixture(
          id: 'activity-1',
          revision: 2,
          reminderHour: hour,
          reminderMinute: minute,
        ),
      ],
    );
    return const ScheduleMutationResultModel(
      cropSeasonId: 'crop-1',
      scheduleRevision: 2,
    );
  }

  @override
  Future<ScheduleMutationResultModel> rescheduleActivity({
    required String activityId,
    required DateTime scheduledDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    rescheduleExpectedRevision = expectedRevision;
    rescheduledDate = scheduledDate;
    return const ScheduleMutationResultModel(
      cropSeasonId: 'crop-1',
      scheduleRevision: 3,
    );
  }
}

Widget _wrap(TaskProvider provider, FarmActivityItemModel activity) {
  return ChangeNotifierProvider<TaskProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: ActivityDetailsScreen(activity: activity),
    ),
  );
}

void main() {
  testWidgets(
    'rapid completion opens one picker and storage failure allows retry',
    (tester) async {
      tester.view
        ..physicalSize = const Size(800, 1200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final provider = _UnavailableQueue();
      addTearDown(provider.dispose);
      await tester.pumpWidget(_wrap(provider, activityFixture()));
      await tester.pumpAndSettle();
      final complete = find.text('Mark as completed');
      await tester.tap(complete);
      await tester.tap(complete);
      await tester.pumpAndSettle();
      final confirm = find.byKey(const Key('date_picker_confirm'));
      expect(confirm, findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(provider.attempts, 1);
      expect(find.text('Unable to update this activity.'), findsOneWidget);
      expect(confirm, findsNothing);
      await tester.tap(complete);
      await tester.pumpAndSettle();
      expect(confirm, findsOneWidget);
    },
  );

  testWidgets(
    'a reminder update refreshes the revision used by the next reschedule',
    (tester) async {
      tester.view
        ..physicalSize = const Size(800, 1200)
        ..devicePixelRatio = 1;
      addTearDown(() {
        tester.view
          ..resetPhysicalSize()
          ..resetDevicePixelRatio();
      });

      final repository = _RevisionRepository()
        ..timeline = timelineFixture(
          activities: [activityFixture(id: 'activity-1', revision: 1)],
        );
      final provider = TaskProvider(
        repository: repository,
        offlineStore: FakeTaskOfflineStore(),
      );
      addTearDown(provider.dispose);

      await provider.bindAccount('acc-1');
      await provider.loadFarm('farm-1');

      final opened = provider.timeline!.activities.first;
      expect(opened.cropScheduleRevision, 1);

      await tester.pumpWidget(_wrap(provider, opened));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reminder time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(repository.reminderExpectedRevision, 1);

      await tester.tap(find.text('Reschedule'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('20'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('date_picker_confirm')));
      await tester.pumpAndSettle();

      expect(repository.rescheduleExpectedRevision, 2);
      expect(repository.rescheduledDate?.day, 20);
      expect(find.text('Manage remaining activities'), findsOneWidget);
    },
  );
}
