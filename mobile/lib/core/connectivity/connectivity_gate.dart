import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/theme/farmmate_theme.dart';
import '../../core/connectivity/connectivity_controller.dart';
import '../../core/connectivity/connectivity_probe.dart';
import '../../core/connectivity/network_settings.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../shared/widgets/connection_required_screen.dart';

/// Centralized connection gate for the whole app.
///
/// The routed child stays mounted underneath the connection screen, so the
/// current route, scroll position, form values, in-memory AI conversation and
/// pending mutations survive a connectivity loss. The gate never rebuilds the
/// navigation stack and never sends the user home.
class ConnectivityGate extends StatefulWidget {
  const ConnectivityGate({
    super.key,
    required this.child,
    this.onReconnected,
    this.networkSettings,
  });

  final Widget child;

  /// Called once when the backend becomes ready again after a problem.
  final VoidCallback? onReconnected;

  final NetworkSettingsLauncher? networkSettings;

  @override
  State<ConnectivityGate> createState() => _ConnectivityGateState();
}

class _ConnectivityGateState extends State<ConnectivityGate>
    with WidgetsBindingObserver {
  ConnectivityController? _controller;
  AuthProvider? _auth;
  bool _hadProblem = false;
  bool _authRetryScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final controller = context.read<ConnectivityController>();
    final auth = context.read<AuthProvider>();

    if (!identical(controller, _controller)) {
      _controller?.removeListener(_onConnectivityChanged);
      _controller = controller..addListener(_onConnectivityChanged);
      _hadProblem = !controller.isReady && controller.state.isProblem;
    }

    _auth = auth;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.removeListener(_onConnectivityChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null) return;

    if (state == AppLifecycleState.resumed) {
      // Returning from system settings must recheck connectivity.
      controller.setForeground(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      controller.setForeground(false);
    }
  }

  void _onConnectivityChanged() {
    final controller = _controller;
    if (controller == null || !mounted) return;

    if (!controller.isReady) {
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
  /// token and leaves auth in its initial state. Once the backend is ready
  /// again, restore the same session instead of forcing a re-login.
  void _retrySessionRestoreIfNeeded() {
    final auth = _auth;
    final controller = _controller;

    if (auth == null || controller == null || !controller.isReady) return;
    // Offline startup skips the very first auth request, so there may be no
    // error message yet. Resume that check as well as transient failures.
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

  ConnectionProblem? _problemFor(ConnectivityController controller) {
    switch (controller.state) {
      case ConnectivityState.ready:
        if (_sessionRestorePending) {
          return ConnectionProblem.serviceUnavailable;
        }
        return null;
      case ConnectivityState.noNetwork:
        return ConnectionProblem.noNetwork;
      case ConnectivityState.serviceUnreachable:
      case ConnectivityState.backendUnavailable:
        return ConnectionProblem.serviceUnavailable;
      case ConnectivityState.reconnecting:
        return controller.lastProblem == ConnectivityState.noNetwork
            ? ConnectionProblem.noNetwork
            : ConnectionProblem.serviceUnavailable;
      case ConnectivityState.checking:
        return null;
    }
  }

  void _retry() {
    final controller = _controller;
    if (controller == null) return;

    // When the backend is reachable but the session restore failed for a
    // temporary reason, retry the restore instead of the health check.
    if (controller.isReady && _sessionRestorePending) {
      unawaited(_auth!.checkAuthStatus());
      return;
    }

    unawaited(controller.checkNow());
  }

  /// The session was not rejected: the restore attempt failed transiently
  /// (the stored token and its local metadata are kept).
  bool get _sessionRestorePending =>
      _auth?.status == AuthStatus.initial && _auth?.errorMessage != null;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ConnectivityController>();
    context.watch<AuthProvider>();
    final problem = _problemFor(controller);
    final blocked = problem != null;

    return Stack(
      children: [
        // Same wrapper structure in both states so the routed subtree keeps
        // its element identity, state and scroll position across the gate.
        Positioned.fill(
          child: ExcludeFocus(
            excluding: !controller.isReady || blocked,
            child: IgnorePointer(
              ignoring: !controller.isReady || blocked,
              child: ExcludeSemantics(
                excluding: !controller.isReady || blocked,
                child: TickerMode(enabled: !blocked, child: widget.child),
              ),
            ),
          ),
        ),
        if (blocked)
          Positioned.fill(
            child: Material(
              color: context.colors.systemBackground,
              child: ConnectionRequiredScreen(
                problem: problem,
                isChecking:
                    controller.isChecking ||
                    controller.state == ConnectivityState.reconnecting,
                networkSettings:
                    widget.networkSettings ??
                    const PlatformNetworkSettingsLauncher(),
                onTryAgain: _retry,
                onRecheck: _retry,
              ),
            ),
          ),
      ],
    );
  }
}
