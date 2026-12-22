import 'package:dio/dio.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/api_client.dart';
import 'models/notification_model.dart';
import 'models/notification_preferences_model.dart';

class NotificationRepository {
  NotificationRepository({ApiClient? apiClient})
    : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  Future<List<AppNotification>> list({bool unreadOnly = false}) async {
    try {
      final response = await _apiClient.dio.get(
        unreadOnly ? ApiConfig.notificationsUnread : ApiConfig.notifications,
      );

      final data = _unwrap(response.data);

      if (data is! List) {
        throw Exception('Unexpected notifications response.');
      }

      return data
          .whereType<Map>()
          .map((item) => AppNotification.fromJson(item.cast<String, dynamic>()))
          .toList();
    } on DioException catch (error) {
      throw Exception(_message(error, 'Unable to load notifications.'));
    }
  }

  Future<int> unreadCount() async {
    try {
      final response = await _apiClient.dio.get(
        ApiConfig.notificationsUnreadCount,
      );

      final data = _unwrap(response.data);

      if (data is Map) {
        return (data['unread_count'] as num?)?.toInt() ?? 0;
      }

      return 0;
    } on DioException catch (error) {
      throw Exception(_message(error, 'Unable to load unread count.'));
    }
  }

  Future<AppNotification> markRead(String id) async {
    try {
      final response = await _apiClient.dio.patch(
        ApiConfig.notificationRead(id),
      );

      final data = _unwrap(response.data);

      if (data is Map) {
        return AppNotification.fromJson(data.cast<String, dynamic>());
      }

      throw Exception('Unexpected notification response.');
    } on DioException catch (error) {
      throw Exception(_message(error, 'Unable to mark notification as read.'));
    }
  }

  Future<void> markAllRead() async {
    try {
      await _apiClient.dio.patch(ApiConfig.notificationsReadAll);
    } on DioException catch (error) {
      throw Exception(
        _message(error, 'Unable to mark all notifications as read.'),
      );
    }
  }

  // ============================================================
  // PREFERENCES
  // ============================================================

  Future<NotificationPreferencesModel> getPreferences() async {
    try {
      final response = await _apiClient.dio.get(
        ApiConfig.notificationsPreferences,
      );

      final data = _unwrap(response.data);

      if (data is Map) {
        return NotificationPreferencesModel.fromJson(
          data.cast<String, dynamic>(),
        );
      }

      throw Exception('Unexpected notification preferences response.');
    } on DioException catch (error) {
      throw Exception(_message(error, 'Unable to load notification settings.'));
    }
  }

  Future<NotificationPreferencesModel> updatePreferences(
    Map<String, dynamic> changes,
  ) async {
    try {
      final response = await _apiClient.dio.patch(
        ApiConfig.notificationsPreferences,
        data: changes,
      );

      final data = _unwrap(response.data);

      if (data is Map) {
        return NotificationPreferencesModel.fromJson(
          data.cast<String, dynamic>(),
        );
      }

      throw Exception('Unexpected notification preferences response.');
    } on DioException catch (error) {
      throw Exception(_message(error, 'Unable to save notification settings.'));
    }
  }

  dynamic _unwrap(dynamic responseData) {
    if (responseData is Map && responseData['success'] == true) {
      return responseData['data'];
    }

    if (responseData is Map) {
      final message = responseData['message']?.toString();

      if (message != null && message.trim().isNotEmpty) {
        throw Exception(message);
      }
    }

    throw Exception('Unexpected response from FarmMate.');
  }

  String _message(DioException error, String fallback) {
    final injected = error.error;

    if (injected is String && injected.trim().isNotEmpty) {
      return injected;
    }

    return fallback;
  }
}
