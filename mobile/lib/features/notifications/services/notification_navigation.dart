import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'push_message.dart';

/// Where a notification tap should land.
enum NotificationDestinationKind {
  activity,
  farm,
  tasks,
  notifications,
  askFm,
  dashboard,
}

class NotificationDestination {
  const NotificationDestination(this.route, this.kind);

  final String route;
  final NotificationDestinationKind kind;

  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static const Set<String> _staticRoutes = {
    '/dashboard',
    '/tasks',
    '/notifications',
    '/ask-fm',
  };

  static String? _id(Object? value) {
    final text = value?.toString().trim() ?? '';

    return _uuid.hasMatch(text) ? text : null;
  }

  static String? _category(Map<String, String> data) {
    final value = (data['category'] ?? '').trim().toLowerCase();

    return value.isEmpty ? null : value;
  }

  /// Resolve a server push payload. Only validated ids and a fixed set of
  /// routes are ever used to build a location.
  static NotificationDestination? fromPush(PushMessage message) {
    final data = message.data;
    final activityId = _id(data['activity_id']);
    final farmId = _id(data['farm_id']);
    final category = _category(data);
    final type = message.type;

    if (activityId != null) {
      return NotificationDestination(
        '/activity/$activityId',
        NotificationDestinationKind.activity,
      );
    }

    if (category != null) {
      if (category.startsWith('weather_alert') ||
          category.startsWith('harvest_reminder') ||
          category.startsWith('stage_alert')) {
        if (farmId != null) {
          return NotificationDestination(
            '/farm/$farmId',
            NotificationDestinationKind.farm,
          );
        }
      }

      if (category.startsWith('daily_ai_advisory')) {
        return const NotificationDestination(
          '/ask-fm',
          NotificationDestinationKind.askFm,
        );
      }

      if (category.startsWith('daily_activity_summary') ||
          category.startsWith('evening_activity_summary')) {
        return const NotificationDestination(
          '/tasks',
          NotificationDestinationKind.tasks,
        );
      }
    }

    if (type == 'WEATHER') {
      if (farmId != null) {
        return NotificationDestination(
          '/farm/$farmId',
          NotificationDestinationKind.farm,
        );
      }

      return const NotificationDestination(
        '/dashboard',
        NotificationDestinationKind.dashboard,
      );
    }

    if (type == 'AI_ADVISOR') {
      return const NotificationDestination(
        '/ask-fm',
        NotificationDestinationKind.askFm,
      );
    }

    if (farmId != null) {
      return NotificationDestination(
        '/farm/$farmId',
        NotificationDestinationKind.farm,
      );
    }

    return _fromRoute(message.requestedRoute) ??
        const NotificationDestination(
          '/notifications',
          NotificationDestinationKind.notifications,
        );
  }

  /// Resolve the payload stored with an on-device reminder.
  ///
  /// Legacy payloads are a bare activity id; new payloads may be a JSON
  /// object with explicit ids. Anything else is ignored.
  static NotificationDestination? fromLocalPayload(String? payload) {
    final raw = payload?.trim() ?? '';

    if (raw.isEmpty) {
      return null;
    }

    final directId = _id(raw);
    if (directId != null) {
      return NotificationDestination(
        '/activity/$directId',
        NotificationDestinationKind.activity,
      );
    }

    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final data = <String, String>{
            for (final entry in decoded.entries)
              if (entry.value != null)
                entry.key.toString(): entry.value.toString(),
          };

          return _fromActivityData(data) ??
              _fromRoute(data['route']?.toString());
        }
      } on FormatException {
        return null;
      }
    }

    return _fromRoute(raw);
  }

  static NotificationDestination? _fromActivityData(Map<String, String> data) {
    final activityId = _id(data['activity_id'] ?? data['activityId']);

    if (activityId == null) {
      return null;
    }

    return NotificationDestination(
      '/activity/$activityId',
      NotificationDestinationKind.activity,
    );
  }

  static NotificationDestination? _fromRoute(String? route) {
    final value = route?.trim() ?? '';

    if (value.isEmpty) {
      return null;
    }

    if (_staticRoutes.contains(value)) {
      return NotificationDestination(value, switch (value) {
        '/ask-fm' => NotificationDestinationKind.askFm,
        '/tasks' => NotificationDestinationKind.tasks,
        '/notifications' => NotificationDestinationKind.notifications,
        _ => NotificationDestinationKind.dashboard,
      });
    }

    final activity = RegExp(r'^/activity/([^/?#]+)$').firstMatch(value);
    if (activity != null) {
      final id = _id(activity.group(1));
      if (id != null) {
        return NotificationDestination(
          '/activity/$id',
          NotificationDestinationKind.activity,
        );
      }
    }

    final farm = RegExp(r'^/farm/([^/?#]+)$').firstMatch(value);
    if (farm != null) {
      final id = _id(farm.group(1));
      if (id != null) {
        return NotificationDestination(
          '/farm/$id',
          NotificationDestinationKind.farm,
        );
      }
    }

    return null;
  }
}

/// Backwards-compatible helper used by older call sites/tests.
class NotificationNavigation {
  NotificationNavigation._();

  static String? resolveRoute(
    PushMessage message, {
    required bool isAuthenticated,
  }) {
    if (!isAuthenticated) {
      return null;
    }

    return NotificationDestination.fromPush(message)?.route;
  }
}

/// Minimal navigation surface so the controller can be tested without a
/// real router.
abstract interface class NotificationRouteNavigator {
  void go(String location);
}

class NotificationAuthSnapshot {
  const NotificationAuthSnapshot({
    required this.isAuthenticated,
    required this.hasFarmerProfile,
    required this.isRestoring,
    this.accountId,
  });

  final bool isAuthenticated;
  final bool hasFarmerProfile;
  final bool isRestoring;
  final String? accountId;
}

/// Routes a notification tap once authentication and router restoration
/// are ready, and never across account boundaries.
class NotificationNavigationController {
  NotificationNavigationController({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const Duration duplicateWindow = Duration(seconds: 5);

  final DateTime Function() _clock;

  NotificationRouteNavigator? _navigator;
  Listenable? _authListenable;
  NotificationAuthSnapshot Function()? _authSnapshot;
  Future<void> _restoration = Future<void>.value();

  NotificationDestination? _pending;
  String? _pendingAccountId;

  String? _lastHandledKey;
  DateTime? _lastHandledAt;

  bool _flushing = false;

  void attach({
    required NotificationRouteNavigator navigator,
    required Listenable authListenable,
    required NotificationAuthSnapshot Function() authSnapshot,
    required Future<void> restoration,
  }) {
    _navigator = navigator;
    _restoration = restoration;
    _authSnapshot = authSnapshot;

    if (!identical(_authListenable, authListenable)) {
      _authListenable?.removeListener(_onAuthChanged);
      _authListenable = authListenable;
      authListenable.addListener(_onAuthChanged);
    }
  }

  Future<void> handlePush(PushMessage message) {
    final key =
        'push:${message.messageId ?? message.data['notification_id'] ?? message.data}';

    return _handle(NotificationDestination.fromPush(message), key);
  }

  Future<void> handleLocalPayload(String? payload) {
    return _handle(
      NotificationDestination.fromLocalPayload(payload),
      'local:${payload ?? ''}',
    );
  }

  Future<void> _handle(NotificationDestination? destination, String key) {
    if (destination == null) {
      return Future<void>.value();
    }

    final now = _clock();
    if (key == _lastHandledKey &&
        _lastHandledAt != null &&
        now.difference(_lastHandledAt!) < duplicateWindow) {
      return Future<void>.value();
    }

    _lastHandledKey = key;
    _lastHandledAt = now;

    final auth = _authSnapshot?.call();

    // Definitively logged out: do not queue a destination that could belong
    // to another account. The user simply signs in normally.
    if (auth == null || (!auth.isAuthenticated && !auth.isRestoring)) {
      return Future<void>.value();
    }

    _pending = destination;
    _pendingAccountId = auth.isAuthenticated ? auth.accountId : null;

    return _flush();
  }

  Future<void> _flush() async {
    if (_flushing) {
      return;
    }

    _flushing = true;

    try {
      final destination = _pending;
      if (destination == null) {
        return;
      }

      await _restoration;

      final auth = _authSnapshot?.call();

      if (auth == null || auth.isRestoring) {
        // The auth listener flushes when restoration finishes.
        return;
      }

      if (!auth.isAuthenticated || !auth.hasFarmerProfile) {
        _pending = null;
        return;
      }

      if (_pendingAccountId != null && auth.accountId != _pendingAccountId) {
        _pending = null;
        return;
      }

      _pending = null;
      _navigator?.go(destination.route);
    } finally {
      _flushing = false;
    }
  }

  void _onAuthChanged() {
    final auth = _authSnapshot?.call();

    if (auth != null && !auth.isAuthenticated && !auth.isRestoring) {
      _pending = null;
    }

    unawaited(_flush());
  }

  void dispose() {
    _authListenable?.removeListener(_onAuthChanged);
    _authListenable = null;
    _navigator = null;
  }
}
