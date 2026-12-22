import 'dart:math' as math;

/// Deterministic retry-delay calculation (full jitter).
class RetryPolicy {
  RetryPolicy._();

  static const int baseSeconds = 2;
  static const int maxExponentialSeconds = 300;
  static const int maxAttempts = 8;

  /// Exponential ceiling for a 1-based attempt.
  static int exponentialCeiling(int attempt) {
    if (attempt < 1) return baseSeconds;
    return math.min(baseSeconds * (1 << (attempt - 1)), maxExponentialSeconds);
  }

  /// Delay for a 1-based attempt using full jitter in [1, ceiling].
  ///
  /// A valid server Retry-After is never shortened by the cap.
  static int delaySeconds({
    required int attempt,
    required int jitterRoll,
    Duration? serverDelay,
  }) {
    final ceiling = exponentialCeiling(attempt);
    var seconds = 1 + (jitterRoll.abs() % ceiling);

    if (serverDelay != null && serverDelay.inSeconds > seconds) {
      seconds = serverDelay.inSeconds;
    }

    return seconds;
  }
}
