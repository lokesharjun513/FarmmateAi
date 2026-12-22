import 'package:flutter/foundation.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/session/session_scoped_notifier.dart';
import '../data/crop_repository.dart';
import '../data/models/crop_recommendation_model.dart';

class CropRecommendationProvider extends ChangeNotifier
    with SessionScopedChangeNotifier {
  CropRecommendationProvider({CropRepository? repository})
    : _repository = repository ?? CropRepository() {
    initSessionScope();
  }

  final CropRepository _repository;

  int _requestId = 0;
  String? _farmId;
  DateTime? _plannedSowingDate;
  CropRecommendationModel? _recommendation;
  bool _isLoading = false;
  bool _hasLoaded = false;
  bool _isDisposed = false;
  String? _errorMessage;

  String? get farmId => _farmId;

  DateTime? get plannedSowingDate => _plannedSowingDate;

  CropRecommendationModel? get recommendation => _recommendation;

  List<RecommendedCropModel> get recommendedCrops =>
      List.unmodifiable(_recommendation?.recommendedCrops ?? const []);

  DateTime? get recommendedSowingDate => _recommendation?.recommendedSowingDate;

  bool get isLoading => _isLoading;

  bool get hasLoaded => _hasLoaded;

  bool get hasError =>
      _errorMessage != null && _errorMessage!.trim().isNotEmpty;

  String? get errorMessage => _errorMessage;

  bool get isEmpty => _hasLoaded && recommendedCrops.isEmpty;

  bool get isInitialLoading => _isLoading && !_hasLoaded;

  Future<void> loadRecommendations(
    String farmId, {
    DateTime? plannedSowingDate,
    bool forceRefresh = false,
  }) async {
    final normalizedFarmId = farmId.trim();

    if (normalizedFarmId.isEmpty) {
      _requestId += 1;
      _farmId = null;
      _plannedSowingDate = null;
      _recommendation = null;
      _isLoading = false;
      _hasLoaded = false;
      _errorMessage = 'Select a farm to get crop recommendations.';
      _notifyListeners();
      return;
    }

    final sameContext =
        normalizedFarmId == _farmId &&
        _sameDate(plannedSowingDate, _plannedSowingDate);

    if (!forceRefresh && sameContext && (_isLoading || _hasLoaded)) {
      return;
    }

    final generation = AuthSession.currentGeneration;
    final requestId = ++_requestId;
    final hadRecommendations = sameContext && _recommendation != null;

    _farmId = normalizedFarmId;
    _plannedSowingDate = plannedSowingDate;

    if (!hadRecommendations) {
      _recommendation = null;
      _hasLoaded = false;
    }

    _isLoading = true;
    _errorMessage = null;
    _notifyListeners();

    try {
      final recommendation = await _repository.getCropRecommendations(
        normalizedFarmId,
        sowingDate: plannedSowingDate,
      );

      if (!_isCurrent(generation, requestId, normalizedFarmId)) {
        return;
      }

      // An empty response must not wipe recommendations the farmer is
      // already looking at: keep the previous list and surface the empty
      // result as a recoverable error instead.
      if (hadRecommendations && recommendation.recommendedCrops.isEmpty) {
        _errorMessage = 'No new recommendations were returned for your farm.';
      } else {
        _recommendation = recommendation;
        _hasLoaded = true;
        _errorMessage = null;
      }
    } catch (error) {
      if (!_isCurrent(generation, requestId, normalizedFarmId)) {
        return;
      }

      if (!hadRecommendations) {
        _recommendation = null;
        _hasLoaded = false;
      }

      _errorMessage = _cleanError(error);
    } finally {
      if (_isCurrent(generation, requestId, normalizedFarmId)) {
        _isLoading = false;
        _notifyListeners();
      }
    }
  }

  Future<void> retry() async {
    final farmId = _farmId;

    if (farmId == null || farmId.isEmpty || _isLoading) {
      return;
    }

    await loadRecommendations(
      farmId,
      plannedSowingDate: _plannedSowingDate,
      forceRefresh: true,
    );
  }

  void clear() {
    _requestId += 1;
    _clearState();
    _notifyListeners();
  }

  void _clearState() {
    _farmId = null;
    _plannedSowingDate = null;
    _recommendation = null;
    _isLoading = false;
    _hasLoaded = false;
    _errorMessage = null;
  }

  @override
  void resetForSessionChange() {
    _requestId += 1;
    _clearState();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _requestId += 1;
    super.dispose();
  }

  bool _isCurrent(int generation, int requestId, String farmId) {
    return !_isDisposed &&
        isSessionActive(generation) &&
        requestId == _requestId &&
        _farmId == farmId;
  }

  bool _sameDate(DateTime? a, DateTime? b) {
    if (a == null || b == null) {
      return a == b;
    }

    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  void _notifyListeners() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  String _cleanError(Object error) {
    var message = error.toString().trim();

    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }

    return message.isEmpty
        ? 'Unable to generate crop recommendations. Please try again.'
        : message;
  }
}
