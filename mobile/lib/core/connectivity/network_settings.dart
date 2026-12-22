import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Opens the platform's network settings.
///
/// Android: the system internet/Wi-Fi panel through a small method channel.
/// iOS: there is no supported public API to open Wi-Fi settings, so the UI
/// falls back to localized guidance in the app settings (never a private
/// URL scheme).
abstract class NetworkSettingsLauncher {
  Future<bool> open();
}

class PlatformNetworkSettingsLauncher implements NetworkSettingsLauncher {
  const PlatformNetworkSettingsLauncher();

  static const MethodChannel channel = MethodChannel(
    'farmmate/network_settings',
  );

  @override
  Future<bool> open() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }

    try {
      return await channel.invokeMethod<bool>('openInternetSettings') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
