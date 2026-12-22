import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/location/location_service.dart' as core_location;

/// ============================================================
/// LOCATION DATA
/// ============================================================

class LocationData {
  final double latitude;
  final double longitude;

  final String locationName;

  final String? state;
  final String? district;
  final String? mandal;
  final String? village;

  const LocationData({
    required this.latitude,
    required this.longitude,
    required this.locationName,
    this.state,
    this.district,
    this.mandal,
    this.village,
  });

  @override
  String toString() {
    return 'LocationData([REDACTED])';
  }
}

/// Converts a weather [LocationData] to the farm-specific
/// [core_location.FarmLocationData] used by farm screens.
extension LocationDataToFarmLocationData on LocationData {
  core_location.FarmLocationData toFarmLocationData() {
    return core_location.FarmLocationData(
      latitude: latitude,
      longitude: longitude,
      state: state,
      district: district,
      mandal: mandal,
      village: village,
    );
  }
}

/// ============================================================
/// DEVICE LOCATION ACCESS
/// ============================================================
///
/// Outcome of the permission/service check, used by screens that need
/// to decide between "ask again", "open settings" and "continue
/// without location". It never carries coordinates.
enum DeviceLocationAccess {
  granted,
  denied,
  deniedForever,
  serviceDisabled,
  unknown,
}

/// ============================================================
/// WEATHER LOCATION SERVICE
/// ============================================================

class LocationService {
  const LocationService();

  // ============================================================
  // GET CURRENT LOCATION
  // ============================================================

  Future<LocationData?> getCurrentLocation() async {
    // ----------------------------------------------------------
    // Check GPS service
    // ----------------------------------------------------------

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      throw Exception('Please turn on GPS/location services and try again.');
    }

    // ----------------------------------------------------------
    // Check permission
    // ----------------------------------------------------------

    var permission = await Geolocator.checkPermission();

    // ----------------------------------------------------------
    // Request permission
    // ----------------------------------------------------------

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    // ----------------------------------------------------------
    // Permission denied / Permanently denied
    // ----------------------------------------------------------

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      debugPrint('Location permission denied: $permission');
      return null;
    }

    // ----------------------------------------------------------
    // Get GPS position with timeout
    // ----------------------------------------------------------

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 15),
      ),
    );

    // ----------------------------------------------------------
    // Reverse geocode
    // ----------------------------------------------------------

    return await _reverseGeocode(
      latitude: position.latitude,
      longitude: position.longitude,
    );
  }

  // ============================================================
  // ACCESS STATUS
  // ============================================================

  /// Checks the current permission/service state without prompting.
  ///
  /// Used after [getCurrentLocation] fails so the UI can offer the
  /// correct action: retry, open settings, or continue without
  /// location. It never triggers a permission dialog.
  Future<DeviceLocationAccess> checkAccess() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      return DeviceLocationAccess.serviceDisabled;
    }

    final permission = await Geolocator.checkPermission();

    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return DeviceLocationAccess.granted;
      case LocationPermission.denied:
        return DeviceLocationAccess.denied;
      case LocationPermission.deniedForever:
        return DeviceLocationAccess.deniedForever;
      case LocationPermission.unableToDetermine:
        return DeviceLocationAccess.unknown;
    }
  }

  /// Opens the application settings page (permission is denied
  /// permanently, so re-requesting would be a no-op).
  Future<bool> openAppSettings() {
    return Geolocator.openAppSettings();
  }

  /// Opens the system location-services settings page.
  Future<bool> openLocationSettings() {
    return Geolocator.openLocationSettings();
  }

  // ============================================================
  // ADDRESS → LOCATION
  // ============================================================

  Future<LocationData?> getLocationFromAddress({
    required String state,
    required String district,
    required String mandal,
    required String village,
  }) async {
    final addressParts = <String>[
      village.trim(),
      mandal.trim(),
      district.trim(),
      state.trim(),
      'India',
    ].where((value) => value.isNotEmpty).toList();

    if (addressParts.isEmpty) {
      return null;
    }

    final address = addressParts.join(', ');

    try {
      final locations = await locationFromAddress(address);

      if (locations.isEmpty) {
        return null;
      }

      final location = locations.first;

      return LocationData(
        latitude: location.latitude,
        longitude: location.longitude,
        locationName: address,
        state: _clean(state),
        district: _clean(district),
        mandal: _clean(mandal),
        village: _clean(village),
      );
    } catch (e) {
      return null;
    }
  }

  // ============================================================
  // REVERSE GEOCODING
  // GPS → ADDRESS
  // ============================================================

  Future<LocationData> _reverseGeocode({
    required double latitude,
    required double longitude,
  }) async {
    String? state;
    String? district;
    String? mandal;
    String? village;
    String locationName = 'Current Location';

    try {
      final placemarks = await placemarkFromCoordinates(latitude, longitude);

      if (placemarks.isNotEmpty) {
        final place = placemarks.first;

        state = _clean(place.administrativeArea);
        district = _clean(place.subAdministrativeArea);
        mandal = _firstAvailable([
          place.subLocality,
          place.locality,
          place.subAdministrativeArea,
        ]);
        village = _firstAvailable([
          place.thoroughfare,
          place.subLocality,
          place.locality,
        ]);

        final parts = <String?>[
          _clean(place.name),
          village,
          district,
          state,
        ].whereType<String>().toList();

        if (parts.isNotEmpty) {
          locationName = parts.join(', ');
        }
      }
    } catch (e) {
      debugPrint('Reverse geocoding failed: ${e.runtimeType}');
    }

    return LocationData(
      latitude: latitude,
      longitude: longitude,
      locationName: locationName,
      state: state,
      district: district,
      mandal: mandal,
      village: village,
    );
  }

  // ============================================================
  // CLEAN STRING
  // ============================================================

  String? _clean(String? value) {
    if (value == null) {
      return null;
    }

    final result = value.trim();

    if (result.isEmpty) {
      return null;
    }

    return result;
  }

  // ============================================================
  // FIRST AVAILABLE VALUE
  // ============================================================

  String? _firstAvailable(List<String?> values) {
    for (final value in values) {
      final cleaned = _clean(value);

      if (cleaned != null) {
        return cleaned;
      }
    }

    return null;
  }
}
