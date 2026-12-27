// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'connectivity_probe.dart';

/// Centralized connectivity controller.
///
/// Responsibilities:
/// - one deduplicated health check at a time (concurrent callers share it);
/// - debounced events so a burst of failed requests triggers one check;
/// - bounded exponential backoff for automatic reconnect attempts;
/// - a generation/token guard so late probe results never overwrite a newer
///   state or a disposed controller.
///
/// It never treats an auth, validation or endpoint error as a global
/// internet failure: only transport evidence and the backend health probe
/// change the state.
class ConnectivityController extends ChangeNotifier {
  ConnectivityController({
    required ConnectivityProbe probe,
    Duration debounce = const Duration(milliseconds: 350),
    Duration initialRetryDelay = const Duration(seconds: 2),
    Duration maxRetryDelay = const Duration(seconds: 30),
    Future<void> Function(Duration)? delay,
    this.autoRetry = true,
  }) : _probe = probe,
       _debounce = debounce,
       _initialRetryDelay = initialRetryDelay,
       _maxRetryDelay = maxRetryDelay,
       _delay = delay ?? Future<void>.delayed;

  final ConnectivityProbe _probe;
  final Duration _debounce;
  final Duration _initialRetryDelay;
  final Duration _maxRetryDelay;
  final Future<void> Function(Duration) _delay;

  /// When false, automatic retries are owned by the connection experience
  /// controller (bounded 2/4/8/10s schedule with a 120s waiting budget).
  /// Deliberately true by default for existing callers and tests.
  final bool autoRetry;

  ConnectivityState _state = ConnectivityState.checking;
  ConnectivityState _lastProblem = ConnectivityState.noNetwork;
  Future<ConnectivityState>? _inFlight;
  int _debounceToken = 0;
  int _retryToken = 0;
  int _retryAttempt = 0;
  bool _foreground = true;
  bool _started = false;
  bool _disposed = false;
  DateTime? _nextRetryAt;
  Timer? _idleCheck;

  // A silent tab has no API traffic to reveal a lost connection. Only check
  // while visible and ready; the existing retry loop handles outages.
  void _scheduleIdleCheck() {
    _idleCheck?.cancel();
    if (!_started || !_foreground || _disposed || !isReady) return;
    _idleCheck = Timer(const Duration(seconds: 30), () {
      unawaited(checkNow());
    });
  }

  ConnectivityState get state => _state;

  /// The most recent problem state, used to choose the right screen while a
  /// confirming check is still running.
  ConnectivityState get lastProblem => _lastProblem;

  bool get isReady => _state == ConnectivityState.ready;

  bool get isChecking => _inFlight != null;

  int get retryAttempt => _retryAttempt;

  DateTime? get nextRetryAt => _nextRetryAt;

  /// Starts automatic checking. Safe to call more than once.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(checkNow());
  }

  /// Runs (or joins) the single in-flight health check.
  Future<ConnectivityState> checkNow() {
    if (_disposed) return Future.value(_state);

    final existing = _inFlight;
    if (existing != null) return existing;

    final future = _runCheck();
    _inFlight = future;
    return future;
  }

  Future<ConnectivityState> _runCheck() async {
    _idleCheck?.cancel();
    // A confirming check supersedes any scheduled reconnect.
    _retryToken++;
    _nextRetryAt = null;

    // A first check stays in `checking` (the splash); only a recheck after a
    // known state shows "reconnecting".
    if (!_disposed &&
        _state != ConnectivityState.ready &&
        _state != ConnectivityState.checking) {
      _setState(ConnectivityState.reconnecting);
    }

    ConnectivityState result;

    try {
      result = await _probe.probe();
    } catch (_) {
      result = ConnectivityState.serviceUnreachable;
    }

    if (_disposed) return result;

    _inFlight = null;
    _apply(result);
    return result;
  }

  void _apply(ConnectivityState result) {
    if (result == ConnectivityState.ready) {
      _retryAttempt = 0;
      _retryToken++;
      _nextRetryAt = null;
      _setState(ConnectivityState.ready);
      _scheduleIdleCheck();
      return;
    }

    _lastProblem = result;
    _setState(result);
    _scheduleRetry();
  }

  /// Schedules one debounced check. Repeated events coalesce.
  void scheduleCheck() {
    if (_disposed) return;
    final token = ++_debounceToken;

    _delay(_debounce).then((_) {
      if (_disposed || token != _debounceToken) return;
      unawaited(checkNow());
    });
  }

  /// An API request succeeded: the backend is reachable.
  void reportRequestSuccess() {
    if (_disposed) return;
    if (isReady) {
      _scheduleIdleCheck();
      return;
    }

    _retryAttempt = 0;
    _retryToken++;
    _nextRetryAt = null;
    _setState(ConnectivityState.ready);
    _scheduleIdleCheck();
  }

  /// An API request failed. Only transport-level failures are recorded;
  /// HTTP responses (including 401/403/404/422) prove reachability and are
  /// deliberately ignored here.
  void reportRequestFailure(Object error) {
    if (_disposed) return;

    final classified = ConnectivityFailureClassifier.classify(error);

    if (classified == null || classified == ConnectivityState.ready) return;

    _lastProblem = classified;

    if (_state == ConnectivityState.ready) {
      _setState(ConnectivityState.reconnecting);
    }

    scheduleCheck();
  }

  void _scheduleRetry() {
    if (_disposed || !_foreground || !autoRetry) return;

    final token = ++_retryToken;
    _retryAttempt++;

    final exponent = math.min(_retryAttempt - 1, 10);
    final ceiling = _initialRetryDelay.inSeconds * (1 << exponent);
    final seconds = math.min(
      math.max(1, ceiling),
      math.max(1, _maxRetryDelay.inSeconds),
    );
    final wait = Duration(seconds: seconds);

    _nextRetryAt = DateTime.now().add(wait);
    notifyListeners();

    _delay(wait).then((_) {
      if (_disposed || token != _retryToken || !_foreground) return;
      _nextRetryAt = null;
      unawaited(checkNow());
    });
  }

  /// App lifecycle: stop automatic probes in the background and recheck on
  /// resume (also used after returning from system settings).
  void setForeground(bool value) {
    if (_foreground == value || _disposed) return;
    _foreground = value;

    if (value) {
      scheduleCheck();
    } else {
      _idleCheck?.cancel();
      _retryToken++;
      _debounceToken++;
      _nextRetryAt = null;
    }
  }

  void _setState(ConnectivityState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _idleCheck?.cancel();
    _disposed = true;
    _debounceToken++;
    _retryToken++;
    super.dispose();
  }
}
