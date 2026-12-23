import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/dashboard/presentation/liquid/greeting_period.dart';

void main() {
  group('GreetingPeriod.forTime', () {
    test('00:00-04:59 is Good night', () {
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 0, 0)),
        GreetingPeriod.night,
      );
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 4, 59, 59)),
        GreetingPeriod.night,
      );
    });

    test('05:00-11:59 is Good morning', () {
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 5, 0)),
        GreetingPeriod.morning,
      );
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 11, 59, 59)),
        GreetingPeriod.morning,
      );
    });

    test('12:00-16:59 is Good afternoon', () {
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 12, 0)),
        GreetingPeriod.afternoon,
      );
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 16, 59, 59)),
        GreetingPeriod.afternoon,
      );
    });

    test('17:00-20:59 is Good evening', () {
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 17, 0)),
        GreetingPeriod.evening,
      );
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 20, 59, 59)),
        GreetingPeriod.evening,
      );
    });

    test('21:00-23:59 is Good night', () {
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 21, 0)),
        GreetingPeriod.night,
      );
      expect(
        GreetingPeriod.forTime(DateTime(2026, 12, 23, 23, 59, 59)),
        GreetingPeriod.night,
      );
    });

    test('period changes exactly at each boundary', () {
      for (final hour in [5, 12, 17, 21]) {
        final justBefore = DateTime(
          2026,
          12,
          23,
          hour,
        ).subtract(const Duration(seconds: 1));
        expect(
          GreetingPeriod.forTime(justBefore),
          isNot(GreetingPeriod.forTime(DateTime(2026, 12, 23, hour))),
        );
      }
    });
  });

  group('GreetingPeriod.nextChangeAfter', () {
    test('returns the next boundary within the same day', () {
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 4, 59)),
        DateTime(2026, 12, 23, 5),
      );
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 9, 30)),
        DateTime(2026, 12, 23, 12),
      );
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 13, 0)),
        DateTime(2026, 12, 23, 17),
      );
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 18, 45)),
        DateTime(2026, 12, 23, 21),
      );
    });

    test('rolls over to midnight after the last boundary', () {
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 21, 0)),
        DateTime(2026, 12, 24),
      );
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 23, 59)),
        DateTime(2026, 12, 24),
      );
    });

    test('is strictly after the given instant at a boundary', () {
      expect(
        GreetingPeriod.nextChangeAfter(DateTime(2026, 12, 23, 5, 0)),
        DateTime(2026, 12, 23, 12),
      );
    });
  });
}
