import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';

import '../../../app/localization/app_localizations.dart';
import '../../../core/utils/timezone_utils.dart';
import '../presentation/weather_visual_theme.dart';
import 'weather_glass_card.dart';
import 'weather_icons.dart';

/// Timezone-aware time formatter for weather timestamps.
String formatWeatherTime(DateTime dt, String? ianaTimezone) {
  final local = toFarmLocal(dt, ianaTimezone);
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '$hour12:$minute $period';
}

/// Formats sunrise/sunset for display — MUST be called through
/// [toFarmLocal] with the weather's IANA timezone so the same timestamp
/// renders identically on the dashboard carousel and weather details screen.
///
/// When a [weather] model is available, prefer [formatWeatherTime] directly.
String formatSunTime(DateTime dt, String? ianaTimezone) {
  return formatWeatherTime(dt, ianaTimezone);
}

/// Immersive weather hero: compact side-by-side layout.
///
/// Large condition icon (left, ~112–128dp standalone) paired with the
/// temperature (68–76sp, light weight) and condition text (right column).
/// High/low are not shown because the current backend payload does not
/// include them (documented in the design system).
///
/// Stacks vertically on narrow screens or high text scales.
class WeatherHero extends StatelessWidget {
  const WeatherHero({
    super.key,
    required this.kind,
    required this.isDay,
    required this.temperature,
    required this.condition,
    required this.feelsLike,
    required this.theme,
    this.weatherCode,
  });

  final WeatherConditionKind kind;
  final bool isDay;
  final double temperature;
  final String condition;
  final double? feelsLike;
  final WeatherVisualTheme theme;

  /// Real weather code passed to the centralized Meteocons resolver.
  final int? weatherCode;

  @override
  Widget build(BuildContext context) {
    final animate = !MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final narrow = MediaQuery.sizeOf(context).width < 340 || textScale > 1.3;

    final icon = WeatherConditionIcon(
      kind: kind,
      isDay: isDay,
      size: 120,
      color: theme.primaryForeground.withValues(alpha: 0.95),
      weatherCode: weatherCode,
      weatherCondition: condition,
    );

    final temperature = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: this.temperature),
        duration: Duration(milliseconds: animate ? 700 : 0),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => Text(
          '${FarmNumbers.of(context).whole(value)}°',
          style: TextStyle(
            fontSize: 72,
            fontWeight: FontWeight.w300,
            letterSpacing: -3,
            height: 1.0,
            color: theme.primaryForeground,
          ),
        ),
      ),
    );

    final conditionText = Text(
      condition,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: theme.primaryForeground,
        fontSize: 17.5,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.2,
        height: 1.2,
      ),
    );

    final feelsLikeText = feelsLike == null
        ? null
        : Text(
            context.l10n.t('feelsLikeTemp', {
              'temp': FarmNumbers.of(context).whole(feelsLike!),
            }),
            style: TextStyle(
              color: theme.secondaryForeground,
              fontSize: 13,
              fontWeight: FontWeight.w400,
            ),
          );

    final column = Column(
      crossAxisAlignment: narrow
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        temperature,
        const SizedBox(height: 6),
        conditionText,
        if (feelsLikeText != null) ...[
          const SizedBox(height: 4),
          feelsLikeText,
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        children: [
          if (narrow)
            Column(children: [icon, const SizedBox(height: 8), column])
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                icon,
                const SizedBox(width: 18),
                Flexible(child: column),
              ],
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SunDaylightCard — premium sunrise/sunset/daylight section
// ---------------------------------------------------------------------------

/// Premium sun and daylight card.
///
/// Displays sunrise and sunset times using [toFarmLocal] with the
/// weather's IANA timezone (never device-local). Shows a curved sun-path
/// arc with progress when the sun is above the horizon.
///
/// Handles all edge cases: before sunrise, after sunset, missing times,
/// international timezones, DST transitions. Uses the astronomical
/// sunrise/sunset from the weather model — never fabricates data.
class SunDaylightCard extends StatelessWidget {
  const SunDaylightCard({
    super.key,
    required this.sunrise,
    required this.sunset,
    required this.timezone,
    this.theme = WeatherVisualTheme.unknown,
    this.title,
    this.now,
  });

  /// Sunrise in UTC from the weather API. Converted via [toFarmLocal].
  final DateTime? sunrise;

  /// Sunset in UTC from the weather API. Converted via [toFarmLocal].
  final DateTime? sunset;

  /// IANA timezone string (e.g. "Asia/Kolkata").
  final String? timezone;

  /// Active weather theme (gradient accents, glass colors).
  final WeatherVisualTheme theme;

  /// Section title. Defaults to the localized "Sun & Daylight".
  final String? title;

  /// Injectable clock for tests; defaults to [utcNow].
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    return _SunCard(
      title: title ?? context.l10n.t('sunAndDaylight'),
      sunrise: sunrise,
      sunset: sunset,
      timezone: timezone,
      theme: theme,
      now: now,
    );
  }
}

class _SunCard extends StatelessWidget {
  const _SunCard({
    required this.title,
    required this.sunrise,
    required this.sunset,
    required this.timezone,
    required this.theme,
    this.now,
  });

  final String title;
  final DateTime? sunrise;
  final DateTime? sunset;
  final String? timezone;
  final WeatherVisualTheme theme;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final hasSun = sunrise != null && sunset != null;

    return WeatherGlassCard(
      theme: theme,
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: theme.secondaryForeground,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SunTimeItem(
                  icon: Icons.wb_sunny_rounded,
                  label: context.l10n.t('sunrise'),
                  time: sunrise != null
                      ? formatSunTime(sunrise!, timezone)
                      : null,
                  color: theme.accent,
                  theme: theme,
                ),
              ),
              Container(width: 1, height: 52, color: theme.dividerColor),
              Expanded(
                child: _SunTimeItem(
                  icon: Icons.nightlight_round,
                  label: context.l10n.t('sunset'),
                  time: sunset != null
                      ? formatSunTime(sunset!, timezone)
                      : null,
                  color: theme.accent.withValues(alpha: 0.78),
                  theme: theme,
                ),
              ),
            ],
          ),
          if (hasSun) ...[
            const SizedBox(height: 6),
            _SunPathArc(
              sunrise: sunrise!,
              sunset: sunset!,
              timezone: timezone,
              theme: theme,
              now: now,
            ),
            const SizedBox(height: 4),
            _DaylightTimeline(
              sunrise: sunrise!,
              sunset: sunset!,
              timezone: timezone,
              theme: theme,
              now: now,
            ),
          ],
        ],
      ),
    );
  }
}

class _SunTimeItem extends StatelessWidget {
  const _SunTimeItem({
    required this.icon,
    required this.label,
    required this.time,
    required this.color,
    required this.theme,
  });

  final IconData icon;
  final String label;
  final String? time;
  final Color color;
  final WeatherVisualTheme theme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, size: 24, color: color),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: theme.secondaryForeground,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          time ?? '--:--',
          style: TextStyle(
            color: time != null
                ? theme.primaryForeground
                : theme.secondaryForeground,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Minimal curved sun path: dashed arc, thin horizon, sun position
/// indicator. A visual representation of elapsed daylight — not an
/// astronomical elevation chart.
class _SunPathArc extends StatelessWidget {
  const _SunPathArc({
    required this.sunrise,
    required this.sunset,
    required this.timezone,
    required this.theme,
    this.now,
  });

  final DateTime sunrise;
  final DateTime sunset;
  final String? timezone;
  final WeatherVisualTheme theme;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final now = (this.now ?? utcNow)();
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: CustomPaint(
        painter: _SunPathPainter(
          sunrise: sunrise,
          sunset: sunset,
          timezone: timezone,
          accent: theme.accent,
          isDay: _isDaytime(now),
          now: now,
        ),
      ),
    );
  }

  bool _isDaytime(DateTime now) {
    final localSunrise = toFarmLocal(sunrise, timezone);
    final localSunset = toFarmLocal(sunset, timezone);
    final localNow = toFarmLocal(now, timezone);
    return localNow.isAfter(localSunrise) && localNow.isBefore(localSunset);
  }
}

class _SunPathPainter extends CustomPainter {
  const _SunPathPainter({
    required this.sunrise,
    required this.sunset,
    required this.timezone,
    required this.accent,
    required this.isDay,
    required this.now,
  });

  final DateTime sunrise;
  final DateTime sunset;
  final String? timezone;
  final Color accent;
  final bool isDay;
  final DateTime now;

  @override
  void paint(Canvas canvas, Size size) {
    final horizonY = size.height * 0.82;
    final arcTop = size.height * 0.10;
    final left = size.width * 0.08;
    final right = size.width * 0.92;
    final width = right - left;
    // Golden-yellow daylight accent; muted condition colors at night.
    final golden = isDay
        ? const Color(0xFFFFD66B)
        : accent.withValues(alpha: 0.55);

    // Thin horizon line.
    final horizonPaint = Paint()
      ..color = golden.withValues(alpha: isDay ? 0.40 : 0.22)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(left, horizonY),
      Offset(right, horizonY),
      horizonPaint,
    );

    // Dashed arc path (semicircle above the horizon).
    final arcPath = Path()..moveTo(left, horizonY);
    final midX = left + width / 2;
    arcPath.quadraticBezierTo(midX, arcTop, right, horizonY);

    final dashPaint = Paint()
      ..color = golden.withValues(alpha: isDay ? 0.60 : 0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    const dash = 5.0;
    const gap = 4.0;
    final metric = arcPath.computeMetrics().first;
    var distance = 0.0;
    final length = metric.length;
    while (distance < length) {
      final end = (distance + dash).clamp(0.0, length);
      canvas.drawPath(metric.extractPath(distance, end), dashPaint);
      distance = end + gap;
    }

    // Sun position indicator with subtle glow — only while the sun is up.
    final daytime = _progress();
    if (isDay && daytime != null) {
      final position = metric.getTangentForOffset(daytime * length);
      if (position != null) {
        canvas.drawCircle(
          position.position,
          9.5,
          Paint()..color = golden.withValues(alpha: 0.22),
        );
        canvas.drawCircle(
          position.position,
          6.5,
          Paint()..color = golden.withValues(alpha: 0.35),
        );
        canvas.drawCircle(position.position, 4.2, Paint()..color = golden);
      }
    }
  }

  double? _progress() {
    final localSunrise = toFarmLocal(sunrise, timezone);
    final localSunset = toFarmLocal(sunset, timezone);
    final localNow = toFarmLocal(now, timezone);
    final total = localSunset.difference(localSunrise).inMinutes;
    if (total <= 0) return null;
    final elapsed = localNow.difference(localSunrise).inMinutes;
    final p = elapsed / total;
    if (p < 0 || p > 1) return null;
    return p;
  }

  @override
  bool shouldRepaint(covariant _SunPathPainter old) =>
      old.sunrise != sunrise ||
      old.sunset != sunset ||
      old.accent != accent ||
      old.isDay != isDay ||
      old.now != now;
}

/// Timeline row under the arc: start time, daylight duration, end time.
class _DaylightTimeline extends StatelessWidget {
  const _DaylightTimeline({
    required this.sunrise,
    required this.sunset,
    required this.timezone,
    required this.theme,
    this.now,
  });

  final DateTime sunrise;
  final DateTime sunset;
  final String? timezone;
  final WeatherVisualTheme theme;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final localSunrise = toFarmLocal(sunrise, timezone);
    final localSunset = toFarmLocal(sunset, timezone);
    final now = toFarmLocal((this.now ?? utcNow)(), timezone);

    final isBeforeSunrise = now.isBefore(localSunrise);
    final isPastSunset = !now.isBefore(localSunset);

    final l10n = context.l10n;

    String progressLabel;
    if (isBeforeSunrise) {
      progressLabel = l10n.t('sunRisesAt', {
        'time': formatSunTime(sunrise, timezone),
      });
    } else if (isPastSunset) {
      progressLabel = l10n.t('daylightEnded');
    } else {
      final remaining = localSunset.difference(now);
      if (remaining.inHours > 0) {
        progressLabel = l10n.t('untilSunsetHM', {
          'h': remaining.inHours,
          'm': remaining.inMinutes % 60,
        });
      } else {
        progressLabel = l10n.t('untilSunsetM', {'m': remaining.inMinutes});
      }
    }

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(
                formatSunTime(sunrise, timezone),
                style: TextStyle(
                  color: theme.secondaryForeground,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                formatSunTime(sunset, timezone),
                style: TextStyle(
                  color: theme.secondaryForeground,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _durationLabel(localSunrise, localSunset, l10n),
          style: TextStyle(color: theme.secondaryForeground, fontSize: 12.5),
        ),
        const SizedBox(height: 6),
        Text(
          progressLabel,
          style: TextStyle(
            color: theme.secondaryForeground.withValues(alpha: 0.85),
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  String _durationLabel(
    DateTime localSunrise,
    DateTime localSunset,
    AppLocalizations l10n,
  ) {
    final dur = localSunset.difference(localSunrise);
    final h = dur.inHours;
    final m = dur.inMinutes % 60;
    return l10n.t('daylightDuration', {'h': h, 'm': m});
  }
}
