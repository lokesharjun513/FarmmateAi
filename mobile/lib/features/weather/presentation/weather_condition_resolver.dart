import 'package:flutter/material.dart';

import '../../../core/utils/timezone_utils.dart';
import 'weather_theme_resolver.dart';

/// Centralized Meteocons condition model used by both the dashboard
/// carousel and the existing Weather Details surface.
enum MeteoconsCondition {
  clear,
  partlyCloudy,
  cloudy,
  overcast,
  mist,
  fog,
  drizzle,
  lightRain,
  rain,
  heavyRain,
  thunderstorms,
  hail,
  snow,
  sleet,
  freezingRain,
  unknown,
}

/// Result of resolving the backend code + human condition string.
class WeatherConditionFacts {
  const WeatherConditionFacts({
    required this.condition,
    required this.iconSlug,
    required this.isAnimated,
  });

  final MeteoconsCondition condition;

  /// Exact bundled Meteocons Fill slug (e.g. `partly-cloudy-day`).
  final String iconSlug;

  /// True when a Lottie JSON exists for [iconSlug]; false means the static
  /// SVG fallback under `assets/weather/meteocons/svg/` is used.
  final bool isAnimated;
}

/// Every condition slug that has a vendored Lottie JSON.
const Set<String> meteoconsLottieSlugs = {
  'clear-day',
  'clear-night',
  'partly-cloudy-day',
  'partly-cloudy-night',
  'cloudy',
  'overcast',
  'mist',
  'fog',
  'drizzle',
  'rain',
  'extreme-rain',
  'thunderstorms',
  'thunderstorms-day',
  'thunderstorms-night',
  'snow',
  'sleet',
  'hail',
  'not-available',
};

/// Small static SVG icons (never animated).
const String meteoconsSunriseSlug = 'sunrise';
const String meteoconsSunsetSlug = 'sunset';
const String meteoconsHumiditySlug = 'humidity';
const String meteoconsRaindropSlug = 'raindrop';
const String meteoconsWindSlug = 'wind';

String meteoconsAssetPath(String slug) {
  if (meteoconsLottieSlugs.contains(slug)) {
    return 'assets/weather/meteocons/lottie/$slug.json';
  }
  return 'assets/weather/meteocons/svg/$slug.svg';
}

String meteoconsFallbackSvgPath(String slug) =>
    'assets/weather/meteocons/svg/$slug.svg';

/// Pure classifier shared by dashboard carousel and weather details.
class WeatherConditionResolver {
  const WeatherConditionResolver._();

  /// Classifies Open-Meteo codes first, then falls back to the condition
  /// string. Missing/invalid codes (`< 0`, e.g. -1) never imply clear sky.
  static MeteoconsCondition classify({
    required int weatherCode,
    required String weatherCondition,
  }) {
    if (weatherCode >= 0) {
      final mapped = _fromOpenMeteoCode(weatherCode);
      if (mapped != null) return mapped;
    }
    return _fromString(weatherCondition);
  }

  /// Catalog key for a human-readable condition label, or null when the
  /// provider's own text is the only honest description.
  static String? localizationKey(MeteoconsCondition condition) {
    return switch (condition) {
      MeteoconsCondition.clear => 'lwConditionClear',
      MeteoconsCondition.partlyCloudy => 'lwConditionPartlyCloudy',
      MeteoconsCondition.cloudy => 'lwConditionCloudy',
      MeteoconsCondition.overcast => 'lwConditionOvercast',
      MeteoconsCondition.mist => 'lwConditionMist',
      MeteoconsCondition.fog => 'lwConditionFog',
      MeteoconsCondition.drizzle => 'lwConditionDrizzle',
      MeteoconsCondition.lightRain => 'lwConditionLightRain',
      MeteoconsCondition.rain => 'lwConditionRain',
      MeteoconsCondition.heavyRain => 'lwConditionHeavyRain',
      MeteoconsCondition.thunderstorms => 'lwConditionThunderstorms',
      MeteoconsCondition.hail => 'lwConditionHail',
      MeteoconsCondition.snow => 'lwConditionSnow',
      MeteoconsCondition.sleet => 'lwConditionSleet',
      MeteoconsCondition.freezingRain => 'lwConditionFreezingRain',
      MeteoconsCondition.unknown => null,
    };
  }

  static MeteoconsCondition? _fromOpenMeteoCode(int code) {
    switch (code) {
      case 0:
        return MeteoconsCondition.clear;
      case 1:
      case 2:
        return MeteoconsCondition.partlyCloudy;
      case 3:
        return MeteoconsCondition.overcast;
      case 45:
        return MeteoconsCondition.mist;
      case 48:
        return MeteoconsCondition.fog;
      case 51:
      case 53:
      case 55:
        return MeteoconsCondition.drizzle;
      case 56:
      case 57:
      case 66:
      case 67:
        return MeteoconsCondition.freezingRain;
      case 61:
      case 80:
        return MeteoconsCondition.lightRain;
      case 63:
      case 81:
        return MeteoconsCondition.rain;
      case 65:
      case 82:
        return MeteoconsCondition.heavyRain;
      case 71:
      case 73:
      case 75:
      case 77:
      case 85:
      case 86:
        return MeteoconsCondition.snow;
      case 95:
      case 96:
      case 99:
        return MeteoconsCondition.thunderstorms;
      default:
        // Includes legacy/provider-specific codes such as 1000, which must
        // use the condition string instead of being guessed.
        return null;
    }
  }

  static MeteoconsCondition _fromString(String condition) {
    final value = condition.trim().toLowerCase();
    if (value.isEmpty) return MeteoconsCondition.unknown;

    if (value.contains('thunder') ||
        value.contains('storm') ||
        value.contains('lightning')) {
      return MeteoconsCondition.thunderstorms;
    }
    if (value.contains('hail')) {
      return MeteoconsCondition.hail;
    }
    if (value.contains('freezing rain') ||
        value.contains('freezing drizzle') ||
        value.contains('ice pellets')) {
      return MeteoconsCondition.freezingRain;
    }
    if (value.contains('sleet')) {
      return MeteoconsCondition.sleet;
    }
    if (value.contains('snow') || value.contains('blizzard')) {
      return MeteoconsCondition.snow;
    }
    if (value.contains('drizzle')) {
      return MeteoconsCondition.drizzle;
    }
    if (value.contains('heavy rain') ||
        value.contains('extreme rain') ||
        value.contains('torrential')) {
      return MeteoconsCondition.heavyRain;
    }
    if (value.contains('light rain') ||
        value.contains('light shower') ||
        value.contains('patchy rain')) {
      return MeteoconsCondition.lightRain;
    }
    if (value.contains('rain') ||
        value.contains('shower') ||
        value.contains('precipitation')) {
      return MeteoconsCondition.rain;
    }
    if (value.contains('fog')) {
      return MeteoconsCondition.fog;
    }
    if (value.contains('mist')) {
      return MeteoconsCondition.mist;
    }
    if (value.contains('haze') ||
        value.contains('smoke') ||
        value.contains('dust')) {
      return MeteoconsCondition.fog;
    }
    if (value.contains('overcast')) {
      return MeteoconsCondition.overcast;
    }
    if (value.contains('partly') ||
        value.contains('scattered') ||
        value.contains('few clouds') ||
        value.contains('mainly clear')) {
      return MeteoconsCondition.partlyCloudy;
    }
    if (value.contains('cloud')) {
      return MeteoconsCondition.cloudy;
    }
    if (value.contains('clear') ||
        value.contains('sunny') ||
        value.contains('sun') ||
        value.contains('fair')) {
      return MeteoconsCondition.clear;
    }
    return MeteoconsCondition.unknown;
  }

  static String slugFor({
    required MeteoconsCondition condition,
    required bool isDay,
  }) {
    switch (condition) {
      case MeteoconsCondition.clear:
        return isDay ? 'clear-day' : 'clear-night';
      case MeteoconsCondition.partlyCloudy:
        return isDay ? 'partly-cloudy-day' : 'partly-cloudy-night';
      case MeteoconsCondition.cloudy:
        return 'cloudy';
      case MeteoconsCondition.overcast:
        return 'overcast';
      case MeteoconsCondition.mist:
        return 'mist';
      case MeteoconsCondition.fog:
        return 'fog';
      case MeteoconsCondition.drizzle:
        return 'drizzle';
      case MeteoconsCondition.lightRain:
      case MeteoconsCondition.rain:
        return 'rain';
      case MeteoconsCondition.heavyRain:
        return 'extreme-rain';
      case MeteoconsCondition.thunderstorms:
        return isDay ? 'thunderstorms-day' : 'thunderstorms-night';
      case MeteoconsCondition.hail:
        return 'hail';
      case MeteoconsCondition.snow:
        return 'snow';
      case MeteoconsCondition.sleet:
        return 'sleet';
      case MeteoconsCondition.freezingRain:
        // Upstream has no freezing-rain slug; sleet is the closest Fill icon.
        return 'sleet';
      case MeteoconsCondition.unknown:
        return 'not-available';
    }
  }

  /// Resolves icon facts from a weather model's code/string + day/night.
  static WeatherConditionFacts resolve({
    required int weatherCode,
    required String weatherCondition,
    required bool isDay,
    bool? isNightOverride,
  }) {
    final condition = classify(
      weatherCode: weatherCode,
      weatherCondition: weatherCondition,
    );
    final night = isNightOverride ?? !isDay;
    final slug = slugFor(condition: condition, isDay: !night);
    return WeatherConditionFacts(
      condition: condition,
      iconSlug: slug,
      isAnimated: meteoconsLottieSlugs.contains(slug),
    );
  }
}

// ---------------------------------------------------------------------------
// Dashboard weather gradients (separate from the approved Weather Details
// palettes in weather_visual_theme.dart, which remain unchanged).
// ---------------------------------------------------------------------------

@immutable
class DashboardWeatherPalette {
  const DashboardWeatherPalette({
    required this.name,
    required this.colors,
    this.scrimOpacity = 0.14,
  });

  final String name;
  final List<Color> colors;
  final double scrimOpacity;
}

class DashboardWeatherGradientResolver {
  const DashboardWeatherGradientResolver._();

  static const sunny = DashboardWeatherPalette(
    name: 'sunny',
    colors: [Color(0xFF2979B9), Color(0xFF83C5ED)],
    scrimOpacity: 0.16,
  );
  static const rainy = DashboardWeatherPalette(
    name: 'rainy',
    colors: [Color(0xFF18264B), Color(0xFF4F7A9E)],
  );
  static const cloudy = DashboardWeatherPalette(
    name: 'cloudy',
    colors: [Color(0xFF52677C), Color(0xFF92A7BA)],
    scrimOpacity: 0.16,
  );
  static const night = DashboardWeatherPalette(
    name: 'night',
    colors: [Color(0xFF10182F), Color(0xFF303E69)],
  );
  static const thunderstorm = DashboardWeatherPalette(
    name: 'thunderstorm',
    colors: [Color(0xFF24233D), Color(0xFF585679)],
  );
  static const sunset = DashboardWeatherPalette(
    name: 'sunset',
    colors: [Color(0xFF414B79), Color(0xFFC78D70)],
    scrimOpacity: 0.16,
  );

  /// Picks a semantic palette from the real condition code/string and the
  /// location-local day/night phase. Unknown or stale data never resolves
  /// to the sunny palette.
  static DashboardWeatherPalette resolve({
    required int weatherCode,
    required String weatherCondition,
    required DateTime? sunrise,
    required DateTime? sunset,
    required String? timezone,
    DateTime? nowUtc,
    DateTime? fetchedAt,
    DateTime? lastUpdated,
  }) {
    final condition = WeatherConditionResolver.classify(
      weatherCode: weatherCode,
      weatherCondition: weatherCondition,
    );
    final now = (nowUtc ?? utcNow()).toUtc();
    final phase = WeatherThemeResolver.dayPhase(
      sunriseUtc: sunrise,
      sunsetUtc: sunset,
      ianaTimezone: timezone,
      nowUtc: now,
      fetchedAt: fetchedAt,
      lastUpdated: lastUpdated,
    );

    if (condition == MeteoconsCondition.unknown) {
      return phase == WeatherDayPhase.night ? night : cloudy;
    }
    if (condition == MeteoconsCondition.thunderstorms) {
      return thunderstorm;
    }
    if (condition == MeteoconsCondition.drizzle ||
        condition == MeteoconsCondition.lightRain ||
        condition == MeteoconsCondition.rain ||
        condition == MeteoconsCondition.heavyRain ||
        condition == MeteoconsCondition.sleet ||
        condition == MeteoconsCondition.freezingRain) {
      return rainy;
    }

    if (phase == WeatherDayPhase.unknown) {
      // Missing/stale solar data cannot prove it is daytime.
      return cloudy;
    }
    if (phase == WeatherDayPhase.night) {
      return night;
    }

    // Daytime from here on.
    if (condition == MeteoconsCondition.clear ||
        condition == MeteoconsCondition.partlyCloudy) {
      if (_isNearSunset(sunset: sunset, timezone: timezone, nowUtc: now)) {
        return DashboardWeatherGradientResolver.sunset;
      }
      return condition == MeteoconsCondition.clear ? sunny : cloudy;
    }

    return cloudy;
  }

  static bool _isNearSunset({
    required DateTime? sunset,
    required String? timezone,
    required DateTime nowUtc,
  }) {
    if (sunset == null) return false;
    try {
      final localSunset = toFarmLocal(sunset.toUtc(), timezone);
      final localNow = toFarmLocal(nowUtc, timezone);
      final diff = localSunset.difference(localNow);
      return !diff.isNegative && diff <= const Duration(minutes: 60);
    } catch (_) {
      return false;
    }
  }
}
