import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app/localization/app_localizations.dart';
import '../shared/widgets/farm_mate_brand_tile.dart';

enum PermissionNotice { location, locationSettings, services, notifications }

/// Device preferences, independent of login/logout and of the current user.
class StartupPermissions {
  const StartupPermissions();

  static const _storage = FlutterSecureStorage();
  Future<bool> seen(String key) async => await _storage.read(key: key) == '1';
  Future<void> remember(String key) => _storage.write(key: key, value: '1');
  Future<LocationPermission> location() => Geolocator.checkPermission();
  Future<LocationPermission> requestLocation() =>
      Geolocator.requestPermission();
  Future<bool> servicesEnabled() => Geolocator.isLocationServiceEnabled();
  Future<PermissionStatus> notifications() => Permission.notification.status;
  Future<PermissionStatus> requestNotifications() =>
      Permission.notification.request();

  Future<void> run(Future<bool> Function(PermissionNotice) explain) async {
    // Save each decision independently so an interrupted launch can finish
    // notification setup without repeating the location dialog.
    const gps = 'startup.foregroundLocation';
    const alerts = 'startup.notifications';
    try {
      if (!await seen(gps)) {
        var status = await location();
        if (status == LocationPermission.denied &&
            await explain(PermissionNotice.location)) {
          status = await requestLocation();
        }
        await remember(gps);
        if (status == LocationPermission.deniedForever) {
          await explain(PermissionNotice.locationSettings);
          status = await location();
        }
        if ((status == LocationPermission.whileInUse ||
                status == LocationPermission.always) &&
            !await servicesEnabled()) {
          await explain(PermissionNotice.services);
        }
      }
    } catch (error) {
      debugPrint('Location setup unavailable: ${error.runtimeType}');
    }
    try {
      if (!await seen(alerts)) {
        var status = await notifications();
        if (status.isDenied) status = await requestNotifications();
        await remember(alerts);
        if (status.isPermanentlyDenied) {
          await explain(PermissionNotice.notifications);
        }
      }
    } catch (error) {
      debugPrint('Notification setup unavailable: ${error.runtimeType}');
    }
  }
}

/// Keep the splash and router mounted during startup. Route restoration waits
/// for this sequence, including a round trip to Android Settings.
class StartupPermissionGate extends StatefulWidget {
  const StartupPermissionGate({
    super.key,
    required this.child,
    required this.ready,
    this.welcomeReady,
    this.permissions = const StartupPermissions(),
  });

  final Widget child;
  final Completer<void> ready;
  final Future<void>? welcomeReady;
  final StartupPermissions permissions;

  @override
  State<StartupPermissionGate> createState() => _StartupPermissionGateState();
}

class _StartupPermissionGateState extends State<StartupPermissionGate> {
  PermissionNotice? _notice;
  Completer<bool>? _choice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || widget.ready.isCompleted) return;
      try {
        await widget.welcomeReady;
        if (!mounted) return;
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          await widget.permissions.run(_explain);
        }
      } finally {
        if (!widget.ready.isCompleted) widget.ready.complete();
      }
    });
  }

  Future<bool> _explain(PermissionNotice notice) async {
    if (!mounted) return false;
    final choice = Completer<bool>();
    setState(() {
      _notice = notice;
      _choice = choice;
    });
    final accepted = await choice.future;
    if (!mounted) return false;
    setState(() => _notice = null);
    if (!accepted || notice == PermissionNotice.location) return accepted;

    final returned = Completer<void>();
    final listener = AppLifecycleListener(
      onResume: () {
        if (!returned.isCompleted) returned.complete();
      },
    );
    try {
      final opened = notice == PermissionNotice.services
          ? await Geolocator.openLocationSettings()
          : await Geolocator.openAppSettings();
      if (opened) await returned.future;
      return opened;
    } finally {
      listener.dispose();
    }
  }

  void _answer(bool accept) {
    if (_choice?.isCompleted == false) _choice!.complete(accept);
  }

  @override
  void dispose() {
    _answer(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    final l10n = context.l10n;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (notice != null) ...[
          const ModalBarrier(dismissible: false, color: Colors.black54),
          PopScope(
            canPop: true,
            onPopInvokedWithResult: (didPop, _) {
              // Android back dismisses the dialog; also resolve the pending
              // choice so the ModalBarrier cannot linger over the app.
              if (didPop) _answer(false);
            },
            child: AlertDialog(
              scrollable: true,
              icon: const Center(child: FarmMateBrandTile()),
              title: Text(
                l10n.t(switch (notice) {
                  PermissionNotice.location => 'onboardingLocationTitle',
                  PermissionNotice.notifications => 'notifications',
                  _ => 'onboardingLocationUnavailable',
                }),
              ),
              content: Text(
                l10n.t(switch (notice) {
                  PermissionNotice.location => 'startupLocation',
                  PermissionNotice.locationSettings =>
                    'onboardingLocationDeniedForever',
                  PermissionNotice.services => 'onboardingLocationServiceOff',
                  PermissionNotice.notifications => 'startupNotificationsOff',
                }),
              ),
              actions: [
                TextButton(
                  onPressed: () => _answer(false),
                  child: Text(l10n.t('startupSkip')),
                ),
                FilledButton(
                  onPressed: () => _answer(true),
                  child: Text(
                    l10n.t(
                      notice == PermissionNotice.location
                          ? 'onboardingContinue'
                          : 'onboardingOpenSettings',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
