import 'package:flutter/foundation.dart';

import 'data/models/weather_model.dart';

/// How the weather detail location was identified.
enum WeatherDetailSource {
  /// The device GPS location.
  device,

  /// A saved farm's coordinates.
  farm,
}

/// Navigation context passed when opening the weather detail screen
/// from a specific carousel card. When provided the detail screen
/// loads weather for exactly this location instead of using the
/// provider's default priority chain.
///
/// Optional [onWeatherUpdated] is called when a manual refresh
/// completes, so the originating carousel card / dashboard can
/// update its cached weather for the same coordinates.
@immutable
class WeatherDetailContext {
  final double? latitude;
  final double? longitude;
  final String label;
  final WeatherDetailSource source;

  /// Actual farm name (farm navigation). Null for the device/GPS
  /// context — GPS shows its resolved location name instead.
  final String? farmName;

  final void Function(CurrentWeatherModel weather)? onWeatherUpdated;

  bool get hasValidCoordinates =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite &&
      latitude! >= -90 &&
      latitude! <= 90 &&
      longitude! >= -180 &&
      longitude! <= 180;

  const WeatherDetailContext({
    required this.latitude,
    required this.longitude,
    required this.label,
    required this.source,
    this.farmName,
    this.onWeatherUpdated,
  });
}
