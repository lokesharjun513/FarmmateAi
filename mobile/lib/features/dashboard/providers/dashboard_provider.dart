// lib/features/dashboard/providers/dashboard_provider.dart

import 'package:flutter/foundation.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../data/models/dashboard_model.dart';
import '../data/repositories/dashboard_repository.dart';

class DashboardProvider extends ChangeNotifier
    with SessionScopedChangeNotifier {
  final DashboardRepository _repository;

  DashboardProvider({DashboardRepository? repository})
    : _repository = repository ?? DashboardRepository() {
    initSessionScope();
  }

  int _requestId = 0;
  bool _dirty = false;
  bool get needsRefresh => _dirty && !_isLoading;

  void invalidateSchedule() {
    if (_dirty) return;
    _dirty = true;
    notifyListeners();
  }

  // ============================================================
  // STATE
  // ============================================================

  DashboardModel? _dashboard;

  bool _isLoading = false;
  bool _hasLoaded = false;

  String? _errorMessage;

  DateTime? _lastUpdated;
  bool _fromCache = false;

  /// The most recent GPS timezone the backend resolved successfully.
  /// Used when the latest request has no timezone (GPS denied or
  /// location resolution failed), so the greeting date can still use
  /// a *geographical* zone — never a farm or device zone.
  String? _lastKnownGpsTimezone;

  // ============================================================
  // GETTERS
  // ============================================================

  DashboardModel? get dashboard => _dashboard;

  /// Current verified GPS timezone from the last response (when the
  /// backend resolved it), else the last-known GPS timezone.
  String? get greetingTimezone => _dashboard?.timezone ?? _lastKnownGpsTimezone;

  /// True when [greetingTimezone] comes from the last-known cache
  /// (clearly identified in the UI) rather than the current response.
  bool get isUsingLastKnownGpsTimezone =>
      _dashboard?.timezone == null && _lastKnownGpsTimezone != null;

  bool get isLoading => _isLoading;

  bool get hasLoaded => _hasLoaded;

  bool get hasDashboard => _dashboard != null;

  bool get hasError =>
      _errorMessage != null && _errorMessage!.trim().isNotEmpty;

  String? get errorMessage => _errorMessage;

  DateTime? get lastUpdated => _lastUpdated;

  /// True when the visible dashboard was restored from the offline cache.
  bool get isUsingCachedData => _fromCache;

  bool get isRefreshing => _isLoading && _dashboard != null;

  bool get isInitialLoading => _isLoading && _dashboard == null;

  // ============================================================
  // LOAD DASHBOARD
  // ============================================================

  Future<void> loadDashboard({
    bool forceRefresh = false,
    double? latitude,
    double? longitude,
  }) async {
    // ----------------------------------------------------------
    // Prevent duplicate requests
    // ----------------------------------------------------------

    if (_isLoading) {
      return;
    }

    // ----------------------------------------------------------
    // Do not request again if dashboard is already loaded
    // unless explicitly requested.
    // ----------------------------------------------------------

    if (_hasLoaded && !forceRefresh && !_dirty) {
      return;
    }

    final generation = AuthSession.currentGeneration;
    final requestId = ++_requestId;

    _dirty = false;
    _isLoading = true;

    // Clear the previous error when starting a new request.
    _errorMessage = null;

    if (kDebugMode) {
      debugPrint(
        '[dashboard-provider] loadDashboard start '
        'forceRefresh=$forceRefresh hasLoaded=$_hasLoaded',
      );
    }

    notifyListeners();

    try {
      final result = await _repository.getDashboard(
        latitude: latitude,
        longitude: longitude,
      );

      if (!_isCurrent(generation, requestId)) {
        return;
      }

      // --------------------------------------------------------
      // SUCCESS
      // --------------------------------------------------------

      if (_dirty) return;
      _dashboard = result;
      _fromCache = _repository.servedFromCache;

      // Remember the latest verified GPS timezone so the greeting can
      // still use a geographical zone when a later request has none.
      if (result.timezone != null) {
        _lastKnownGpsTimezone = result.timezone;
      }

      _hasLoaded = true;

      _lastUpdated = _fromCache
          ? (_repository.cachedAt ?? DateTime.now())
          : DateTime.now();

      _errorMessage = null;

      if (kDebugMode) {
        debugPrint(
          '[dashboard-provider] dashboard loaded '
          'weatherAvailable=${result.weather.isAvailable}',
        );
      }
    } catch (error) {
      if (!_isCurrent(generation, requestId)) {
        return;
      }

      // --------------------------------------------------------
      // FAILURE
      // --------------------------------------------------------

      _errorMessage = _cleanError(error);

      if (kDebugMode) {
        debugPrint('[dashboard-provider] load failed: $_errorMessage');
      }

      // --------------------------------------------------------
      // IMPORTANT:
      //
      // Do NOT clear the existing dashboard when refresh fails.
      //
      // This means:
      //
      // Existing dashboard
      //        +
      // Refresh fails
      //        ↓
      // Existing dashboard remains visible
      //        +
      // Error available to UI
      //
      // This is much better UX for mobile.
      // --------------------------------------------------------
    } finally {
      if (_isCurrent(generation, requestId)) {
        _isLoading = false;

        notifyListeners();
      }
    }
  }

  // ============================================================
  // INITIAL LOAD
  // ============================================================

  Future<void> initialize() async {
    await loadDashboard(forceRefresh: false);
  }

  // ============================================================
  // REFRESH
  // ============================================================

  Future<void> refreshDashboard({double? latitude, double? longitude}) async {
    await loadDashboard(
      forceRefresh: true,
      latitude: latitude,
      longitude: longitude,
    );
  }

  // ============================================================
  // RELOAD
  // ============================================================
  //
  // Convenience method for UI/navigation code.
  //
  // Example:
  //
  // provider.reload();
  //
  // ============================================================

  Future<void> reload() async {
    await refreshDashboard();
  }

  // ============================================================
  // RETRY
  // ============================================================

  Future<void> retry() async {
    await refreshDashboard();
  }

  // ============================================================
  // CLEAR DASHBOARD
  // ============================================================
  //
  // Useful during:
  //
  // - Logout
  // - Account switching
  // - Farmer switching
  // - Authentication reset
  //
  // ============================================================

  void clear() {
    _requestId++;
    _clearState();

    notifyListeners();
  }

  // ============================================================
  // CLEAR ERROR
  // ============================================================

  void clearError() {
    if (_errorMessage == null) {
      return;
    }

    _errorMessage = null;

    notifyListeners();
  }

  // ============================================================
  // RESET
  // ============================================================
  //
  // Completely resets provider state.
  //
  // ============================================================

  void reset() {
    _requestId++;
    _clearState();

    notifyListeners();
  }

  void _clearState() {
    _dirty = false;
    _dashboard = null;

    _isLoading = false;

    _hasLoaded = false;

    _errorMessage = null;

    _lastUpdated = null;

    _fromCache = false;

    _lastKnownGpsTimezone = null;
  }

  bool _isCurrent(int generation, int requestId) {
    return requestId == _requestId && isSessionActive(generation);
  }

  @override
  void resetForSessionChange() {
    _requestId++;
    _clearState();
  }

  @override
  void dispose() {
    _requestId++;
    super.dispose();
  }

  // ============================================================
  // ERROR CLEANUP
  // ============================================================

  String _cleanError(Object error) {
    var message = error.toString().trim();

    // ----------------------------------------------------------
    // Remove Dart Exception prefix
    // ----------------------------------------------------------

    if (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length);
    }

    // ----------------------------------------------------------
    // Remove repeated Exception prefixes
    // ----------------------------------------------------------

    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length);
    }

    // ----------------------------------------------------------
    // Fallback
    // ----------------------------------------------------------

    if (message.isEmpty) {
      return 'Unable to load dashboard.';
    }

    return message;
  }
}
