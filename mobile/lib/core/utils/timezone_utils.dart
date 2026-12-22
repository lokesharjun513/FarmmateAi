/// Timezone utilities for Farmate AI.
///
/// # Design goals
///
/// - Never hardcode an offset (e.g. `+05:30`).  Always use the IANA
///   timezone identifier persisted on the farm record (e.g. `"Asia/Kolkata"`).
/// - Never use `DateTime.toLocal()` which returns the *device* local time
///   regardless of the farm's location.
/// - All UTC instants stored in the DB are converted to farm-local using the
///   timezone's IANA database — correctly handling DST transitions.
///
/// # Resolution order
///
/// 1. `timezone` field on the farm record (most specific).
/// 2. Device local timezone as fallback (graceful degradation only).
/// 3. UTC when timezone is unavailable (last resort).
///
/// The policy mirrors the backend's `resolve_farm_timezone_or_none` /
/// `require_timezone` hierarchy in `app/core/timezone_utils.py`.
library;

import 'package:timezone/data/latest.dart' show initializeTimeZones;
import 'package:timezone/timezone.dart' as tz;

bool _tzInitialized = false;

/// Ensures the IANA timezone database is loaded before any lookup.
/// Safe to call repeatedly; a no-op after the first successful init.
void ensureTimeZonesInitialized() {
  if (_tzInitialized) {
    return;
  }

  try {
    initializeTimeZones();
    _tzInitialized = true;
  } catch (_) {
    // Leave _tzInitialized false so a later call can retry.
  }
}

/// UTC now — used consistently everywhere so it can be overridden in tests.
DateTime utcNow() => DateTime.now().toUtc();

/// Converts a UTC [instant] to the wall-clock time in [ianaTimezone].
///
/// Returns the [instant] unchanged when [ianaTimezone] is null or unknown
/// so callers never receive a null result.
///
/// Uses the `timezone` package's IANA database, so DST transitions are
/// handled correctly.
DateTime toFarmLocal(DateTime instant, String? ianaTimezone) {
  if (ianaTimezone == null || ianaTimezone.isEmpty) {
    return instant;
  }

  try {
    ensureTimeZonesInitialized();
    final location = tz.getLocation(ianaTimezone);
    return tz.TZDateTime.from(instant.toUtc(), location);
  } catch (_) {
    return instant;
  }
}

/// Short abbreviation for [ianaTimezone] as of now (e.g. "IST", "EST",
/// "AEDT") using the zone database — never a hardcoded offset. Returns
/// null when the timezone is missing or unknown. DST-safe by using the
/// zone's own `timeZoneName` for the current instant.
String? tzAbbreviation(String? ianaTimezone) {
  if (ianaTimezone == null || ianaTimezone.isEmpty) {
    return null;
  }
  try {
    ensureTimeZonesInitialized();
    final location = tz.getLocation(ianaTimezone);
    return tz.TZDateTime.now(location).timeZoneName;
  } catch (_) {
    return null;
  }
}

/// The next local midnight (start of the next local calendar day) in
/// [ianaTimezone], expressed as a UTC instant. Falls back to the next
/// UTC midnight when the timezone is null/unknown.
DateTime nextLocalMidnightUtc(DateTime nowUtc, String? ianaTimezone) {
  final local = toFarmLocal(nowUtc.toUtc(), ianaTimezone);
  // day + 1 normalizes across month/year boundaries.
  final nextLocalMidnight = DateTime(local.year, local.month, local.day + 1);

  if (ianaTimezone == null || ianaTimezone.isEmpty) {
    return nextLocalMidnight.toUtc();
  }

  try {
    ensureTimeZonesInitialized();
    return tz.TZDateTime(
      tz.getLocation(ianaTimezone),
      nextLocalMidnight.year,
      nextLocalMidnight.month,
      nextLocalMidnight.day,
    ).toUtc();
  } catch (_) {
    return nextLocalMidnight.toUtc();
  }
}

/// Returns the farm-local date for [ianaTimezone].
///
/// Uses [now] (default: [utcNow]) converted through the timezone, so the
/// returned date is correct even during a DST fall-back transition where the
/// UTC date differs from the farm-local date.
Date? farmLocalToday(String? ianaTimezone, {DateTime? now}) {
  final local = toFarmLocal(now ?? utcNow(), ianaTimezone);
  return Date(local.year, local.month, local.day);
}

/// Wraps a [DateTime] as a pure date value — year, month, day only.
/// Used as the return type of `farmLocalToday` to avoid the `DateTime`
/// trap where `.date` is a `DateTime` with the time fields zeroed but still
/// carries the wrong UTC offset.
class Date {
  final int year;
  final int month;
  final int day;

  const Date(this.year, this.month, this.day);

  factory Date.fromDateTime(DateTime dt) {
    return Date(dt.year, dt.month, dt.day);
  }

  /// Returns a plain local calendar date (time fields zeroed) suitable
  /// for date pickers and date-only sends to the backend.
  DateTime toDateTime() => DateTime(year, month, day);

  /// Formatted as `DD MMM YYYY` (e.g. "07 Dec 2026").
  String formatShort() {
    const months_ = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${day.toString().padLeft(2, '0')} '
        '${months_[month - 1]} '
        '$year';
  }

  /// Formatted as "weekday, D Month" in sentence case
  /// (e.g. "Tuesday, 8 December").
  String formatLong() {
    const weekdays_ = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months_ = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    return '${weekdays_[weekday - 1]}, $day ${months_[month - 1]}';
  }

  int get weekday {
    // Zeller's congruence for Gregorian dates (Monday=1 .. Sunday=7).
    final m = month < 3 ? month + 12 : month;
    final y = month < 3 ? year - 1 : year;
    final k = y % 100;
    final j = y ~/ 100;
    final h =
        (day + ((13 * (m + 1)) ~/ 5) + k + (k ~/ 4) + (j ~/ 4) +
            (5 * j)) %
        7;
    // h: 0=Saturday, 1=Sunday ... 6=Friday → Monday=1..Sunday=7.
    return (h + 5) % 7 + 1;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Date &&
          runtimeType == other.runtimeType &&
          year == other.year &&
          month == other.month &&
          day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => 'Date($year-$month-$day)';
}
