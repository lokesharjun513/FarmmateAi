import 'package:flutter/material.dart';

import '../../../weather/presentation/weather_condition_resolver.dart';
import '../../../weather/presentation/weather_theme_resolver.dart';

/// Dashboard weather colors come from observed condition and farm-local solar
/// phase only. Every foreground is selected for the actual palette luminance.
class WeatherCardTheme {
  const WeatherCardTheme._();

  static const _sunny = WeatherCardThemeEntry(
    gradient: [Color(0xFF8ABCE6), Color(0xFFD6E8F3), Color(0xFFF8E4A5)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x5535463C),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x665B492D),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.clear,
  );
  static const _blue = WeatherCardThemeEntry(
    gradient: [Color(0xFF8EBCD9), Color(0xFFD7E6F0), Color(0xFFF5F8FC)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x663D566B),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x66496981),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.partlyCloudy,
  );
  static const _lightRain = WeatherCardThemeEntry(
    gradient: [Color(0xFF8BAFCB), Color(0xFFC2D5E7), Color(0xFF9CB9D2)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x663D566B),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x66496981),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.rain,
  );
  static const _moderateRain = WeatherCardThemeEntry(
    gradient: [Color(0xFF8BAFCB), Color(0xFFC2D5E7), Color(0xFF9CB9D2)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x663D566B),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x664A6580),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.rain,
  );
  static const _heavyRain = WeatherCardThemeEntry(
    gradient: [Color(0xFF8BAFCB), Color(0xFFC2D5E7), Color(0xFF9CB9D2)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x663D566B),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x66496B8C),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.heavyRain,
  );
  static const _overcast = WeatherCardThemeEntry(
    gradient: [Color(0xFFA8B8C9), Color(0xFFE0E7EF), Color(0xFFF6F8FC)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x663D566B),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x665C6B7B),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.overcast,
  );
  static const _storm = WeatherCardThemeEntry(
    gradient: [Color(0xFF39455F), Color(0xFF68758D), Color(0xFF9A9DB2)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFF2F4F8),
    metricSurface: Color(0x38142D45),
    metricLabel: Color(0xFFF2F4F8),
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
    gradient: [Color(0xFFBCCDD3), Color(0xFFE6EDF0), Color(0xFFF7F9FA)],
    primaryText: Color(0xFF20343E),
    secondaryText: Color(0xFF20343E),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF20343E),
    metricValue: Color(0xFF20343E),
    divider: Color(0x66526772),
    refresh: Color(0xFF20343E),
    icon: Color(0xFF20343E),
    border: Color(0x66617571),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF20343E),
    condition: MeteoconsCondition.fog,
  );
  static const _clearNight = WeatherCardThemeEntry(
    gradient: [Color(0xFF14253F), Color(0xFF344F73), Color(0xFF4C6386)],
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
  static const _snow = WeatherCardThemeEntry(
    gradient: [Color(0xFFA8CCE5), Color(0xFFE3EFF7), Color(0xFFF8FCFF)],
    primaryText: Color(0xFF172B3C),
    secondaryText: Color(0xFF172B3C),
    metricSurface: Color(0x33FFFFFF),
    metricLabel: Color(0xFF172B3C),
    metricValue: Color(0xFF172B3C),
    divider: Color(0x663D566B),
    refresh: Color(0xFF172B3C),
    icon: Color(0xFF172B3C),
    border: Color(0x665B7183),
    badgeSurface: Color(0x33FFFFFF),
    badgeText: Color(0xFF172B3C),
    condition: MeteoconsCondition.snow,
  );
  static const _unknown = WeatherCardThemeEntry(
    gradient: [Color(0xFF34475C), Color(0xFF40566C), Color(0xFF4A6278)],
    primaryText: Colors.white,
    secondaryText: Color(0xFFE4EAF0),
    metricSurface: Color(0x38304762),
    metricLabel: Color(0xFFE4EAF0),
    metricValue: Colors.white,
    divider: Color(0x66FFFFFF),
    refresh: Colors.white,
    icon: Colors.white,
    border: Color(0x667F91A4),
    badgeSurface: Color(0x38304762),
    badgeText: Colors.white,
    condition: MeteoconsCondition.unknown,
  );
  static const fallback = _unknown;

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
      MeteoconsCondition.snow || MeteoconsCondition.hail => _snow,
      MeteoconsCondition.unknown => _unknown,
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

  /// Keeps each condition's hue while shifting it to deep blue-grey in dark
  /// mode, rather than mechanically inverting the light palette.
  WeatherCardThemeEntry forDarkTheme() {
    const nightSurface = Color(0xFF101C30);
    return WeatherCardThemeEntry(
      gradient: gradient
          .map((color) => Color.lerp(color, nightSurface, 0.78)!)
          .toList(growable: false),
      primaryText: const Color(0xFFF5F4EF),
      secondaryText: const Color(0xFFE1E6EC),
      metricSurface: const Color(0x383B526B),
      metricLabel: const Color(0xFFE1E6EC),
      metricValue: const Color(0xFFF5F4EF),
      divider: const Color(0x66FFFFFF),
      refresh: const Color(0xFFF5F4EF),
      icon: const Color(0xFFF5F4EF),
      border: const Color(0x667F91A4),
      badgeSurface: const Color(0x383B526B),
      badgeText: const Color(0xFFF5F4EF),
      condition: condition,
    );
  }
}

/// Lightweight, static atmospheric layers stay behind card content and never
/// compete with text or the bundled weather illustration.
class WeatherAtmospherePainter extends CustomPainter {
  const WeatherAtmospherePainter(this.condition, this.phase);

  final MeteoconsCondition condition;
  final WeatherDayPhase phase;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    final white = Paint()..color = Colors.white.withValues(alpha: 0.12);
    final cloud = Paint()
      ..color = const Color(0xFF71849A).withValues(alpha: 0.09);
    switch (condition) {
      case MeteoconsCondition.clear:
        if (phase == WeatherDayPhase.night) {
          for (var i = 0; i < 12; i++) {
            canvas.drawCircle(
              Offset(
                width * ((i * 41 % 94) / 100),
                height * ((i * 23 % 37) / 100),
              ),
              i.isEven ? 1.4 : 1,
              Paint()..color = const Color(0xFFFFF3D4).withValues(alpha: 0.58),
            );
          }
        } else {
          final center = Offset(width * 0.82, height * 0.25);
          canvas.drawCircle(
            center,
            width * 0.46,
            Paint()
              ..shader =
                  RadialGradient(
                    colors: [
                      const Color(0xFFFFF3C2).withValues(alpha: 0.24),
                      const Color(0xFFFFF3C2).withValues(alpha: 0),
                    ],
                  ).createShader(
                    Rect.fromCircle(center: center, radius: width * 0.46),
                  ),
          );
        }
      case MeteoconsCondition.partlyCloudy:
        _cloudLayer(canvas, width, height, white, 0.72, 0.35);
      case MeteoconsCondition.cloudy || MeteoconsCondition.overcast:
        _cloudLayer(canvas, width, height, white, 0.65, 0.32);
        _cloudLayer(canvas, width, height, cloud, 0.42, 0.48);
      case MeteoconsCondition.lightRain ||
          MeteoconsCondition.drizzle ||
          MeteoconsCondition.rain ||
          MeteoconsCondition.heavyRain ||
          MeteoconsCondition.freezingRain ||
          MeteoconsCondition.sleet:
        _cloudLayer(canvas, width, height, white, 0.64, 0.30);
        for (var i = 0; i < 12; i++) {
          final x = width * ((i * 37 % 97) / 100);
          final y = height * (0.39 + (i * 19 % 54) / 100);
          canvas.drawLine(
            Offset(x, y),
            Offset(x - 3, y + 8),
            Paint()
              ..color = Colors.white.withValues(alpha: 0.16)
              ..strokeWidth = 1.2
              ..strokeCap = StrokeCap.round,
          );
        }
      case MeteoconsCondition.thunderstorms:
        canvas.drawRect(
          Offset.zero & size,
          Paint()..color = const Color(0x66101827),
        );
        _cloudLayer(canvas, width, height, cloud, 0.62, 0.29);
        _cloudLayer(canvas, width, height, white, 0.4, 0.4);
      case MeteoconsCondition.mist || MeteoconsCondition.fog:
        for (final band in [0.38, 0.53, 0.68]) {
          final rect = Rect.fromLTWH(0, height * band, width, height * 0.08);
          canvas.drawRect(
            rect,
            Paint()
              ..shader = LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0),
                  Colors.white.withValues(alpha: 0.18),
                  Colors.white.withValues(alpha: 0),
                ],
              ).createShader(rect),
          );
        }
      case MeteoconsCondition.snow || MeteoconsCondition.hail:
        for (var i = 0; i < 16; i++) {
          canvas.drawCircle(
            Offset(
              width * ((i * 43 % 97) / 100),
              height * (0.25 + (i * 29 % 70) / 100),
            ),
            i.isEven ? 1.5 : 1,
            white,
          );
        }
      case MeteoconsCondition.unknown:
        break;
    }
  }

  void _cloudLayer(
    Canvas canvas,
    double width,
    double height,
    Paint paint,
    double left,
    double top,
  ) {
    final cloudWidth = width * 0.42;
    final cloudHeight = height * 0.17;
    canvas.drawOval(
      Rect.fromLTWH(width * left, height * top, cloudWidth, cloudHeight),
      paint,
    );
    canvas.drawOval(
      Rect.fromLTWH(
        width * left + cloudWidth * 0.18,
        height * top - cloudHeight * 0.35,
        cloudWidth * 0.62,
        cloudHeight * 0.9,
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant WeatherAtmospherePainter oldDelegate) =>
      condition != oldDelegate.condition || phase != oldDelegate.phase;
}
