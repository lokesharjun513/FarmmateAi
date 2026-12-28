import 'package:flutter/material.dart';

import '../../../weather/presentation/weather_condition_resolver.dart';
import '../../../weather/presentation/weather_theme_resolver.dart';

/// Dashboard weather colors come from observed condition and farm-local solar
/// phase only. Every foreground is selected for the actual palette luminance.
class WeatherCardTheme {
  const WeatherCardTheme._();

  static const _sunny = WeatherCardThemeEntry(
    gradient: [Color(0xFFA96E32), Color(0xFFD4A254), Color(0xFFEAC47C)],
    primaryText: Color(0xFF050C07),
    secondaryText: Color(0xFF050C07),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF050C07),
    metricValue: Color(0xFF050C07),
    divider: Color(0x5535463C),
    refresh: Color(0xFF050C07),
    icon: Color(0xFF050C07),
    border: Color(0x665B492D),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF050C07),
    condition: MeteoconsCondition.clear,
  );
  static const _blue = WeatherCardThemeEntry(
    gradient: [Color(0xFF345D89), Color(0xFF496981)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE5EFF7),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFE4EDF5),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66496981),
    badgeSurface: Color(0x38304762),
    badgeText: Colors.white,
    condition: MeteoconsCondition.partlyCloudy,
  );
  static const _lightRain = WeatherCardThemeEntry(
    gradient: [Color(0xFF304962), Color(0xFF496981)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE4EDF3),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFE4EDF3),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66496981),
    badgeSurface: Color(0x38304962),
    badgeText: Colors.white,
    condition: MeteoconsCondition.rain,
  );
  static const _moderateRain = WeatherCardThemeEntry(
    gradient: [Color(0xFF344D6B), Color(0xFF4A6580)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE8EFF5),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFE8EFF5),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x664A6580),
    badgeSurface: Color(0x38344D6B),
    badgeText: Colors.white,
    condition: MeteoconsCondition.rain,
  );
  static const _heavyRain = WeatherCardThemeEntry(
    gradient: [Color(0xFF263E5B), Color(0xFF496B8C)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE0EAF2),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFE0EAF2),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66496B8C),
    badgeSurface: Color(0x38263E5B),
    badgeText: Colors.white,
    condition: MeteoconsCondition.heavyRain,
  );
  static const _overcast = WeatherCardThemeEntry(
    gradient: [Color(0xFF465564), Color(0xFF5C6B7B)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFEAF0F4),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFEAF0F4),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x665C6B7B),
    badgeSurface: Color(0x38465564),
    badgeText: Colors.white,
    condition: MeteoconsCondition.overcast,
  );
  static const _storm = WeatherCardThemeEntry(
    gradient: [Color(0xFF20263F), Color(0xFF424B71)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE1E5F0),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFE1E5F0),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66424B71),
    badgeSurface: Color(0x3820263F),
    badgeText: Colors.white,
    condition: MeteoconsCondition.thunderstorms,
  );
  static const _fog = WeatherCardThemeEntry(
    gradient: [Color(0xFF536B6B), Color(0xFF617571)],
    primaryText: Colors.white,
    secondaryText: Colors.white,
    metricSurface: Color(0x38142D45),
    metricLabel: Colors.white,
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66617571),
    badgeSurface: Color(0x38536B6B),
    badgeText: Colors.white,
    condition: MeteoconsCondition.fog,
  );
  static const _clearNight = WeatherCardThemeEntry(
    gradient: [Color(0xFF101C30), Color(0xFF344B70)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFDDE6F1),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFDDE6F1),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66344B70),
    badgeSurface: Color(0x38101C30),
    badgeText: Colors.white,
    condition: MeteoconsCondition.clear,
  );
  static const _cloudyNight = WeatherCardThemeEntry(
    gradient: [Color(0xFF243247), Color(0xFF53647D)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE1E7EE),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFE1E7EE),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x6653647D),
    badgeSurface: Color(0x38243247),
    badgeText: Colors.white,
    condition: MeteoconsCondition.cloudy,
  );
  static const _sunrise = WeatherCardThemeEntry(
    gradient: [Color(0xFFA96B58), Color(0xFFE8B67D)],
    primaryText: Color(0xFF100804),
    secondaryText: Color(0xFF100804),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF100804),
    metricValue: Color(0xFF100804),
    divider: Color(0x5548362F),
    refresh: Color(0xFF100804),
    icon: Color(0xFF100804),
    border: Color(0x6648362F),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF100804),
    condition: MeteoconsCondition.clear,
  );
  static const _sunset = WeatherCardThemeEntry(
    gradient: [Color(0xFF59476F), Color(0xFF795E5A)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFF2E5E2),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFF2E5E2),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x66795E5A),
    badgeSurface: Color(0x3859476F),
    badgeText: Colors.white,
    condition: MeteoconsCondition.clear,
  );

  static const fallback = _overcast;

  static WeatherCardThemeEntry resolve({
    required WeatherConditionFacts facts,
    required WeatherDayPhase phase,
    DateTime? now,
    DateTime? sunrise,
    DateTime? sunset,
  }) {
    if (phase == WeatherDayPhase.unknown) return fallback;
    if (now != null && sunrise != null && sunset != null) {
      final localNow = now.toUtc();
      final localRise = sunrise.toUtc();
      final localSet = sunset.toUtc();
      if (localNow.difference(localRise).abs() <= const Duration(minutes: 45)) {
        return _sunrise;
      }
      if (localSet.difference(localNow).abs() <= const Duration(minutes: 45)) {
        return _sunset;
      }
    }
    final isDay = phase == WeatherDayPhase.day;
    return switch (facts.condition) {
      MeteoconsCondition.clear => isDay ? _sunny : _clearNight,
      MeteoconsCondition.partlyCloudy => isDay ? _blue : _cloudyNight,
      MeteoconsCondition.cloudy ||
      MeteoconsCondition.overcast => isDay ? _overcast : _cloudyNight,
      MeteoconsCondition.mist || MeteoconsCondition.fog => _fog,
      MeteoconsCondition.heavyRain ||
      MeteoconsCondition.freezingRain ||
      MeteoconsCondition.sleet => _heavyRain,
      MeteoconsCondition.lightRain || MeteoconsCondition.drizzle => _lightRain,
      MeteoconsCondition.rain => _moderateRain,
      MeteoconsCondition.thunderstorms => _storm,
      MeteoconsCondition.snow || MeteoconsCondition.hail => _overcast,
      MeteoconsCondition.unknown => fallback,
    };
  }
}

@immutable
class WeatherCardThemeEntry {
  const WeatherCardThemeEntry({
    required this.gradient,
    required this.primaryText,
    required this.secondaryText,
    required this.metricSurface,
    required this.metricLabel,
    required this.metricValue,
    required this.divider,
    required this.refresh,
    required this.icon,
    required this.border,
    required this.badgeSurface,
    required this.badgeText,
    required this.condition,
  });

  final List<Color> gradient;
  final Color primaryText;
  final Color secondaryText;
  final Color metricSurface;
  final Color metricLabel;
  final Color metricValue;
  final Color divider;
  final Color refresh;
  final Color icon;
  final Color border;
  final Color badgeSurface;
  final Color badgeText;
  final MeteoconsCondition condition;
}
