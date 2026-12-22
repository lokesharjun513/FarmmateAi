import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/notifications/data/models/notification_preferences_model.dart';
import 'package:mobile/features/notifications/services/local_notifications_service.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'fake_task_services.dart';

class RecordingLocalService implements LocalNotificationsService {
  final List<int> scheduled = [];
  final List<int> cancelled = [];
  int cancelAllCalls = 0;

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
  Future<void> cancel(int id) async {
    cancelled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
  }

  @override
  Future<Set<int>> pendingIds() async => pending.toSet();

  @override
  Future<String?> launchPayload() async => launchPayloadValue;

  final Set<int> pending = {};
  String? launchPayloadValue;
}

String _t(String key, [Map<String, Object?> values = const {}]) => key;

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('LocalReminderPlanner', () {
    test('requires a resolved farm timezone', () {
      final reminders = LocalReminderPlanner.plan(
        activities: [activityFixture()],
        preferences: const NotificationPreferencesModel(),
        farmTimezone: null,
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      );

      expect(reminders, isEmpty);
    });

    test('respects the activity reminders toggle', () {
      final reminders = LocalReminderPlanner.plan(
        activities: [activityFixture()],
        preferences: const NotificationPreferencesModel(
          activityRemindersEnabled: false,
        ),
        farmTimezone: 'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      );

      expect(reminders, isEmpty);
    });

    test('plans advance, today and first overdue reminders', () {
      final activity = activityFixture(scheduledDate: DateTime(2026, 12, 20));

      final reminders = LocalReminderPlanner.plan(
        activities: [activity],
        preferences: const NotificationPreferencesModel(
          quietHoursEnabled: false,
        ),
        farmTimezone: 'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      );

      expect(reminders.length, 3);

      final dates = reminders.map((item) => item.when.toUtc()).toList();

      // 6 AM farm-local == 00:30 UTC.
      expect(dates[0], DateTime.utc(2026, 12, 19, 0, 30));
      expect(dates[1], DateTime.utc(2026, 12, 20, 0, 30));
      expect(dates[2], DateTime.utc(2026, 12, 21, 0, 30));
    });

    test('activity-specific reminder time overrides the default', () {
      final activity = activityFixture(
        scheduledDate: DateTime(2026, 12, 20),
        reminderHour: 9,
        reminderMinute: 15,
      );

      final reminders = LocalReminderPlanner.plan(
        activities: [activity],
        preferences: const NotificationPreferencesModel(
          quietHoursEnabled: false,
        ),
        farmTimezone: 'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      );

      final instants = reminders
          .map((item) => item.when.toUtc().millisecondsSinceEpoch)
          .toList();

      int epoch(int y, int m, int d, int h, int min) =>
          DateTime.utc(y, m, d, h, min).millisecondsSinceEpoch;

      // 09:15 farm-local == 03:45 UTC for advance and today.
      expect(instants, contains(epoch(2026, 12, 19, 3, 45)));
      expect(instants, contains(epoch(2026, 12, 20, 3, 45)));
      // The default 06:00 reminder is not used for this activity.
      expect(instants, isNot(contains(epoch(2026, 12, 20, 0, 30))));
      // Overdue keeps the morning-briefing hour.
      expect(instants, contains(epoch(2026, 12, 21, 0, 30)));
    });

    test('ids are stable across calls', () {
      final activity = activityFixture(scheduledDate: DateTime(2026, 12, 20));

      List<int> ids() => LocalReminderPlanner.plan(
        activities: [activity],
        preferences: const NotificationPreferencesModel(),
        farmTimezone: 'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      ).map((item) => item.id).toList();

      expect(ids(), ids());
    });

    test('quiet hours move delivery to the end of the window', () {
      final activity = activityFixture(scheduledDate: DateTime(2026, 12, 20));

      final reminders = LocalReminderPlanner.plan(
        activities: [activity],
        preferences: const NotificationPreferencesModel(
          quietHoursEnabled: true,
          quietHoursStartHour: 21,
          quietHoursEndHour: 5,
          defaultReminderHour: 22,
          advanceReminderDays: 0,
        ),
        farmTimezone: 'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      );

      // 22:00 farm-local falls in quiet hours -> next day 05:00 local,
      // i.e. 2026-12-20 23:30 UTC for the 2026-12-20 wall date.
      expect(reminders.first.when.toUtc(), DateTime.utc(2026, 12, 20, 23, 30));
    });

    test('excludes resolved activities', () {
      final activity = activityFixture(
        status: TaskActivityStatus.completed,
        completedDate: DateTime(2026, 12, 19),
      );

      final reminders = LocalReminderPlanner.plan(
        activities: [activity],
        preferences: const NotificationPreferencesModel(),
        farmTimezone: 'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 18, 12),
        t: _t,
      );

      expect(reminders, isEmpty);
    });
  });

  group('LocalReminderSync', () {
    test('cancels removed reminders and schedules only new ones', () async {
      final service = RecordingLocalService();
      final sync = LocalReminderSync(service: service);

      LocalReminder reminder(int id) => LocalReminder(
        id: id,
        activityId: 'activity-$id',
        title: 't',
        body: 'b',
        when: DateTime.utc(2026, 12, 20, 6),
      );

      await sync.sync([reminder(1), reminder(2)]);

      expect(service.scheduled, [1, 2]);

      await sync.sync([reminder(2), reminder(3)]);

      expect(service.cancelled, [1]);
      expect(service.scheduled, [1, 2, 3]);

      await sync.clear();

      expect(service.cancelAllCalls, 1);
      expect(sync.scheduledIds, isEmpty);
    });

    test('reconciles reminders left by a previous process', () async {
      final service = RecordingLocalService()..pending.addAll({7, 9});
      final sync = LocalReminderSync(service: service);

      LocalReminder reminder(int id) => LocalReminder(
        id: id,
        activityId: 'activity-$id',
        title: 't',
        body: 'b',
        when: DateTime.utc(2026, 12, 20, 6),
      );

      await sync.sync([reminder(1)]);

      expect(service.cancelled, [7, 9]);
      expect(service.scheduled, [1]);
    });

    test('reschedules a reminder whose payload changed', () async {
      final service = RecordingLocalService();
      final sync = LocalReminderSync(service: service);

      LocalReminder reminder(DateTime when) => LocalReminder(
        id: 5,
        activityId: 'activity-5',
        title: 'Irrigate',
        body: 'Due today',
        when: when,
      );

      await sync.sync([reminder(DateTime.utc(2026, 12, 20, 6))]);
      await sync.sync([reminder(DateTime.utc(2026, 12, 20, 9))]);
      // Unchanged payload is not scheduled again.
      await sync.sync([reminder(DateTime.utc(2026, 12, 20, 9))]);

      expect(service.scheduled, [5, 5]);
    });
  });
}
