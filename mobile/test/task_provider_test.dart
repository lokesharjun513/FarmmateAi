import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/notifications/data/models/notification_preferences_model.dart';
import 'package:mobile/features/notifications/services/local_notifications_service.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'fake_task_services.dart';

class _RecordingLocalService implements LocalNotificationsService {
  final List<int> scheduled = [];

  @override
  Future<void> initialize({void Function(String? payload)? onTap}) async {}

  @override
  Future<LocalPermissionStatus> requestPermission() async =>
      LocalPermissionStatus.granted;

  @override
  Future<LocalPermissionStatus> permissionStatus() async =>
      LocalPermissionStatus.granted;

  @override
  Future<void> schedule(LocalReminder reminder) async {
    scheduled.add(reminder.id);
  }

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<Set<int>> pendingIds() async => <int>{};

  @override
  Future<String?> launchPayload() async => null;
}

Future<void> _neverRetry(Duration _) => Completer<void>().future;

TaskProvider _provider(
  FakeTaskRepository repository,
  FakeTaskOfflineStore store, {
  Future<void> Function(Duration)? retryDelay,
}) {
  return TaskProvider(
    repository: repository,
    offlineStore: store,
    retryDelay: retryDelay ?? _neverRetry,
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('bindAccount loads cached overview and queue', () async {
    final store = FakeTaskOfflineStore()
      ..overview = TasksOverviewModel(
        farms: [farmFixture()],
        totals: progressFixture(),
      )
      ..queues['acc-1'] = [
        PendingTaskOperation(
          id: 'op-1',
          kind: PendingOperationKind.reschedule,
          activityId: 'activity-1',
          cropSeasonId: 'crop-1',
          activityTitle: 'Irrigate field',
          createdAt: DateTime(2026, 12, 19),
          scheduledDate: DateTime(2026, 12, 22),
        ),
      ];

    final repository = FakeTaskRepository()
      ..nextError = const TaskApiException('No internet connection.');

    final provider = _provider(repository, store);

    // The queued change cannot reach the server in this test, so it stays
    // queued (the auto-sync attempt fails with a network error).
    await provider.bindAccount('acc-1');
    await _settle();

    expect(provider.overview, isNotNull);
    expect(provider.pendingCount, 1);
    expect(provider.syncState, TaskSyncState.waitingToSync);

    provider.dispose();
  });

  test(
    'offline completion stays queued and is applied optimistically',
    () async {
      final repository = FakeTaskRepository();

      final store = FakeTaskOfflineStore();

      final provider = _provider(repository, store);

      await provider.bindAccount('acc-1');
      await provider.loadFarm('farm-1');

      repository.nextError = const TaskApiException(
        'No internet connection. Changes will wait to sync.',
      );

      await provider.completeActivity(provider.timeline!.activities.first);

      await _settle();

      expect(provider.pendingCount, 1);
      expect(provider.syncState, TaskSyncState.waitingToSync);

      final optimistic = provider.timeline!.activities.first;
      expect(optimistic.status, TaskActivityStatus.completed);
      expect(optimistic.completedDate, isNotNull);

      expect(store.queues['acc-1']?.length, 1);

      provider.dispose();
    },
  );

  test('reconnect syncs each pending operation exactly once', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();

    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException('No internet connection.');

    await provider.completeActivity(provider.timeline!.activities.first);

    await _settle();

    expect(provider.pendingCount, 1);

    repository.nextError = null;

    await provider.retrySync();
    await _settle();

    expect(repository.completeCalls, 1);
    expect(provider.pendingCount, 0);
    expect(provider.syncState, TaskSyncState.synced);
    expect(store.queues['acc-1'], isEmpty);

    // A second sync must not replay the confirmed operation.
    await provider.sync();

    expect(repository.completeCalls, 1);

    provider.dispose();
  });

  test(
    '409 conflict is surfaced and resolved with the server version',
    () async {
      final repository = FakeTaskRepository();
      final store = FakeTaskOfflineStore();

      final provider = _provider(repository, store);

      await provider.bindAccount('acc-1');
      await provider.loadFarm('farm-1');

      repository.nextError = const TaskApiException(
        'Schedule changed on another device.',
        statusCode: 409,
        code: 'schedule_conflict',
      );

      await provider.completeActivity(provider.timeline!.activities.first);

      await _settle();

      expect(provider.syncState, TaskSyncState.conflict);

      final operation = provider.pendingOperations.first;

      await provider.useServerVersion(operation);

      expect(provider.pendingCount, 0);

      provider.dispose();
    },
  );

  test('keepMyChange retries with the latest server revision', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();

    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException(
      'Schedule changed.',
      statusCode: 409,
      code: 'schedule_conflict',
    );

    await provider.completeActivity(provider.timeline!.activities.first);

    await _settle();

    repository.nextError = null;
    repository.schedule = cropScheduleFixture(revision: 7);

    final operation = provider.pendingOperations.first;

    await provider.keepMyChange(operation);
    await _settle();

    expect(provider.pendingCount, 0);
    expect(repository.completeCalls, 1);

    provider.dispose();
  });

  test('accounts are isolated in memory and in the persisted queue', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();

    final provider = _provider(repository, store);

    await provider.bindAccount('acc-a');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException('No internet connection.');

    await provider.completeActivity(provider.timeline!.activities.first);

    await _settle();

    expect(provider.pendingCount, 1);

    await provider.bindAccount('acc-b');

    expect(provider.pendingCount, 0);
    expect(provider.overview, isNull);

    await provider.bindAccount('acc-a');

    expect(provider.pendingCount, 1);

    provider.dispose();
  });

  test('network failure keeps cached overview visible', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore()
      ..overview = TasksOverviewModel(
        farms: [farmFixture()],
        totals: progressFixture(),
      );

    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');

    repository.nextError = const TaskApiException('No internet connection.');

    await provider.loadOverview(forceRefresh: true);

    expect(provider.overview, isNotNull);
    expect(provider.overviewError, isNull);
    expect(provider.syncState, TaskSyncState.offline);

    provider.dispose();
  });

  test('zero-activity overview keeps a null percentage', () async {
    final repository = FakeTaskRepository()
      ..overview = TasksOverviewModel(
        farms: [
          farmFixture(
            progress: progressFixture(
              total: 0,
              completed: 0,
              pending: 0,
              overdue: 0,
              today: 0,
              percentage: null,
              label: 'No activities planned',
            ),
            crops: const [],
          ),
        ],
        totals: progressFixture(
          total: 0,
          completed: 0,
          pending: 0,
          overdue: 0,
          today: 0,
          percentage: null,
          label: 'No activities planned',
        ),
      );

    final provider = _provider(repository, FakeTaskOfflineStore());

    await provider.bindAccount('acc-1');
    await provider.loadOverview();

    expect(provider.overview!.totals.percentage, isNull);
    expect(provider.overview!.farms.first.progress.percentage, isNull);

    provider.dispose();
  });

  test('local reminders wait for preferences before planning', () async {
    tzdata.initializeTimeZones();

    final repository = FakeTaskRepository()
      ..timeline = timelineFixture(
        activities: [
          activityFixture(
            scheduledDate: DateTime.now(),
            reminderHour: 23,
            reminderMinute: 59,
          ),
        ],
      );

    final service = _RecordingLocalService();
    var preferencesLoaded = false;

    final provider = TaskProvider(
      repository: repository,
      offlineStore: FakeTaskOfflineStore(),
      retryDelay: _neverRetry,
      localReminderSync: LocalReminderSync(service: service),
      preferencesReader: () => preferencesLoaded
          ? const NotificationPreferencesModel(quietHoursEnabled: false)
          : null,
      preferencesLoader: () async {
        preferencesLoaded = true;
      },
    );

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');
    await _settle();

    expect(preferencesLoaded, isTrue);
    expect(service.scheduled, isNotEmpty);

    provider.dispose();
  });
}
