import 'package:flutter/material.dart';

import '../presentation/weather_condition_resolver.dart';
import '../presentation/weather_visual_theme.dart';
import 'meteocons_weather_icon.dart';

/// Central condition-icon selection for the Weather Details surface.
///
/// Uses the same centralized condition resolver and vendored Meteocons Fill
/// assets as the dashboard weather carousel.
class WeatherConditionIcon extends StatelessWidget {
  const WeatherConditionIcon({
    super.key,
    required this.kind,
    required this.isDay,
    this.size = 28,
    this.color,
    this.weatherCode,
    this.weatherCondition,
  });

  final WeatherConditionKind kind;

  /// True when the selected location is in daytime (drives sun vs moon).
  final bool isDay;

  final double size;

  /// Retained for API compatibility; Meteocons Fill icons are full-colour.
  final Color? color;

  /// When supplied, the centralized resolver maps the real weather code and
  /// condition string to the exact Meteocons Fill slug.
  final int? weatherCode;
  final String? weatherCondition;

  String get _slug {
    if (weatherCode != null || weatherCondition != null) {
      return WeatherConditionResolver.resolve(
        weatherCode: weatherCode ?? -1,
        weatherCondition: weatherCondition ?? '',
        isDay: isDay,
      ).iconSlug;
    }
    final condition = switch (kind) {
      WeatherConditionKind.sunny => MeteoconsCondition.clear,
      WeatherConditionKind.partlyCloudy => MeteoconsCondition.partlyCloudy,
      WeatherConditionKind.cloudy => MeteoconsCondition.cloudy,
      WeatherConditionKind.rain => MeteoconsCondition.rain,
      WeatherConditionKind.thunderstorm => MeteoconsCondition.thunderstorms,
      WeatherConditionKind.fog => MeteoconsCondition.fog,
      WeatherConditionKind.snow => MeteoconsCondition.snow,
      WeatherConditionKind.unknown => MeteoconsCondition.unknown,
    };
    return WeatherConditionResolver.slugFor(
      condition: condition,
      isDay: isDay,
    );
  }

  @override
  Widget build(BuildContext context) {
    final slug = _slug;
    final staticSlug = _staticSlug(slug);
    // Dense detail rows use static SVG; large hero icons use animated Lottie.
    return MeteoconsWeatherIcon(
      slug: staticSlug ?? slug,
      size: size,
      animate: size >= 64,
    );
  }

  String? _staticSlug(String slug) {
    // Prefer static SVG on dense detail rows so rows stay cheap.
    if (kind == WeatherConditionKind.unknown && weatherCode == null) {
      return 'not-available';
    }
    if (slug == 'extreme-rain') return 'rain';
    return slug;
  }
}
