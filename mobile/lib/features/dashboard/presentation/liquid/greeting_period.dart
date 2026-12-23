/// Time-of-day greeting rules for the Home dashboard.
///
/// Pure logic (no Flutter dependencies beyond the enum itself) so the
/// boundaries can be unit-tested without a widget tree.
///
/// | Local time      | Greeting       |
/// |-----------------|----------------|
/// | 00:00 - 04:59   | Good night     |
/// | 05:00 - 11:59   | Good morning   |
/// | 12:00 - 16:59   | Good afternoon |
/// | 17:00 - 20:59   | Good evening   |
/// | 21:00 - 23:59   | Good night     |
enum GreetingPeriod {
  morning('lhGoodMorning'),
  afternoon('lhGoodAfternoon'),
  evening('lhGoodEvening'),
  night('lhGoodNight');

  const GreetingPeriod(this.localizationKey);

  /// Catalog key resolved through [AppLocalizations].
  final String localizationKey;

  /// Resolves the greeting for [time]'s local wall clock.
  static GreetingPeriod forTime(DateTime time) {
    final hour = time.hour;

    if (hour < 5) return GreetingPeriod.night;
    if (hour < 12) return GreetingPeriod.morning;
    if (hour < 17) return GreetingPeriod.afternoon;
    if (hour < 21) return GreetingPeriod.evening;

    return GreetingPeriod.night;
  }

  /// First instant strictly after [from] at which [forTime] changes.
  ///
  /// Used to schedule a refresh exactly when the greeting period rolls
  /// over, instead of polling every minute.
  static DateTime nextChangeAfter(DateTime from) {
    const boundaries = <int>[0, 5, 12, 17, 21];
    final midnight = DateTime(from.year, from.month, from.day);

    for (final hour in boundaries) {
      final candidate = midnight.add(Duration(hours: hour));
      if (candidate.isAfter(from)) return candidate;
    }

    return midnight.add(const Duration(days: 1));
  }
}
