import '../../../core/utils/timezone_utils.dart';
import 'weather_visual_theme.dart';

/// Phase of the day at the selected weather location.
enum WeatherDayPhase { day, night, unknown }

/// Pure resolver from weather facts to [WeatherVisualTheme].
///
/// Selection is a pure function of the condition kind and the resolved
/// day/night phase — it performs no I/O and knows nothing about
/// providers or repositories.
class WeatherThemeResolver {
  const WeatherThemeResolver._();

  /// Past this age the payload's observation is no longer trusted, so
  /// the phase falls back to unknown. This is *freshness* — it is
  /// deliberately separate from solar-data validity (step 3 below).
  static const Duration maxTrustedDataAge = Duration(hours: 48);

  /// Resolves the day/night phase at the *selected weather location*,
  /// never the device's timezone.
  ///
  /// Decision order:
  ///   1. Missing or invalid sunrise/sunset → [WeatherDayPhase.unknown]
  ///      (this also covers polar day/night, where one or both times
  ///      are absent).
  ///   2. Payload older than [maxTrustedDataAge] → unknown (stale
  ///      observation; freshness is separate from solar-data validity).
  ///   3. "Now" is not on the same geographical calendar date as either
  ///      the observed sunrise or sunset (in the observation's IANA
  ///      timezone) → unknown. The pair describes a different day's
  ///      solar cycle, so yesterday's values are never extrapolated
  ///      into today's phase — including right after local midnight.
  ///      Both dates are accepted because daylight can cross local
  ///      midnight (sunset after midnight falls on the next local date).
  ///   4. Otherwise compare the location-local now against the
  ///      location-local sunrise/sunset instants (IANA timezone via
  ///      [toFarmLocal]; DST-safe). If the timezone is unknown, the
  ///      comparison still runs on identical UTC instants, so the
  ///      ordering is correct.
  static WeatherDayPhase dayPhase({
    required DateTime? sunriseUtc,
    required DateTime? sunsetUtc,
    required String? ianaTimezone,
    DateTime? nowUtc,
    DateTime? fetchedAt,
    DateTime? lastUpdated,
  }) {
    if (sunriseUtc == null || sunsetUtc == null) {
      return WeatherDayPhase.unknown;
    }
    if (!sunsetUtc.isAfter(sunriseUtc)) {
      return WeatherDayPhase.unknown;
    }

    final now = (nowUtc ?? utcNow()).toUtc();

    // Stale observation: no longer describes current conditions.
    final payloadTime = fetchedAt ?? lastUpdated;
    if (payloadTime != null &&
        now.difference(payloadTime.toUtc()) > maxTrustedDataAge) {
      return WeatherDayPhase.unknown;
    }

    final localSunrise = toFarmLocal(sunriseUtc, ianaTimezone);
    final localSunset = toFarmLocal(sunsetUtc, ianaTimezone);
    final localNow = toFarmLocal(now, ianaTimezone);

    bool sameDate(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;

    // Solar-data validity: the observed sunrise/sunset must belong to
    // the same local calendar cycle as "now" (geographical dates in the
    // observation's IANA timezone). Daylight crossing local midnight
    // lands sunset on the next date, so either matching date is valid.
    if (!sameDate(localNow, localSunrise) && !sameDate(localNow, localSunset)) {
      return WeatherDayPhase.unknown;
    }

    if (localNow.isBefore(localSunrise) || !localNow.isBefore(localSunset)) {
      return WeatherDayPhase.night;
    }
    return WeatherDayPhase.day;
  }

  /// Maps a condition kind and resolved phase to its visual theme.
  ///
  /// Unknown phase → [WeatherVisualTheme.unknown] (neutral slate-blue,
  /// never sunny). Unknown condition with a known phase still gets the
  /// correct day/night identity.
  static WeatherVisualTheme resolve(
    WeatherConditionKind kind,
    WeatherDayPhase phase,
  ) {
    if (phase == WeatherDayPhase.unknown) {
      return WeatherVisualTheme.unknown;
    }
    final isDay = phase == WeatherDayPhase.day;
    return switch (kind) {
      WeatherConditionKind.sunny =>
        isDay ? WeatherVisualTheme.sunnyDay : WeatherVisualTheme.clearNight,
      WeatherConditionKind.partlyCloudy =>
        isDay
            ? WeatherVisualTheme.partlyCloudyDay
            : WeatherVisualTheme.partlyCloudyNight,
      WeatherConditionKind.cloudy =>
        isDay ? WeatherVisualTheme.cloudyDay : WeatherVisualTheme.cloudyNight,
      WeatherConditionKind.rain =>
        isDay ? WeatherVisualTheme.rainDay : WeatherVisualTheme.rainNight,
      WeatherConditionKind.thunderstorm =>
        isDay
            ? WeatherVisualTheme.thunderstormDay
            : WeatherVisualTheme.thunderstormNight,
      WeatherConditionKind.fog =>
        isDay ? WeatherVisualTheme.fogDay : WeatherVisualTheme.fogNight,
      WeatherConditionKind.snow =>
        isDay ? WeatherVisualTheme.snowDay : WeatherVisualTheme.snowNight,
      WeatherConditionKind.unknown => WeatherVisualTheme.unknown,
    };
  }
}
