import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../tasks/data/models/task_models.dart';
import '../data/models/notification_preferences_model.dart';

/// One local reminder to be scheduled on the device.
class LocalReminder {
  const LocalReminder({
    required this.id,
    required this.activityId,
    required this.title,
    required this.body,
    required this.when,
  });

  final int id;
  final String activityId;
  final String title;
  final String body;

  /// Absolute UTC instant.
  final DateTime when;

  @override
  bool operator ==(Object other) =>
      other is LocalReminder &&
      other.id == id &&
      other.when == when &&
      other.title == title &&
      other.body == body;

  @override
  int get hashCode => Object.hash(id, when, title, body);
}

/// Pure planner: farm-local activity dates + preferences -> device reminders.
///
/// Mirrors the backend rules (advance, same day, first overdue morning) but
/// only for the near horizon. It never invents a timezone: when the farm has
/// no resolved IANA timezone nothing is scheduled.
class LocalReminderPlanner {
  const LocalReminderPlanner._();

  static int reminderId(String activityId, String kind, DateTime day) {
    final raw =
        '$activityId:$kind:${day.year}-${day.month}-${day.day}'.hashCode &
        0x7fffffff;

    return raw == 0 ? 1 : raw;
  }

  static List<LocalReminder> plan({
    required List<FarmActivityItemModel> activities,
    required NotificationPreferencesModel preferences,
    required String? farmTimezone,
    required DateTime now,
    required String Function(String key, [Map<String, Object?> values]) t,
    int horizonDays = 7,
  }) {
    if (!preferences.activityRemindersEnabled) return const [];

    if (farmTimezone == null || farmTimezone.trim().isEmpty) {
      return const [];
    }

    final tz.Location location;

    try {
      location = tz.getLocation(farmTimezone);
    } catch (_) {
      return const [];
    }

    final farmNow = tz.TZDateTime.from(now, location);
    final farmToday = tz.TZDateTime(
      location,
      farmNow.year,
      farmNow.month,
      farmNow.day,
    );

    final planned = <int, LocalReminder>{};

    for (final activity in activities) {
      if (!activity.isOpen) continue;

      // An activity-specific reminder time wins over the farmer default,
      // mirroring the backend reminder generator.
      final reminderHour =
          activity.reminderHour ?? preferences.defaultReminderHour;
      final reminderMinute =
          activity.reminderMinute ?? preferences.defaultReminderMinute;

      final candidates = <(String, DateTime, int, int)>[
        (
          'advance',
          activity.scheduledDate.subtract(
            Duration(days: preferences.advanceReminderDays),
          ),
          reminderHour,
          reminderMinute,
        ),
        ('today', activity.scheduledDate, reminderHour, reminderMinute),
        (
          'overdue',
          activity.scheduledDate.add(const Duration(days: 1)),
          preferences.morningBriefingHour,
          0,
        ),
      ];

      for (final (kind, day, hour, minute) in candidates) {
        final date = DateTime(day.year, day.month, day.day);

        if (date.isBefore(
          DateTime(farmToday.year, farmToday.month, farmToday.day),
        )) {
          continue;
        }

        if (date.isAfter(
          DateTime(
            farmToday.year,
            farmToday.month,
            farmToday.day,
          ).add(Duration(days: horizonDays)),
        )) {
          continue;
        }

        var wall = tz.TZDateTime(
          location,
          date.year,
          date.month,
          date.day,
          hour,
          minute,
        );

        wall = _moveOutOfQuietHours(wall, preferences);

        if (!wall.isAfter(farmNow)) continue;

        final id = reminderId(activity.id, kind, date);

        final (title, body) = switch (kind) {
          'advance' => (
            t('advanceTitle'),
            t('advanceBody', {
              'crop': activity.cropName,
              'title': activity.title,
            }),
          ),
          'today' => (
            t('todayTitle'),
            t('todayBody', {
              'crop': activity.cropName,
              'title': activity.title,
            }),
          ),
          _ => (
            t('overdueTitle'),
            t('overdueBody', {
              'crop': activity.cropName,
              'title': activity.title,
              'date': formatFarmDate(activity.scheduledDate),
            }),
          ),
        };

        planned[id] = LocalReminder(
          id: id,
          activityId: activity.id,
          title: title,
          body: body,
          when: wall.toUtc(),
        );
      }
    }

    final result = planned.values.toList()
      ..sort((a, b) => a.when.compareTo(b.when));

    return result;
  }

  static tz.TZDateTime _moveOutOfQuietHours(
    tz.TZDateTime wall,
    NotificationPreferencesModel preferences,
  ) {
    if (!preferences.quietHoursEnabled) return wall;

    final start = preferences.quietHoursStartHour;
    final end = preferences.quietHoursEndHour;

    if (start == end) return wall;

    bool quiet(int hour) =>
        start < end ? hour >= start && hour < end : hour >= start || hour < end;

    if (!quiet(wall.hour)) return wall;

    if (start < end) {
      return tz.TZDateTime(wall.location, wall.year, wall.month, wall.day, end);
    }

    if (wall.hour >= start) {
      final next = wall.add(const Duration(days: 1));
      return tz.TZDateTime(wall.location, next.year, next.month, next.day, end);
    }

    return tz.TZDateTime(wall.location, wall.year, wall.month, wall.day, end);
  }
}

// ============================================================
// PLATFORM SERVICE
// ============================================================

enum LocalPermissionStatus { granted, denied, unknown }

abstract class LocalNotificationsService {
  Future<void> initialize({void Function(String? payload)? onTap});

  Future<LocalPermissionStatus> requestPermission();

  Future<LocalPermissionStatus> permissionStatus();

  Future<void> schedule(LocalReminder reminder);

  Future<void> cancel(int id);

  Future<void> cancelAll();

  /// IDs of reminders still scheduled by the OS. Used to reconcile across
  /// app restarts and account changes (the in-memory set starts empty).
  Future<Set<int>> pendingIds();

  /// Payload of the notification that launched a terminated application,
  /// or null when the app was opened normally.
  Future<String?> launchPayload();
}

/// Real implementation backed by flutter_local_notifications.
///
/// Uses inexact scheduling (no exact-alarm permission) and one Android
/// channel. Delivery is best-effort: the OS may defer or suppress it.
class FlutterLocalNotificationsService implements LocalNotificationsService {
  FlutterLocalNotificationsService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const _channelId = 'farmmate_activities';
  static const _channelName = 'Farm activity reminders';

  bool _initialized = false;

  @override
  Future<void> initialize({void Function(String? payload)? onTap}) async {
    if (_initialized) return;

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        onTap?.call(response.payload);
      },
    );

    _initialized = true;
  }

  @override
  Future<LocalPermissionStatus> requestPermission() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      if (android != null) {
        final granted = await android.requestNotificationsPermission();
        return granted == true
            ? LocalPermissionStatus.granted
            : LocalPermissionStatus.denied;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();

      if (ios != null) {
        final granted = await ios.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted == true
            ? LocalPermissionStatus.granted
            : LocalPermissionStatus.denied;
      }
    } catch (_) {
      return LocalPermissionStatus.unknown;
    }

    return LocalPermissionStatus.unknown;
  }

  @override
  Future<LocalPermissionStatus> permissionStatus() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

      if (android != null) {
        final enabled = await android.areNotificationsEnabled();
        return enabled == true
            ? LocalPermissionStatus.granted
            : LocalPermissionStatus.denied;
      }

      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();

      if (ios != null) {
        final options = await ios.checkPermissions();
        return options?.isEnabled == true
            ? LocalPermissionStatus.granted
            : LocalPermissionStatus.denied;
      }
    } catch (_) {
      return LocalPermissionStatus.unknown;
    }

    return LocalPermissionStatus.unknown;
  }

  @override
  Future<void> schedule(LocalReminder reminder) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Reminders for planned farm activities',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    final zoned = tz.TZDateTime.from(reminder.when, tz.local);

    await _plugin.zonedSchedule(
      reminder.id,
      reminder.title,
      reminder.body,
      zoned,
      details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: reminder.activityId,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<Set<int>> pendingIds() async {
    final pending = await _plugin.pendingNotificationRequests();

    return pending.map((request) => request.id).toSet();
  }

  @override
  Future<String?> launchPayload() async {
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();

      if (details?.didNotificationLaunchApp != true) {
        return null;
      }

      return details?.notificationResponse?.payload;
    } catch (_) {
      return null;
    }
  }
}

/// No-op boundary used in tests and on unsupported platforms.
class NoopLocalNotificationsService implements LocalNotificationsService {
  @override
  Future<void> initialize({void Function(String? payload)? onTap}) async {}

  @override
  Future<LocalPermissionStatus> requestPermission() async =>
      LocalPermissionStatus.unknown;

  @override
  Future<LocalPermissionStatus> permissionStatus() async =>
      LocalPermissionStatus.unknown;

  @override
  Future<void> schedule(LocalReminder reminder) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<Set<int>> pendingIds() async => <int>{};

  @override
  Future<String?> launchPayload() async => null;
}

// ============================================================
// RECONCILER
// ============================================================

class LocalReminderSync {
  LocalReminderSync({required this._service});

  final LocalNotificationsService _service;

  // Known OS-scheduled reminders by id. A hydrated id maps to null
  // because we only know it exists, not its payload.
  final Map<int, LocalReminder?> _scheduled = {};

  bool _hydrated = false;

  Set<int> get scheduledIds => Set.unmodifiable(_scheduled.keys);

  Future<void> _tail = Future.value();

  // Serialize plugin operations so overlapping refreshes diff against the
  // completed plan and logout cancellation runs after any pending schedule.
  Future<void> _serialize(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((_) {});
    return next;
  }

  /// Import reminders scheduled by a previous process/account so [sync]
  /// can cancel the ones that are no longer desired. Best effort: a plugin
  /// failure must not break the reminder refresh.
  Future<void> _hydrate() async {
    if (_hydrated) return;
    _hydrated = true;

    try {
      for (final id in await _service.pendingIds()) {
        _scheduled.putIfAbsent(id, () => null);
      }
    } catch (_) {
      // Keep whatever we already know.
    }
  }

  Future<void> sync(List<LocalReminder> desired) => _serialize(() async {
    await _hydrate();

    final desiredIds = desired.map((item) => item.id).toSet();

    for (final id in _scheduled.keys.toList()) {
      if (!desiredIds.contains(id)) {
        await _service.cancel(id);
        _scheduled.remove(id);
      }
    }

    for (final reminder in desired) {
      // Re-schedule when the payload changed (time, quiet-hours shift,
      // title/body) even if the id is unchanged; the plugin replaces the
      // existing alarm for the same id.
      if (_scheduled[reminder.id] != reminder) {
        await _service.schedule(reminder);
        _scheduled[reminder.id] = reminder;
      }
    }
  });

  Future<void> clear() => _serialize(() async {
    await _service.cancelAll();
    _scheduled.clear();
    _hydrated = true;
  });
}
