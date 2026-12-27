import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'connection_experience_controller.dart';
import 'connectivity_controller.dart';
import 'startup_orchestrator.dart';
import 'network_settings.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../shared/widgets/connection_required_screen.dart';

/// Centralized connection gate for the whole app.
///
/// The routed child stays mounted underneath the branded connection screen, so
/// the current route, scroll position, form values, in-memory AI conversation
/// and pending mutations survive a connectivity loss. The gate never rebuilds
/// the navigation stack, never sends the user home, and never clears tokens.
class ConnectivityGate extends StatefulWidget {
  const ConnectivityGate({
    super.key,
    required this.child,
    this.onReconnected,
    this.networkSettings,
    this.animationBuilder,
    this.orchestrator,
  });

  final Widget child;

  /// Called once when the backend becomes ready again after a problem.
  final VoidCallback? onReconnected;

  final NetworkSettingsLauncher? networkSettings;

  /// Optional animation override used by regression tests.
  final WidgetBuilder? animationBuilder;

  /// Optional startup coordinator that gates the story on permission handling
  /// and holds the final sunrise success scene before navigation.
  final StartupOrchestrator? orchestrator;

  @override
  State<ConnectivityGate> createState() => _ConnectivityGateState();
}

class _ConnectivityGateState extends State<ConnectivityGate>
    with WidgetsBindingObserver {
  ConnectionExperienceController? _experience;
  ConnectivityController? _controller;
  AuthProvider? _auth;
  StartupOrchestrator? _orchestrator;
  bool _hadProblem = false;
  bool _authRetryScheduled = false;
  bool _visibilityScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final experience = context.read<ConnectionExperienceController>();
    final controller = context.read<ConnectivityController>();
    final auth = context.read<AuthProvider>();

    if (!identical(experience, _experience)) {
      _experience?.removeListener(_onConnectionChanged);
      _experience = experience..addListener(_onConnectionChanged);
      _hadProblem = !experience.connectivity.isReady;
    }

    _controller = controller;
    _auth = auth;

    if (!identical(widget.orchestrator, _orchestrator)) {
      _orchestrator?.removeListener(_onConnectionChanged);
      if (widget.orchestrator != null) {
        _orchestrator = widget.orchestrator!..addListener(_onConnectionChanged);
      } else {
        _orchestrator = null;
      }
    }
    _scheduleVisibilitySync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _experience?.removeListener(_onConnectionChanged);
    _orchestrator?.removeListener(_onConnectionChanged);
    super.dispose();
  }

  void _scheduleVisibilitySync() {
    if (_visibilityScheduled) return;
    _visibilityScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityScheduled = false;
      if (!mounted) return;
      final orchestrator = _orchestrator;
      final experience = _experience;
      if (orchestrator == null ||
          orchestrator.startupComplete ||
          experience == null) {
        return;
      }
      if (_showStartupOverlay(orchestrator, experience)) {
        orchestrator.markConnectionScreenVisible();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    final experience = _experience;
    if (controller == null || experience == null) return;

    if (state == AppLifecycleState.resumed) {
      // Returning from system settings must recheck connectivity.
      controller.setForeground(true);
      experience.setForeground(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      controller.setForeground(false);
      experience.setForeground(false);
    }
  }

  void _onConnectionChanged() {
    final experience = _experience;
    if (experience == null || !mounted) return;
    // StartupOrchestrator phase changes (e.g. final success scene →
    // navigating) must rebuild this gate even when connectivity is stable.
    setState(() {});
    _scheduleVisibilitySync();

    if (experience.state != ConnectionExperienceState.backendReady) {
      _hadProblem = true;
      return;
    }

    if (_hadProblem) {
      _hadProblem = false;
      widget.onReconnected?.call();
      _retrySessionRestoreIfNeeded();
    }
  }

  /// A temporary network failure during session restore keeps the stored
  /// token and leaves auth in its initial state. Once readiness is confirmed
  /// again, restore the same session instead of forcing a re-login.
  void _retrySessionRestoreIfNeeded() {
    final auth = _auth;
    final controller = _controller;

    if (auth == null || controller == null || !controller.isReady) return;
    if (auth.status != AuthStatus.initial) return;
    if (_authRetryScheduled) return;

    _authRetryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _authRetryScheduled = false;
      if (!mounted || !(_controller?.isReady ?? false)) return;
      if (_auth?.status == AuthStatus.initial) {
        unawaited(_auth!.checkAuthStatus());
      }
    });
  }

  void _retry() {
    final experience = _experience;
    final auth = _auth;
    final controller = _controller;
    if (experience == null || controller == null) return;

    // Backend is reachable but session restore failed transiently: retry the
    // restore instead of the health check.
    if (controller.isReady && _sessionRestorePending && auth != null) {
      unawaited(auth.checkAuthStatus());
      return;
    }

    final orchestrator = _orchestrator;
    if (orchestrator != null) {
      unawaited(orchestrator.retry());
    } else {
      unawaited(experience.retryNow());
    }
  }

  /// The session was not rejected: the restore attempt failed transiently
  /// (the stored token and its local metadata are kept).
  bool get _sessionRestorePending =>
      _auth?.status == AuthStatus.initial && _auth?.errorMessage != null;

  bool _showStartupOverlay(
    StartupOrchestrator startup,
    ConnectionExperienceController experience,
  ) =>
      startup.showFinalSuccessScene ||
      (startup.canShowConnectionScreen &&
          !startup.shouldNavigate &&
          (experience.state != ConnectionExperienceState.backendReady ||
              _sessionRestorePending));

  @override
  Widget build(BuildContext context) {
    final experience = context.watch<ConnectionExperienceController>();
    context.watch<AuthProvider>();
    final orchestrator = _orchestrator;
    final gatingOrchestrator =
        orchestrator != null && !orchestrator.startupComplete
        ? orchestrator
        : null;
    final sessionRestorePending = _sessionRestorePending;
    final blocked = gatingOrchestrator == null
        ? experience.state != ConnectionExperienceState.backendReady ||
              sessionRestorePending
        : _showStartupOverlay(gatingOrchestrator, experience);

    final problem =
        experience.state == ConnectionExperienceState.internetUnavailable
        ? ConnectionProblem.noNetwork
        : ConnectionProblem.serviceUnavailable;

    return Stack(
      children: [
        // Identical subtree in both states so the routed child keeps its
        // element identity, state and scroll position across the gate.
        Positioned.fill(
          child: ExcludeFocus(
            excluding: blocked,
            child: IgnorePointer(
              ignoring: blocked,
              child: ExcludeSemantics(
                excluding: blocked,
                child: TickerMode(enabled: !blocked, child: widget.child),
              ),
            ),
          ),
        ),
        if (blocked)
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: ConnectionRequiredScreen(
                problem: problem,
                state: experience.state,
                elapsed: experience.elapsed,
                isChecking: experience.connectivity.isChecking,
                retrySeconds: experience.retrySeconds,
                showManualRetry:
                    sessionRestorePending ||
                    experience.state ==
                        ConnectionExperienceState.extendedServerFailure,
                allowStory: gatingOrchestrator?.allowStory ?? true,
                showFinalSuccessScene:
                    gatingOrchestrator?.showFinalSuccessScene ?? false,
                transitionDuration:
                    gatingOrchestrator?.transitionDuration ??
                    const Duration(milliseconds: 280),
                networkSettings:
                    widget.networkSettings ??
                    const PlatformNetworkSettingsLauncher(),
                onTryAgain: _retry,
                onRecheck: _retry,
                animationBuilder: widget.animationBuilder,
              ),
            ),
          ),
      ],
    );
  }
}
