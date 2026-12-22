import 'package:flutter/foundation.dart';

import 'auth_session.dart';

/// Mixin for ChangeNotifier state holders that must discard stale async work
/// and clear account-owned state whenever [AuthSession] changes.
mixin SessionScopedChangeNotifier on ChangeNotifier {
  bool _sessionDisposed = false;
  bool _sessionScopeInitialized = false;

  void initSessionScope() {
    if (_sessionScopeInitialized) return;
    _sessionScopeInitialized = true;
    AuthSession.instance.addListener(_handleSessionInvalidated);
  }

  bool isSessionActive(int generation) {
    return !_sessionDisposed && AuthSession.isCurrentGeneration(generation);
  }

  void _handleSessionInvalidated() {
    if (_sessionDisposed) return;
    resetForSessionChange();
    if (!_sessionDisposed) {
      notifyListeners();
    }
  }

  /// Subclasses must clear all account-owned state and bump any local request
  /// identifiers so superseded completions cannot touch the new session.
  @protected
  void resetForSessionChange();

  @override
  void dispose() {
    _sessionDisposed = true;
    if (_sessionScopeInitialized) {
      AuthSession.instance.removeListener(_handleSessionInvalidated);
    }
    super.dispose();
  }
}
