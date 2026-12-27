import 'dart:async';

import 'package:flutter/foundation.dart';

import 'connectivity_controller.dart';
import 'connectivity_probe.dart';

/// The six user-facing connection states of the animated connection experience.
enum ConnectionExperienceState {
  /// First check has not returned yet.
  checkingConnection,

  /// First attempt is reaching the configured FarmMate server.
  connectingToServer,

  /// Internet appears available, but health/readiness have not succeeded yet.
  /// Automatic bounded retries are in progress; the cause is not asserted.
  waitingForBackendReadiness,

  /// Transport evidence confirmed a device/internet outage.
  internetUnavailable,

  /// Health and readiness both confirmed; the app can continue.
  backendReady,

  /// The ~120s automatic waiting budget expired without readiness.
  extendedServerFailure,
}

/// Centralized connection experience state machine on top of
/// [ConnectivityController].
///
/// Differences from raw connectivity state:
/// - a backend timeout or refused connection is never reported as "no internet";
/// - automatic retries follow 2s, 4s, 8s, then 10s (no overlapping probes);
/// - an automatic waiting budget of ~120s ends with a manual retry option;
/// - elapsed waiting time drives reassuring status messages;
/// - disposal cancels all outstanding retry work.
class ConnectionExperienceController extends ChangeNotifier {
  ConnectionExperienceController({
    required this.connectivity,
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
    this.waitingBudget = const Duration(seconds: 120),
    List<Duration>? retryIntervals,
  }) : _now = now ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed,
       _retryIntervals =
           retryIntervals ??
           const [
             Duration(seconds: 2),
             Duration(seconds: 4),
             Duration(seconds: 8),
             Duration(seconds: 10),
           ];

  final ConnectivityController connectivity;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;
  final Duration waitingBudget;
  final List<Duration> _retryIntervals;

  ConnectionExperienceState _state =
      ConnectionExperienceState.checkingConnection;
  DateTime? _problemStartedAt;
  int _attempt = 0;
  int _consecutiveNoNetwork = 0;
  int _retryToken = 0;
  bool _pendingRetry = false;
  bool _started = false;
  bool _foreground = true;
  bool _disposed = false;

  ConnectionExperienceState get state => _state;

  /// Time spent waiting for a connection to become ready.
  Duration get elapsed => _problemStartedAt == null
      ? Duration.zero
      : _now().difference(_problemStartedAt!);

  /// Seconds until the next automatic retry, for subtle status display.
  int? get retrySeconds =>
      _state == ConnectionExperienceState.extendedServerFailure
      ? null
      : _nextRetryAt?.difference(_now()).inSeconds.clamp(0, 10);

  DateTime? _nextRetryAt;

  /// Starts observing connectivity and evaluates the current state.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    connectivity.addListener(_onConnectivityChanged);
    if (connectivity.isReady) {
      _markReady();
    } else {
      _evaluate();
      if (_state != ConnectionExperienceState.backendReady &&
          _state != ConnectionExperienceState.extendedServerFailure) {
        _scheduleRetry();
      }
    }
  }

  void _onConnectivityChanged() {
    if (_disposed || !_started) return;
    if (connectivity.isReady) {
      _markReady();
      return;
    }
    if (connectivity.isChecking &&
        connectivity.state == ConnectivityState.checking) {
      return;
    }
    _evaluate();
    if (!connectivity.isChecking && _isWaitingState(_state)) {
      _scheduleRetry();
    }
  }

  bool _isWaitingState(ConnectionExperienceState value) =>
      value == ConnectionExperienceState.checkingConnection ||
      value == ConnectionExperienceState.connectingToServer ||
      value == ConnectionExperienceState.waitingForBackendReadiness ||
      value == ConnectionExperienceState.internetUnavailable;

  void _markReady() {
    _retryToken++;
    _pendingRetry = false;
    _nextRetryAt = null;
    _attempt = 0;
    _consecutiveNoNetwork = 0;
    _problemStartedAt = null;
    _setState(ConnectionExperienceState.backendReady);
  }

  void _evaluate() {
    if (_disposed) return;

    // `reconnecting` is a transient check-in-progress state, not evidence
    // about the network; only confirmed probe results change the counter.
    if (connectivity.state == ConnectivityState.noNetwork) {
      _consecutiveNoNetwork++;
    } else if (connectivity.state != ConnectivityState.reconnecting) {
      _consecutiveNoNetwork = 0;
    }

    _problemStartedAt ??= _now();
    final waited = elapsed;

    if (waited >= waitingBudget) {
      _retryToken++;
      _pendingRetry = false;
      _nextRetryAt = null;
      _setState(ConnectionExperienceState.extendedServerFailure);
      return;
    }

    // A single DNS/socket hint is not proof the internet is down: Render cold
    // starts can surface transient resolution errors. Require repeated evidence
    // before claiming the farmer is offline.
    final offline =
        _consecutiveNoNetwork >= 2 ||
        (_state == ConnectionExperienceState.internetUnavailable &&
            connectivity.state == ConnectivityState.noNetwork);

    final next = offline
        ? ConnectionExperienceState.internetUnavailable
        : waited < const Duration(seconds: 5)
        ? ConnectionExperienceState.connectingToServer
        : ConnectionExperienceState.waitingForBackendReadiness;

    _setState(next);
  }

  void _setState(ConnectionExperienceState value) {
    if (_state == value) return;
    _state = value;
    notifyListeners();
  }

  void _scheduleRetry() {
    if (_disposed || !_foreground || !_started || _pendingRetry) return;
    if (_state == ConnectionExperienceState.backendReady ||
        _state == ConnectionExperienceState.extendedServerFailure) {
      return;
    }

    _pendingRetry = true;
    final token = ++_retryToken;
    final index = _attempt < _retryIntervals.length
        ? _attempt
        : _retryIntervals.length - 1;
    final wait = _retryIntervals[index];
    _attempt++;
    _nextRetryAt = _now().add(wait);
    notifyListeners();

    _delay(wait).then((_) async {
      if (_disposed || token != _retryToken || !_foreground) return;
      _pendingRetry = false;
      _nextRetryAt = null;
      // Never overlap an in-flight health/readiness check.
      if (connectivity.isChecking) {
        _scheduleRetry();
        return;
      }
      await connectivity.checkNow();
      if (_disposed || token != _retryToken) return;
      _onConnectivityChanged();
    });
  }

  /// Manual retry from the extended-failure state or a settings recheck.
  /// Resets the automatic waiting budget and backoff.
  Future<void> retryNow() async {
    if (_disposed) return;
    _retryToken++;
    _pendingRetry = false;
    _nextRetryAt = null;
    _attempt = 0;
    _consecutiveNoNetwork = 0;
    _problemStartedAt = _now();
    _setState(ConnectionExperienceState.connectingToServer);
    await connectivity.checkNow();
    if (_disposed) return;
    _onConnectivityChanged();
    if (_state != ConnectionExperienceState.backendReady &&
        _state != ConnectionExperienceState.extendedServerFailure) {
      _scheduleRetry();
    }
  }

  /// Pauses automatic checks while backgrounded; re-arms on foreground.
  void setForeground(bool value) {
    if (_disposed || _foreground == value) return;
    _foreground = value;
    if (!value) {
      _retryToken++;
      _pendingRetry = false;
      _nextRetryAt = null;
      return;
    }
    if (_started) _scheduleRetry();
  }

  @override
  void dispose() {
    _disposed = true;
    _retryToken++;
    _pendingRetry = false;
    _nextRetryAt = null;
    connectivity.removeListener(_onConnectivityChanged);
    super.dispose();
  }
}
