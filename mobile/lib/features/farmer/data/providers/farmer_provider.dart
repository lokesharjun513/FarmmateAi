import 'package:flutter/material.dart';

import '../../../../core/offline/offline_cache_store.dart';
import '../../../../core/session/auth_session.dart';
import '../../../../core/session/session_scoped_notifier.dart';
import '../farmer_repository.dart';
import '../../data/models/farmer_profile_model.dart';

class FarmerProvider extends ChangeNotifier with SessionScopedChangeNotifier {
  final FarmerRepository _farmerRepository;

  FarmerProfileModel? _profile;

  bool _isLoading = false;
  bool _isSaving = false;
  int _sessionToken = 0;

  String? _errorMessage;
  bool _fromCache = false;

  FarmerProvider({FarmerRepository? farmerRepository, OfflineCacheStore? cache})
    : _farmerRepository = farmerRepository ?? FarmerRepository(),
      _cache = cache ?? OfflineCacheStore.shared {
    initSessionScope();
  }

  final OfflineCacheStore _cache;

  FarmerProfileModel? get profile => _profile;

  bool get isLoading => _isLoading;

  bool get isSaving => _isSaving;

  String? get errorMessage => _errorMessage;

  /// True when the visible profile was restored from the offline cache.
  bool get isUsingCachedData => _fromCache;

  // ------------------------------------------------------------
  // GET PROFILE
  // ------------------------------------------------------------

  Future<bool> loadProfile() async {
    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    if (_cache.currentAccountId != null) {
      await _restoreCache(generation, sessionToken);
    }

    if (!_isCurrent(generation, sessionToken)) {
      return false;
    }

    try {
      final profile = await _farmerRepository.getProfile();

      if (!_isCurrent(generation, sessionToken)) {
        return false;
      }

      _profile = profile;
      _isLoading = false;

      if (profile != null) {
        await _saveCache(profile, generation, sessionToken);
      }

      notifyListeners();

      return profile != null;
    } catch (e) {
      if (!_isCurrent(generation, sessionToken)) {
        return false;
      }

      _errorMessage = e.toString().replaceFirst('Exception: ', '');

      _isLoading = false;

      notifyListeners();

      return false;
    }
  }

  // ------------------------------------------------------------
  // UPDATE PROFILE
  // ------------------------------------------------------------

  Future<bool> updateProfile({
    required String preferredLanguage,
    required int experienceYears,
  }) async {
    final generation = AuthSession.currentGeneration;
    final sessionToken = _sessionToken;

    _isSaving = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updatedProfile = await _farmerRepository.updateProfile(
        preferredLanguage: preferredLanguage,
        experienceYears: experienceYears,
      );

      if (!_isCurrent(generation, sessionToken)) {
        return false;
      }

      _profile = updatedProfile;

      await _saveCache(updatedProfile, generation, sessionToken);

      _isSaving = false;

      notifyListeners();

      return true;
    } catch (e) {
      if (!_isCurrent(generation, sessionToken)) {
        return false;
      }

      _errorMessage = e.toString().replaceFirst('Exception: ', '');

      _isSaving = false;

      notifyListeners();

      return false;
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void clearProfile() {
    _sessionToken++;
    _profile = null;
    _errorMessage = null;
    _isLoading = false;
    _isSaving = false;

    notifyListeners();
  }

  Future<void> _restoreCache(int generation, int sessionToken) async {
    if (_profile != null) return;

    final accountId = _cache.currentAccountId;
    if (accountId == null) return;

    final record = await _cache.read(
      accountId: accountId,
      resourceType: 'farmer_profile',
      resourceId: 'latest',
    );

    if (record == null || !_isCurrent(generation, sessionToken)) return;

    try {
      _profile = FarmerProfileModel.fromJson(record.data);
      _fromCache = true;
      notifyListeners();
    } catch (_) {
      // Corrupt payload: the network refresh will repair it.
    }
  }

  Future<void> _saveCache(
    FarmerProfileModel profile,
    int generation,
    int sessionToken,
  ) async {
    final accountId = _cache.currentAccountId;

    if (accountId == null || !_isCurrent(generation, sessionToken)) return;

    try {
      await _cache.write(
        accountId: accountId,
        resourceType: 'farmer_profile',
        resourceId: 'latest',
        data: profile.toJson(),
      );
    } catch (_) {
      // Caching is best effort and must never fail the user action.
    }
  }

  bool _isCurrent(int generation, int sessionToken) {
    return sessionToken == _sessionToken && isSessionActive(generation);
  }

  @override
  void resetForSessionChange() {
    _sessionToken++;
    _profile = null;
    _errorMessage = null;
    _isLoading = false;
    _isSaving = false;
    _fromCache = false;
  }

  @override
  void dispose() {
    _sessionToken++;
    super.dispose();
  }
}
