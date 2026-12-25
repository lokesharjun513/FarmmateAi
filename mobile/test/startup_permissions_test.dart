import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mobile/core/startup_permissions.dart';
import 'package:mobile/shared/widgets/farm_mate_brand_tile.dart';
import 'package:permission_handler/permission_handler.dart';

class _Permissions extends StartupPermissions {
  final decisions = <String>{};
  final events = <String>[];
  final result = Completer<LocationPermission>();
  LocationPermission gps = LocationPermission.denied;
  PermissionStatus alerts = PermissionStatus.denied;
  bool enabled = true;

  @override
  Future<bool> seen(String key) async => decisions.contains(key);
  @override
  Future<void> remember(String key) async => decisions.add(key);
  @override
  Future<LocationPermission> location() async => gps;
  @override
  Future<LocationPermission> requestLocation() {
    events.add('location');
    return result.future;
  }

  @override
  Future<bool> servicesEnabled() async => enabled;
  @override
  Future<PermissionStatus> notifications() async => alerts;
  @override
  Future<PermissionStatus> requestNotifications() async {
    events.add('notifications');
    return alerts;
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('explain, await location, then notify once ($brightness)', (
      tester,
    ) async {
      final permissions = _Permissions();
      final ready = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          builder: (_, child) => StartupPermissionGate(
            permissions: permissions,
            ready: ready,
            child: child!,
          ),
          home: const Scaffold(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FarmMateBrandTile), findsOneWidget);
      expect(find.textContaining('Approximate location'), findsOneWidget);
      expect(permissions.events, isEmpty);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(permissions.events, ['location']);
      expect(ready.isCompleted, isFalse);
      permissions.result.complete(LocationPermission.denied);
      await tester.pumpAndSettle();
      expect(ready.isCompleted, isTrue);
      await permissions.run((_) => fail('Repeated permission prompt'));
      expect(permissions.events, ['location', 'notifications']);
    });
  }

  test('skip location, still request notifications', () async {
    final permissions = _Permissions();
    await permissions.run((_) async => false);
    expect(permissions.events, ['notifications']);
  });

  test('grants do not prompt; disabled services offer settings', () async {
    final permissions = _Permissions()
      ..gps = LocationPermission.whileInUse
      ..alerts = PermissionStatus.granted
      ..enabled = false;
    await permissions.run((notice) async {
      permissions.events.add(notice.name);
      return false;
    });
    expect(permissions.events, ['services']);
  });

  test('permanent denial offers settings without retrying', () async {
    final permissions = _Permissions()
      ..gps = LocationPermission.deniedForever
      ..alerts = PermissionStatus.permanentlyDenied;
    final notices = <PermissionNotice>[];
    await permissions.run((notice) async {
      notices.add(notice);
      return false;
    });
    expect(notices, [
      PermissionNotice.locationSettings,
      PermissionNotice.notifications,
    ]);
    expect(permissions.events, isEmpty);
  });
}
