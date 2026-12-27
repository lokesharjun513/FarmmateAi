import 'dart:async';

import 'package:flutter/widgets.dart';

import 'connection_experience_controller.dart';
import 'connectivity_controller.dart';

/// Explicit startup phases for the animated connection experience.
enum StartupPhase {
  /// App is initializing; no animation may run yet.
  initializing,

  /// Location / notification permission dialogs are being handled.
  handlingPermissions,

  /// Permissions dismissed and app resumed; story may play from frame one.
  connecting,

  /// Health and readiness confirmed.
  backendReady,

  /// Final sunrise artwork + localized headline shown without loading UI.
  showingFinalSuccessScene,

  /// Final scene hold completed; the route is being revealed.
  navigating,

  /// Automatic waiting budget expired while backend was unavailable.
  connectionUnavailable,
}

/// Coordinates permission handling, connection animation, readiness and
/// navigation so the cartoon story never plays behind permission dialogs and
/// never restarts once the backend becomes ready.
class StartupOrchestrator extends ChangeNotifier with WidgetsBindingObserver {
  StartupOrchestrator({
    required this.connectivity,
    required this.experience,
    required this.permissionsReady,
    Future<void> Function(Duration)? delay,
    this.successHold = const Duration(milliseconds: 1500),
    this.transitionDuration = const Duration(milliseconds: 280),
    this.reducedMotion = false,
  }) : _delay = delay ?? Future<void>.delayed {
    connectivity.addListener(_onConnectivityChanged);
    experience.addListener(_onConnectivityChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  final ConnectivityController connectivity;
  final ConnectionExperienceController experience;
  final Future<void> permissionsReady;
  final Future<void> Function(Duration) _delay;
  final Duration successHold;
  final Duration transitionDuration;

  bool reducedMotion;
  StartupPhase _phase = StartupPhase.initializing;
  bool _started = false;
  bool _permissionsDone = false;
  bool _resumed = true;
  bool _connectionScreenVisible = false;
  bool _navigated = false;
  bool _disposed = false;
  int _transitionToken = 0;

  StartupPhase get phase => _phase;

  bool get canShowConnectionScreen => _permissionsDone;

  /// True only after permissions are dismissed and the app is resumed.
  bool get allowStory =>
      _phase == StartupPhase.connecting && canShowConnectionScreen && _resumed;

  /// True when the final sunrise success scene should be shown instead of the
  /// story, leaf loaders, status message or retry controls.
  bool get showFinalSuccessScene =>
      _phase == StartupPhase.showingFinalSuccessScene;

  /// True when the connection overlay should be removed and the app revealed.
  bool get shouldNavigate => _phase == StartupPhase.navigating;

  /// Once startup navigation has completed, later mid-session outages are
  /// handled by the connection gate directly without startup gating.
  bool get startupComplete => _navigated;

  /// Called by the connection gate whenever it is showing the connection UI.
  void markConnectionScreenVisible() {
    if (_disposed || _connectionScreenVisible || _navigated) return;
    _connectionScreenVisible = true;
    _evaluate();
  }

  void start() {
    if (_started || _disposed) return;
    _started = true;
    unawaited(_awaitPermissions());
    _evaluate();
  }

  Future<void> _awaitPermissions() async {
    try {
      await permissionsReady;
    } catch (_) {
      // Denied or failed optional permissions must never block startup.
    }
    if (_disposed) return;
    _permissionsDone = true;
    _evaluate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    _resumed =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (_resumed && _started) _evaluate();
  }

  void setReducedMotion(bool value) {
    if (reducedMotion == value) return;
    reducedMotion = value;
    notifyListeners();
  }

  void _onConnectivityChanged() {
    if (_disposed || !_started) return;
    _evaluate();
  }

  void _evaluate() {
    if (_disposed || !_started) return;

    if (connectivity.isReady) {
      _handleBackendReady();
      return;
    }

    if (_navigated) return;
    if (!_permissionsDone || !_resumed) {
      _setPhase(
        _connectionScreenVisible
            ? StartupPhase.handlingPermissions
            : StartupPhase.initializing,
      );
      return;
    }
    if (experience.state == ConnectionExperienceState.extendedServerFailure) {
      _setPhase(StartupPhase.connectionUnavailable);
      return;
    }
    _setPhase(StartupPhase.connecting);
  }

  void _handleBackendReady() {
    if (_disposed || _navigated || !_permissionsDone) return;
    // Connectivity and experience listeners can both report the same
    // readiness event; only one transition may be scheduled.
    if (_phase == StartupPhase.showingFinalSuccessScene ||
        _phase == StartupPhase.navigating) {
      return;
    }
    _setPhase(StartupPhase.backendReady);

    // Subsequent/normal launches with an already-ready backend avoid any
    // artificial delay or final-scene hold.
    if (!_connectionScreenVisible) {
      _navigated = true;
      _setPhase(StartupPhase.navigating);
      return;
    }

    // The connection screen was shown: present the calm final sunrise scene
    // (no story, no loaders, no technical copy), then navigate.
    final token = ++_transitionToken;
    _setPhase(StartupPhase.showingFinalSuccessScene);
    unawaited(
      _delay(transitionDuration).then((_) async {
        if (_disposed || token != _transitionToken || _navigated) return;
        await _delay(reducedMotion ? Duration.zero : successHold);
        if (_disposed || token != _transitionToken || _navigated) return;
        _navigated = true;
        _setPhase(StartupPhase.navigating);
      }),
    );
  }

  /// Manual retry from the extended-unavailable state resets the waiting
  /// budget and re-enters the connecting phase.
  Future<void> retry() async {
    if (_disposed) return;
    _transitionToken++;
    _navigated = false;
    _setPhase(StartupPhase.connecting);
    await experience.retryNow();
    _evaluate();
  }

  void _setPhase(StartupPhase value) {
    if (_phase == value) return;
    _phase = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _transitionToken++;
    WidgetsBinding.instance.removeObserver(this);
    connectivity.removeListener(_onConnectivityChanged);
    experience.removeListener(_onConnectivityChanged);
    super.dispose();
  }
}
