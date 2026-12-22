import 'package:flutter/material.dart';

import 'weather_condition_resolver.dart';

/// Classifies an observed weather condition into a visual family that
/// drives both the dynamic background theme and the condition icon.
///
/// Classification is a pure function of the backend weather code (when
/// non-zero) with a string fallback, mirroring the legacy `contains`
/// matching used across the app — never guesses unknown conditions as
/// sunny.
enum WeatherConditionKind {
  sunny,
  partlyCloudy,
  cloudy,
  rain,
  thunderstorm,
  fog,
  snow,
  unknown,
}

/// Backend weather codes follow the Open-Meteo convention (0 = clear,
/// 1–3 = cloud cover, 45/48 = fog, 51–67 = rain/drizzle, 71–77 = snow,
/// 80–86 = showers, 95–99 = thunderstorm).
int classifyWeatherKind({
  required int weatherCode,
  required String weatherCondition,
}) {
  final condition = WeatherConditionResolver.classify(
    weatherCode: weatherCode,
    weatherCondition: weatherCondition,
  );
  final kind = switch (condition) {
    MeteoconsCondition.clear => WeatherConditionKind.sunny,
    MeteoconsCondition.partlyCloudy => WeatherConditionKind.partlyCloudy,
    MeteoconsCondition.cloudy || MeteoconsCondition.overcast =>
      WeatherConditionKind.cloudy,
    MeteoconsCondition.mist ||
    MeteoconsCondition.fog => WeatherConditionKind.fog,
    MeteoconsCondition.drizzle ||
    MeteoconsCondition.lightRain ||
    MeteoconsCondition.rain ||
    MeteoconsCondition.heavyRain ||
    MeteoconsCondition.sleet ||
    MeteoconsCondition.freezingRain => WeatherConditionKind.rain,
    MeteoconsCondition.thunderstorms => WeatherConditionKind.thunderstorm,
    MeteoconsCondition.snow ||
    MeteoconsCondition.hail => WeatherConditionKind.snow,
    MeteoconsCondition.unknown => WeatherConditionKind.unknown,
  };
  return kind.index;
}

WeatherConditionKind weatherKindFrom({
  required int weatherCode,
  required String weatherCondition,
}) =>
    WeatherConditionKind.values[classifyWeatherKind(
      weatherCode: weatherCode,
      weatherCondition: weatherCondition,
    )];

/// Immutable visual identity for the Weather Details screen.
///
/// The theme is purely presentation state: it is derived from the
/// weather condition and the selected location's day/night phase, and
/// is kept fully independent of API fetching and business logic.
///
/// [gradientColors] holds the approved top-to-bottom palette stops.
/// Days use the brighter daytime palettes with an accent highlight;
/// nights use near-black palettes. Foreground/glass colors are the same
/// white-based system across conditions — contrast against the lighter
/// daytime gradients is provided by a scrim layer (see
/// [scrimTopAlpha]/[scrimBottomAlpha]).
@immutable
class WeatherVisualTheme {
  /// Approved palette stops, top to bottom.
  final List<Color> gradientColors;

  /// Harvest-gold / condition accent used for highlights and the sun
  /// path.
  final Color accent;

  /// Main text on gradients and glass surfaces.
  final Color primaryForeground;

  /// Secondary / supporting text on gradients and glass surfaces.
  final Color secondaryForeground;

  /// Translucent glass surface tint (white, low alpha).
  final Color glassSurface;

  /// Translucent glass border tint.
  final Color glassBorder;

  /// Hairline divider inside glass panels.
  final Color dividerColor;

  /// Icon color on gradients (hero orb, header controls).
  final Color iconColor;

  /// Skeleton placeholder color on the loading gradient.
  final Color skeletonColor;

  /// How the status-bar icons must appear over the gradient top.
  final Brightness statusBarIconBrightness;

  /// Scrim opacity at the very top of the background (darkens the
  /// lightest palette stop so white text keeps contrast).
  final double scrimTopAlpha;

  /// Scrim opacity at the bottom of the background.
  final double scrimBottomAlpha;

  const WeatherVisualTheme({
    required this.gradientColors,
    required this.accent,
    required this.primaryForeground,
    required this.secondaryForeground,
    required this.glassSurface,
    required this.glassBorder,
    required this.dividerColor,
    required this.iconColor,
    required this.skeletonColor,
    required this.statusBarIconBrightness,
    this.scrimTopAlpha = 0.22,
    this.scrimBottomAlpha = 0.38,
  });

  // ------------------------------------------------------------------
  // Approved palettes (mesh gradient specs)
  // ------------------------------------------------------------------

  /// Full sunny — Orange and golden yellow
  static const WeatherVisualTheme sunnyDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFFC45C12),
      Color(0xFFE99A25),
      Color(0xFFFFD66B),
      Color(0xFF9E390F),
    ],
    accent: Color(0xFFFFDA79),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF), // ~9% white
    glassBorder: Color(0x29FFFFFF), // ~16% white
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Partly cloudy — Blue and warm yellow
  static const WeatherVisualTheme partlyCloudyDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF357FBC),
      Color(0xFF78B9E8),
      Color(0xFFF7C76C),
      Color(0xFF294C90),
    ],
    accent: Color(0xFFFFE2A1),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Cloudy — Steel blue
  static const WeatherVisualTheme cloudyDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF455C82),
      Color(0xFF849DBB),
      Color(0xFFB3C8DA),
      Color(0xFF293B56),
    ],
    accent: Color(0xFFE3EDF5),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Rainy — Ocean blue and teal
  static const WeatherVisualTheme rainDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF103B79),
      Color(0xFF286DAD),
      Color(0xFF3CA8BD),
      Color(0xFF071C40),
    ],
    accent: Color(0xFF91C8FF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Smoky haze / Fog — Muted sand and slate
  static const WeatherVisualTheme fogDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF665D7C),
      Color(0xFFA6A4AE),
      Color(0xFFCDBB99),
      Color(0xFF3E4C60),
    ],
    accent: Color(0xFFDFE9EC),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Thunderstorm — Purple and indigo
  static const WeatherVisualTheme thunderstormDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF292346),
      Color(0xFF62549C),
      Color(0xFF9379C0),
      Color(0xFF141A36),
    ],
    accent: Color(0xFFE5CCFF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Snow — Ice blue
  static const WeatherVisualTheme snowDay = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF426C9D),
      Color(0xFF85B7DA),
      Color(0xFFD4E9F7),
      Color(0xFF344B81),
    ],
    accent: Color(0xFFE6F5FF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Clear night — Midnight black
  static const WeatherVisualTheme clearNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF10182D),
      Color(0xFF344269),
      Color(0xFF53658A),
      Color(0xFF05070F),
    ],
    accent: Color(0xFFE5CCFF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Rainy night — Deep navy
  static const WeatherVisualTheme rainNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF07152E),
      Color(0xFF153C70),
      Color(0xFF225B83),
      Color(0xFF030812),
    ],
    accent: Color(0xFF91C8FF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Cloudy night
  static const WeatherVisualTheme cloudyNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF182333),
      Color(0xFF46576F),
      Color(0xFF64788F),
      Color(0xFF090E18),
    ],
    accent: Color(0xFFE3EDF5),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Partly cloudy night
  static const WeatherVisualTheme partlyCloudyNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF19273F),
      Color(0xFF415478),
      Color(0xFF71829D),
      Color(0xFF080F20),
    ],
    accent: Color(0xFFE5CCFF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Thunderstorm night
  static const WeatherVisualTheme thunderstormNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF130F28),
      Color(0xFF35245B),
      Color(0xFF54457C),
      Color(0xFF050711),
    ],
    accent: Color(0xFFE5CCFF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Foggy night
  static const WeatherVisualTheme fogNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF252A37),
      Color(0xFF4D5264),
      Color(0xFF746B70),
      Color(0xFF10141D),
    ],
    accent: Color(0xFFDFE9EC),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Snowy night
  static const WeatherVisualTheme snowNight = WeatherVisualTheme(
    gradientColors: [
      Color(0xFF15273F),
      Color(0xFF34587D),
      Color(0xFF789ABF),
      Color(0xFF070E20),
    ],
    accent: Color(0xFFE6F5FF),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );

  /// Neutral slate-blue gradient for unknown conditions or when the
  /// day/night phase cannot be resolved reliably. Never sunny.
  static const WeatherVisualTheme unknown = WeatherVisualTheme(
    gradientColors: [Color(0xFF46536B), Color(0xFF2B3649), Color(0xFF141B28)],
    accent: Color(0xFFB9C7DC),
    primaryForeground: Colors.white,
    secondaryForeground: Color(0xD9FFFFFF),
    glassSurface: Color(0x17FFFFFF),
    glassBorder: Color(0x29FFFFFF),
    dividerColor: Color(0x1FFFFFFF),
    iconColor: Colors.white,
    skeletonColor: Color(0x2EFFFFFF),
    statusBarIconBrightness: Brightness.light,
  );
}
