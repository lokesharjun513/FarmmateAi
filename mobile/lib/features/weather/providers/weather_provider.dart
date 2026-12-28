import 'package:flutter/foundation.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../../weather/data/models/weather_model.dart';
import '../../weather/data/models/weather_repository.dart';
import '../location_service.dart';

/// Where the weather coordinates came from.
enum WeatherSource {
  /// The selected farm's saved coordinates.
  farm,

  /// The device's current GPS position.
  device,

  /// A location the user picked manually (map picker).
  manual,
}

extension WeatherSourceLabel on WeatherSource {
  String get label {
    switch (this) {
      case WeatherSource.farm:
        return 'Farm weather';
      case WeatherSource.device:
        return 'Current location weather';
      case WeatherSource.manual:
        return 'Selected location weather';
    }
  }
}

/// Coordinates + label for a farm (or manual) weather target.
class WeatherFarmLocation {
  final double? latitude;
  final double? longitude;
  final String label;

  const WeatherFarmLocation({
    this.latitude,
    this.longitude,
    required this.label,
  });

  bool get hasValidCoordinates =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite &&
      latitude! >= -90 &&
      latitude! <= 90 &&
      longitude! >= -180 &&
      longitude! <= 180;
}

class WeatherProvider extends ChangeNotifier with SessionScopedChangeNotifier {
  final WeatherRepository _weatherRepository;
  final LocationService _locationService;
  final Future<WeatherFarmLocation?> Function()? _farmLocationResolver;

  CurrentWeatherModel? _weather;
  WeatherSource? _source;

  bool _isLoading = false;
  String? _errorMessage;

  /// Monotonic request id. Only the latest request may commit its
  /// result; older responses (e.g. from a previously selected farm)
  /// are discarded.
  int _requestId = 0;

  /// Set when [loadCurrentWeather] is called while a fetch is already
  /// in flight; the next completed fetch starts a fresh one.
  bool _pendingReload = false;

  WeatherFarmLocation? _manualLocation;

  WeatherProvider({
    WeatherRepository? weatherRepository,
    LocationService? locationService,
    this._farmLocationResolver,
  }) : _weatherRepository = weatherRepository ?? WeatherRepository(),
       _locationService = locationService ?? const LocationService() {
    initSessionScope();
  }

  CurrentWeatherModel? get weather => _weather;

  WeatherSource? get source => _source;

  bool get isLoading => _isLoading;

  String? get errorMessage => _errorMessage;

  bool get hasWeather => _weather != null;

  String get sourceLabel => _source?.label ?? '';

  bool get isFarmWeather => _source == WeatherSource.farm;

  /// Loads weather using the priority:
  ///
  /// 1. Selected farm's saved coordinates (when available).
  /// 2. Device GPS (when permission granted).
  /// 3. Manually selected location (when GPS unavailable).
  Future<void> loadCurrentWeather({bool preferDevice = false}) async {
    if (_isLoading) {
      // Dedup: an identical request is already in flight and will
      // serve this call. Only reloadForFarmSwitch schedules a fresh
      // fetch mid-flight (target may have changed).
      return;
    }

    _isLoading = true;
    _errorMessage = null;

    final generation = AuthSession.currentGeneration;
    final requestId = ++_requestId;

    notifyListeners();

    try {
      // --------------------------------------------------------
      // 1. Resolve target coordinates by priority
      // --------------------------------------------------------

      WeatherFarmLocation? target;
      WeatherSource? targetSource;

      // 1a. Farm coordinates (skipped when the caller explicitly wants the
      // device context, e.g. the dashboard's current-location card).
      if (!preferDevice && _farmLocationResolver != null) {
        final farmLocation = await _farmLocationResolver();

        if (!_isCurrent(generation, requestId)) {
          return;
        }

        if (farmLocation != null) {
          target = farmLocation;
          targetSource = WeatherSource.farm;
        }
      }

      // 1b. Device GPS.
      if (target == null) {
        final location = await _locationService.getCurrentLocation();

        if (!_isCurrent(generation, requestId)) {
          return;
        }

        if (location != null) {
          target = WeatherFarmLocation(
            latitude: location.latitude,
            longitude: location.longitude,
            label: location.village ?? 'Current Location',
          );
          targetSource = WeatherSource.device;
        }
      }

      // 1c. Manual location (fallback when GPS unavailable).
      if (target == null && _manualLocation != null) {
        target = _manualLocation;
        targetSource = WeatherSource.manual;
      }

      if (target == null) {
        if (!_isCurrent(generation, requestId)) {
          return;
        }

        _errorMessage = 'Location permission is required.';
        return;
      }

      if (!target.hasValidCoordinates) {
        _weather = null;
        _source = null;
        _errorMessage = targetSource == WeatherSource.farm
            ? 'updateFarmLocationForWeather'
            : 'Weather coordinates are invalid.';
        return;
      }

      if (_weather != null &&
          (_weather!.latitude != target.latitude ||
              _weather!.longitude != target.longitude)) {
        _weather = null;
        _source = null;
      }

      // --------------------------------------------------------
      // 2. Request weather from backend
      // --------------------------------------------------------

      final weather = await _weatherRepository.getCurrentWeather(
        latitude: target.latitude!,
        longitude: target.longitude!,
        location: _backendLocation(target.label),
      );

      // Stale-response guard: this fetch is no longer the latest one
      // (e.g. the farm or account changed mid-request); discard it.
      if (!_isCurrent(generation, requestId) || _pendingReload) {
        return;
      }

      _weather = weather;
      _source = targetSource;
      _errorMessage = null;

      if (kDebugMode) {
        debugPrint(
          '[weather-provider] weather loaded '
          '(${targetSource?.label}): ${weather.weatherCondition} '
          '${weather.temperature}°C',
        );
      }
    } catch (e) {
      if (!_isCurrent(generation, requestId) || _pendingReload) {
        return;
      }

      _errorMessage = e.toString().replaceFirst('Exception: ', '');

      if (kDebugMode) {
        debugPrint('[weather-provider] load failed: $_errorMessage');
      }
    } finally {
      if (_isCurrent(generation, requestId)) {
        _isLoading = false;
        notifyListeners();

        // A farm switch happened while we were fetching: run a fresh
        // load for the new farm.
        if (_pendingReload) {
          _pendingReload = false;
          loadCurrentWeather();
        }
      }
    }
  }

  bool _isCurrent(int generation, int requestId) {
    return requestId == _requestId && isSessionActive(generation);
  }

  @override
  void resetForSessionChange() {
    _requestId++;
    _weather = null;
    _source = null;
    _manualLocation = null;
    _isLoading = false;
    _pendingReload = false;
    _errorMessage = null;
  }

  @override
  void dispose() {
    _requestId++;
    super.dispose();
  }

  /// Normalizes the location label sent to the backend.
  ///
  /// The backend enforces a 100-char limit on the query param (and a
  /// 2-char minimum), so long farm addresses must be clamped here —
  /// otherwise the request would be rejected with a 422 validation
  /// error and weather would fail entirely.
  static String _backendLocation(String label) {
    final trimmed = label.trim();

    if (trimmed.isEmpty) {
      return 'Unknown Location';
    }

    if (trimmed.length <= 100) {
      return trimmed;
    }

    return trimmed.substring(0, 100);
  }

  /// Sets the fallback manual location used when farm coordinates and
  /// GPS are unavailable.
  void setManualLocation({
    required double latitude,
    required double longitude,
    required String label,
  }) {
    _manualLocation = WeatherFarmLocation(
      latitude: latitude,
      longitude: longitude,
      label: label,
    );
  }

  void clearManualLocation() {
    _manualLocation = null;
  }

  /// Reloads weather for the current (possibly changed) primary farm.
  ///
  /// Unlike [loadCurrentWeather], a switch requested while a fetch is
  /// in flight schedules a fresh load after the in-flight one finishes.
  Future<void> reloadForFarmSwitch() async {
    _weather = null;
    _source = null;
    _errorMessage = null;
    if (_isLoading) {
      _pendingReload = true;
      notifyListeners();
      return;
    }

    await loadCurrentWeather();
  }

  /// Loads weather for the device's current location, ignoring farm
  /// coordinates (used by the dashboard's current-location context).
  Future<void> loadDeviceWeather() => loadCurrentWeather(preferDevice: true);

  /// Applies a weather snapshot returned by the details screen so the
  /// dashboard reflects a refresh without a second network request.
  void applyUpdatedWeather(CurrentWeatherModel weather) {
    _weather = weather;
    notifyListeners();
  }

  void clearWeather() {
    _requestId++;
    _isLoading = false;
    _pendingReload = false;
    _weather = null;
    _source = null;
    _errorMessage = null;
    notifyListeners();
  }
}
