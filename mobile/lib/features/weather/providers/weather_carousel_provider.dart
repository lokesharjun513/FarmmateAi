import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../data/models/weather_model.dart';
import '../data/models/weather_repository.dart';
import '../location_service.dart';

/// A location that can appear as a weather card in the carousel.
/// [key] uniquely identifies the card (farm id or 'device').
class WeatherCarouselLocation {
  final String key;
  final double? latitude;
  final double? longitude;
  final String label;
  final bool isPrimary;
  final bool isDeviceLocation;

  /// Actual farm name (farm cards) — used as the card title. Null for
  /// the device/GPS card.
  final String? farmName;

  const WeatherCarouselLocation({
    required this.key,
    this.latitude,
    this.longitude,
    required this.label,
    this.isPrimary = false,
    this.isDeviceLocation = false,
    this.farmName,
  });

  bool get hasCoordinates =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite &&
      latitude! >= -90 &&
      latitude! <= 90 &&
      longitude! >= -180 &&
      longitude! <= 180;

  String get cacheKey => '$latitude,$longitude';

  WeatherCarouselLocation copyWith({
    double? latitude,
    double? longitude,
    String? label,
    bool? isPrimary,
    bool? isDeviceLocation,
    String? farmName,
  }) {
    return WeatherCarouselLocation(
      key: key,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      label: label ?? this.label,
      isPrimary: isPrimary ?? this.isPrimary,
      isDeviceLocation: isDeviceLocation ?? this.isDeviceLocation,
      farmName: farmName ?? this.farmName,
    );
  }
}

enum WeatherCardStatus { loading, success, error }

/// Why a card has no weather data (or no coordinates to request it).
enum WeatherLocationIssue {
  none,
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,
  missingCoordinates,
  unavailable,
}

class WeatherCardData {
  final WeatherCarouselLocation location;
  final WeatherCardStatus status;
  final CurrentWeatherModel? weather;
  final String? errorMessage;
  final bool isCached;
  final bool isStale;
  final bool isRefreshing;
  final WeatherLocationIssue locationIssue;
  final DateTime? fetchedAt;

  const WeatherCardData({
    required this.location,
    required this.status,
    this.weather,
    this.errorMessage,
    this.isCached = false,
    this.isStale = false,
    this.isRefreshing = false,
    this.locationIssue = WeatherLocationIssue.none,
    this.fetchedAt,
  });
}

class WeatherCarouselProvider extends ChangeNotifier
    with SessionScopedChangeNotifier {
  /// Stable wire/display fallback for the device-location card. UI code
  /// localizes it at render time; it is never translated in the data model.
  static const String deviceLocationFallbackLabel = 'Current Location';

  final WeatherRepository _repository;
  final LocationService? _locationService;

  WeatherCarouselProvider({
    WeatherRepository? repository,
    this._locationService,
  }) : _repository = repository ?? WeatherRepository() {
    initSessionScope();
  }

  int _sessionToken = 0;

  List<WeatherCarouselLocation> _locations = [];

  /// location key -> cached response. Entries always store the coordinates
  /// they were fetched for so a farm coordinate edit invalidates them.
  final Map<String, _CachedWeather> _cache = {};

  /// `${key}@lat,lon` -> in-flight request (per-location deduplication).
  final Map<String, Future<void>> _inFlight = {};

  /// location key -> newest request sequence (per-location stale guard).
  final Map<String, int> _lastSeq = {};
  int _sequence = 0;
  int _locationsRevision = 0;
  int get locationsRevision => _locationsRevision;

  /// True once the user swiped/tapped to a specific card. Until then the
  /// default selection follows the first card (primary farm when present).
  bool _hasExplicitSelection = false;

  final Set<String> _refreshing = {};

  int _activeIndex = 0;
  String? _selectedKey;
  bool _autoScrollActive = false;
  bool _userInteracting = false;
  bool _carouselVisible = true;
  bool _activeTimerEnabled = true;

  WeatherCarouselLocation? _selectedLocation;

  LocationData? _deviceLocation;
  WeatherLocationIssue _deviceIssue = WeatherLocationIssue.none;
  bool _deviceResolved = false;
  bool _deviceResolving = false;
  Future<LocationData?>? _deviceFuture;
  int _deviceSeq = 0;

  static const int _staleAfterMinutes = 30;

  List<WeatherCarouselLocation> get locations => List.unmodifiable(_locations);

  int get activeIndex => _activeIndex;

  bool get hasMultipleCards => _locations.length > 1;

  bool get autoScrollActive => _autoScrollActive;

  bool get userInteracting => _userInteracting;

  bool get carouselVisible => _carouselVisible;

  WeatherCarouselLocation? get selectedLocation => _selectedLocation;

  String? get selectedKey => _selectedKey;

  LocationData? get deviceLocation => _deviceLocation;

  WeatherLocationIssue get deviceIssue => _deviceIssue;

  bool get isResolvingDeviceLocation => _deviceResolving;

  bool get isDeviceLocationResolved => _deviceResolved;

  bool get isAutoScrollPaused =>
      !_autoScrollActive ||
      _userInteracting ||
      !_carouselVisible ||
      !_activeTimerEnabled;

  // ------------------------------------------------------------
  // Location list management (farm edits/deletes/GPS updates)
  // ------------------------------------------------------------

  /// Rebuilds the ordered card list: primary farm first, current location
  /// second (only when farms exist), remaining farms in stable order. With
  /// zero farms the current-location card is the sole card.
  void setLocations({
    required List<WeatherCarouselLocation> deviceCard,
    required List<WeatherCarouselLocation> farmCards,
  }) {
    final farms = List<WeatherCarouselLocation>.from(farmCards);

    if (farms.length > 1) {
      final primaryIndex = farms.indexWhere((loc) => loc.isPrimary);
      if (primaryIndex > 0) {
        final primary = farms.removeAt(primaryIndex);
        farms.insert(0, primary);
      }
    }

    final devices = [for (final loc in deviceCard) _mergeResolvedDevice(loc)];

    final next = <WeatherCarouselLocation>[
      if (farms.isNotEmpty) ...[
        farms.first,
        ...devices,
        ...farms.skip(1),
      ] else
        ...devices,
    ];

    final previousByKey = <String, WeatherCarouselLocation>{
      for (final loc in _locations) loc.key: loc,
    };
    final nextKeys = next.map((loc) => loc.key).toSet();

    // Coordinate edits invalidate that farm's cache and supersede in-flight
    // requests so an old-coordinate response can never overwrite new data.
    for (final loc in next) {
      final previous = previousByKey[loc.key];
      if (previous != null &&
          (previous.latitude != loc.latitude ||
              previous.longitude != loc.longitude)) {
        _invalidateLocation(loc.key);
      }
    }

    // Drop caches for locations that disappeared (e.g. deleted farm).
    for (final key in _cache.keys.toList()) {
      if (!nextKeys.contains(key)) _invalidateLocation(key);
    }
    for (final key in _lastSeq.keys.toList()) {
      if (!nextKeys.contains(key)) _lastSeq.remove(key);
    }

    final changed = !_sameLocations(_locations, next);
    _locations = next;

    if (farmCards.isNotEmpty) {
      _selectedLocation = farmCards.firstWhere(
        (loc) => loc.isPrimary,
        orElse: () => farmCards.first,
      );
    } else {
      _selectedLocation = null;
    }

    // Preserve an explicit user selection across list reorder/refresh.
    // Otherwise follow the first card (primary farm when farms exist).
    if (!_hasExplicitSelection ||
        _selectedKey == null ||
        !next.any((loc) => loc.key == _selectedKey)) {
      _selectedKey = next.isEmpty ? null : next.first.key;
      _hasExplicitSelection = false;
    }
    final selectedIndex = next.indexWhere((loc) => loc.key == _selectedKey);
    _activeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    if (_activeIndex >= next.length && next.isNotEmpty) {
      _activeIndex = next.length - 1;
    }
    if (next.isEmpty) _activeIndex = 0;

    if (changed) {
      _locationsRevision++;
      notifyListeners();
    }
  }

  WeatherCarouselLocation _mergeResolvedDevice(WeatherCarouselLocation loc) {
    if (!loc.isDeviceLocation || loc.hasCoordinates) return loc;
    final device = _deviceLocation;
    if (device == null) return loc;
    return loc.copyWith(
      latitude: device.latitude,
      longitude: device.longitude,
      label: _deviceLabel(device),
    );
  }

  bool _sameLocations(
    List<WeatherCarouselLocation> a,
    List<WeatherCarouselLocation> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.key != y.key ||
          x.latitude != y.latitude ||
          x.longitude != y.longitude ||
          x.label != y.label ||
          x.isPrimary != y.isPrimary ||
          x.isDeviceLocation != y.isDeviceLocation ||
          x.farmName != y.farmName) {
        return false;
      }
    }
    return true;
  }

  void _invalidateLocation(String key) {
    _cache.remove(key);
    _refreshing.remove(key);
    _lastSeq.remove(key);
    _inFlight.removeWhere((flightKey, _) => flightKey.startsWith('$key@'));
  }

  // ------------------------------------------------------------
  // Device location resolution
  // ------------------------------------------------------------

  /// Resolves the device GPS once (deduplicated). Never re-prompts while the
  /// same resolution is in flight. Retry with [force] after an error.
  Future<LocationData?> resolveDeviceLocation({
    bool force = false,
    bool prompt = true,
  }) {
    if (_deviceResolving && _deviceFuture != null) return _deviceFuture!;
    if (_deviceResolved && !force) return Future.value(_deviceLocation);

    final service = _locationService;
    if (service == null) {
      _deviceResolved = true;
      _deviceIssue = WeatherLocationIssue.unavailable;
      notifyListeners();
      return Future.value(null);
    }

    _deviceResolving = true;
    final seq = ++_deviceSeq;
    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;
    notifyListeners();

    final future =
        _resolveDevice(
          service,
          seq,
          generation,
          sessionToken,
          prompt,
        ).whenComplete(() {
          if (_isCurrent(generation, sessionToken) && seq == _deviceSeq) {
            _deviceResolving = false;
            _deviceFuture = null;
            notifyListeners();
          }
        });
    _deviceFuture = future;
    return future;
  }

  Future<LocationData?> _resolveDevice(
    LocationService service,
    int seq,
    int generation,
    int sessionToken,
    bool prompt,
  ) async {
    LocationData? location;
    String? caughtMessage;

    try {
      if (prompt ||
          await service.checkAccess() == DeviceLocationAccess.granted) {
        if (!_isCurrent(generation, sessionToken) || seq != _deviceSeq) {
          return null;
        }
        location = await service.getCurrentLocation();
      }
    } catch (e) {
      caughtMessage = e.toString().replaceFirst('Exception: ', '');
    }

    if (!_isCurrent(generation, sessionToken) || seq != _deviceSeq) {
      return null;
    }

    if (location != null) {
      final previous = _deviceLocation;
      _deviceLocation = location;
      _deviceIssue = WeatherLocationIssue.none;
      _deviceResolved = true;
      final coordsChanged =
          previous == null ||
          previous.latitude != location.latitude ||
          previous.longitude != location.longitude;
      _applyDeviceToLocations(location, invalidateIfChanged: coordsChanged);
      return location;
    }

    WeatherLocationIssue issue;
    try {
      final access = await service.checkAccess();
      issue = switch (access) {
        DeviceLocationAccess.denied => WeatherLocationIssue.permissionDenied,
        DeviceLocationAccess.deniedForever =>
          WeatherLocationIssue.permissionDeniedForever,
        DeviceLocationAccess.serviceDisabled =>
          WeatherLocationIssue.serviceDisabled,
        DeviceLocationAccess.granted ||
        DeviceLocationAccess.unknown => WeatherLocationIssue.unavailable,
      };
    } catch (_) {
      final text = (caughtMessage ?? '').toLowerCase();
      if (text.contains('gps') || text.contains('location service')) {
        issue = WeatherLocationIssue.serviceDisabled;
      } else if (caughtMessage == null) {
        // getCurrentLocation returned null without throwing (permission
        // denied path in the platform service).
        issue = WeatherLocationIssue.permissionDenied;
      } else {
        issue = WeatherLocationIssue.unavailable;
      }
    }

    if (!_isCurrent(generation, sessionToken) || seq != _deviceSeq) {
      return null;
    }

    // Keep a previously resolved location/cached data on a transient failure.
    if (_deviceLocation != null) {
      return _deviceLocation;
    }
    _deviceIssue = issue;
    _deviceResolved = true;
    return null;
  }

  void _applyDeviceToLocations(
    LocationData location, {
    required bool invalidateIfChanged,
  }) {
    final label = _deviceLabel(location);
    var changed = false;
    final updated = <WeatherCarouselLocation>[];
    for (final loc in _locations) {
      if (!loc.isDeviceLocation) {
        updated.add(loc);
        continue;
      }
      final next = loc.copyWith(
        latitude: location.latitude,
        longitude: location.longitude,
        label: label,
      );
      if (loc.latitude != next.latitude || loc.longitude != next.longitude) {
        if (invalidateIfChanged) _invalidateLocation(loc.key);
      }
      if (loc.latitude != next.latitude ||
          loc.longitude != next.longitude ||
          loc.label != next.label) {
        changed = true;
      }
      updated.add(next);
    }
    _locations = updated;
    _locationsRevision++;
    if (changed) {
      final selectedIndex = _locations.indexWhere(
        (loc) => loc.key == _selectedKey,
      );
      if (selectedIndex >= 0) _activeIndex = selectedIndex;
    }
  }

  String _deviceLabel(LocationData location) {
    final village = location.village?.trim() ?? '';
    if (village.isNotEmpty) return village;
    final name = location.locationName.trim();
    return name.isNotEmpty ? name : deviceLocationFallbackLabel;
  }

  // ------------------------------------------------------------
  // Weather fetching (per-location cache + dedup + stale guard)
  // ------------------------------------------------------------

  WeatherCardData cardData(int index) {
    if (index < 0 || index >= _locations.length) {
      throw RangeError.index(index, _locations, 'locations');
    }

    final loc = _locations[index];
    final cached = _cache[loc.key];
    final refreshing = _refreshing.contains(loc.key);

    if (!loc.hasCoordinates) {
      if (loc.isDeviceLocation && _deviceResolving && cached == null) {
        return WeatherCardData(
          location: loc,
          status: WeatherCardStatus.loading,
          isRefreshing: true,
        );
      }
      final issue = loc.isDeviceLocation
          ? (_deviceIssue == WeatherLocationIssue.none
                ? WeatherLocationIssue.unavailable
                : _deviceIssue)
          : WeatherLocationIssue.missingCoordinates;
      return WeatherCardData(
        location: loc,
        status: WeatherCardStatus.error,
        locationIssue: issue,
        isRefreshing: refreshing,
      );
    }

    final flightKey = _flightKey(loc);
    final inFlight = _inFlight.containsKey(flightKey);

    if (inFlight && (cached == null || cached.weather == null)) {
      return WeatherCardData(
        location: loc,
        status: WeatherCardStatus.loading,
        isRefreshing: true,
      );
    }

    if (cached != null && cached.weather != null) {
      final age = DateTime.now().difference(cached.fetchedAt);
      final isStale = age.inMinutes > _staleAfterMinutes;
      return WeatherCardData(
        location: loc,
        status: WeatherCardStatus.success,
        weather: cached.weather,
        isCached: true,
        isStale: isStale,
        isRefreshing: refreshing || inFlight,
        fetchedAt: cached.fetchedAt,
      );
    }

    if (cached != null && cached.errorMessage != null) {
      return WeatherCardData(
        location: loc,
        status: WeatherCardStatus.error,
        errorMessage: cached.errorMessage,
        isRefreshing: refreshing,
      );
    }

    return WeatherCardData(
      location: loc,
      status: WeatherCardStatus.loading,
      isRefreshing: refreshing || inFlight,
    );
  }

  String _flightKey(WeatherCarouselLocation loc) =>
      '${loc.key}@${loc.latitude},${loc.longitude}';

  /// Loads every coordinate-backed card (pull-to-refresh / direct use).
  Future<void> load() async {
    final requests = <Future<void>>[];

    for (final loc in List<WeatherCarouselLocation>.from(_locations)) {
      if (!loc.hasCoordinates) continue;
      final req = _loadFor(loc, forceRefresh: false);
      if (req != null) requests.add(req);
    }

    if (requests.isNotEmpty) {
      await Future.wait(requests);
    }
  }

  /// Lazily loads one card when it has never been loaded (no duplicate
  /// request on rebuild/scroll — cache errors are only retried explicitly).
  Future<void> loadCard(int index) async {
    if (index < 0 || index >= _locations.length) return;
    final loc = _locations[index];
    if (!loc.hasCoordinates) return;
    if (_cache.containsKey(loc.key)) return;
    await _loadFor(loc, forceRefresh: false);
  }

  /// A denied result is cached. Only retry that lookup when access has
  /// actually become available after returning from system settings.
  Future<void> refreshAfterLocationGrant() async {
    if (_deviceResolving ||
        !const {
          WeatherLocationIssue.permissionDenied,
          WeatherLocationIssue.permissionDeniedForever,
          WeatherLocationIssue.serviceDisabled,
        }.contains(_deviceIssue)) {
      return;
    }
    final generation = AuthSession.currentGeneration;
    final session = _sessionToken;
    if (await _locationService?.checkAccess() != DeviceLocationAccess.granted ||
        !_isCurrent(generation, session)) {
      return;
    }
    final fix = await resolveDeviceLocation(force: true, prompt: false);
    if (fix == null || !_isCurrent(generation, session)) return;
    final index = _locations.indexWhere((item) => item.isDeviceLocation);
    if (index >= 0) await loadCard(index);
  }

  /// Automatic refresh never initiates GPS or fetches neighboring pages.
  Future<void> refreshActiveIfDue({bool timerTick = false}) async {
    if (_locations.isEmpty) return;
    final loc = _locations[_activeIndex];
    if (!loc.hasCoordinates) return;
    final cached = _cache[loc.key];
    if (cached == null) {
      await loadCard(_activeIndex);
      return;
    }
    if (!timerTick &&
        DateTime.now().difference(cached.fetchedAt) <
            const Duration(minutes: 10)) {
      return;
    }
    await _loadFor(loc, forceRefresh: true);
  }

  /// Refreshes one card while preserving any cached success on failure.
  Future<void> refreshCard(int index, {bool force = true}) async {
    if (index < 0 || index >= _locations.length) return;
    final loc = _locations[index];
    if (!loc.hasCoordinates) {
      if (loc.isDeviceLocation) {
        await resolveDeviceLocation(force: true);
        final updatedIndex = _locations.indexWhere((l) => l.key == loc.key);
        if (updatedIndex >= 0 && _locations[updatedIndex].hasCoordinates) {
          await _loadFor(_locations[updatedIndex], forceRefresh: force);
        }
      }
      return;
    }
    await _loadFor(loc, forceRefresh: force);
  }

  /// Refreshes the active card and any visible neighbor that already has
  /// cached data, so visible weather refreshes without eagerly fetching
  /// swiped-away cards.
  Future<void> refreshVisible({bool force = true}) async {
    if (_locations.isEmpty) return;
    final indices = <int>{_activeIndex};
    for (final offset in const [-1, 1]) {
      final index = _activeIndex + offset;
      if (index < 0 || index >= _locations.length) continue;
      final loc = _locations[index];
      if (!loc.hasCoordinates) continue;
      if (_cache.containsKey(loc.key) || loc.isDeviceLocation) {
        indices.add(index);
      }
    }
    await Future.wait([
      for (final index in indices) refreshCard(index, force: force),
    ]);
  }

  /// Clears a cached failure and fetches again (error-card retry).
  Future<void> retry(int index) async {
    if (index < 0 || index >= _locations.length) return;
    final loc = _locations[index];
    if (!loc.hasCoordinates) {
      if (loc.isDeviceLocation) {
        final resolved = await resolveDeviceLocation(force: true);
        if (resolved != null) {
          final updatedIndex = _locations.indexWhere((l) => l.key == loc.key);
          if (updatedIndex >= 0) {
            _cache.remove(loc.key);
            await _loadFor(_locations[updatedIndex], forceRefresh: false);
          }
        }
      }
      return;
    }
    _cache.remove(loc.key);
    await _loadFor(loc, forceRefresh: false);
  }

  /// Updates matching cards after a successful detail-screen refresh so the
  /// dashboard reflects the new observation immediately without another
  /// network request.
  void updateCache({
    required double? latitude,
    required double? longitude,
    required CurrentWeatherModel weather,
  }) {
    if (latitude == null || longitude == null) return;
    var changed = false;
    for (final loc in _locations) {
      final lat = loc.latitude;
      final lon = loc.longitude;
      if (lat == null || lon == null) continue;
      if ((lat - latitude).abs() < 1e-6 && (lon - longitude).abs() < 1e-6) {
        _invalidateLocation(loc.key);
        _cache[loc.key] = _CachedWeather(
          weather: weather,
          latitude: lat,
          longitude: lon,
        );
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  Future<void>? _loadFor(
    WeatherCarouselLocation loc, {
    required bool forceRefresh,
  }) {
    final lat = loc.latitude;
    final lon = loc.longitude;
    if (lat == null || lon == null) return null;

    final flightKey = _flightKey(loc);
    final inflight = _inFlight[flightKey];
    if (inflight != null) return inflight;

    final seq = ++_sequence;
    _lastSeq[loc.key] = seq;
    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    if (forceRefresh) {
      _refreshing.add(loc.key);
      notifyListeners();
    }

    final future = _fetch(loc, seq, generation, sessionToken, forceRefresh);
    _inFlight[flightKey] = future;

    future.whenComplete(() {
      if (_isCurrent(generation, sessionToken) &&
          _inFlight[flightKey] == future) {
        _inFlight.remove(flightKey);
      }
      if (_isCurrent(generation, sessionToken) && seq == _lastSeq[loc.key]) {
        _refreshing.remove(loc.key);
      }
    });

    return future;
  }

  Future<void> _fetch(
    WeatherCarouselLocation loc,
    int seq,
    int generation,
    int sessionToken,
    bool forceRefresh,
  ) async {
    final lat = loc.latitude!;
    final lon = loc.longitude!;
    try {
      final CurrentWeatherModel weather;
      if (forceRefresh && _repository.runtimeType == WeatherRepository) {
        final result = await _repository.refreshCurrentWeather(
          latitude: lat,
          longitude: lon,
          location: _backendLocation(loc.label),
          forceRefresh: true,
        );
        weather = result.$1;
      } else {
        weather = await _repository.getCurrentWeather(
          latitude: lat,
          longitude: lon,
          location: _backendLocation(loc.label),
        );
      }

      // Stale-response protection: a newer sequence for THIS location,
      // a coordinate edit, or a newer account session superseded us.
      if (!_isCurrent(generation, sessionToken) || seq != _lastSeq[loc.key]) {
        return;
      }

      _cache[loc.key] = _CachedWeather(
        weather: weather,
        latitude: lat,
        longitude: lon,
      );
    } catch (e) {
      if (!_isCurrent(generation, sessionToken) || seq != _lastSeq[loc.key]) {
        return;
      }

      // Keep a previous success; only record the error when we have
      // nothing good to show.
      final existing = _cache[loc.key];
      if (existing != null && existing.weather != null) return;

      _cache[loc.key] = _CachedWeather(
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
        latitude: lat,
        longitude: lon,
      );
    } finally {
      if (_isCurrent(generation, sessionToken) && seq == _lastSeq[loc.key]) {
        notifyListeners();
      }
    }
  }

  static String _backendLocation(String label) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) return 'Current Location';
    if (trimmed.length <= 100) return trimmed;
    return trimmed.substring(0, 100);
  }

  bool _isCurrent(int generation, int sessionToken) {
    return sessionToken == _sessionToken && isSessionActive(generation);
  }

  // ------------------------------------------------------------
  // Auto-scroll / selection control
  // ------------------------------------------------------------

  void activateAutoScroll() {
    _autoScrollActive = true;
  }

  void pauseAutoScroll() {
    _autoScrollActive = false;
  }

  void setUserInteracting(bool value) {
    if (_userInteracting == value) return;
    _userInteracting = value;
    notifyListeners();
  }

  void setCarouselVisible(bool value) {
    if (_carouselVisible == value) return;
    _carouselVisible = value;
    notifyListeners();
  }

  /// Advance to the next logical card (wraps at the end).
  void advance() {
    if (_locations.isEmpty) return;
    _setActive((_activeIndex + 1) % _locations.length, notify: true);
  }

  void setActiveIndex(int index, {bool explicit = true}) {
    if (index < 0 || index >= _locations.length) return;
    if (index == _activeIndex) return;
    _hasExplicitSelection = explicit;
    _setActive(index, notify: true);
  }

  void _setActive(int index, {required bool notify}) {
    _activeIndex = index;
    _selectedKey = _locations[index].key;
    if (notify) notifyListeners();
  }

  void toggleManualPause() {
    _activeTimerEnabled = !_activeTimerEnabled;
    notifyListeners();
  }

  @override
  void resetForSessionChange() {
    _sessionToken++;
    _deviceSeq++;
    _locations = [];
    _locationsRevision++;
    _cache.clear();
    _inFlight.clear();
    _lastSeq.clear();
    _refreshing.clear();
    _selectedLocation = null;
    _selectedKey = null;
    _hasExplicitSelection = false;
    _activeIndex = 0;
    _autoScrollActive = false;
    _userInteracting = false;
    _carouselVisible = true;
    _activeTimerEnabled = true;
    _deviceLocation = null;
    _deviceIssue = WeatherLocationIssue.none;
    _deviceResolved = false;
    _deviceResolving = false;
    _deviceFuture = null;
  }

  @override
  void dispose() {
    _sessionToken++;
    _deviceSeq++;
    _inFlight.clear();
    super.dispose();
  }
}

class _CachedWeather {
  final CurrentWeatherModel? weather;
  final String? errorMessage;
  final double? latitude;
  final double? longitude;
  final DateTime fetchedAt;

  _CachedWeather({
    this.weather,
    this.errorMessage,
    this.latitude,
    this.longitude,
  }) : fetchedAt = DateTime.now();
}
