import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../../core/offline/offline_cache_store.dart';
import '../../../core/session/auth_session.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../data/farm_repository.dart';
import '../data/models/farm_model.dart';

class FarmProvider extends ChangeNotifier with SessionScopedChangeNotifier {
  FarmProvider({FarmRepository? repository, OfflineCacheStore? cache})
    : _repository = repository ?? FarmRepository(),
      _cache = cache ?? OfflineCacheStore.shared {
    initSessionScope();
  }

  final FarmRepository _repository;
  final OfflineCacheStore _cache;
  int _sessionToken = 0;

  List<FarmModel> _farms = const [];
  bool _isLoading = false;
  bool _hasLoaded = false;
  bool _isCreating = false;
  bool _isDisposed = false;
  String? _updatingFarmId;
  String? _settingPrimaryFarmId;
  String? _errorMessage;
  DateTime? _lastUpdated;
  bool _fromCache = false;

  // In-flight dedup: a Completer for the active loadFarms() call.
  // Concurrent calls share the same Future so only one network request
  // is ever in flight at a time.
  Completer<void>? _loadCompleter;

  // Deletion state
  String? _deletingFarmId;
  bool _isDeletionPreviewLoading = false;
  FarmDeletionPreview? _deletionPreview;
  String? _deletionPreviewError;

  List<FarmModel> get farms => List.unmodifiable(_farms);

  bool get isLoading => _isLoading;

  bool get hasLoaded => _hasLoaded;

  bool get isCreating => _isCreating;

  bool get isUpdatingFarm => _updatingFarmId != null;

  String? get updatingFarmId => _updatingFarmId;

  bool isUpdatingFarmFor(String farmId) => _updatingFarmId == farmId;

  bool get isSettingPrimary => _settingPrimaryFarmId != null;

  String? get settingPrimaryFarmId => _settingPrimaryFarmId;

  bool isSettingPrimaryFor(String farmId) => _settingPrimaryFarmId == farmId;

  bool get hasError =>
      _errorMessage != null && _errorMessage!.trim().isNotEmpty;

  String? get errorMessage => _errorMessage;

  DateTime? get lastUpdated => _lastUpdated;

  /// True when the list was restored from the offline cache.
  bool get isUsingCachedData => _fromCache;

  bool get isInitialLoading => _isLoading && !_hasLoaded;

  bool get isRefreshing => _isLoading && _hasLoaded;

  bool get isEmpty => _hasLoaded && _farms.isEmpty;

  bool get hasFarms => _farms.isNotEmpty;

  bool get canCreateFarm => _hasLoaded && !_isLoading;

  bool? get nextFarmIsPrimary => _hasLoaded ? _farms.isEmpty : null;

  // Deletion getters
  bool get isDeletingFarm => _deletingFarmId != null;

  bool get isDeletionPreviewLoading => _isDeletionPreviewLoading;

  FarmDeletionPreview? get deletionPreview => _deletionPreview;

  String? get deletionPreviewError =>
      _deletionPreviewError?.trim().isNotEmpty == true
      ? _deletionPreviewError
      : null;

  String? get deletingFarmId => _deletingFarmId;

  Future<void> loadFarms({bool forceRefresh = false}) async {
    // In-flight dedup: return the same Future if a load is already in progress.
    if (_loadCompleter != null && !forceRefresh) {
      return _loadCompleter!.future;
    }

    if (_hasLoaded && !forceRefresh) {
      return;
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    final completer = Completer<void>();
    _loadCompleter = completer;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    if (_cache.currentAccountId != null) {
      await _restoreCache(generation, sessionToken);
    }

    if (!_isCurrent(generation, sessionToken) ||
        !identical(_loadCompleter, completer)) {
      completer.complete();
      return;
    }

    final previousFarms = _farms;
    try {
      final farms = await _repository.getFarms();

      if (!_isCurrent(generation, sessionToken) ||
          !identical(_loadCompleter, completer) ||
          !identical(_farms, previousFarms)) {
        return;
      }

      _farms = _sortFarms(farms);
      _fromCache = false;
      _hasLoaded = true;
      _lastUpdated = DateTime.now();
      _errorMessage = null;

      await _saveCache(generation, sessionToken);
    } catch (error) {
      if (_isCurrent(generation, sessionToken) &&
          identical(_loadCompleter, completer) &&
          identical(_farms, previousFarms)) {
        _errorMessage = _cleanError(error);
      }
    } finally {
      if (_isCurrent(generation, sessionToken) &&
          identical(_loadCompleter, completer)) {
        _loadCompleter = null;
        _isLoading = false;
        notifyListeners();
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<void> refreshFarms() async {
    await loadFarms(forceRefresh: true);
  }

  Future<FarmModel> createFarm(FarmCreateInput input) async {
    if (_isCreating) {
      throw Exception('A farm is already being added. Please wait.');
    }

    if (!_hasLoaded) {
      throw Exception('Load your farms before adding a new one.');
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _isCreating = true;
    notifyListeners();

    try {
      final createdFarm = await _repository.createFarm(input);

      if (!_isCurrent(generation, sessionToken)) {
        return createdFarm;
      }

      final nextFarms = _farms
          .where((farm) => farm.id != createdFarm.id)
          .map(
            (farm) =>
                createdFarm.isPrimary ? farm.copyWith(isPrimary: false) : farm,
          )
          .toList();

      if (createdFarm.isPrimary) {
        nextFarms.insert(0, createdFarm);
      } else {
        nextFarms.add(createdFarm);
      }

      _farms = _sortFarms(nextFarms);
      _lastUpdated = DateTime.now();
      _errorMessage = null;

      return createdFarm;
    } finally {
      if (_isCurrent(generation, sessionToken)) {
        _isCreating = false;
        notifyListeners();
      }
    }
  }

  Future<FarmModel> updateFarm(String farmId, FarmUpdateInput input) async {
    final normalizedFarmId = farmId.trim();

    if (normalizedFarmId.isEmpty) {
      throw Exception('Select a farm to edit.');
    }

    if (_updatingFarmId != null) {
      throw Exception('A farm is already being edited. Please wait.');
    }

    bool hasFarm = false;

    for (final farm in _farms) {
      if (farm.id == normalizedFarmId) {
        hasFarm = true;
        break;
      }
    }

    if (!hasFarm) {
      throw Exception('This farm could not be found. Refresh and try again.');
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _updatingFarmId = normalizedFarmId;
    notifyListeners();

    try {
      final updatedFarm = await _repository.updateFarm(normalizedFarmId, input);

      if (!_isCurrent(generation, sessionToken)) {
        return updatedFarm;
      }

      _farms = _sortFarms([
        for (final farm in _farms)
          if (farm.id == updatedFarm.id) updatedFarm else farm,
      ]);
      _lastUpdated = DateTime.now();
      _errorMessage = null;

      return updatedFarm;
    } finally {
      if (_isCurrent(generation, sessionToken)) {
        _updatingFarmId = null;
        notifyListeners();
      }
    }
  }

  Future<FarmModel> setPrimary(String farmId) async {
    final normalizedFarmId = farmId.trim();

    if (_settingPrimaryFarmId != null) {
      throw Exception(
        'Another farm is already being set as primary. Please wait.',
      );
    }

    if (!_hasLoaded) {
      throw Exception('Load your farms before choosing a primary farm.');
    }

    FarmModel? selectedFarm;

    for (final farm in _farms) {
      if (farm.id == normalizedFarmId) {
        selectedFarm = farm;
        break;
      }
    }

    if (selectedFarm == null) {
      throw Exception('This farm could not be found. Refresh and try again.');
    }

    if (selectedFarm.isPrimary) {
      return selectedFarm;
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _settingPrimaryFarmId = normalizedFarmId;
    notifyListeners();

    try {
      final updatedFarm = await _repository.setPrimary(normalizedFarmId);
      final primaryFarm = updatedFarm.copyWith(isPrimary: true);

      if (!_isCurrent(generation, sessionToken)) {
        return primaryFarm;
      }

      final nextFarms = _farms
          .map(
            (farm) => farm.id == primaryFarm.id
                ? primaryFarm
                : farm.copyWith(isPrimary: false),
          )
          .toList();

      _farms = _sortFarms(nextFarms);
      _lastUpdated = DateTime.now();
      _errorMessage = null;

      return primaryFarm;
    } finally {
      if (_isCurrent(generation, sessionToken)) {
        _settingPrimaryFarmId = null;
        notifyListeners();
      }
    }
  }

  // ========================================================
  // DELETION
  // ========================================================

  /// Load the deletion preview for a farm. Shows what will be
  /// deleted before the user confirms.
  Future<void> loadDeletionPreview(String farmId) async {
    final normalizedFarmId = farmId.trim();

    if (normalizedFarmId.isEmpty) {
      return;
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _isDeletionPreviewLoading = true;
    _deletionPreviewError = null;
    notifyListeners();

    try {
      final preview = await _repository.getDeletionPreview(normalizedFarmId);
      if (_isCurrent(generation, sessionToken)) {
        _deletionPreview = preview;
      }
    } catch (error) {
      if (_isCurrent(generation, sessionToken)) {
        _deletionPreviewError = _cleanError(error);
      }
    } finally {
      if (_isCurrent(generation, sessionToken)) {
        _isDeletionPreviewLoading = false;
        notifyListeners();
      }
    }
  }

  /// Delete the farm. Returns true on success.
  /// On success, the farm is removed from the list.
  /// Throws on failure; caller is responsible for error display.
  Future<void> deleteFarm(String farmId) async {
    final normalizedFarmId = farmId.trim();

    if (normalizedFarmId.isEmpty) {
      throw Exception('Select a farm to delete.');
    }

    if (_deletingFarmId != null) {
      throw Exception('A farm is already being deleted. Please wait.');
    }

    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _deletingFarmId = normalizedFarmId;
    notifyListeners();

    try {
      await _repository.deleteFarm(normalizedFarmId);

      if (!_isCurrent(generation, sessionToken)) {
        return;
      }

      // Remove the farm from the list on success.
      _farms = _farms.where((farm) => farm.id != normalizedFarmId).toList();

      _lastUpdated = DateTime.now();
      _deletionPreview = null;
      _deletionPreviewError = null;

      notifyListeners();
      // Resynchronize with the backend: deleting the primary farm
      // promotes a replacement server-side.
      await loadFarms(forceRefresh: true);
    } finally {
      if (_isCurrent(generation, sessionToken)) {
        _deletingFarmId = null;
        notifyListeners();
      }
    }
  }

  /// Clear the current deletion preview. Call when the user
  /// dismisses the deletion flow without confirming.
  void clearDeletionPreview() {
    _deletionPreview = null;
    _deletionPreviewError = null;
    notifyListeners();
  }

  List<FarmModel> _sortFarms(List<FarmModel> farms) {
    final primaryFarms = farms.where((farm) => farm.isPrimary).toList();
    final otherFarms = farms.where((farm) => !farm.isPrimary).toList();

    return [...primaryFarms, ...otherFarms];
  }

  String _cleanError(Object error) {
    var message = error.toString().trim();

    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }

    return message.isEmpty
        ? 'Unable to load your farms. Please try again.'
        : message;
  }

  Future<void> _restoreCache(int generation, int sessionToken) async {
    if (_hasLoaded) return;

    final accountId = _cache.currentAccountId;
    if (accountId == null) return;

    final record = await _cache.read(
      accountId: accountId,
      resourceType: 'farm_list',
      resourceId: 'latest',
    );

    if (record == null || !_isCurrent(generation, sessionToken)) return;

    try {
      final items = record.data['items'];
      if (items is! List) return;

      _farms = _sortFarms([
        for (final item in items)
          if (item is Map) FarmModel.fromJson(item.cast<String, dynamic>()),
      ]);
      _hasLoaded = true;
      _fromCache = true;
      _lastUpdated = record.syncedAt;
      notifyListeners();
    } catch (_) {
      // Corrupt payload: keep the empty state and refresh from the server.
    }
  }

  Future<void> _saveCache(int generation, int sessionToken) async {
    final accountId = _cache.currentAccountId;

    if (accountId == null || !_isCurrent(generation, sessionToken)) return;

    try {
      await _cache.write(
        accountId: accountId,
        resourceType: 'farm_list',
        resourceId: 'latest',
        data: {
          'items': [for (final farm in _farms) farm.toJson()],
        },
      );
    } catch (_) {
      // Best effort only.
    }
  }

  bool _isCurrent(int generation, int sessionToken) {
    return !_isDisposed &&
        sessionToken == _sessionToken &&
        isSessionActive(generation);
  }

  @override
  void resetForSessionChange() {
    _sessionToken++;
    _fromCache = false;
    _farms = const [];
    _isLoading = false;
    _hasLoaded = false;
    _isCreating = false;
    _updatingFarmId = null;
    _settingPrimaryFarmId = null;
    _errorMessage = null;
    _lastUpdated = null;
    _deletingFarmId = null;
    _isDeletionPreviewLoading = false;
    _deletionPreview = null;
    _deletionPreviewError = null;
    final completer = _loadCompleter;
    _loadCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _sessionToken++;
    _loadCompleter?.complete();
    _loadCompleter = null;
    super.dispose();
  }
}
