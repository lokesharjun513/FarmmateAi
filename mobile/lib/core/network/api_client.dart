import 'package:dio/dio.dart';
import '../session/auth_session.dart';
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
        onError: (DioException e, handler) {
          _release(e.requestOptions);
          if (CancelToken.isCancel(e)) return handler.next(e);
          if (e.response != null) {
            // Auth/validation/endpoint errors prove the service answered.
            onReachable?.call();
          } else {
            onUnreachable?.call(e);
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
