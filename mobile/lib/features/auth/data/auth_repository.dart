import 'package:dio/dio.dart';
import '../../../core/config/api_config.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/request_dedup.dart';
import 'auth_error_mapper.dart';
import 'models/auth_response.dart';
import 'models/user_model.dart';

class AuthRepository {
  final ApiClient _apiClient;
  final RequestDedup _dedup;

  AuthRepository({ApiClient? apiClient, RequestDedup? dedup})
    : _apiClient = apiClient ?? ApiClient(),
      _dedup = dedup ?? RequestDedup.shared;

  Future<RegistrationData> register({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        ApiConfig.register,
        data: {
          'full_name': fullName,
          'mobile': mobile,
          'email': email,
          'password': password,
        },
      );

      final authResponse = AuthResponse<RegistrationData>.fromJson(
        response.data,
        (json) => RegistrationData.fromJson(json as Map<String, dynamic>),
      );

      if (authResponse.success && authResponse.data != null) {
        return authResponse.data!;
      } else {
        throw AuthException(
          AuthErrorMapper.messageFor(
            authResponse.message,
            unknownMessage: 'Registration failed. Please try again.',
          ),
        );
      }
    } on DioException catch (e) {
      throw AuthException(
        AuthErrorMapper.fromDio(
          e,
          unknownMessage: 'Registration failed. Please try again.',
        ),
      );
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        AuthErrorMapper.messageFor(
          e,
          unknownMessage: 'Registration failed. Please try again.',
        ),
      );
    }
  }

  Future<LoginData> login({
    required String identifier,
    required String password,
  }) async {
    try {
      final response = await _apiClient.dio.post(
        ApiConfig.login,
        data: {'identifier': identifier, 'password': password},
      );

      final authResponse = AuthResponse<LoginData>.fromJson(
        response.data,
        (json) => LoginData.fromJson(json as Map<String, dynamic>),
      );

      if (authResponse.success && authResponse.data != null) {
        return authResponse.data!;
      } else {
        throw AuthException(
          AuthErrorMapper.messageFor(
            authResponse.message,
            unknownMessage: 'Login failed. Please try again.',
          ),
        );
      }
    } on DioException catch (e) {
      throw AuthException(
        AuthErrorMapper.fromDio(
          e,
          unknownMessage: 'Login failed. Please try again.',
        ),
      );
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        AuthErrorMapper.messageFor(
          e,
          unknownMessage: 'Login failed. Please try again.',
        ),
      );
    }
  }

  /// Shares the in-flight session lookup across concurrent callers
  /// (app startup + splash + multiple screens can all request /me).
  Future<UserModel> getMe({bool forceRefresh = false}) {
    const key = 'auth_repository:get_me';

    return _dedup.execute(key, _getMeImpl, forceRefresh: forceRefresh);
  }

  Future<UserModel> _getMeImpl() async {
    try {
      final response = await _apiClient.dio.get(ApiConfig.me);

      final authResponse = AuthResponse<UserModel>.fromJson(
        response.data,
        (json) => UserModel.fromJson(json as Map<String, dynamic>),
      );

      if (authResponse.success && authResponse.data != null) {
        return authResponse.data!;
      } else {
        throw AuthException(
          AuthErrorMapper.messageFor(
            authResponse.message,
            unknownMessage: 'Session verification failed.',
          ),
        );
      }
    } on DioException catch (e) {
      throw AuthException(
        AuthErrorMapper.fromDio(
          e,
          unknownMessage: 'Session verification failed.',
        ),
      );
    } catch (e) {
      if (e is AuthException) rethrow;
      throw AuthException(
        AuthErrorMapper.messageFor(
          e,
          unknownMessage: 'Session verification failed.',
        ),
      );
    }
  }

  // ============================================================
  // PASSWORD RESET
  // ============================================================

  Future<Map<String, dynamic>> forgotPassword({
    required String identifier,
  }) async {
    final response = await _apiClient.dio.post(
      ApiConfig.forgotPassword,
      data: {'identifier': identifier},
    );
    return response.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    final response = await _apiClient.dio.post(
      ApiConfig.verifyResetOtp,
      data: {'identifier': email, 'otp': otp},
    );
    return response.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    final response = await _apiClient.dio.post(
      ApiConfig.resetPassword,
      data: {'reset_token': resetToken, 'new_password': newPassword},
    );
    return response.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resendResetOtp({required String email}) async {
    final response = await _apiClient.dio.post(
      ApiConfig.resendResetOtp,
      data: {'identifier': email},
    );
    return response.data as Map<String, dynamic>;
  }

  /// Best-effort server-side revocation of the refresh credential.
  ///
  /// Session state is cleared locally regardless of the outcome.
  Future<void> revokeRefreshToken(String refreshToken) async {
    await _apiClient.dio.post(
      ApiConfig.logout,
      data: {'refresh_token': refreshToken},
    );
  }

  // ============================================================
  // EMAIL VERIFICATION (Registration)
  // ============================================================

  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    final response = await _apiClient.dio.post(
      ApiConfig.verifyEmailOtp,
      data: {'identifier': email, 'otp': otp},
    );
    return response.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> resendEmailOtp({required String email}) async {
    final response = await _apiClient.dio.post(
      ApiConfig.resendEmailOtp,
      data: {'identifier': email},
    );
    return response.data as Map<String, dynamic>;
  }
}
