import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/notifications/data/models/notification_preferences_model.dart';
import 'package:mobile/features/notifications/data/notification_repository.dart';
import 'package:mobile/features/notifications/presentation/screens/notification_preferences_screen.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:mobile/features/notifications/services/local_notifications_service.dart';
import 'package:provider/provider.dart';

class _FakeRepository extends NotificationRepository {
  _FakeRepository();

  NotificationPreferencesModel stored = const NotificationPreferencesModel();

  Map<String, dynamic>? lastChanges;

  bool failLoad = false;
  bool failUpdate = false;

  @override
  Future<NotificationPreferencesModel> getPreferences() async {
    if (failLoad) throw Exception('No internet connection.');
    return stored;
  }

  @override
  Future<NotificationPreferencesModel> updatePreferences(
    Map<String, dynamic> changes,
  ) async {
    lastChanges = changes;

    if (failUpdate) throw Exception('Unable to save.');

    stored = NotificationPreferencesModel.fromJson({
      ..._toJson(stored),
      ...changes,
    });

    return stored;
  }

  Map<String, dynamic> _toJson(NotificationPreferencesModel value) => {
    'morning_briefing_enabled': value.morningBriefingEnabled,
    'morning_briefing_hour': value.morningBriefingHour,
    'evening_summary_enabled': value.eveningSummaryEnabled,
    'evening_summary_hour': value.eveningSummaryHour,
    'activity_reminders_enabled': value.activityRemindersEnabled,
    'advance_reminder_days': value.advanceReminderDays,
    'default_reminder_hour': value.defaultReminderHour,
    'default_reminder_minute': value.defaultReminderMinute,
    'crop_stage_alerts_enabled': value.cropStageAlertsEnabled,
    'overdue_alerts_enabled': value.overdueAlertsEnabled,
    'weather_alerts_enabled': value.weatherAlertsEnabled,
    'ai_recommendations_enabled': value.aiRecommendationsEnabled,
    'harvest_reminders_enabled': value.harvestRemindersEnabled,
    'quiet_hours_enabled': value.quietHoursEnabled,
    'quiet_hours_start_hour': value.quietHoursStartHour,
    'quiet_hours_end_hour': value.quietHoursEndHour,
    'sound_enabled': value.soundEnabled,
    'vibration_enabled': value.vibrationEnabled,
  };
}

class _NoopService implements LocalNotificationsService {
  @override
  Future<void> initialize({void Function(String? payload)? onTap}) async {}

  @override
  Future<LocalPermissionStatus> requestPermission() async =>
      LocalPermissionStatus.granted;

  @override
  Future<LocalPermissionStatus> permissionStatus() async =>
      LocalPermissionStatus.granted;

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

Widget _wrap(NotificationProvider provider) {
  return ChangeNotifierProvider<NotificationProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: FarmMateTheme.light,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: NotificationPreferencesScreen(reminderService: _NoopService()),
    ),
  );
}

void main() {
  test('diff sends only changed fields', () {
    const before = NotificationPreferencesModel();

    final after = before.copyWith(
      morningBriefingHour: 8,
      quietHoursEnabled: false,
    );

    final changes = before.diff(after);

    expect(changes, {'morning_briefing_hour': 8, 'quiet_hours_enabled': false});
  });

  test('savePreferences rolls back on failure', () async {
    final repository = _FakeRepository()..failUpdate = true;

    final provider = NotificationProvider(repository: repository);

    await provider.loadPreferences();

    final before = provider.preferences!;

    final success = await provider.savePreferences(
      before.copyWith(defaultReminderHour: 9),
    );

    expect(success, isFalse);
    expect(provider.preferences!.defaultReminderHour, 6);
    expect(provider.preferencesError, isNotNull);

    provider.dispose();
  });

  testWidgets('toggling a preference patches the backend', (tester) async {
    final repository = _FakeRepository();

    final provider = NotificationProvider(repository: repository);

    await tester.pumpWidget(_wrap(provider));
    await tester.pumpAndSettle();

    final toggle = find.descendant(
      of: find.byKey(const Key('pref_morning_briefing')),
      matching: find.byType(CupertinoSwitch),
    );

    expect(toggle, findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(repository.lastChanges, {'morning_briefing_enabled': false});

    provider.dispose();
  });

  testWidgets('renders grouped sections from the server values', (
    tester,
  ) async {
    final provider = NotificationProvider(repository: _FakeRepository());

    await tester.pumpWidget(_wrap(provider));
    await tester.pumpAndSettle();

    expect(find.text('DAILY SUMMARIES'), findsOneWidget);
    expect(find.text('ACTIVITY REMINDERS'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('SYSTEM PERMISSION'),
      300,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('AGRICULTURAL ALERTS'), findsOneWidget);
    expect(find.text('DELIVERY'), findsOneWidget);
    expect(find.text('SYSTEM PERMISSION'), findsOneWidget);

    provider.dispose();
  });
}
