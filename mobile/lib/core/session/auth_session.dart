import 'package:flutter/foundation.dart';

import '../network/request_dedup.dart';

/// Monotonic generation for the authenticated account/session.
///
/// Every logout, failed session restore, or successful new login invalidates
/// the current generation. Providers capture the generation before starting
/// async work and discard any result/error that belongs to an older one.
class AuthSession extends ChangeNotifier {
  AuthSession._();

  static final AuthSession instance = AuthSession._();

  int _generation = 0;

  int get generation => _generation;

  bool isCurrent(int generation) => generation == _generation;

  static int get currentGeneration => instance._generation;

  static bool isCurrentGeneration(int generation) =>
      instance._generation == generation;

  /// Start a new session generation, drop shared in-flight requests, and
  /// notify session-scoped providers so they clear account-owned state.
  void invalidate() {
    _generation++;
    RequestDedup.clearAll();
    notifyListeners();
  }

  static void reset() {
    instance.invalidate();
  }
}
