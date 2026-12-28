import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/dashboard/presentation/liquid/weather_theme.dart';
import 'package:mobile/features/weather/presentation/weather_condition_resolver.dart';
import 'package:mobile/features/weather/presentation/weather_theme_resolver.dart';

void main() {
  const clear = WeatherConditionFacts(
    condition: MeteoconsCondition.clear,
    iconSlug: 'clear-day',
    isAnimated: false,
  );
  const unknown = WeatherConditionFacts(
    condition: MeteoconsCondition.unknown,
    iconSlug: 'unknown',
    isAnimated: false,
  );

  test('clear daytime and nighttime weather use distinct palettes', () {
    final day = WeatherCardTheme.resolve(
      facts: clear,
      phase: WeatherDayPhase.day,
    );
    final night = WeatherCardTheme.resolve(
      facts: clear,
      phase: WeatherDayPhase.night,
    );

    expect(day.gradient, isNot(night.gradient));
    expect(day.gradient, const [
      Color(0xFF8ABCE6),
      Color(0xFFD6E8F3),
      Color(0xFFF8E4A5),
    ]);
    expect(night.gradient, const [
      Color(0xFF14253F),
      Color(0xFF344F73),
      Color(0xFF4C6386),
    ]);
  });

  test('unknown condition or solar phase never resolves as sunny', () {
    final unknownCondition = WeatherCardTheme.resolve(
      facts: unknown,
      phase: WeatherDayPhase.day,
    );
    final unknownPhase = WeatherCardTheme.resolve(
      facts: clear,
      phase: WeatherDayPhase.unknown,
    );

    expect(unknownCondition.gradient, WeatherCardTheme.fallback.gradient);
    expect(unknownPhase.gradient, WeatherCardTheme.fallback.gradient);
  });

  test('near-sunrise palette is limited to valid observed solar times', () {
    final sunrise = DateTime.utc(2026, 12, 28, 6);
    final palette = WeatherCardTheme.resolve(
      facts: clear,
      phase: WeatherDayPhase.day,
      now: sunrise.add(const Duration(minutes: 20)),
      sunrise: sunrise,
      sunset: DateTime.utc(2026, 12, 28, 18),
    );

    expect(palette.gradient.first, const Color(0xFFA96B58));
  });

  test('weather gradient text meets WCAG AA at both ends', () {
    const conditions = MeteoconsCondition.values;
    for (final phase in [WeatherDayPhase.day, WeatherDayPhase.night]) {
      for (final condition in conditions) {
        final palette = WeatherCardTheme.resolve(
          facts: WeatherConditionFacts(
            condition: condition,
            iconSlug: 'test',
            isAnimated: false,
          ),
          phase: phase,
        );
        for (final background in palette.gradient) {
          final atmosphericBackground =
              palette.condition == MeteoconsCondition.thunderstorms
              ? Color.alphaBlend(const Color(0x66101827), background)
              : background;
          final surfaces = [
            (palette.primaryText, atmosphericBackground, 'primary'),
            (palette.secondaryText, atmosphericBackground, 'secondary'),
            (
              palette.metricLabel,
              Color.alphaBlend(palette.metricSurface, atmosphericBackground),
              'metric label',
            ),
            (
              palette.metricValue,
              Color.alphaBlend(palette.metricSurface, atmosphericBackground),
              'metric value',
            ),
            (
              palette.badgeText,
              Color.alphaBlend(palette.badgeSurface, atmosphericBackground),
              'badge',
            ),
            (
              palette.refresh,
              Color.alphaBlend(
                Colors.white.withValues(
                  alpha: palette.refresh.computeLuminance() < 0.2 ? 0.22 : 0.04,
                ),
                atmosphericBackground,
              ),
              'refresh glass',
            ),
          ];
          for (final (foreground, surface, role) in surfaces) {
            final foregroundLuminance = foreground.computeLuminance();
            final backgroundLuminance = surface.computeLuminance();
            final lighter = foregroundLuminance > backgroundLuminance
                ? foregroundLuminance
                : backgroundLuminance;
            final darker = foregroundLuminance > backgroundLuminance
                ? backgroundLuminance
                : foregroundLuminance;
            expect(
              (lighter + 0.05) / (darker + 0.05),
              greaterThanOrEqualTo(4.5),
              reason: '$condition / $phase $role on $surface',
            );
          }
        }
      }
    }
  });

  test('sunny palette uses the approved gradient and readable foreground', () {
    final palette = WeatherCardTheme.resolve(
      facts: clear,
      phase: WeatherDayPhase.day,
    );
    expect(palette.gradient, const [
      Color(0xFF8ABCE6),
      Color(0xFFD6E8F3),
      Color(0xFFF8E4A5),
    ]);

    for (final background in palette.gradient) {
      final surface = Color.alphaBlend(const Color(0x3DFFFFFF), background);
      final foregroundLuminance = palette.primaryText.computeLuminance();
      final backgroundLuminance = surface.computeLuminance();
      final lighter = foregroundLuminance > backgroundLuminance
          ? foregroundLuminance
          : backgroundLuminance;
      final darker = foregroundLuminance > backgroundLuminance
          ? backgroundLuminance
          : foregroundLuminance;
      expect((lighter + 0.05) / (darker + 0.05), greaterThanOrEqualTo(4.5));
    }
  });

  test(
    'dark variants retain condition hues with readable composited surfaces',
    () {
      for (final condition in MeteoconsCondition.values) {
        final light = WeatherCardTheme.resolve(
          facts: WeatherConditionFacts(
            condition: condition,
            iconSlug: 'test',
            isAnimated: false,
          ),
          phase: WeatherDayPhase.day,
        );
        final dark = light.forDarkTheme();
        expect(dark.gradient, hasLength(light.gradient.length));
        for (final background in dark.gradient) {
          final metricBackground = Color.alphaBlend(
            dark.metricSurface,
            background,
          );
          final badgeBackground = Color.alphaBlend(
            dark.badgeSurface,
            background,
          );
          for (final (foreground, surface, role) in [
            (dark.primaryText, background, 'primary'),
            (dark.secondaryText, background, 'secondary'),
            (dark.metricLabel, metricBackground, 'metric label'),
            (dark.metricValue, metricBackground, 'metric value'),
            (dark.badgeText, badgeBackground, 'badge'),
            (dark.refresh, background, 'refresh'),
          ]) {
            final a = foreground.computeLuminance();
            final b = surface.computeLuminance();
            expect(
              (a > b ? a : b) + 0.05,
              greaterThanOrEqualTo(((a < b ? a : b) + 0.05) * 4.5),
              reason: '$condition dark $role on $surface',
            );
          }
        }
      }
    },
  );

  test('sunrise and sunset palettes keep readable foreground contrast', () {
    final sunrise = DateTime.utc(2026, 12, 28, 6);
    final sunset = DateTime.utc(2026, 12, 28, 18);
    final palettes = [
      (
        'sunrise',
        WeatherCardTheme.resolve(
          facts: clear,
          phase: WeatherDayPhase.day,
          now: sunrise.add(const Duration(minutes: 20)),
          sunrise: sunrise,
          sunset: sunset,
        ),
      ),
      (
        'sunset',
        WeatherCardTheme.resolve(
          facts: clear,
          phase: WeatherDayPhase.day,
          now: sunset.subtract(const Duration(minutes: 20)),
          sunrise: sunrise,
          sunset: sunset,
        ),
      ),
    ];

    for (final (name, palette) in palettes) {
      for (final background in palette.gradient) {
        final surfaces = [
          (palette.primaryText, background),
          (
            palette.metricLabel,
            Color.alphaBlend(palette.metricSurface, background),
          ),
          (
            palette.badgeText,
            Color.alphaBlend(palette.badgeSurface, background),
          ),
          (
            palette.refresh,
            Color.alphaBlend(
              Colors.white.withValues(
                alpha: palette.refresh.computeLuminance() < 0.2 ? 0.22 : 0.04,
              ),
              background,
            ),
          ),
        ];
        for (final (foreground, surface) in surfaces) {
          final foregroundLuminance = foreground.computeLuminance();
          final backgroundLuminance = surface.computeLuminance();
          final lighter = foregroundLuminance > backgroundLuminance
              ? foregroundLuminance
              : backgroundLuminance;
          final darker = foregroundLuminance > backgroundLuminance
              ? backgroundLuminance
              : foregroundLuminance;
          expect(
            (lighter + 0.05) / (darker + 0.05),
            greaterThanOrEqualTo(4.5),
            reason: '$name foreground $foreground on $surface',
          );
        }
      }
    }
  });
}
