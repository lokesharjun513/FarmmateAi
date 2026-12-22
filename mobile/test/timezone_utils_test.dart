// Unit tests for the mobile timezone utilities (lib/core/utils/
// timezone_utils.dart).
//
// The rules under test:
// - Never hardcode an offset; always use an IANA identifier.
// - Never use DateTime.toLocal() (device-local is wrong for a farm).
// - DST transitions are handled by the IANA database.
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/utils/timezone_utils.dart';

void main() {
  group('utcNow', () {
    test('returns a UTC instant', () {
      final now = utcNow();
      expect(now.isUtc, isTrue);
      // Within a sane distance of the real clock.
      expect(DateTime.now().difference(now).inMinutes.abs() < 5, isTrue);
    });
  });

  group('ensureTimeZonesInitialized', () {
    test('is idempotent and never throws', () {
      expect(ensureTimeZonesInitialized, returnsNormally);
      expect(ensureTimeZonesInitialized, returnsNormally);
    });
  });

  group('toFarmLocal', () {
    test('returns the instant unchanged when timezone is null', () {
      final instant = DateTime.utc(2026, 12, 7, 4, 0);
      expect(toFarmLocal(instant, null), same(instant));
    });

    test('returns the instant unchanged when timezone is empty', () {
      final instant = DateTime.utc(2026, 12, 7, 4, 0);
      expect(toFarmLocal(instant, ''), same(instant));
    });

    test('returns the instant unchanged for an unknown timezone', () {
      final instant = DateTime.utc(2026, 12, 7, 4, 0);
      expect(toFarmLocal(instant, 'Mars/Olympus_Mons'), same(instant));
    });

    test('converts UTC to Asia/Kolkata (+05:30, no DST)', () {
      final local = toFarmLocal(
        DateTime.utc(2026, 12, 7, 4, 0),
        'Asia/Kolkata',
      );
      expect(local.year, 2026);
      expect(local.month, 12);
      expect(local.day, 7);
      expect(local.hour, 9);
      expect(local.minute, 30);
    });

    test('UTC evening rolls to the next farm-local day in Kolkata', () {
      // 20:00 UTC on Dec 6 == 01:30 IST on Dec 7.
      final local = toFarmLocal(
        DateTime.utc(2026, 12, 6, 20, 0),
        'Asia/Kolkata',
      );
      expect(local.day, 7);
      expect(local.hour, 1);
      expect(local.minute, 30);
    });

    test('DST summer: America/New_York is UTC-4 (EDT)', () {
      final local = toFarmLocal(
        DateTime.utc(2026, 7, 1, 12, 0),
        'America/New_York',
      );
      expect(local.hour, 8);
    });

    test('DST winter: America/New_York is UTC-5 (EST)', () {
      final local = toFarmLocal(
        DateTime.utc(2026, 1, 15, 12, 0),
        'America/New_York',
      );
      expect(local.hour, 7);
    });

    test('negative offset: America/Los_Angeles is UTC-7 in summer', () {
      final local = toFarmLocal(
        DateTime.utc(2026, 7, 1, 12, 0),
        'America/Los_Angeles',
      );
      expect(local.hour, 5);
    });
  });

  group('farmLocalToday', () {
    test('returns the UTC date when timezone is null', () {
      final date = farmLocalToday(
        null,
        now: DateTime.utc(2026, 12, 7, 4, 0),
      );
      expect(date, const Date(2026, 12, 7));
    });

    test('returns the farm-local date when UTC date differs', () {
      // 20:00 UTC Dec 6 == Dec 7 in Kolkata.
      final date = farmLocalToday(
        'Asia/Kolkata',
        now: DateTime.utc(2026, 12, 6, 20, 0),
      );
      expect(date, const Date(2026, 12, 7));
    });

    test('DST fall-back: UTC evening is still previous NY day', () {
      // Nov 1 2026 05:00 UTC == 01:00 EDT (UTC-4) — same date.
      final date = farmLocalToday(
        'America/New_York',
        now: DateTime.utc(2026, 11, 1, 5, 0),
      );
      expect(date, const Date(2026, 11, 1));
    });
  });

  group('Date', () {
    test('formatShort renders "DD MMM YYYY"', () {
      expect(const Date(2026, 12, 7).formatShort(), '07 Dec 2026');
      expect(const Date(2026, 1, 2).formatShort(), '02 Jan 2026');
    });

    test('formatLong renders "Weekday, D Month" in sentence case', () {
      expect(
        const Date(2026, 12, 7).formatLong(),
        'Monday, 7 December',
      );
    });

    test('weekday via Zeller matches known calendar dates', () {
      expect(const Date(2026, 12, 7).weekday, 1); // Monday
      expect(const Date(2026, 12, 6).weekday, 7); // Sunday
      expect(const Date(2026, 12, 1).weekday, 2); // Tuesday
      expect(const Date(2024, 2, 29).weekday, 4); // Thursday (leap)
      expect(const Date(2000, 1, 1).weekday, 6); // Saturday
    });

    test('toDateTime returns a zeroed local calendar date', () {
      final dt = const Date(2026, 12, 7).toDateTime();
      expect(dt.year, 2026);
      expect(dt.month, 12);
      expect(dt.day, 7);
      expect(dt.hour, 0);
      expect(dt.minute, 0);
      expect(dt.second, 0);
    });

    test('Date.fromDateTime copies the calendar fields', () {
      final dt = DateTime(2026, 12, 7, 14, 30);
      expect(Date.fromDateTime(dt), const Date(2026, 12, 7));
    });

    test('equality and hashCode follow the value fields', () {
      expect(const Date(2026, 12, 7), const Date(2026, 12, 7));
      expect(const Date(2026, 12, 7), isNot(const Date(2026, 12, 8)));
      expect(
        const Date(2026, 12, 7).hashCode,
        const Date(2026, 12, 7).hashCode,
      );
    });
  });
}
