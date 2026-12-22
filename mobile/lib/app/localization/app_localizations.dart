import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'strings/auth_strings.dart';
import 'strings/connectivity_strings.dart';
import 'strings/crop_strings.dart';
import 'strings/farm_strings.dart';
import 'strings/home_strings.dart';
import 'strings/liquid_farms_strings.dart';
import 'strings/liquid_home_strings.dart';
import 'strings/liquid_tasks_strings.dart';
import 'strings/liquid_weather_strings.dart';
import 'strings/onboarding_strings.dart';
import 'strings/tasks_strings.dart';

/// Lightweight, dependency-free localization for English, Telugu and Hindi.
///
/// Stored identifiers and wire codes stay language-independent; only display
/// strings live here. Unknown keys fall back to English so a missing
/// translation can never render an empty label.
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = [Locale('en'), Locale('te'), Locale('hi')];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        const AppLocalizations(Locale('en'));
  }

  String get languageCode {
    final code = locale.languageCode;

    return _strings.containsKey(code) ? code : 'en';
  }

  String t(String key, [Map<String, Object?> values = const {}]) {
    final catalog = _strings[languageCode] ?? _strings['en']!;

    final template = catalog[key] ?? _strings['en']![key] ?? key;

    try {
      return template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (match) {
        final name = match.group(1)!;

        return values[name]?.toString() ?? match.group(0)!;
      });
    } catch (_) {
      return template;
    }
  }

  /// Localized medium date (e.g. "19 Dec 2026", "19 డిసె 2026").
  ///
  /// Fully defensive: if the locale data has not been initialized (for
  /// example in a widget test), it falls back to English and finally to
  /// a numeric date instead of throwing during build.
  String formatDate(DateTime date) {
    try {
      return DateFormat.yMMMd(languageCode).format(date);
    } catch (_) {
      // fall through
    }

    try {
      return DateFormat.yMMMd('en').format(date);
    } catch (_) {
      return '${date.day}/${date.month}/${date.year}';
    }
  }

  /// Every key that exists in any language catalog. Used by coverage tests.
  static Set<String> get allKeys => {
    for (final catalog in _strings.values) ...catalog.keys,
  };

  /// Keys missing from one of the supported languages.
  static Map<String, List<String>> get missingTranslations {
    final result = <String, List<String>>{};

    for (final language in ['en', 'te', 'hi']) {
      final catalog = _strings[language] ?? const <String, String>{};

      final missing =
          allKeys.where((key) => (catalog[key] ?? '').trim().isEmpty).toList()
            ..sort();

      if (missing.isNotEmpty) result[language] = missing;
    }

    return result;
  }

  static final Map<String, Map<String, String>> _strings = _merge([
    _commonStrings,
    authStrings,
    onboardingStrings,
    farmStrings,
    cropStrings,
    homeStrings,
    tasksStrings,
    liquidHomeStrings,
    liquidWeatherStrings,
    liquidFarmsStrings,
    liquidTasksStrings,
    connectivityStrings,
  ]);

  static Map<String, Map<String, String>> _merge(
    List<Map<String, Map<String, String>>> catalogs,
  ) {
    final result = <String, Map<String, String>>{};

    for (final catalog in catalogs) {
      catalog.forEach((language, values) {
        result.putIfAbsent(language, () => {}).addAll(values);
      });
    }

    result.putIfAbsent('en', () => {});

    return result;
  }

  static const Map<String, Map<String, String>> _commonStrings = {
    'en': {
      'appName': 'FarmMate AI',
      'goodMorning': 'Good morning',
      'commonSearch': 'Search',
      'commonClose': 'Close',
      'commonClearSearch': 'Clear search',
      'commonConfirmSelection': 'Confirm selection',
      'commonNoOptions': 'No options available.',
      'commonNoResultsFor': 'No results for "{query}".',
      'tasks': 'Tasks',
      'myFarms': 'My Farms',
      'today': 'Today',
      'overdue': 'Overdue',
      'completed': 'Completed',
      'previous': 'Previous',
      'upcoming': 'Upcoming',
      'nothingToday': 'Nothing due today.',
      'noActivitiesPlanned': 'No activities planned',
      'planCropHint': 'Plan a crop to generate its activity schedule.',
      'noFarmsYet': 'No farms yet',
      'noFarmsHint': 'Add a farm to see its crop tasks here.',
      'tryAgain': 'Try again',
      'offlineSaved': 'Offline - showing saved data',
      'changesWaiting': '{count} change(s) waiting to sync',
      'syncing': 'Syncing changes...',
      'syncFailed': 'Sync failed',
      'conflictBanner':
          'A change conflicts with the server. Open a farm to review.',
      'retry': 'Retry',
      'synced': 'Synced',
      'timeline': 'Timeline',
      'calendar': 'Calendar',
      'selectDate': 'Select a date to see its activities.',
      'noActivitiesOn': 'No activities on {date}.',
      'history': 'History',
      'allCrops': 'All crops',
      'farmLocationUnresolved':
          'Farm location is not resolved. Today and overdue dates may be unavailable until the farm location is updated.',
      'inProgress': 'In progress',
      'skipped': 'Skipped',
      'dueToday': 'Due today',
      'daysOverdue': '{count} days overdue',
      'oneDayOverdue': '1 day overdue',
      'critical': 'Critical',
      'activity': 'Activity',
      'schedule': 'Schedule',
      'originalDate': 'Original date',
      'currentDate': 'Current date',
      'actualStart': 'Actual start',
      'completedOn': 'Completed on',
      'skippedOn': 'Skipped on',
      'guidance': 'Guidance',
      'purpose': 'Purpose',
      'instructions': 'Instructions and precautions',
      'context': 'Context',
      'crop': 'Crop',
      'stage': 'Stage',
      'cropStatus': 'Crop status',
      'estimatedTime': 'Estimated time',
      'skipRecord': 'Skip record',
      'skipReason': 'Skip reason',
      'noReasonRecorded': 'No reason recorded',
      'markCompleted': 'Mark as completed',
      'reschedule': 'Reschedule',
      'skip': 'Skip',
      'askAi': 'Ask FarmMate AI',
      'restoreActivity': 'Restore activity',
      'correctRecord': 'Correct record',
      'reopenActivity': 'Reopen activity',
      'activityHistory': 'Activity history',
      'noRecordedChanges': 'No recorded changes yet.',
      'unableHistory': 'Unable to load history.',
      'manageRemaining': 'Manage remaining activities',
      'manageRemainingSubtitle':
          'How would you like to manage the rest of this crop\'s schedule?',
      'rescheduleAi': 'Reschedule using AI',
      'rescheduleAiSubtitle':
          'FarmMate proposes new dates for review. Nothing changes until you confirm.',
      'rescheduleManual': 'Reschedule manually',
      'rescheduleManualSubtitle':
          'Edit the remaining dates yourself and save them atomically.',
      'keepSchedule': 'Keep remaining schedule unchanged',
      'keepScheduleSubtitle': 'Only the activity you changed is updated.',
      'recommended': 'Recommended',
      'whenCompleted': 'When was this completed?',
      'newScheduledDate': 'New scheduled date',
      'correctRecordedDate': 'Correct recorded date',
      'whyCorrect': 'Why is this being corrected?',
      'whySkip': 'Why are you skipping this?',
      'criticalSkipWarning':
          'This is a critical activity. Skipping it may affect the crop.',
      'tellUs': 'Tell us what happened',
      'skipActivity': 'Skip activity',
      'save': 'Save',
      'todayQuick': 'Today',
      'yesterday': 'Yesterday',
      'useDate': 'Use {date}',
      'aiScheduleReview': 'AI schedule review',
      'editSchedule': 'Edit schedule',
      'revision': 'revision {value}',
      'noChangesAi': 'The AI found no changes worth making.',
      'applyAi': 'Apply AI schedule',
      'editDates': 'Edit dates',
      'preview': 'Preview',
      'saveChanges': 'Save changes',
      'noOpenActivities': 'No open activities remain for this crop.',
      'changesValid': 'Changes are valid.',
      'estimatedHarvest':
          'Estimated harvest: {previous} → {proposed} (estimate only)',
      'modified': 'Modified',
      'was': 'was {date}',
      'notifications': 'Notifications',
      'markAllRead': 'Mark all read',
      'marking': 'Marking...',
      'all': 'All',
      'unread': 'Unread',
      'noUnread': 'No unread notifications',
      'noNotifications': 'No notifications yet',
      'notificationsHint':
          'Activity reminders, weather alerts and AI advice will appear here.',
      'todayUpper': 'TODAY',
      'yesterdayUpper': 'YESTERDAY',
      'earlier': 'EARLIER',
      'preferences': 'Preferences',
      'notificationPreferences': 'Notification settings',
      'dailySummaries': 'Daily summaries',
      'morningBriefing': 'Morning briefing',
      'morningBriefingHint': 'A short plan for the day, once each morning.',
      'eveningSummary': 'Evening summary',
      'eveningSummaryHint': 'Optional recap of what is still open.',
      'activityReminders': 'Activity reminders',
      'activityRemindersHint': 'Advance and same-day reminders for tasks.',
      'advanceReminder': 'Advance reminder',
      'advanceReminderValue': '{count} day(s) before',
      'defaultReminderTime': 'Default reminder time',
      'agriculturalAlerts': 'Agricultural alerts',
      'cropStageAlerts': 'Crop stage alerts',
      'overdueAlerts': 'Overdue alerts',
      'weatherAlerts': 'Relevant weather alerts',
      'aiRecommendations': 'AI recommendations',
      'harvestReminders': 'Harvest reminders',
      'delivery': 'Delivery',
      'quietHours': 'Quiet hours',
      'quietHoursHint': 'Hold notifications between these times.',
      'quietHoursRange': '{start} to {end}',
      'sound': 'Sound',
      'vibration': 'Vibration',
      'systemPermission': 'System permission',
      'permissionGranted': 'Allowed',
      'permissionDenied': 'Not allowed',
      'permissionUnknown': 'Unknown',
      'permissionHint':
          'You can change this in your device settings at any time.',
      'preferencesSaved': 'Notification settings saved.',
      'unableSave': 'Unable to save. Try again.',
      'appearance': 'Appearance',
      'light': 'Light',
      'dark': 'Dark',
      'system': 'System',
      'language': 'Language',
      'english': 'English',
      'telugu': 'తెలుగు',
      'hindi': 'हिन्दी',
      'keepMine': 'Keep my change',
      'keepServer': 'Keep saved server state',
      'reviewAnotherDate': 'Choose another date',
      'resolveLater': 'Resolve later',
      'conflictTitle': 'Change conflict',
      'conflictSubtitle':
          'This change was not synced because the schedule changed elsewhere.',
      'yourOfflineChange': 'Your offline change',
      'serverState': 'Latest server state',
      'cachedState': 'Originally cached',
      'conflictReason': 'Reason',
      'keepMineInvalid': 'This change can no longer be applied as-is.',
      'reviewLifecycleFirst':
          'The activity was completed or skipped on the server. Review it before choosing.',
      'discard': 'Discard',
      'advanceTitle': 'Upcoming activity',
      'advanceBody': '{crop}: {title} is planned for tomorrow.',
      'todayTitle': "Today's activity",
      'todayBody': '{crop}: {title} is due today.',
      'overdueTitle': 'Activity overdue',
      'overdueBody': '{crop}: {title} was due on {date}.',
    },
    'te': {
      'appName': 'ఫార్మ్‌మేట్ AI',
      'goodMorning': 'శుభోదయం',
      'commonSearch': 'వెతకండి',
      'commonClose': 'మూసివేయి',
      'commonClearSearch': 'శోధన తొలగించు',
      'commonConfirmSelection': 'ఎంపికను నిర్ధారించు',
      'commonNoOptions': 'ఎంపికలు లేవు.',
      'commonNoResultsFor': '"{query}" కోసం ఫలితాలు లేవు.',
      'tasks': 'పనులు',
      'myFarms': 'నా పొలాలు',
      'today': 'ఈరోజు',
      'overdue': 'గడువు మించినవి',
      'completed': 'పూర్తయినవి',
      'previous': 'మునుపటివి',
      'upcoming': 'రాబోయేవి',
      'nothingToday': 'ఈరోజు ఏ పనీ లేదు.',
      'noActivitiesPlanned': 'పనులు ప్రణాళిక చేయలేదు',
      'planCropHint': 'పనుల షెడ్యూల్ కోసం పంటను ప్రణాళిక చేయండి.',
      'noFarmsYet': 'ఇంకా పొలాలు లేవు',
      'noFarmsHint': 'పనులు చూడటానికి పొలాన్ని జోడించండి.',
      'tryAgain': 'మళ్లీ ప్రయత్నించండి',
      'offlineSaved': 'ఆఫ్లైన్ - సేవ్ చేసిన డేటా',
      'changesWaiting': '{count} మార్పులు సింక్ కోసం వేచి ఉన్నాయి',
      'syncing': 'సింక్ అవుతోంది...',
      'syncFailed': 'సింక్ విఫలమైంది',
      'conflictBanner': 'ఒక మార్పు సర్వర్తో ఘర్షణలో ఉంది. పొలాన్ని తెరవండి.',
      'retry': 'మళ్లీ ప్రయత్నించండి',
      'synced': 'సింక్ అయింది',
      'timeline': 'కాలక్రమం',
      'calendar': 'క్యాలెండర్',
      'history': 'చరిత్ర',
      'allCrops': 'అన్ని పంటలు',
      'inProgress': 'జరుగుతోంది',
      'skipped': 'దాటవేయబడింది',
      'dueToday': 'ఈరోజు చేయాలి',
      'critical': 'కీలకం',
      'activity': 'పని',
      'schedule': 'షెడ్యూల్',
      'originalDate': 'అసలు తేదీ',
      'currentDate': 'ప్రస్తుత తేదీ',
      'completedOn': 'పూర్తయిన తేదీ',
      'skippedOn': 'దాటవేసిన తేదీ',
      'guidance': 'సూచనలు',
      'context': 'సందర్భం',
      'crop': 'పంట',
      'stage': 'దశ',
      'markCompleted': 'పూర్తయిందిగా గుర్తించండి',
      'reschedule': 'తేదీ మార్చండి',
      'skip': 'దాటవేయండి',
      'askAi': 'FarmMate AI ని అడగండి',
      'restoreActivity': 'పనిని పునరుద్ధరించండి',
      'correctRecord': 'రికార్డును సరిచేయండి',
      'reopenActivity': 'పనిని తిరిగి తెరవండి',
      'activityHistory': 'పని చరిత్ర',
      'manageRemaining': 'మిగిలిన పనులను నిర్వహించండి',
      'recommended': 'సిఫార్సు',
      'save': 'సేవ్ చేయండి',
      'notifications': 'నోటిఫికేషన్లు',
      'markAllRead': 'అన్నీ చదివినట్లు',
      'all': 'అన్నీ',
      'unread': 'చదవనివి',
      'preferences': 'ప్రాధాన్యతలు',
      'appearance': 'రూపం',
      'light': 'లైట్',
      'dark': 'డార్క్',
      'system': 'సిస్టమ్',
      'language': 'భాష',
      'advanceTitle': 'రాబోయే పని',
      'advanceBody': '{crop}: {title} రేపటికి ప్రణాళిక చేయబడింది.',
      'todayTitle': 'ఈరోజు పని',
      'todayBody': '{crop}: {title} ఈరోజు చేయాలి.',
      'overdueTitle': 'పని గడువు మించింది',
      'overdueBody': '{crop}: {title} గడువు {date}.',
    },
    'hi': {
      'appName': 'फार्ममेट AI',
      'goodMorning': 'सुप्रभात',
      'commonSearch': 'खोजें',
      'commonClose': 'बंद करें',
      'commonClearSearch': 'खोज साफ़ करें',
      'commonConfirmSelection': 'चयन की पुष्टि करें',
      'commonNoOptions': 'कोई विकल्प उपलब्ध नहीं.',
      'commonNoResultsFor': '"{query}" के लिए कोई परिणाम नहीं.',
      'tasks': 'कार्य',
      'myFarms': 'मेरे खेत',
      'today': 'आज',
      'overdue': 'अतिदेय',
      'completed': 'पूर्ण',
      'previous': 'पिछले',
      'upcoming': 'आगामी',
      'nothingToday': 'आज कुछ भी देय नहीं है।',
      'noActivitiesPlanned': 'कोई कार्य नियोजित नहीं',
      'planCropHint': 'कार्यों का शेड्यूल बनाने के लिए फसल नियोजित करें।',
      'noFarmsYet': 'अभी कोई खेत नहीं',
      'noFarmsHint': 'कार्य देखने के लिए खेत जोड़ें।',
      'tryAgain': 'पुनः प्रयास करें',
      'offlineSaved': 'ऑफ़लाइन - सहेजा डेटा',
      'changesWaiting': '{count} बदलाव सिंक की प्रतीक्षा में',
      'syncing': 'सिंक हो रहा है...',
      'syncFailed': 'सिंक विफल',
      'conflictBanner': 'एक बदलाव सर्वर से टकरा रहा है। खेत खोलें।',
      'retry': 'पुनः प्रयास',
      'synced': 'सिंक हुआ',
      'timeline': 'समयरेखा',
      'calendar': 'कैलेंडर',
      'history': 'इतिहास',
      'allCrops': 'सभी फसलें',
      'inProgress': 'चल रहा है',
      'skipped': 'छोड़ा गया',
      'dueToday': 'आज देय',
      'critical': 'महत्वपूर्ण',
      'activity': 'कार्य',
      'schedule': 'शेड्यूल',
      'originalDate': 'मूल तिथि',
      'currentDate': 'वर्तमान तिथि',
      'completedOn': 'पूर्ण हुआ',
      'skippedOn': 'छोड़ा गया',
      'guidance': 'मार्गदर्शन',
      'context': 'संदर्भ',
      'crop': 'फसल',
      'stage': 'चरण',
      'markCompleted': 'पूर्ण चिह्नित करें',
      'reschedule': 'पुनर्निर्धारित करें',
      'skip': 'छोड़ें',
      'askAi': 'FarmMate AI से पूछें',
      'restoreActivity': 'कार्य पुनर्स्थापित करें',
      'correctRecord': 'रिकॉर्ड सुधारें',
      'reopenActivity': 'कार्य फिर खोलें',
      'activityHistory': 'कार्य इतिहास',
      'manageRemaining': 'शेष कार्य प्रबंधित करें',
      'recommended': 'अनुशंसित',
      'save': 'सहेजें',
      'notifications': 'सूचनाएँ',
      'markAllRead': 'सभी पढ़ी हुई',
      'all': 'सभी',
      'unread': 'अपठित',
      'preferences': 'प्राथमिकताएँ',
      'appearance': 'रूप',
      'light': 'लाइट',
      'dark': 'डार्क',
      'system': 'सिस्टम',
      'language': 'भाषा',
      'advanceTitle': 'आगामी कार्य',
      'advanceBody': '{crop}: {title} कल के लिए नियोजित है।',
      'todayTitle': 'आज का कार्य',
      'todayBody': '{crop}: {title} आज करना है।',
      'overdueTitle': 'कार्य अतिदेय',
      'overdueBody': '{crop}: {title} की तिथि {date} थी।',
    },
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return AppLocalizations.supportedLocales
        .map((item) => item.languageCode)
        .contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
