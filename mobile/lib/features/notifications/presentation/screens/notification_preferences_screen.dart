import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../data/models/notification_preferences_model.dart';
import '../../providers/notification_provider.dart';
import '../../services/local_notifications_service.dart';

/// iOS-Settings-inspired notification preferences.
///
/// Every change is persisted to the backend (account-level, so it follows
/// the farmer to other devices). The OS permission state is read from the
/// platform and can only be requested, never forced.
class NotificationPreferencesScreen extends StatefulWidget {
  const NotificationPreferencesScreen({super.key, this.reminderService});

  final LocalNotificationsService? reminderService;

  @override
  State<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends State<NotificationPreferencesScreen> {
  late final LocalNotificationsService _service =
      widget.reminderService ?? FlutterLocalNotificationsService();

  LocalPermissionStatus _permission = LocalPermissionStatus.unknown;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      await context.read<NotificationProvider>().loadPreferences();

      final status = await _service.permissionStatus();

      if (!mounted) return;

      setState(() {
        _permission = status;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final provider = context.watch<NotificationProvider>();

    final preferences = provider.preferences;

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('notification_preferences_back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      l10n.t('notificationPreferences'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  if (provider.isSavingPreferences)
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.primaryAction,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: _buildBody(context, provider, preferences)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    NotificationProvider provider,
    NotificationPreferencesModel? preferences,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;

    if (provider.isLoadingPreferences && preferences == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (provider.preferencesError != null && preferences == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, color: colors.critical, size: 34),
              const SizedBox(height: 10),
              Text(
                provider.preferencesError!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => provider.loadPreferences(forceRefresh: true),
                child: Text(l10n.t('tryAgain')),
              ),
            ],
          ),
        ),
      );
    }

    if (preferences == null) {
      return const SizedBox.shrink();
    }

    void save(NotificationPreferencesModel next) {
      provider.savePreferences(next).then((success) {
        if (!success && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  provider.preferencesError ?? l10n.t('unableSave'),
                ),
              ),
            );
        }
      });
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      physics: const BouncingScrollPhysics(),
      children: [
        IOSGroupedSection(
          title: l10n.t('dailySummaries'),
          children: [
            _SwitchRow(
              key: const Key('pref_morning_briefing'),
              title: l10n.t('morningBriefing'),
              subtitle: l10n.t('morningBriefingHint'),
              value: preferences.morningBriefingEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(morningBriefingEnabled: value)),
            ),
            if (preferences.morningBriefingEnabled)
              _TimeRow(
                key: const Key('pref_morning_time'),
                title: l10n.t('morningBriefing'),
                hour: preferences.morningBriefingHour,
                onChanged: (hour) =>
                    save(preferences.copyWith(morningBriefingHour: hour)),
              ),
            _SwitchRow(
              key: const Key('pref_evening_summary'),
              title: l10n.t('eveningSummary'),
              subtitle: l10n.t('eveningSummaryHint'),
              value: preferences.eveningSummaryEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(eveningSummaryEnabled: value)),
            ),
            if (preferences.eveningSummaryEnabled)
              _TimeRow(
                key: const Key('pref_evening_time'),
                title: l10n.t('eveningSummary'),
                hour: preferences.eveningSummaryHour,
                onChanged: (hour) =>
                    save(preferences.copyWith(eveningSummaryHour: hour)),
              ),
          ],
        ),
        IOSGroupedSection(
          title: l10n.t('activityReminders'),
          children: [
            _SwitchRow(
              key: const Key('pref_activity_reminders'),
              title: l10n.t('activityReminders'),
              subtitle: l10n.t('activityRemindersHint'),
              value: preferences.activityRemindersEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(activityRemindersEnabled: value)),
            ),
            if (preferences.activityRemindersEnabled) ...[
              _ValueRow(
                key: const Key('pref_advance_days'),
                title: l10n.t('advanceReminder'),
                value: l10n.t('advanceReminderValue', {
                  'count': preferences.advanceReminderDays,
                }),
                onTap: () => _pickAdvanceDays(context, preferences, save),
              ),
              _TimeRow(
                key: const Key('pref_default_time'),
                title: l10n.t('defaultReminderTime'),
                hour: preferences.defaultReminderHour,
                onChanged: (hour) =>
                    save(preferences.copyWith(defaultReminderHour: hour)),
              ),
            ],
          ],
        ),
        IOSGroupedSection(
          title: l10n.t('agriculturalAlerts'),
          children: [
            _SwitchRow(
              title: l10n.t('cropStageAlerts'),
              value: preferences.cropStageAlertsEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(cropStageAlertsEnabled: value)),
            ),
            _SwitchRow(
              title: l10n.t('overdueAlerts'),
              value: preferences.overdueAlertsEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(overdueAlertsEnabled: value)),
            ),
            _SwitchRow(
              title: l10n.t('weatherAlerts'),
              value: preferences.weatherAlertsEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(weatherAlertsEnabled: value)),
            ),
            _SwitchRow(
              title: l10n.t('aiRecommendations'),
              value: preferences.aiRecommendationsEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(aiRecommendationsEnabled: value)),
            ),
            _SwitchRow(
              title: l10n.t('harvestReminders'),
              value: preferences.harvestRemindersEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(harvestRemindersEnabled: value)),
            ),
          ],
        ),
        IOSGroupedSection(
          title: l10n.t('delivery'),
          children: [
            _SwitchRow(
              key: const Key('pref_quiet_hours'),
              title: l10n.t('quietHours'),
              subtitle: l10n.t('quietHoursHint'),
              value: preferences.quietHoursEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(quietHoursEnabled: value)),
            ),
            if (preferences.quietHoursEnabled) ...[
              _TimeRow(
                title: l10n.t('quietHoursStart'),
                hour: preferences.quietHoursStartHour,
                onChanged: (hour) =>
                    save(preferences.copyWith(quietHoursStartHour: hour)),
              ),
              _TimeRow(
                title: l10n.t('quietHoursEnd'),
                hour: preferences.quietHoursEndHour,
                onChanged: (hour) =>
                    save(preferences.copyWith(quietHoursEndHour: hour)),
              ),
            ],
            _SwitchRow(
              title: l10n.t('sound'),
              value: preferences.soundEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(soundEnabled: value)),
            ),
            _SwitchRow(
              title: l10n.t('vibration'),
              value: preferences.vibrationEnabled,
              onChanged: (value) =>
                  save(preferences.copyWith(vibrationEnabled: value)),
            ),
          ],
        ),
        IOSGroupedSection(
          title: l10n.t('systemPermission'),
          children: [
            _ValueRow(
              key: const Key('pref_permission'),
              title: l10n.t('systemPermission'),
              value: switch (_permission) {
                LocalPermissionStatus.granted => l10n.t('permissionGranted'),
                LocalPermissionStatus.denied => l10n.t('permissionDenied'),
                LocalPermissionStatus.unknown => l10n.t('permissionUnknown'),
              },
              onTap: () async {
                final status = await _service.requestPermission();
                if (!mounted) return;
                setState(() => _permission = status);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                l10n.t('permissionHint'),
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickAdvanceDays(
    BuildContext context,
    NotificationPreferencesModel preferences,
    void Function(NotificationPreferencesModel) save,
  ) async {
    final colors = context.colors;

    final value = await showModalBottomSheet<int>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.t('advanceReminder'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                for (final days in [0, 1, 2, 3, 5, 7])
                  ListTile(
                    key: Key('advance_days_$days'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.l10n.t('advanceReminderValue', {'count': days}),
                      style: TextStyle(color: colors.textPrimary),
                    ),
                    trailing: preferences.advanceReminderDays == days
                        ? Icon(Icons.check_rounded, color: colors.primaryAction)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(days),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (value == null) return;

    save(preferences.copyWith(advanceReminderDays: value));
  }
}

// ============================================================
// ROWS
// ============================================================

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if ((subtitle ?? '').isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: colors.green,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({
    super.key,
    required this.title,
    required this.hour,
    required this.onChanged,
  });

  final String title;
  final int hour;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      child: InkWell(
        onTap: () async {
          final picked = await _pickTime(context, hour);

          if (picked != null) {
            onChanged(picked.$1);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                _formatHour(hour),
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: colors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    super.key,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: colors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// HELPERS
// ============================================================

String _formatHour(int hour) {
  final value = hour % 24;
  return '${value.toString().padLeft(2, '0')}:00';
}

Future<(int, int)?> _pickTime(BuildContext context, int hour) {
  var selected = DateTime(2026, 1, 1, hour);

  return showModalBottomSheet<(int, int)>(
    context: context,
    builder: (sheetContext) {
      final colors = sheetContext.colors;

      return SafeArea(
        child: SizedBox(
          height: 300,
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('time_picker_done'),
                  onPressed: () => Navigator.of(
                    sheetContext,
                  ).pop((selected.hour, selected.minute)),
                  child: Text(context.l10n.t('done')),
                ),
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  use24hFormat: true,
                  initialDateTime: selected,
                  onDateTimeChanged: (value) {
                    selected = value;
                  },
                ),
              ),
              Container(height: 0.6, color: colors.separator),
            ],
          ),
        ),
      );
    },
  );
}
