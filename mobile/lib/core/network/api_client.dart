import 'package:dio/dio.dart';
import '../session/auth_session.dart';
import '../session/session_refresher.dart';
import '../config/api_config.dart';
import '../storage/token_storage.dart';

class ApiClient {
  late final Dio dio;
  final TokenStorage _tokenStorage;

  /// Optional reachability observers used by the centralized connectivity
  /// controller. Any HTTP response proves the backend is reachable; only
  /// transport failures (no response) are reported as unreachable.
  final void Function()? onReachable;
  final void Function(Object error)? onUnreachable;

  ApiClient({
    TokenStorage? tokenStorage,
    Dio? dio,
    this.onReachable,
    this.onUnreachable,
  }) : _tokenStorage = tokenStorage ?? TokenStorage() {
    this.dio =
        dio ??
        Dio(
          BaseOptions(
            baseUrl: ApiConfig.baseUrl,
            connectTimeout: ApiConfig.connectTimeout,
            sendTimeout: ApiConfig.sendTimeout,
            receiveTimeout: ApiConfig.receiveTimeout,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
          ),
        );

    this.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final generation = AuthSession.currentGeneration;
          final token = await _tokenStorage.getToken();
          if (!AuthSession.isCurrentGeneration(generation)) {
            handler.reject(
              DioException.requestCancelled(
                requestOptions: options,
                reason: 'Session changed',
              ),
            );
            return;
          }
          if (options.method == 'GET' && options.cancelToken == null) {
            final cancellation = CancelToken()..requestOptions = options;
            options.cancelToken = cancellation;
            void cancel() {
              _release(options);
              cancellation.cancel('Session changed');
            }

            options.extra[_cancelKey] = cancel;
            AuthSession.instance.addListener(cancel);
          }
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          return handler.next(options);
        },
        onResponse: (response, handler) {
          _release(response.requestOptions);
          onReachable?.call();
          handler.next(response);
        },
        onError: (DioException e, handler) async {
          _release(e.requestOptions);
          if (CancelToken.isCancel(e)) return handler.next(e);
          if (e.response != null) {
            // Auth/validation/endpoint errors prove the service answered.
            onReachable?.call();
          } else {
            onUnreachable?.call(e);
          }

          final retry = await _retryAfterRefresh(e);
          if (retry != null) {
            return handler.resolve(retry);
          }

          final errorMessage = _handleDioError(e);
          return handler.next(
            DioException(
              requestOptions: e.requestOptions,
              error: errorMessage,
              response: e.response,
              type: e.type,
            ),
          );
        },
      ),
    );
  }

  static const _cancelKey = 'farmmate.sessionCancel';

  /// Marks a request that has already been replayed once after a refresh,
  /// so a second 401 can never start another refresh/retry cycle.
  static const _retriedKey = 'farmmate.authRetried';

  static const Set<String> _credentialEndpoints = {
    '/auth/login',
    '/auth/register',
    '/auth/refresh',
    '/auth/logout',
    '/auth/forgot-password',
    '/auth/verify-reset-otp',
    '/auth/resend-reset-otp',
    '/auth/reset-password',
    '/auth/verify-email-otp',
    '/auth/resend-email-otp',
  };

  /// Silently renews the session on a 401 and replays the request once.
  ///
  /// Returns the retried response, or null when the caller should handle
  /// the original error (no refresh token, transient refresh failure, or a
  /// credential endpoint).
  Future<Response<dynamic>?> _retryAfterRefresh(DioException error) async {
    final options = error.requestOptions;
    if (error.response?.statusCode != 401) return null;
    if (options.extra[_retriedKey] == true) return null;
    if (_credentialEndpoints.contains(options.path)) return null;

    final result = await SessionRefresher.instance.refresh();

    switch (result) {
      case SessionRefreshResult.refreshed:
        final token = await _tokenStorage.getToken();
        options.extra[_retriedKey] = true;
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        try {
          return await dio.fetch<dynamic>(options);
        } catch (_) {
          return null;
        }
      case SessionRefreshResult.rejected:
        SessionRefresher.instance.onSessionExpired?.call();
        return null;
      case SessionRefreshResult.transient:
      case SessionRefreshResult.noSession:
        return null;
    }
  }

  static void _release(RequestOptions options) {
    final cancel = options.extra.remove(_cancelKey) as void Function()?;
    if (cancel != null) AuthSession.instance.removeListener(cancel);
  }

  String _handleDioError(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return 'Unable to connect to FarmMate AI. Please check your internet connection.';
    }

    if (error.response != null) {
      final data = error.response?.data;
      if (data is Map<String, dynamic> && data.containsKey('message')) {
        return data['message'].toString();
      }
      switch (error.response?.statusCode) {
        case 400:
          return 'Bad request. Please check your inputs.';
        case 401:
          return 'Unauthorized. Please login again.';
        case 403:
          return 'Access forbidden.';
        case 404:
          return 'Requested resource not found.';
        case 422:
          return 'Validation error. Please check your information.';
        case 500:
          return 'Server error. Please try again later.';
        default:
          return 'Something went wrong. Please try again.';
      }
    }
    return 'An unexpected error occurred. Please try again.';
  }
}
