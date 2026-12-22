import '../../../app/localization/app_localizations.dart';

/// Returns the date-group label for a notification timestamp.
///
/// [now] is injected so tests can pin the calendar day; production callers
/// pass the device clock. The day difference is computed from calendar dates
/// normalized to UTC, so a DST transition cannot turn "yesterday" into
/// "today". [createdAt] is converted to local time exactly as before, and the
/// older-than-yesterday label keeps the locale-aware [AppLocalizations]
/// date format.
String notificationDayLabel({
  required DateTime? createdAt,
  required DateTime now,
  required AppLocalizations l10n,
}) {
  if (createdAt == null) return l10n.t('earlier');

  final local = createdAt.toLocal();
  final date = DateTime(local.year, local.month, local.day);
  final today = DateTime(now.year, now.month, now.day);

  final difference = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(date.year, date.month, date.day))
      .inDays;

  if (difference == 0) return l10n.t('todayUpper');
  if (difference == 1) return l10n.t('yesterdayUpper');

  return l10n.formatDate(local);
}
