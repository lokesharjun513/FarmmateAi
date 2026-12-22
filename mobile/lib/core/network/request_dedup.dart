import 'package:flutter/foundation.dart';

/// A utility to deduplicate identical in-flight asynchronous requests.
///
/// Ensures concurrent identical requests return the same [Future],
/// while subsequent calls after completion return new [Future]s.
///
/// A shared [shared] instance is available so that repositories across
/// different providers can deduplicate the same HTTP request
/// (cross-provider dedup). Use [clear] for targeted post-mutation
/// invalidation and [clearAll] to drop every in-flight slot on logout /
/// session teardown.
class RequestDedup {
  final Map<String, Future<dynamic>> _inFlight = {};
  int _generation = 0;

  /// Shared instance used by repositories when cross-provider dedup is
  /// desired. All repositories that do not supply their own dedup use
  /// this instance, so identical requests from different providers share
  /// one HTTP operation.
  static final RequestDedup shared = RequestDedup();

  RequestDedup();

  int get generation => _generation;

  String _slotKey(String key) => '$_generation::$key';

  /// Executes a request, or returns the in-flight [Future] if one exists
  /// for [key] in the current session generation. When [forceRefresh] is
  /// true, any existing in-flight slot is ignored and a fresh request is
  /// started.
  Future<T> execute<T>(
    String key,
    Future<T> Function() request, {
    bool forceRefresh = false,
  }) {
    final generation = _generation;
    final slotKey = _slotKey(key);

    if (!forceRefresh && _inFlight.containsKey(slotKey)) {
      if (kDebugMode) {
        debugPrint('[RequestDedup] Shared in-flight request');
      }
      return _inFlight[slotKey]! as Future<T>;
    }

    final future = request();
    if (generation == _generation) {
      _inFlight[slotKey] = future;
    }

    // Only clear the slot if this future is still the one registered for
    // the key in the same session generation. A newer request or session
    // may have already replaced/cleared it, and an older request completing
    // must never tear down newer in-flight work.
    // Using then() with both onValue and onError (instead of whenComplete)
    // avoids creating an unobserved Future that completes with an error
    // when the original future fails, which would be reported as an
    // unhandled asynchronous gap by the test framework.
    future.then(
      (_) {
        if (generation == _generation && _inFlight[slotKey] == future) {
          _inFlight.remove(slotKey);
        }
      },
      onError: (_) {
        if (generation == _generation && _inFlight[slotKey] == future) {
          _inFlight.remove(slotKey);
        }
      },
    );

    return future;
  }

  /// Remove a specific dedup slot (e.g. after a mutation invalidates the
  /// cached in-flight result). Safe to call when no request is in flight.
  void clear(String key) {
    _inFlight.remove(_slotKey(key));
  }

  /// Drop every in-flight slot on the shared instance and advance its
  /// generation. Call on logout / session teardown so that the next session
  /// never reuses a stale in-flight future from a previous account, and
  /// callbacks from older futures cannot clear newer slots.
  static void clearAll() {
    shared._inFlight.clear();
    shared._generation++;
    if (kDebugMode) debugPrint('[RequestDedup] Cleared all in-flight slots');
  }
}
