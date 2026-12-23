import 'package:dio/dio.dart';

import '../config/api_config.dart';
import '../storage/token_storage.dart';

/// Outcome of one silent session refresh attempt.
enum SessionRefreshResult {
  /// New tokens were obtained and stored.
  refreshed,

  /// The server definitively rejected the refresh credential (invalid,
  /// expired or revoked). The stored session has been cleared.
  rejected,

  /// The refresh could not be completed right now (offline, timeout,
  /// server error). The session is kept so it can be retried later.
  transient,

  /// There is no stored refresh credential.
  noSession,
}

/// Result of the HTTP exchange itself, classified by the transport layer.
class RefreshExchangeResult {
  const RefreshExchangeResult.success({
    required this.accessToken,
    this.refreshToken,
  }) : rejected = false;

  const RefreshExchangeResult.rejected()
    : accessToken = null,
      refreshToken = null,
      rejected = true;

  const RefreshExchangeResult.transient()
    : accessToken = null,
      refreshToken = null,
      rejected = false;

  final String? accessToken;
  final String? refreshToken;
  final bool rejected;
}

typedef RefreshExchange =
    Future<RefreshExchangeResult> Function(String refreshToken);

/// Coordinates silent access-token renewal.
///
/// Single-flight: any number of concurrent 401s share one refresh exchange,
/// so the rotating refresh token is never consumed twice.
class SessionRefresher {
  SessionRefresher({
    TokenStorage? tokenStorage,
    Dio? dio,
    this.exchange,
    this.timeout = const Duration(seconds: 20),
  }) : _tokenStorage = tokenStorage ?? TokenStorage(),
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: ApiConfig.baseUrl,
               connectTimeout: ApiConfig.connectTimeout,
               sendTimeout: ApiConfig.sendTimeout,
               receiveTimeout: ApiConfig.receiveTimeout,
               headers: const {
                 'Content-Type': 'application/json',
                 'Accept': 'application/json',
               },
             ),
           );

  /// Shared instance used by every [ApiClient]. Replaceable in tests.
  static SessionRefresher instance = SessionRefresher();

  final TokenStorage _tokenStorage;
  final Dio _dio;
  final RefreshExchange? exchange;
  final Duration timeout;

  /// Called once when the server definitively rejects the session.
  void Function()? onSessionExpired;

  Future<SessionRefreshResult>? _inFlight;

  /// Renews the session, joining an in-flight attempt when one exists.
  Future<SessionRefreshResult> refresh() {
    final existing = _inFlight;
    if (existing != null) return existing;

    final future = _performRefresh();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  Future<SessionRefreshResult> _performRefresh() async {
    String? refreshToken;

    try {
      refreshToken = await _tokenStorage.getRefreshToken();
    } catch (_) {
      return SessionRefreshResult.noSession;
    }

    if (refreshToken == null || refreshToken.trim().isEmpty) {
      return SessionRefreshResult.noSession;
    }

    late RefreshExchangeResult result;

    try {
      result = await (exchange ?? _httpExchange)(refreshToken).timeout(timeout);
    } catch (_) {
      // Transport failure, timeout or malformed payload: keep the session.
      return SessionRefreshResult.transient;
    }

    if (result.rejected) {
      try {
        await _tokenStorage.deleteToken();
      } catch (_) {
        // The in-memory session is still dropped by the caller.
      }
      return SessionRefreshResult.rejected;
    }

    final accessToken = result.accessToken?.trim() ?? '';
    if (accessToken.isEmpty) {
      return SessionRefreshResult.transient;
    }

    try {
      await _tokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: result.refreshToken,
      );
    } catch (_) {
      return SessionRefreshResult.transient;
    }

    return SessionRefreshResult.refreshed;
  }

  Future<RefreshExchangeResult> _httpExchange(String refreshToken) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        ApiConfig.refresh,
        data: {'refresh_token': refreshToken},
      );

      final data = response.data?['data'];
      if (response.statusCode == 200 && data is Map) {
        return RefreshExchangeResult.success(
          accessToken: data['access_token']?.toString(),
          refreshToken: data['refresh_token']?.toString(),
        );
      }

      return RefreshExchangeResult.transient();
    } on DioException catch (e) {
      final status = e.response?.statusCode ?? 0;
      final code = _authCode(e.response?.data);

      // An explicit backend authentication code is authoritative.
      if (code != null) {
        return _definitiveCodes.contains(code)
            ? const RefreshExchangeResult.rejected()
            : const RefreshExchangeResult.transient();
      }

      // Legacy backend without explicit codes: 401/403 mean the credential
      // itself was rejected. 400/404/422 (routing, schema or deployment
      // mismatch) and 5xx never end a session on their own.
      if (status == 401 || status == 403) {
        return const RefreshExchangeResult.rejected();
      }

      return const RefreshExchangeResult.transient();
    } catch (_) {
      return const RefreshExchangeResult.transient();
    }
  }

  /// Only these codes prove the refresh credential is unusable.
  static const Set<String> _definitiveCodes = {
    'refresh_token_invalid',
    'refresh_token_expired',
    'refresh_token_revoked',
  };

  /// Extracts an authentication error code from either a flat body
  /// (`{"code": ...}`) or a nested FastAPI detail (`{"detail": {"code": ...}}`).
  String? _authCode(Object? body) {
    if (body is! Map) return null;

    final direct = body['code'];
    if (direct is String && direct.isNotEmpty) return direct;

    final detail = body['detail'];
    if (detail is Map) {
      final nested = detail['code'];
      if (nested is String && nested.isNotEmpty) return nested;
    }

    return null;
  }
}
