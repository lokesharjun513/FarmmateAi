// lib/features/farmer/data/farmer_repository.dart

import 'package:dio/dio.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/request_dedup.dart';
import 'models/farmer_profile_model.dart';

/// Raised when the backend reports that a farmer profile already exists
/// for the authenticated user (HTTP 409).
///
/// Onboarding treats this as a recoverable race: it refreshes the profile
/// and continues with an idempotent update instead of creating a duplicate.
class FarmerProfileAlreadyExistsException implements Exception {
  const FarmerProfileAlreadyExistsException();

  @override
  String toString() {
    return 'Farmer profile already exists.';
  }
}

class FarmerRepository {
  final ApiClient _apiClient;
  final RequestDedup _dedup;

  FarmerRepository({ApiClient? apiClient, RequestDedup? dedup})
    : _apiClient = apiClient ?? ApiClient(),
      _dedup = dedup ?? RequestDedup();

  // ============================================================
  // GET FARMER PROFILE
  // ============================================================

  Future<FarmerProfileModel?> getProfile({bool forceRefresh = false}) {
    const key = 'farmer_repository:get_profile';

    return _dedup.execute(key, _getProfileImpl, forceRefresh: forceRefresh);
  }

  Future<FarmerProfileModel?> _getProfileImpl() async {
    try {
      final response = await _apiClient.dio.get(ApiConfig.farmerProfile);

      final data = response.data;

      if (data is Map<String, dynamic>) {
        if (data['success'] == true && data['data'] != null) {
          return FarmerProfileModel.fromJson(
            data['data'] as Map<String, dynamic>,
          );
        }

        final message = data['message']?.toString() ?? '';

        if (message == 'Farmer profile not found.') {
          return null;
        }

        throw Exception(
          message.isNotEmpty ? message : 'Unable to retrieve farmer profile.',
        );
      }

      throw Exception('Invalid profile response.');
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return null;
      }

      throw Exception(
        _getDioErrorMessage(e, fallback: 'Unable to retrieve farmer profile.'),
      );
    }
  }

  // ============================================================
  // CREATE FARMER PROFILE
  // ============================================================

  Future<FarmerProfileModel> createProfile({
    required String preferredLanguage,
    required int experienceYears,
    bool completeOnboarding = false,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        ApiConfig.farmerProfile,
        data: {
          'preferred_language': preferredLanguage,
          'experience_years': experienceYears,
          if (completeOnboarding) 'complete_onboarding': true,
        },
      );

      final data = response.data;

      if (data is Map<String, dynamic> &&
          data['success'] == true &&
          data['data'] != null) {
        return FarmerProfileModel.fromJson(
          data['data'] as Map<String, dynamic>,
        );
      }

      final message = data is Map<String, dynamic>
          ? data['message']?.toString()
          : null;

      throw Exception(
        message?.isNotEmpty == true
            ? message!
            : 'Unable to create farmer profile.',
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) {
        throw const FarmerProfileAlreadyExistsException();
      }

      throw Exception(
        _getDioErrorMessage(e, fallback: 'Unable to create farmer profile.'),
      );
    }
  }

  // ============================================================
  // UPDATE FARMER PROFILE
  // ============================================================

  Future<FarmerProfileModel> updateProfile({
    required String preferredLanguage,
    required int experienceYears,
    bool completeOnboarding = false,
  }) async {
    try {
      final response = await _apiClient.dio.patch(
        ApiConfig.farmerProfile,
        data: {
          'preferred_language': preferredLanguage,
          'experience_years': experienceYears,
          if (completeOnboarding) 'complete_onboarding': true,
        },
      );

      final data = response.data;

      if (data is Map<String, dynamic> &&
          data['success'] == true &&
          data['data'] != null) {
        return FarmerProfileModel.fromJson(
          data['data'] as Map<String, dynamic>,
        );
      }

      final message = data is Map<String, dynamic>
          ? data['message']?.toString()
          : null;

      throw Exception(
        message?.isNotEmpty == true
            ? message!
            : 'Unable to update farmer profile.',
      );
    } on DioException catch (e) {
      throw Exception(
        _getDioErrorMessage(e, fallback: 'Unable to update farmer profile.'),
      );
    }
  }

  // ============================================================
  // DIO ERROR MESSAGE
  // ============================================================

  String _getDioErrorMessage(DioException error, {required String fallback}) {
    final responseData = error.response?.data;

    if (responseData is Map<String, dynamic>) {
      final message = responseData['message'];

      if (message != null && message.toString().isNotEmpty) {
        return message.toString();
      }

      final detail = responseData['detail'];

      if (detail != null && detail.toString().isNotEmpty) {
        return detail.toString();
      }
    }

    if (error.message != null && error.message!.isNotEmpty) {
      return error.message!;
    }

    return fallback;
  }
}
