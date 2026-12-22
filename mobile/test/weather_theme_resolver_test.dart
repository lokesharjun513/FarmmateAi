// Unit tests for the dynamic weather theme system:
// condition classification, day/night phase resolution, and the
// kind × phase → visual theme mapping.
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/core/utils/timezone_utils.dart';
import 'package:mobile/features/weather/presentation/weather_theme_resolver.dart';
import 'package:mobile/features/weather/presentation/weather_visual_theme.dart';

void main() {
  setUpAll(ensureTimeZonesInitialized);

  group('classifyWeatherKind', () {
    test('Open-Meteo weather codes map to the right family', () {
      // Code 0 is a valid Open-Meteo code (clear sky). It maps to sunny when
      // the condition contains 'clear', 'sun', or 'fair'.
      expect(weatherKindFrom(weatherCode: 0, weatherCondition: 'Clear Sky'),
          WeatherConditionKind.sunny);
      expect(weatherKindFrom(weatherCode: 1, weatherCondition: 'x'),
          WeatherConditionKind.partlyCloudy);
      expect(weatherKindFrom(weatherCode: 2, weatherCondition: 'x'),
          WeatherConditionKind.partlyCloudy);
      expect(weatherKindFrom(weatherCode: 3, weatherCondition: 'x'),
          WeatherConditionKind.cloudy);
      expect(weatherKindFrom(weatherCode: 45, weatherCondition: 'x'),
          WeatherConditionKind.fog);
      expect(weatherKindFrom(weatherCode: 48, weatherCondition: 'x'),
          WeatherConditionKind.fog);
      expect(weatherKindFrom(weatherCode: 51, weatherCondition: 'x'),
          WeatherConditionKind.rain);
      expect(weatherKindFrom(weatherCode: 61, weatherCondition: 'x'),
          WeatherConditionKind.rain);
      expect(weatherKindFrom(weatherCode: 80, weatherCondition: 'x'),
          WeatherConditionKind.rain);
      expect(weatherKindFrom(weatherCode: 71, weatherCondition: 'x'),
          WeatherConditionKind.snow);
      expect(weatherKindFrom(weatherCode: 77, weatherCondition: 'x'),
          WeatherConditionKind.snow);
      expect(weatherKindFrom(weatherCode: 85, weatherCondition: 'x'),
          WeatherConditionKind.snow);
      expect(weatherKindFrom(weatherCode: 95, weatherCondition: 'x'),
          WeatherConditionKind.thunderstorm);
      expect(weatherKindFrom(weatherCode: 99, weatherCondition: 'x'),
          WeatherConditionKind.thunderstorm);
    });

    test('string fallback is used when the code is not informative', () {
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Partly cloudy'),
          WeatherConditionKind.partlyCloudy);
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Light rain shower'),
          WeatherConditionKind.rain);
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Thunderstorms'),
          WeatherConditionKind.thunderstorm);
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Heavy snow'),
          WeatherConditionKind.snow);
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Haze'),
          WeatherConditionKind.fog);
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Overcast'),
          WeatherConditionKind.cloudy);
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Clear Sky'),
          WeatherConditionKind.sunny);
    });

    test('unknown conditions are never guessed as sunny', () {
      expect(weatherKindFrom(weatherCode: 1000, weatherCondition: 'Something else'),
          WeatherConditionKind.unknown);
      expect(weatherKindFrom(weatherCode: -1, weatherCondition: ''),
          WeatherConditionKind.unknown);
    });
  });

  group('WeatherThemeResolver.dayPhase', () {
    // Asia/Kolkata: sunrise 01:06Z = 06:36 IST, sunset 12:45Z = 18:15 IST.
    final sunrise = DateTime.utc(2026, 12, 8, 1, 6);
    final sunset = DateTime.utc(2026, 12, 8, 12, 45);

    WeatherDayPhase phase(DateTime now,
        {DateTime? sr, DateTime? ss, String? tz = 'Asia/Kolkata', DateTime? fetchedAt}) {
      return WeatherThemeResolver.dayPhase(
        sunriseUtc: sr ?? sunrise,
        sunsetUtc: ss ?? sunset,
        ianaTimezone: tz,
        nowUtc: now,
        fetchedAt: fetchedAt,
      );
    }

    test('day when location-local now is between sunrise and sunset', () {
      // 07:00Z = 12:30 IST — midday in Kolkata.
      expect(phase(DateTime.utc(2026, 12, 8, 7, 0)), WeatherDayPhase.day);
    });

    test('midnight rollover resolves unknown — yesterday\'s sun times are not extrapolated', () {
      // 23:00Z = 04:30 IST on 2026-12-09. The only solar data we have
      // is for 2026-12-08 (local date), so the pair belongs to the
      // previous cycle: unknown (neutral), never a guessed phase.
      expect(phase(DateTime.utc(2026, 12, 8, 23, 0)), WeatherDayPhase.unknown);
    });

    test('night after local sunset', () {
      // 15:00Z = 20:30 IST — after sunset.
      expect(phase(DateTime.utc(2026, 12, 8, 15, 0)), WeatherDayPhase.night);
    });

    test('exact sunrise instant is day; one minute before is night', () {
      // [sunrise, sunset) is daylight — the sun is up at sunrise itself.
      expect(phase(DateTime.utc(2026, 12, 8, 1, 5)), WeatherDayPhase.night);
      expect(phase(DateTime.utc(2026, 12, 8, 1, 6)), WeatherDayPhase.day);
    });

    test('exact sunset instant is night; one minute before is day', () {
      expect(phase(DateTime.utc(2026, 12, 8, 12, 44)), WeatherDayPhase.day);
      expect(phase(DateTime.utc(2026, 12, 8, 12, 45)), WeatherDayPhase.night);
    });

    test('missing sunrise or sunset resolves unknown', () {
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: null,
          sunsetUtc: sunset,
          ianaTimezone: 'Asia/Kolkata',
          nowUtc: DateTime.utc(2026, 12, 8, 7, 0),
        ),
        WeatherDayPhase.unknown,
      );
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sunrise,
          sunsetUtc: null,
          ianaTimezone: 'Asia/Kolkata',
          nowUtc: DateTime.utc(2026, 12, 8, 7, 0),
        ),
        WeatherDayPhase.unknown,
      );
    });

    test('inverted sunrise/sunset resolves unknown', () {
      expect(
        phase(DateTime.utc(2026, 12, 8, 7, 0), sr: sunset, ss: sunrise),
        WeatherDayPhase.unknown,
      );
    });

    test('stale payload (>48h) resolves unknown even with valid sun times', () {
      final now = DateTime.utc(2026, 12, 10, 7, 0);
      final staleFetchedAt = now.subtract(const Duration(hours: 60));
      expect(
        phase(now, fetchedAt: staleFetchedAt),
        WeatherDayPhase.unknown,
      );
    });

    test('yesterday\'s sun times within 48h do not drive today\'s phase', () {
      // Fresh payload (fetched 20h ago) carrying yesterday's sun times
      // (sunrise 01:06Z / sunset 12:45Z on 2026-12-07). Now is 07:00Z
      // on 2026-12-08 → local calendar dates differ → the pair belongs
      // to yesterday's cycle → unknown. Freshness alone (step 2) does
      // not make stale-for-calendar solar data valid (step 3).
      final now = DateTime.utc(2026, 12, 8, 7, 0);
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: DateTime.utc(2026, 12, 7, 1, 6),
          sunsetUtc: DateTime.utc(2026, 12, 7, 12, 45),
          ianaTimezone: 'Asia/Kolkata',
          nowUtc: now,
          fetchedAt: now.subtract(const Duration(hours: 20)),
        ),
        WeatherDayPhase.unknown,
      );
    });

    test('sun times from a different calendar cycle are not trusted', () {
      // Both sun times fall on 2026-12-09 (local) while now is on
      // 2026-12-08 → unknown, regardless of absolute hour distance.
      final now = DateTime.utc(2026, 12, 8, 7, 0);
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: now.add(const Duration(hours: 13)),
          sunsetUtc: now.add(const Duration(hours: 24)),
          ianaTimezone: 'Asia/Kolkata',
          nowUtc: now,
          fetchedAt: now,
        ),
        WeatherDayPhase.unknown,
      );
    });

    test('fresh payload stays resolvable', () {
      final now = DateTime.utc(2026, 12, 8, 7, 0);
      expect(
        phase(now, fetchedAt: now.subtract(const Duration(minutes: 2))),
        WeatherDayPhase.day,
      );
    });

    test('lastUpdated is used as freshness fallback when fetchedAt is absent', () {
      final now = DateTime.utc(2026, 12, 8, 7, 0);
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sunrise,
          sunsetUtc: sunset,
          ianaTimezone: 'Asia/Kolkata',
          nowUtc: now,
          lastUpdated: now.subtract(const Duration(minutes: 5)),
        ),
        WeatherDayPhase.day,
      );
    });

    test('unknown timezone still resolves ordering via UTC instants', () {
      expect(phase(DateTime.utc(2026, 12, 8, 7, 0), tz: null),
          WeatherDayPhase.day);
      expect(phase(DateTime.utc(2026, 12, 8, 15, 0), tz: null),
          WeatherDayPhase.night);
    });

    test('daylight crossing local midnight stays valid on both dates', () {
      // Atlantic/Reykjavik (UTC+0) in June: sunrise 02:55 on 2026-06-21,
      // sunset 00:05 on 2026-06-22 — the daylight interval spans midnight.
      final sr = DateTime.utc(2026, 6, 21, 2, 55);
      final ss = DateTime.utc(2026, 6, 22, 0, 5);

      // Before sunrise on the sunrise date → night.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'Atlantic/Reykjavik',
          nowUtc: DateTime.utc(2026, 6, 21, 1, 0),
        ),
        WeatherDayPhase.night,
      );
      // Late on the sunrise date (still before midnight) → day.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'Atlantic/Reykjavik',
          nowUtc: DateTime.utc(2026, 6, 21, 23, 30),
        ),
        WeatherDayPhase.day,
      );
      // Just before sunset on the next local date → day.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'Atlantic/Reykjavik',
          nowUtc: DateTime.utc(2026, 6, 22, 0, 3),
        ),
        WeatherDayPhase.day,
      );
      // After sunset on the next local date → night.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'Atlantic/Reykjavik',
          nowUtc: DateTime.utc(2026, 6, 22, 1, 0),
        ),
        WeatherDayPhase.night,
      );
    });

    test('DST spring-forward day uses mixed offsets correctly', () {
      // America/New_York on 2026-03-08 (US DST starts 02:00 EST → 03:00
      // EDT). Sunrise 06:15 EST (= 11:15Z), sunset 18:53 EDT (= 22:53Z);
      // morning stamps are EST, evening stamps are EDT on the same date.
      final sr = DateTime.utc(2026, 3, 8, 11, 15);
      final ss = DateTime.utc(2026, 3, 8, 22, 53);

      // 10:00Z = 05:00 EST — before sunrise on the transition day.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'America/New_York',
          nowUtc: DateTime.utc(2026, 3, 8, 10, 0),
          fetchedAt: DateTime.utc(2026, 3, 8, 9, 58),
        ),
        WeatherDayPhase.night,
      );
      // 20:00Z = 16:00 EDT — daytime.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'America/New_York',
          nowUtc: DateTime.utc(2026, 3, 8, 20, 0),
          fetchedAt: DateTime.utc(2026, 3, 8, 19, 58),
        ),
        WeatherDayPhase.day,
      );
      // 23:30Z = 19:30 EDT — after sunset.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: sr,
          sunsetUtc: ss,
          ianaTimezone: 'America/New_York',
          nowUtc: DateTime.utc(2026, 3, 8, 23, 30),
          fetchedAt: DateTime.utc(2026, 3, 8, 19, 58),
        ),
        WeatherDayPhase.night,
      );
    });

    test('polar day/night (missing sun times) resolve unknown', () {
      // Open-Meteo reports no sunset in polar summer (midnight sun) and
      // no sunrise in polar winter. Both cases must resolve unknown and
      // never guess a phase.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: DateTime.utc(2026, 6, 21, 2, 55),
          sunsetUtc: null,
          ianaTimezone: 'Atlantic/Reykjavik',
          nowUtc: DateTime.utc(2026, 6, 21, 12, 0),
        ),
        WeatherDayPhase.unknown,
      );
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: null,
          sunsetUtc: DateTime.utc(2026, 12, 21, 15, 5),
          ianaTimezone: 'Atlantic/Reykjavik',
          nowUtc: DateTime.utc(2026, 12, 21, 12, 0),
        ),
        WeatherDayPhase.unknown,
      );
    });

    test('DST: same UTC instant is day in July New York but night in December', () {
      // New York in July is EDT (UTC-4): 20:00Z = 16:00 EDT, between
      // a 7:00–19:30 daylight span → day.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: DateTime.utc(2026, 7, 8, 11, 0),
          sunsetUtc: DateTime.utc(2026, 7, 8, 23, 30),
          ianaTimezone: 'America/New_York',
          nowUtc: DateTime.utc(2026, 7, 8, 20, 0),
          fetchedAt: DateTime.utc(2026, 7, 8, 19, 58),
        ),
        WeatherDayPhase.day,
      );
      // New York in December is EST (UTC-5): 23:00Z = 18:00 EST, after
      // an 8:00–17:30 daylight span → night.
      expect(
        WeatherThemeResolver.dayPhase(
          sunriseUtc: DateTime.utc(2026, 12, 8, 13, 0),
          sunsetUtc: DateTime.utc(2026, 12, 8, 22, 30),
          ianaTimezone: 'America/New_York',
          nowUtc: DateTime.utc(2026, 12, 8, 23, 0),
          fetchedAt: DateTime.utc(2026, 12, 8, 19, 58),
        ),
        WeatherDayPhase.night,
      );
    });
  });

  group('WeatherThemeResolver.resolve', () {
    test('every condition maps to its approved day palette', () {
      const cases = <(WeatherConditionKind, WeatherVisualTheme)>[
        (WeatherConditionKind.sunny, WeatherVisualTheme.sunnyDay),
        (WeatherConditionKind.partlyCloudy, WeatherVisualTheme.partlyCloudyDay),
        (WeatherConditionKind.cloudy, WeatherVisualTheme.cloudyDay),
        (WeatherConditionKind.rain, WeatherVisualTheme.rainDay),
        (WeatherConditionKind.thunderstorm, WeatherVisualTheme.thunderstormDay),
        (WeatherConditionKind.fog, WeatherVisualTheme.fogDay),
        (WeatherConditionKind.snow, WeatherVisualTheme.snowDay),
      ];
      for (final (kind, expected) in cases) {
        expect(
          WeatherThemeResolver.resolve(kind, WeatherDayPhase.day),
          same(expected),
          reason: '$kind day theme',
        );
      }
    });

    test('every condition maps to its approved night palette', () {
      const cases = <(WeatherConditionKind, WeatherVisualTheme)>[
        (WeatherConditionKind.sunny, WeatherVisualTheme.clearNight),
        (WeatherConditionKind.partlyCloudy, WeatherVisualTheme.partlyCloudyNight),
        (WeatherConditionKind.cloudy, WeatherVisualTheme.cloudyNight),
        (WeatherConditionKind.rain, WeatherVisualTheme.rainNight),
        (WeatherConditionKind.thunderstorm, WeatherVisualTheme.thunderstormNight),
        (WeatherConditionKind.fog, WeatherVisualTheme.fogNight),
        (WeatherConditionKind.snow, WeatherVisualTheme.snowNight),
      ];
      for (final (kind, expected) in cases) {
        expect(
          WeatherThemeResolver.resolve(kind, WeatherDayPhase.night),
          same(expected),
          reason: '$kind night theme',
        );
      }
    });

    test('unknown condition resolves neutral even with a known phase', () {
      expect(
        WeatherThemeResolver.resolve(WeatherConditionKind.unknown, WeatherDayPhase.day),
        same(WeatherVisualTheme.unknown),
      );
      expect(
        WeatherThemeResolver.resolve(WeatherConditionKind.unknown, WeatherDayPhase.night),
        same(WeatherVisualTheme.unknown),
      );
    });

    test('unknown phase resolves neutral even for a sunny condition', () {
      expect(
        WeatherThemeResolver.resolve(WeatherConditionKind.sunny, WeatherDayPhase.unknown),
        same(WeatherVisualTheme.unknown),
      );
    });

    test('night sunny uses clear night, never the sunny-day palette', () {
      final theme = WeatherThemeResolver.resolve(
          WeatherConditionKind.sunny, WeatherDayPhase.night);
      expect(theme, same(WeatherVisualTheme.clearNight));
      expect(theme.gradientColors, isNot(equals(WeatherVisualTheme.sunnyDay.gradientColors)));
    });
  });
}
