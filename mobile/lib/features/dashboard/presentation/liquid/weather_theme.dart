import 'package:flutter/material.dart';

import '../../../weather/presentation/weather_condition_resolver.dart';
import '../../../weather/presentation/weather_theme_resolver.dart';

/// A centralized, reusable weather theme resolver for the dashboard.
///
/// Selection is a pure function of the backend condition and the resolved
/// day/night phase at the *weather location* — never the device timezone.
/// Unknown conditions resolve to a neutral slate-blue theme (never sunny).
class WeatherCardTheme {
  const WeatherCardTheme._();

  /// Approved dashboard weather palettes. Daytime backgrounds stay light and
  /// readable outdoors; night themes use dark near-black gradients.
  static const Map<String, WeatherCardThemeEntry> _palettes = {
    'clear': WeatherCardThemeEntry(
      background: Color(0xFFFFF0CF),
      primaryText: Color(0xFF8C601C),
      condition: MeteoconsCondition.clear,
    ),
    'partlyCloudy': WeatherCardThemeEntry(
      background: Color(0xFFE5F1FA),
      primaryText: Color(0xFF315D70),
      condition: MeteoconsCondition.partlyCloudy,
    ),
    'rainy': WeatherCardThemeEntry(
      background: Color(0xFFDCE5EF),
      primaryText: Color(0xFF3A5877),
      condition: MeteoconsCondition.rain,
    ),
    'overcast': WeatherCardThemeEntry(
      background: Color(0xFFE5E9EC),
      primaryText: Color(0xFF52616C),
      condition: MeteoconsCondition.overcast,
    ),
    'thunderstorm': WeatherCardThemeEntry(
      background: Color(0xFF343B55),
      primaryText: Color(0xFFE6E8FA),
      condition: MeteoconsCondition.thunderstorms,
    ),
    'clearNight': WeatherCardThemeEntry(
      background: Color(0xFF182F49),
      primaryText: Color(0xFFDCEBFF),
      condition: MeteoconsCondition.clear,
    ),
    'foggy': WeatherCardThemeEntry(
      background: Color(0xFFE6EDE9),
      primaryText: Color(0xFF536B65),
      condition: MeteoconsCondition.fog,
    ),
    'rainyNight': WeatherCardThemeEntry(
      background: Color(0xFF233C50),
      primaryText: Color(0xFFC7E0F5),
      condition: MeteoconsCondition.rain,
    ),
  };

  /// Neutral fallback for unknown conditions or unresolved day/night phase.
  static const WeatherCardThemeEntry fallback = WeatherCardThemeEntry(
    background: Color(0xFF46536B),
    primaryText: Color(0xFFB9C7DC),
    condition: MeteoconsCondition.unknown,
  );

  /// Resolves the theme entry for [facts] and [phase].
  ///
  /// Day/night preference order: provider day/night phase, then sunrise/sunset
  /// information, never the device timezone.
  static WeatherCardThemeEntry resolve({
    required WeatherConditionFacts facts,
    required WeatherDayPhase phase,
  }) {
    final isDay = phase == WeatherDayPhase.day;
    final key = _themeKey(facts.condition, isDay);
    return _palettes[key] ?? fallback;
  }

  static String _themeKey(MeteoconsCondition condition, bool isDay) {
    switch (condition) {
      case MeteoconsCondition.clear:
        return isDay ? 'clear' : 'clearNight';
      case MeteoconsCondition.partlyCloudy:
        return 'partlyCloudy';
      case MeteoconsCondition.cloudy:
      case MeteoconsCondition.overcast:
        return 'overcast';
      case MeteoconsCondition.mist:
      case MeteoconsCondition.fog:
        return 'foggy';
      case MeteoconsCondition.drizzle:
      case MeteoconsCondition.lightRain:
      case MeteoconsCondition.rain:
      case MeteoconsCondition.heavyRain:
      case MeteoconsCondition.sleet:
      case MeteoconsCondition.freezingRain:
        return isDay ? 'rainy' : 'rainyNight';
      case MeteoconsCondition.thunderstorms:
        return 'thunderstorm';
      case MeteoconsCondition.snow:
      case MeteoconsCondition.hail:
        return 'overcast';
      case MeteoconsCondition.unknown:
        return 'fallback';
    }
  }
}

/// A single resolved weather card theme.
class WeatherCardThemeEntry {
  const WeatherCardThemeEntry({
    required this.background,
    required this.primaryText,
    required this.condition,
  });

  final Color background;
  final Color primaryText;
  final MeteoconsCondition condition;

  /// Secondary text derived from [primaryText] with reduced opacity.
  Color get secondaryText =>
      primaryText.withValues(alpha: isDark ? 0.82 : 0.72);

  /// Whether the background is dark enough to require light icons/text.
  bool get isDark {
    final luminance = background.computeLuminance();
    return luminance < 0.5;
  }
}
