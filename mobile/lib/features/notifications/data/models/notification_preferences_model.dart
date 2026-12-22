class NotificationPreferencesModel {
  const NotificationPreferencesModel({
    this.morningBriefingEnabled = true,
    this.morningBriefingHour = 6,
    this.eveningSummaryEnabled = false,
    this.eveningSummaryHour = 18,
    this.activityRemindersEnabled = true,
    this.advanceReminderDays = 1,
    this.defaultReminderHour = 6,
    this.defaultReminderMinute = 0,
    this.cropStageAlertsEnabled = true,
    this.overdueAlertsEnabled = true,
    this.weatherAlertsEnabled = true,
    this.aiRecommendationsEnabled = true,
    this.harvestRemindersEnabled = true,
    this.quietHoursEnabled = true,
    this.quietHoursStartHour = 21,
    this.quietHoursEndHour = 5,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
  });

  final bool morningBriefingEnabled;
  final int morningBriefingHour;
  final bool eveningSummaryEnabled;
  final int eveningSummaryHour;
  final bool activityRemindersEnabled;
  final int advanceReminderDays;
  final int defaultReminderHour;
  final int defaultReminderMinute;
  final bool cropStageAlertsEnabled;
  final bool overdueAlertsEnabled;
  final bool weatherAlertsEnabled;
  final bool aiRecommendationsEnabled;
  final bool harvestRemindersEnabled;
  final bool quietHoursEnabled;
  final int quietHoursStartHour;
  final int quietHoursEndHour;
  final bool soundEnabled;
  final bool vibrationEnabled;

  factory NotificationPreferencesModel.fromJson(Map<String, dynamic> json) {
    bool flag(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    int number(String key, int fallback) {
      final value = json[key];
      return value is num ? value.toInt() : fallback;
    }

    return NotificationPreferencesModel(
      morningBriefingEnabled: flag('morning_briefing_enabled', true),
      morningBriefingHour: number('morning_briefing_hour', 6),
      eveningSummaryEnabled: flag('evening_summary_enabled', false),
      eveningSummaryHour: number('evening_summary_hour', 18),
      activityRemindersEnabled: flag('activity_reminders_enabled', true),
      advanceReminderDays: number('advance_reminder_days', 1),
      defaultReminderHour: number('default_reminder_hour', 6),
      defaultReminderMinute: number('default_reminder_minute', 0),
      cropStageAlertsEnabled: flag('crop_stage_alerts_enabled', true),
      overdueAlertsEnabled: flag('overdue_alerts_enabled', true),
      weatherAlertsEnabled: flag('weather_alerts_enabled', true),
      aiRecommendationsEnabled: flag('ai_recommendations_enabled', true),
      harvestRemindersEnabled: flag('harvest_reminders_enabled', true),
      quietHoursEnabled: flag('quiet_hours_enabled', true),
      quietHoursStartHour: number('quiet_hours_start_hour', 21),
      quietHoursEndHour: number('quiet_hours_end_hour', 5),
      soundEnabled: flag('sound_enabled', true),
      vibrationEnabled: flag('vibration_enabled', true),
    );
  }

  NotificationPreferencesModel copyWith({
    bool? morningBriefingEnabled,
    int? morningBriefingHour,
    bool? eveningSummaryEnabled,
    int? eveningSummaryHour,
    bool? activityRemindersEnabled,
    int? advanceReminderDays,
    int? defaultReminderHour,
    int? defaultReminderMinute,
    bool? cropStageAlertsEnabled,
    bool? overdueAlertsEnabled,
    bool? weatherAlertsEnabled,
    bool? aiRecommendationsEnabled,
    bool? harvestRemindersEnabled,
    bool? quietHoursEnabled,
    int? quietHoursStartHour,
    int? quietHoursEndHour,
    bool? soundEnabled,
    bool? vibrationEnabled,
  }) {
    return NotificationPreferencesModel(
      morningBriefingEnabled:
          morningBriefingEnabled ?? this.morningBriefingEnabled,
      morningBriefingHour: morningBriefingHour ?? this.morningBriefingHour,
      eveningSummaryEnabled:
          eveningSummaryEnabled ?? this.eveningSummaryEnabled,
      eveningSummaryHour: eveningSummaryHour ?? this.eveningSummaryHour,
      activityRemindersEnabled:
          activityRemindersEnabled ?? this.activityRemindersEnabled,
      advanceReminderDays: advanceReminderDays ?? this.advanceReminderDays,
      defaultReminderHour: defaultReminderHour ?? this.defaultReminderHour,
      defaultReminderMinute:
          defaultReminderMinute ?? this.defaultReminderMinute,
      cropStageAlertsEnabled:
          cropStageAlertsEnabled ?? this.cropStageAlertsEnabled,
      overdueAlertsEnabled: overdueAlertsEnabled ?? this.overdueAlertsEnabled,
      weatherAlertsEnabled: weatherAlertsEnabled ?? this.weatherAlertsEnabled,
      aiRecommendationsEnabled:
          aiRecommendationsEnabled ?? this.aiRecommendationsEnabled,
      harvestRemindersEnabled:
          harvestRemindersEnabled ?? this.harvestRemindersEnabled,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietHoursStartHour: quietHoursStartHour ?? this.quietHoursStartHour,
      quietHoursEndHour: quietHoursEndHour ?? this.quietHoursEndHour,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
    );
  }

  /// Only changed fields are sent to the backend.
  Map<String, dynamic> diff(NotificationPreferencesModel next) {
    final payload = <String, dynamic>{};

    void put(String key, Object? before, Object? after) {
      if (before != after) payload[key] = after;
    }

    put(
      'morning_briefing_enabled',
      morningBriefingEnabled,
      next.morningBriefingEnabled,
    );
    put('morning_briefing_hour', morningBriefingHour, next.morningBriefingHour);
    put(
      'evening_summary_enabled',
      eveningSummaryEnabled,
      next.eveningSummaryEnabled,
    );
    put('evening_summary_hour', eveningSummaryHour, next.eveningSummaryHour);
    put(
      'activity_reminders_enabled',
      activityRemindersEnabled,
      next.activityRemindersEnabled,
    );
    put('advance_reminder_days', advanceReminderDays, next.advanceReminderDays);
    put('default_reminder_hour', defaultReminderHour, next.defaultReminderHour);
    put(
      'default_reminder_minute',
      defaultReminderMinute,
      next.defaultReminderMinute,
    );
    put(
      'crop_stage_alerts_enabled',
      cropStageAlertsEnabled,
      next.cropStageAlertsEnabled,
    );
    put(
      'overdue_alerts_enabled',
      overdueAlertsEnabled,
      next.overdueAlertsEnabled,
    );
    put(
      'weather_alerts_enabled',
      weatherAlertsEnabled,
      next.weatherAlertsEnabled,
    );
    put(
      'ai_recommendations_enabled',
      aiRecommendationsEnabled,
      next.aiRecommendationsEnabled,
    );
    put(
      'harvest_reminders_enabled',
      harvestRemindersEnabled,
      next.harvestRemindersEnabled,
    );
    put('quiet_hours_enabled', quietHoursEnabled, next.quietHoursEnabled);
    put(
      'quiet_hours_start_hour',
      quietHoursStartHour,
      next.quietHoursStartHour,
    );
    put('quiet_hours_end_hour', quietHoursEndHour, next.quietHoursEndHour);
    put('sound_enabled', soundEnabled, next.soundEnabled);
    put('vibration_enabled', vibrationEnabled, next.vibrationEnabled);

    return payload;
  }
}
