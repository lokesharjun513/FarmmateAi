import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/notifications/services/notification_navigation.dart';
import 'package:mobile/features/notifications/services/push_message.dart';

const _activityId = '11111111-1111-4111-8111-111111111111';
const _farmId = '22222222-2222-4222-8222-222222222222';

class _RecordingNavigator implements NotificationRouteNavigator {
  final List<String> routes = [];

  @override
  void go(String location) => routes.add(location);
}

class _FakeAuth extends ChangeNotifier {
  bool isAuthenticated = false;
  bool hasFarmerProfile = true;
  bool isRestoring = false;
  String? accountId;

  NotificationAuthSnapshot snapshot() => NotificationAuthSnapshot(
    isAuthenticated: isAuthenticated,
    hasFarmerProfile: hasFarmerProfile,
    isRestoring: isRestoring,
    accountId: accountId,
  );

  void update({
    bool? authenticated,
    bool? restoring,
    bool? profile,
    String? account,
  }) {
    if (authenticated != null) isAuthenticated = authenticated;
    if (restoring != null) isRestoring = restoring;
    if (profile != null) hasFarmerProfile = profile;
    if (account != null) accountId = account;
    notifyListeners();
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('NotificationDestination', () {
    test('local activity payload resolves to activity details', () {
      final destination = NotificationDestination.fromLocalPayload(_activityId);

      expect(destination?.route, '/activity/$_activityId');
      expect(destination?.kind, NotificationDestinationKind.activity);
    });

    test('local JSON payload resolves validated ids', () {
      final destination = NotificationDestination.fromLocalPayload(
        '{"activity_id":"$_activityId"}',
      );

      expect(destination?.route, '/activity/$_activityId');
    });

    test('legacy resolveRoute keeps auth gating', () {
      const message = PushMessage(
        title: 'Advisor',
        body: 'Body',
        data: {'route': '/ask-fm'},
      );

      expect(
        NotificationNavigation.resolveRoute(message, isAuthenticated: false),
        isNull,
      );
      expect(
        NotificationNavigation.resolveRoute(message, isAuthenticated: true),
        '/ask-fm',
      );
    });

    test('push categories map to existing destinations', () {
      PushMessage message(Map<String, String> data) =>
          PushMessage(title: 't', body: 'b', data: data);

      expect(
        NotificationDestination.fromPush(
          message({
            'activity_id': _activityId,
            'category': 'activity_reminder',
          }),
        )?.route,
        '/activity/$_activityId',
      );
      expect(
        NotificationDestination.fromPush(
          message({'farm_id': _farmId, 'category': 'weather_alert'}),
        )?.route,
        '/farm/$_farmId',
      );
      expect(
        NotificationDestination.fromPush(
          message({'category': 'daily_activity_summary'}),
        )?.route,
        '/tasks',
      );
      expect(
        NotificationDestination.fromPush(
          message({'notification_type': 'AI_ADVISOR'}),
        )?.route,
        '/ask-fm',
      );
      expect(
        NotificationDestination.fromPush(
          message({'notification_type': 'SYSTEM'}),
        )?.route,
        '/notifications',
      );
    });

    test('arbitrary route payloads are never used directly', () {
      final destination = NotificationDestination.fromPush(
        const PushMessage(title: 't', body: 'b', data: {'route': '/admin'}),
      );

      expect(destination?.route, '/notifications');
    });

    test('invalid ids and empty payloads are ignored', () {
      expect(NotificationDestination.fromLocalPayload(null), isNull);
      expect(NotificationDestination.fromLocalPayload('   '), isNull);
      expect(NotificationDestination.fromLocalPayload('../dashboard'), isNull);
      expect(
        NotificationDestination.fromPush(
          const PushMessage(
            title: 't',
            body: 'b',
            data: {'activity_id': 'not-a-uuid'},
          ),
        )?.route,
        '/notifications',
      );
    });
  });

  group('NotificationNavigationController', () {
    late _RecordingNavigator navigator;
    late _FakeAuth auth;
    late NotificationNavigationController controller;

    void attach({Future<void>? restoration}) {
      controller = NotificationNavigationController(
        clock: () => DateTime(2026, 12, 21, 12),
      );
      controller.attach(
        navigator: navigator,
        authListenable: auth,
        authSnapshot: auth.snapshot,
        restoration: restoration ?? Future<void>.value(),
      );
    }

    setUp(() {
      navigator = _RecordingNavigator();
      auth = _FakeAuth();
    });

    tearDown(() => controller.dispose());

    test('navigates immediately when authenticated', () async {
      auth.isAuthenticated = true;
      auth.accountId = 'account-a';
      attach();

      await controller.handleLocalPayload(_activityId);

      expect(navigator.routes, ['/activity/$_activityId']);
    });

    test('push tap resolves through the same controller', () async {
      auth.isAuthenticated = true;
      auth.accountId = 'account-a';
      attach();

      await controller.handlePush(
        const PushMessage(
          title: 'Weather',
          body: 'Rain expected',
          data: {'farm_id': _farmId, 'category': 'weather_alert'},
          messageId: 'message-1',
        ),
      );

      expect(navigator.routes, ['/farm/$_farmId']);
    });

    test('does not queue for a definitively logged-out user', () async {
      attach();

      await controller.handleLocalPayload(_activityId);
      auth.update(authenticated: true, account: 'account-a');
      await _settle();

      expect(navigator.routes, isEmpty);
    });

    test('waits for authentication restoration then navigates', () async {
      auth.isRestoring = true;
      attach();

      await controller.handleLocalPayload(_activityId);
      expect(navigator.routes, isEmpty);

      auth.update(authenticated: true, restoring: false, account: 'account-a');
      await _settle();

      expect(navigator.routes, ['/activity/$_activityId']);
    });

    test('waits for router restoration', () async {
      auth.isAuthenticated = true;
      auth.accountId = 'account-a';
      final restoration = Completer<void>();
      attach(restoration: restoration.future);

      unawaited(controller.handleLocalPayload(_activityId));
      await _settle();
      expect(navigator.routes, isEmpty);

      restoration.complete();
      await _settle();

      expect(navigator.routes, ['/activity/$_activityId']);
    });

    test('drops a pending destination when the account changes', () async {
      auth.isAuthenticated = true;
      auth.accountId = 'account-a';
      final restoration = Completer<void>();
      attach(restoration: restoration.future);

      unawaited(controller.handleLocalPayload(_activityId));
      await _settle();
      expect(navigator.routes, isEmpty);

      auth.update(account: 'account-b');
      restoration.complete();
      await _settle();

      expect(navigator.routes, isEmpty);
    });

    test('duplicate tap callbacks are suppressed', () async {
      auth.isAuthenticated = true;
      auth.accountId = 'account-a';
      attach();

      await controller.handleLocalPayload(_activityId);
      await controller.handleLocalPayload(_activityId);

      expect(navigator.routes, ['/activity/$_activityId']);
    });
  });
}
