import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/features/notifications/data/models/notification_preferences_model.dart';
import 'package:mobile/features/notifications/services/local_notifications_service.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'fake_task_services.dart';

Future<void> _neverRetry(Duration _) => Completer<void>().future;

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _RecordingLocalService implements LocalNotificationsService {
  final Map<int, LocalReminder> scheduled = {};
  final List<int> cancelled = [];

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
    scheduled[reminder.id] = reminder;
  }

  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelled.addAll(scheduled.keys);
    scheduled.clear();
  }

  @override
  Future<Set<int>> pendingIds() async => <int>{};

  @override
  Future<String?> launchPayload() async => null;
}

class _SlowOverviewRepository extends FakeTaskRepository {
  Completer<TasksOverviewModel>? overviewCompleter;

  @override
  Future<TasksOverviewModel> getOverview() {
    final completer = overviewCompleter;
    if (completer != null) return completer.future;
    return super.getOverview();
  }
}

TaskProvider _provider(
  FakeTaskRepository repository,
  FakeTaskOfflineStore store, {
  LocalReminderSync? reminders,
  NotificationPreferencesModel? preferences,
}) {
  return TaskProvider(
    repository: repository,
    offlineStore: store,
    retryDelay: _neverRetry,
    localReminderSync: reminders,
    preferencesReader: preferences == null ? null : () => preferences,
  );
}

PendingTaskOperation _operation({String? accountId, String id = 'op-1'}) {
  return PendingTaskOperation(
    id: id,
    kind: PendingOperationKind.complete,
    activityId: 'activity-1',
    cropSeasonId: 'crop-1',
    activityTitle: 'Irrigate field',
    createdAt: DateTime(2026, 12, 20),
    completedDate: DateTime(2026, 12, 20),
    accountId: accountId,
  );
}

void main() {
  setUp(() {
    AuthSession.reset();
  });

  test('a failed preflight never queues or submits a new task edit', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();
    final provider = TaskProvider(
      repository: repository,
      offlineStore: store,
      canStartMutation: () async => false,
    );
    addTearDown(provider.dispose);
    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');
    final activity = provider.timeline!.activities.first;
    expect(await provider.completeActivity(activity), isFalse);
    expect(provider.pendingCount, 0);
    expect(store.queues['acc-1'] ?? [], isEmpty);
    expect(repository.completeCalls, 0);
    expect(provider.timeline!.activities.first.status, activity.status);
  });

  test('new saved operations carry their owning account id', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();
    final provider = _provider(repository, store);
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException('No internet connection.');

    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(store.queues['acc-1']?.single.accountId, 'acc-1');
    expect(store.queues['acc-1']?.single.farmId, 'farm-1');
  });

  test('a foreign account operation is never restored or executed', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation(accountId: 'acc-2')];

    final provider = _provider(repository, store);
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await _settle();

    expect(provider.pendingCount, 0);
    expect(repository.completeCalls, 0);
  });

  test('same-account reauthentication restores the saved queue', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();
    final provider = _provider(repository, store);
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException('No internet connection.');
    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.pendingCount, 1);

    AuthSession.reset();
    await provider.bindAccount('acc-1');
    await _settle();

    expect(provider.pendingCount, 1);
    expect(provider.pendingOperations.single.accountId, 'acc-1');
  });

  test('switching accounts cannot display the other account queue', () async {
    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore();
    final provider = _provider(repository, store);
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');
    repository.nextError = const TaskApiException('No internet connection.');
    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.pendingCount, 1);

    AuthSession.reset();
    await provider.bindAccount('acc-2');
    await _settle();

    expect(provider.pendingCount, 0);
    expect(provider.pendingOperationForActivity('activity-1'), isNull);
    // The original account's saved work was not deleted.
    expect(store.queues['acc-1'], isNotEmpty);
  });

  test(
    'a late previous-account response cannot update the new account',
    () async {
      final repository = _SlowOverviewRepository();
      final store = FakeTaskOfflineStore();
      final provider = _provider(repository, store);
      addTearDown(provider.dispose);

      await provider.bindAccount('acc-1');

      final response = Completer<TasksOverviewModel>();
      repository.overviewCompleter = response;

      final loading = provider.loadOverview();

      AuthSession.reset();
      await provider.bindAccount('acc-2');

      response.complete(
        TasksOverviewModel(farms: [farmFixture()], totals: progressFixture()),
      );
      repository.overviewCompleter = null;

      await loading;
      await _settle();

      expect(provider.overview, isNull);
    },
  );

  test('manual retry respects the server Retry-After window', () async {
    final repository = FakeTaskRepository();
    final provider = _provider(repository, FakeTaskOfflineStore());
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException(
      'Too many requests.',
      statusCode: 429,
      retryAfter: Duration(minutes: 5),
    );

    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.retryBlockedUntil, isNotNull);
    expect(provider.canRetrySync, isFalse);

    await provider.retrySync();
    await _settle();

    expect(repository.completeCalls, 0);
    expect(provider.pendingCount, 1);
  });

  test('auth expiry pauses the queue and reconnect cannot bypass it', () async {
    final repository = FakeTaskRepository();
    final provider = _provider(repository, FakeTaskOfflineStore());
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException(
      'Session expired.',
      statusCode: 401,
    );

    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.pendingAuthCount, 1);
    expect(provider.isAuthPaused, isTrue);

    repository.nextError = null;
    await provider.onConnectivityRestored();
    await _settle();

    expect(repository.completeCalls, 0);
    expect(provider.pendingCount, 1);
  });

  test('connectivity restoration resumes an eligible retry', () async {
    final repository = FakeTaskRepository();
    final provider = _provider(repository, FakeTaskOfflineStore());
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException('No internet connection.');
    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.pendingCount, 1);

    repository.nextError = null;
    await provider.onConnectivityRestored();
    await _settle();

    expect(repository.completeCalls, 1);
    expect(provider.pendingCount, 0);
  });

  test('optimistic completion is marked until the server confirms', () async {
    final repository = FakeTaskRepository();
    final provider = _provider(repository, FakeTaskOfflineStore());
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException('No internet connection.');
    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.pendingOperationForActivity('activity-1'), isNotNull);
    expect(
      provider.timeline!.activities.first.status,
      TaskActivityStatus.completed,
    );

    repository.nextError = null;
    await provider.retrySync();
    await _settle();

    expect(provider.pendingOperationForActivity('activity-1'), isNull);
  });

  test('a conflict is not retried blindly', () async {
    final repository = FakeTaskRepository();
    final provider = _provider(repository, FakeTaskOfflineStore());
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.nextError = const TaskApiException(
      'Schedule changed.',
      statusCode: 409,
      code: 'schedule_conflict',
    );

    await provider.completeActivity(provider.timeline!.activities.first);
    await _settle();

    expect(provider.pendingConflictCount, 1);
    expect(provider.canRetrySync, isFalse);

    await provider.retrySync();
    await _settle();

    expect(repository.completeCalls, 0);
  });

  test(
    'a saved completion reconciles the local reminder without duplicates',
    () async {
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
      final reminders = LocalReminderSync(service: service);

      final provider = _provider(
        repository,
        FakeTaskOfflineStore(),
        reminders: reminders,
        preferences: const NotificationPreferencesModel(
          quietHoursEnabled: false,
        ),
      );
      addTearDown(provider.dispose);

      await provider.bindAccount('acc-1');
      await provider.loadFarm('farm-1');
      await _settle();

      expect(service.scheduled, isNotEmpty);
      final scheduledBefore = service.scheduled.length;

      repository.nextError = const TaskApiException('No internet connection.');
      await provider.completeActivity(provider.timeline!.activities.first);
      await _settle();

      expect(service.scheduled, isEmpty);
      expect(service.cancelled.length, scheduledBefore);
      expect(service.cancelled.toSet().length, scheduledBefore);
    },
  );
}
