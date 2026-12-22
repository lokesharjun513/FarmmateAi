import 'dart:io' show HttpDate;

import 'package:dio/dio.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/api_client.dart';
import 'models/task_models.dart';

/// Error surfaced by task/schedule calls.
///
/// Keeps the HTTP status and stable backend code so the provider can
/// distinguish a stale-schedule conflict (409) from a network failure or
/// an authorization problem.
class TaskApiException implements Exception {
  const TaskApiException(
    this.message, {
    this.statusCode,
    this.code,
    this.retryAfter,
  });

  final String message;
  final int? statusCode;
  final String? code;

  /// Server-requested delay (HTTP Retry-After), when present and valid.
  final Duration? retryAfter;

  bool get isConflict => statusCode == 409 || code == 'schedule_conflict';

  /// A missing/expired session: pause and wait for re-authentication.
  bool get isAuthenticationFailure => statusCode == 401;

  /// Authenticated but not allowed: retrying cannot fix this.
  bool get isAuthorizationFailure => statusCode == 403;

  bool get isUnauthorized => isAuthenticationFailure || isAuthorizationFailure;

  bool get isNetworkFailure =>
      statusCode == null &&
      (message.toLowerCase().contains('connect') ||
          message.toLowerCase().contains('internet') ||
          message.toLowerCase().contains('network'));

  @override
  String toString() => message;
}

class TaskRepository {
  TaskRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  // ============================================================
  // READS
  // ============================================================

  Future<TasksOverviewModel> getOverview() async {
    final data = await _get(ApiConfig.scheduleTasks);
    return TasksOverviewModel.fromJson(data);
  }

  Future<FarmTaskSummaryModel> getFarmSummary(String farmId) async {
    final data = await _get(ApiConfig.farmTaskSummary(farmId));
    return FarmTaskSummaryModel.fromJson(data);
  }

  Future<ScheduleTimelineModel> getFarmTimeline(String farmId) async {
    final data = await _get(ApiConfig.farmTimeline(farmId));
    return ScheduleTimelineModel.fromJson(data);
  }

  Future<CropScheduleModel> getCropSchedule(String cropId) async {
    final data = await _get(ApiConfig.cropSchedule(cropId));
    return CropScheduleModel.fromJson(data);
  }

  Future<FarmActivityItemModel> getActivity(String activityId) async {
    final data = await _get(ApiConfig.activitySchedule(activityId));
    return FarmActivityItemModel.fromJson(data);
  }

  Future<List<ActivityHistoryEventModel>> getActivityHistory(
    String activityId,
  ) async {
    final response = await _request(
      () => _apiClient.dio.get(ApiConfig.activityHistory(activityId)),
    );

    final list = _unwrapList(response.data);

    return list
        .whereType<Map>()
        .map(
          (item) =>
              ActivityHistoryEventModel.fromJson(item.cast<String, dynamic>()),
        )
        .toList();
  }

  // ============================================================
  // ACTIVITY MUTATIONS
  // ============================================================

  Future<ScheduleMutationResultModel> rescheduleActivity({
    required String activityId,
    required DateTime scheduledDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    final data = await _patch(ApiConfig.activityReschedule(activityId), {
      'scheduled_date': formatIsoDate(scheduledDate),
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
      'note': ?note,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> completeActivity({
    required String activityId,
    DateTime? completedDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    final data = await _patch(ApiConfig.activityScheduleComplete(activityId), {
      if (completedDate != null) 'completed_date': formatIsoDate(completedDate),
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
      'note': ?note,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> skipActivity({
    required String activityId,
    required TaskSkipReason reason,
    String? reasonNote,
    int? expectedRevision,
    String? operationId,
  }) async {
    final data = await _patch(ApiConfig.activityScheduleSkip(activityId), {
      'skip_reason': reason.wireValue,
      'skip_reason_note': ?reasonNote,
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> restoreActivity({
    required String activityId,
    int? expectedRevision,
    String? operationId,
  }) async {
    final data = await _patch(ApiConfig.activityRestore(activityId), {
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> reopenActivity({
    required String activityId,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    final data = await _patch(ApiConfig.activityReopen(activityId), {
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
      'note': ?note,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> correctActivity({
    required String activityId,
    required DateTime completedDate,
    required String note,
    int? expectedRevision,
    String? operationId,
  }) async {
    final data = await _patch(ApiConfig.activityCorrect(activityId), {
      'completed_date': formatIsoDate(completedDate),
      'note': note,
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> setActivityReminderTime({
    required String activityId,
    required int hour,
    required int minute,
    int? expectedRevision,
    String? operationId,
  }) async {
    final data = await _patch(ApiConfig.activityReminder(activityId), {
      'reminder_hour': hour,
      'reminder_minute': minute,
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  // ============================================================
  // STAGE MUTATIONS
  // ============================================================

  Future<Map<String, dynamic>> startStage({
    required String stageId,
    DateTime? startedOn,
    int? expectedRevision,
    String? operationId,
  }) async {
    return _patch(ApiConfig.stageStart(stageId), {
      if (startedOn != null) 'started_on': formatIsoDate(startedOn),
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
    });
  }

  Future<ScheduleMutationResultModel> rescheduleStage({
    required String stageId,
    required DateTime plannedStartDate,
    DateTime? plannedEndDate,
    int? expectedRevision,
    String? operationId,
  }) async {
    final data = await _patch(ApiConfig.stageReschedule(stageId), {
      'planned_start_date': formatIsoDate(plannedStartDate),
      if (plannedEndDate != null)
        'planned_end_date': formatIsoDate(plannedEndDate),
      'expected_revision': ?expectedRevision,
      'client_operation_id': ?operationId,
    });

    return ScheduleMutationResultModel.fromJson(data);
  }

  // ============================================================
  // BULK / AI
  // ============================================================

  Future<BulkPreviewModel> previewBulk(
    String cropId,
    List<ScheduleChangeInput> changes,
  ) async {
    final data = await _post(ApiConfig.schedulePreview(cropId), {
      'changes': changes.map((item) => item.toJson()).toList(),
    });

    return BulkPreviewModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> applyBulk(
    String cropId, {
    required List<ScheduleChangeInput> changes,
    required int expectedRevision,
    required String operationId,
    String? note,
  }) async {
    final data = await _post(ApiConfig.scheduleApply(cropId), {
      'changes': changes.map((item) => item.toJson()).toList(),
      'expected_revision': expectedRevision,
      'client_operation_id': operationId,
      'note': ?note,
    });

    return ScheduleMutationResultModel(
      cropSeasonId: data['crop_season_id']?.toString() ?? '',
      scheduleRevision: (data['schedule_revision'] as num?)?.toInt() ?? 0,
      replayed: data['replayed'] == true,
      message: 'Schedule updated.',
    );
  }

  Future<AIProposalModel> proposeAiSchedule(
    String cropId, {
    String? triggerActivityId,
    String? observation,
  }) async {
    final data = await _post(
      ApiConfig.scheduleAiProposal(cropId),
      {'trigger_activity_id': ?triggerActivityId, 'observation': ?observation},
      receiveTimeout: ApiConfig.aiRequestTimeout,
    );

    return AIProposalModel.fromJson(data);
  }

  Future<ScheduleMutationResultModel> confirmAiSchedule(
    String cropId, {
    required List<ScheduleChangeInput> changes,
    required int baseRevision,
    required String operationId,
    String? rationale,
  }) async {
    final data = await _post(ApiConfig.scheduleAiConfirm(cropId), {
      'changes': changes.map((item) => item.toJson()).toList(),
      'base_revision': baseRevision,
      'client_operation_id': operationId,
      'rationale': ?rationale,
    });

    return ScheduleMutationResultModel(
      cropSeasonId: data['crop_season_id']?.toString() ?? '',
      scheduleRevision: (data['schedule_revision'] as num?)?.toInt() ?? 0,
      replayed: data['replayed'] == true,
      message: 'AI schedule applied.',
    );
  }

  // ============================================================
  // TRANSPORT
  // ============================================================

  Future<Map<String, dynamic>> _get(String path) async {
    final response = await _request(() => _apiClient.dio.get(path));
    return _unwrap(response.data);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    Duration? receiveTimeout,
  }) async {
    final response = await _request(
      () => _apiClient.dio.post(
        path,
        data: body,
        options: receiveTimeout == null
            ? null
            : Options(receiveTimeout: receiveTimeout),
      ),
    );

    return _unwrap(response.data);
  }

  Future<Map<String, dynamic>> _patch(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _request(
      () => _apiClient.dio.patch(path, data: body),
    );

    return _unwrap(response.data);
  }

  Future<Response<dynamic>> _request(
    Future<Response<dynamic>> Function() call,
  ) async {
    try {
      return await call();
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  TaskApiException _mapError(DioException error) {
    final responseData = error.response?.data;

    String? code;
    String? message;

    if (responseData is Map) {
      code = responseData['code']?.toString();
      message = responseData['message']?.toString();
    }

    if (message == null || message.trim().isEmpty) {
      final injected = error.error;

      if (injected is String && injected.trim().isNotEmpty) {
        message = injected;
      }
    }

    final type = error.type;

    if (type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.sendTimeout ||
        type == DioExceptionType.receiveTimeout ||
        type == DioExceptionType.connectionError) {
      message ??= 'No internet connection. Changes will wait to sync.';
    } else if (type == DioExceptionType.cancel) {
      message ??= 'Request cancelled.';
    } else {
      message ??= 'Something went wrong. Please try again.';
    }
    return TaskApiException(
      message,
      statusCode: error.response?.statusCode,
      code: code,
      retryAfter: parseRetryAfter(error.response?.headers.value('retry-after')),
    );
  }

  /// Parses HTTP Retry-After (delta seconds or HTTP-date).
  ///
  /// Returns null for missing, invalid, or already-expired values.
  static Duration? parseRetryAfter(String? raw, {DateTime? now}) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;

    final seconds = int.tryParse(value);
    if (seconds != null) {
      return seconds > 0 ? Duration(seconds: seconds) : null;
    }

    try {
      final date = HttpDate.parse(value);
      final delay = date.difference(now ?? DateTime.now());
      return delay > Duration.zero ? delay : null;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _unwrap(dynamic responseData) {
    if (responseData is Map) {
      final data = Map<String, dynamic>.from(responseData);

      if (data['success'] == true && data['data'] is Map) {
        return Map<String, dynamic>.from(data['data'] as Map);
      }

      final message = data['message']?.toString();

      if (message != null && message.trim().isNotEmpty) {
        throw TaskApiException(message);
      }
    }

    throw const TaskApiException('Unexpected response from FarmMate.');
  }

  List<dynamic> _unwrapList(dynamic responseData) {
    if (responseData is Map) {
      final data = Map<String, dynamic>.from(responseData);

      if (data['success'] == true && data['data'] is List) {
        return data['data'] as List;
      }

      final message = data['message']?.toString();

      if (message != null && message.trim().isNotEmpty) {
        throw TaskApiException(message);
      }
    }

    throw const TaskApiException('Unexpected response from FarmMate.');
  }
}
