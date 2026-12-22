import 'package:flutter/material.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../data/onboarding_repository.dart';

enum OnboardingStatus { initial, loading, completed, required, error }

class OnboardingProvider extends ChangeNotifier
    with SessionScopedChangeNotifier {
  final OnboardingRepository _repository;

  OnboardingStatus _status = OnboardingStatus.initial;

  bool _hasProfile = false;
  String? _errorMessage;
  int _requestId = 0;

  OnboardingProvider({required this._repository}) {
    initSessionScope();
  }

  // ============================================================
  // GETTERS
  // ============================================================

  OnboardingStatus get status => _status;

  bool get hasProfile => _hasProfile;

  bool get needsOnboarding => !_hasProfile;

  String? get errorMessage => _errorMessage;

  bool get isLoading => _status == OnboardingStatus.loading;

  bool get hasError => _status == OnboardingStatus.error;

  bool get isCompleted => _status == OnboardingStatus.completed;

  // ============================================================
  // CHECK PROFILE
  // ============================================================

  Future<bool> checkProfileExists() async {
    final generation = AuthSession.currentGeneration;
    final requestId = ++_requestId;

    _status = OnboardingStatus.loading;
    _errorMessage = null;

    notifyListeners();

    try {
      final hasProfile = await _repository.checkProfileExists();

      if (!_isCurrent(generation, requestId)) {
        return false;
      }

      _hasProfile = hasProfile;

      _status = _hasProfile
          ? OnboardingStatus.completed
          : OnboardingStatus.required;

      notifyListeners();

      return _hasProfile;
    } catch (e) {
      if (!_isCurrent(generation, requestId)) {
        return false;
      }

      _hasProfile = false;

      _errorMessage = e.toString().replaceFirst('Exception: ', '');

      _status = OnboardingStatus.error;

      notifyListeners();

      return false;
    }
  }

  // ============================================================
  // REFRESH PROFILE STATUS
  // ============================================================

  Future<bool> refresh() async {
    return checkProfileExists();
  }

  // ============================================================
  // MARK ONBOARDING COMPLETE
  // ============================================================

  void markOnboardingComplete() {
    _hasProfile = true;
    _errorMessage = null;
    _status = OnboardingStatus.completed;

    notifyListeners();
  }

  // ============================================================
  // RESET
  // ============================================================

  void reset() {
    _requestId++;
    _hasProfile = false;
    _errorMessage = null;
    _status = OnboardingStatus.initial;

    notifyListeners();
  }

  bool _isCurrent(int generation, int requestId) {
    return requestId == _requestId && isSessionActive(generation);
  }

  @override
  void resetForSessionChange() {
    _requestId++;
    _hasProfile = false;
    _errorMessage = null;
    _status = OnboardingStatus.initial;
  }

  @override
  void dispose() {
    _requestId++;
    super.dispose();
  }

  // ============================================================
  // CLEAR ERROR
  // ============================================================

  void clearError() {
    _errorMessage = null;

    if (_status == OnboardingStatus.error) {
      _status = _hasProfile
          ? OnboardingStatus.completed
          : OnboardingStatus.required;
    }

    notifyListeners();
  }
}
