import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool _meteoconsLicenseRegistered = false;

/// Registers the bundled Meteocons Fill MIT license with Flutter's
/// [LicenseRegistry] so it appears in the standard license page.
void registerMeteoconsLicense() {
  if (_meteoconsLicenseRegistered) return;
  _meteoconsLicenseRegistered = true;

  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString(
      'assets/weather/meteocons/LICENSE',
    );
    yield LicenseEntryWithLineBreaks(const ['Meteocons'], license);
  });
}
