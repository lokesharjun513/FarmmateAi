import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/features/weather/presentation/weather_condition_resolver.dart';

void main() {
  group('WeatherConditionResolver.classify', () {
    test('maps Open-Meteo codes', () {
      MeteoconsCondition classify(int code) =>
          WeatherConditionResolver.classify(
            weatherCode: code,
            weatherCondition: '',
          );

      expect(classify(0), MeteoconsCondition.clear);
      expect(classify(2), MeteoconsCondition.partlyCloudy);
      expect(classify(3), MeteoconsCondition.overcast);
      expect(classify(45), MeteoconsCondition.mist);
      expect(classify(48), MeteoconsCondition.fog);
      expect(classify(53), MeteoconsCondition.drizzle);
      expect(classify(61), MeteoconsCondition.lightRain);
      expect(classify(65), MeteoconsCondition.heavyRain);
      expect(classify(71), MeteoconsCondition.snow);
      expect(classify(95), MeteoconsCondition.thunderstorms);
    });

    test('a missing code never implies clear sky', () {
      expect(
        WeatherConditionResolver.classify(
          weatherCode: -1,
          weatherCondition: 'Weird',
        ),
        MeteoconsCondition.unknown,
      );
    });

    test('provider-specific codes fall back to the condition string', () {
      expect(
        WeatherConditionResolver.classify(
          weatherCode: 1000,
          weatherCondition: 'Sunny',
        ),
        MeteoconsCondition.clear,
      );
    });

    test('classifies legacy condition strings', () {
      MeteoconsCondition classify(String condition) =>
          WeatherConditionResolver.classify(
            weatherCode: -1,
            weatherCondition: condition,
          );

      expect(classify('Thunderstorm'), MeteoconsCondition.thunderstorms);
      expect(classify('Patchy light rain'), MeteoconsCondition.lightRain);
      expect(classify('Light rain shower'), MeteoconsCondition.lightRain);
      expect(classify('Heavy rain'), MeteoconsCondition.heavyRain);
      expect(classify('Partly cloudy'), MeteoconsCondition.partlyCloudy);
      expect(classify('Overcast'), MeteoconsCondition.overcast);
      expect(classify('Haze'), MeteoconsCondition.fog);
      expect(classify('Blizzard'), MeteoconsCondition.snow);
      expect(classify(''), MeteoconsCondition.unknown);
    });
  });

  group('localizationKey', () {
    test('known conditions have catalog entries; unknown stays honest', () {
      for (final condition in MeteoconsCondition.values) {
        final key = WeatherConditionResolver.localizationKey(condition);
        if (condition == MeteoconsCondition.unknown) {
          expect(key, isNull);
          continue;
        }
        expect(key, isNotNull, reason: 'missing key for $condition');
        expect(
          AppLocalizations.allKeys,
          contains(key),
          reason: '$key is not in any catalog',
        );
      }
    });
  });

  group('slugFor', () {
    test('uses day and night variants', () {
      expect(
        WeatherConditionResolver.slugFor(
          condition: MeteoconsCondition.clear,
          isDay: true,
        ),
        'clear-day',
      );
      expect(
        WeatherConditionResolver.slugFor(
          condition: MeteoconsCondition.clear,
          isDay: false,
        ),
        'clear-night',
      );
      expect(
        WeatherConditionResolver.slugFor(
          condition: MeteoconsCondition.partlyCloudy,
          isDay: false,
        ),
        'partly-cloudy-night',
      );
      expect(
        WeatherConditionResolver.slugFor(
          condition: MeteoconsCondition.thunderstorms,
          isDay: false,
        ),
        'thunderstorms-night',
      );
    });

    test('every resolved slug has a bundled Meteocons asset', () {
      for (final condition in MeteoconsCondition.values) {
        for (final isDay in [true, false]) {
          final slug = WeatherConditionResolver.slugFor(
            condition: condition,
            isDay: isDay,
          );
          final hasLottie = File(
            'assets/weather/meteocons/lottie/$slug.json',
          ).existsSync();
          final hasSvg = File(
            'assets/weather/meteocons/svg/$slug.svg',
          ).existsSync();
          expect(
            hasLottie || hasSvg,
            isTrue,
            reason: 'missing bundled asset for $slug',
          );
        }
      }

      for (final slug in [
        meteoconsSunriseSlug,
        meteoconsSunsetSlug,
        meteoconsHumiditySlug,
        meteoconsRaindropSlug,
        meteoconsWindSlug,
      ]) {
        expect(
          File('assets/weather/meteocons/svg/$slug.svg').existsSync(),
          isTrue,
          reason: 'missing static asset for $slug',
        );
      }
    });

    test('resolve reports animation availability honestly', () {
      final animated = WeatherConditionResolver.resolve(
        weatherCode: 0,
        weatherCondition: 'Sunny',
        isDay: true,
      );
      expect(animated.condition, MeteoconsCondition.clear);
      expect(animated.iconSlug, 'clear-day');
      expect(animated.isAnimated, isTrue);

      final nightOverride = WeatherConditionResolver.resolve(
        weatherCode: 0,
        weatherCondition: 'Sunny',
        isDay: true,
        isNightOverride: true,
      );
      expect(nightOverride.iconSlug, 'clear-night');
    });
  });

  group('DashboardWeatherGradientResolver', () {
    final sunrise = DateTime.utc(2026, 12, 8, 1, 6);
    final sunset = DateTime.utc(2026, 12, 8, 12, 45);

    DashboardWeatherPalette resolve({
      required int weatherCode,
      required String condition,
      required DateTime nowUtc,
    }) {
      return DashboardWeatherGradientResolver.resolve(
        weatherCode: weatherCode,
        weatherCondition: condition,
        sunrise: sunrise,
        sunset: sunset,
        timezone: 'Asia/Kolkata',
        nowUtc: nowUtc,
      );
    }

    test('unknown condition never resolves to sunny', () {
      final palette = resolve(
        weatherCode: -1,
        condition: 'Weird',
        nowUtc: DateTime.utc(2026, 12, 8, 6),
      );
      expect(palette, isNot(DashboardWeatherGradientResolver.sunny));
    });

    test('clear day is sunny, night is night', () {
      expect(
        resolve(
          weatherCode: 0,
          condition: 'Sunny',
          nowUtc: DateTime.utc(2026, 12, 8, 6),
        ),
        DashboardWeatherGradientResolver.sunny,
      );
      expect(
        resolve(
          weatherCode: 0,
          condition: 'Sunny',
          nowUtc: DateTime.utc(2026, 12, 8, 18),
        ),
        DashboardWeatherGradientResolver.night,
      );
    });

    test('rain and thunderstorm use their semantic palettes', () {
      expect(
        resolve(
          weatherCode: 61,
          condition: 'Light rain',
          nowUtc: DateTime.utc(2026, 12, 8, 6),
        ),
        DashboardWeatherGradientResolver.rainy,
      );
      expect(
        resolve(
          weatherCode: 95,
          condition: 'Thunderstorm',
          nowUtc: DateTime.utc(2026, 12, 8, 6),
        ),
        DashboardWeatherGradientResolver.thunderstorm,
      );
    });
  });
}
