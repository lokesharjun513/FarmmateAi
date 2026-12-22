import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

/// ============================================================
/// FARM LOCATION DATA
/// ============================================================
///
/// Location information used by FarmMate farm screens.
///
/// This model is intentionally separate from the weather
/// LocationData model.
class FarmLocationData {
  final double latitude;
  final double longitude;

  final String? state;
  final String? district;
  final String? mandal;
  final String? village;
  final String? pinCode;

  const FarmLocationData({
    required this.latitude,
    required this.longitude,
    this.state,
    this.district,
    this.mandal,
    this.village,
    this.pinCode,
  });

  @override
  String toString() {
    return 'FarmLocationData([REDACTED])';
  }
}

/// ============================================================
/// FARM LOCATION ACCESS
/// ============================================================

enum CoreLocationAccess {
  granted,
  denied,
  deniedForever,
  serviceDisabled,
  unknown,
}

/// ============================================================
/// LOCATION SERVICE
/// ============================================================

class LocationService {
  const LocationService();

  // ============================================================
  // CURRENT GPS LOCATION
  // ============================================================

  Future<FarmLocationData?> getCurrentLocation() async {
    try {
      // --------------------------------------------------------
      // CHECK LOCATION SERVICE
      // --------------------------------------------------------

      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        throw Exception('Location service is disabled. Please turn on GPS.');
      }

      // --------------------------------------------------------
      // CHECK LOCATION PERMISSION
      // --------------------------------------------------------

      var permission = await Geolocator.checkPermission();

      // --------------------------------------------------------
      // REQUEST LOCATION PERMISSION
      // --------------------------------------------------------

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      // --------------------------------------------------------
      // PERMISSION DENIED / PERMANENTLY DENIED
      // --------------------------------------------------------

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        // Return null to indicate that location cannot be accessed,
        // allowing the UI to handle the graceful fallback.
        debugPrint('Location permission denied: $permission');
        return null;
      }

      // --------------------------------------------------------
      // GET CURRENT GPS POSITION
      // --------------------------------------------------------

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          // Bounded GPS wait: the UI must never stay on an infinite
          // loading state. Matches the weather location service.
          timeLimit: Duration(seconds: 15),
        ),
      );

      final latitude = position.latitude;
      final longitude = position.longitude;

      debugPrint('Farmer latitude: [REDACTED]');
      debugPrint('Farmer longitude: [REDACTED]');

      // --------------------------------------------------------
      // REVERSE GEOCODING
      // GPS → ADDRESS
      // --------------------------------------------------------

      String? state;
      String? district;
      String? mandal;
      String? village;

      try {
        final placemarks = await placemarkFromCoordinates(latitude, longitude);

        if (placemarks.isNotEmpty) {
          final place = placemarks.first;

          state = _clean(place.administrativeArea);
          district = _clean(place.subAdministrativeArea);
          mandal = _clean(place.subLocality);
          village = _clean(place.locality);

          village ??= _clean(place.subLocality);
          mandal ??= _clean(place.locality);

          debugPrint('Reverse geocoding result:');
          debugPrint('State: [REDACTED]');
          debugPrint('District: [REDACTED]');
          debugPrint('Mandal: [REDACTED]');
          debugPrint('Village: [REDACTED]');
        }
      } catch (e) {
        debugPrint('Reverse geocoding failed: ${e.runtimeType}');
      }

      // --------------------------------------------------------
      // RETURN FARM LOCATION
      // --------------------------------------------------------

      return FarmLocationData(
        latitude: latitude,
        longitude: longitude,
        state: state,
        district: district,
        mandal: mandal,
        village: village,
      );
    } catch (e) {
      debugPrint('Current location failed: ${e.runtimeType}');

      rethrow;
    }
  }

  // ============================================================
  // ACCESS STATUS
  // ============================================================

  /// Non-prompting permission/service check used after a GPS failure so
  /// the UI can offer retry, settings or manual selection.
  Future<CoreLocationAccess> checkAccess() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();

    if (!serviceEnabled) {
      return CoreLocationAccess.serviceDisabled;
    }

    final permission = await Geolocator.checkPermission();

    switch (permission) {
      case LocationPermission.always:
      case LocationPermission.whileInUse:
        return CoreLocationAccess.granted;
      case LocationPermission.denied:
        return CoreLocationAccess.denied;
      case LocationPermission.deniedForever:
        return CoreLocationAccess.deniedForever;
      case LocationPermission.unableToDetermine:
        return CoreLocationAccess.unknown;
    }
  }

  Future<bool> openAppSettings() {
    return Geolocator.openAppSettings();
  }

  Future<bool> openLocationSettings() {
    return Geolocator.openLocationSettings();
  }

  // ============================================================
  // ADDRESS → LATITUDE / LONGITUDE
  // ============================================================

  Future<FarmLocationData?> getLocationFromAddress({
    required String state,
    required String district,
    required String mandal,
    required String village,
  }) async {
    // ----------------------------------------------------------
    // CLEAN INPUT
    // ----------------------------------------------------------

    final cleanState = state.trim();
    final cleanDistrict = district.trim();
    final cleanMandal = mandal.trim();
    final cleanVillage = village.trim();

    // ----------------------------------------------------------
    // VALIDATE ADDRESS
    // ----------------------------------------------------------

    if (cleanState.isEmpty ||
        cleanDistrict.isEmpty ||
        cleanMandal.isEmpty ||
        cleanVillage.isEmpty) {
      return null;
    }

    // ----------------------------------------------------------
    // COMPLETE ADDRESS
    // ----------------------------------------------------------

    final address = [
      cleanVillage,
      cleanMandal,
      cleanDistrict,
      cleanState,
      'India',
    ].join(', ');

    try {
      // --------------------------------------------------------
      // TRY 1
      // Village + Mandal + District + State + India
      // --------------------------------------------------------

      List<Location> locations = [];

      try {
        locations = await locationFromAddress(address);
      } catch (e) {
        debugPrint('Full address geocoding failed: ${e.runtimeType}');
      }

      // --------------------------------------------------------
      // TRY 2
      // Village + Mandal + District + State
      // --------------------------------------------------------

      if (locations.isEmpty) {
        final address2 = [
          cleanVillage,
          cleanMandal,
          cleanDistrict,
          cleanState,
        ].join(', ');

        try {
          locations = await locationFromAddress(address2);
        } catch (e) {
          debugPrint('Simplified address geocoding failed: ${e.runtimeType}');
        }
      }

      // --------------------------------------------------------
      // TRY 3
      // Mandal + District + State + India
      // --------------------------------------------------------

      if (locations.isEmpty) {
        final address3 = [
          cleanMandal,
          cleanDistrict,
          cleanState,
          'India',
        ].join(', ');

        try {
          locations = await locationFromAddress(address3);
        } catch (e) {
          debugPrint('Mandal address geocoding failed: ${e.runtimeType}');
        }
      }

      // --------------------------------------------------------
      // NO RESULT
      // --------------------------------------------------------

      if (locations.isEmpty) {
        debugPrint('No coordinates found for address.');

        return null;
      }

      // --------------------------------------------------------
      // FIRST RESULT
      // --------------------------------------------------------

      final location = locations.first;

      final latitude = location.latitude;
      final longitude = location.longitude;

      debugPrint('Address resolved successfully.');
      debugPrint('Latitude: [REDACTED]');
      debugPrint('Longitude: [REDACTED]');

      // --------------------------------------------------------
      // RETURN LOCATION
      // --------------------------------------------------------

      return FarmLocationData(
        latitude: latitude,
        longitude: longitude,
        state: cleanState,
        district: cleanDistrict,
        mandal: cleanMandal,
        village: cleanVillage,
      );
    } catch (e) {
      debugPrint('Address geocoding failed: ${e.runtimeType}');

      return null;
    }
  }

  // ============================================================
  // STRING CLEANER
  // ============================================================

  String? _clean(String? value) {
    final result = value?.trim();

    return result?.isEmpty == true ? null : result;
  }
}
