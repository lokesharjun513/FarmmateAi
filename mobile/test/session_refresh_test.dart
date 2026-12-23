import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/session/session_refresher.dart';
import 'package:mobile/core/storage/token_storage.dart';

// ============================================================
// FAKES
// ============================================================

class _MemoryTokenStorage extends TokenStorage {
  _MemoryTokenStorage({this.access, this.refresh});

  String? access;
  String? refresh;

  @override
  Future<String?> getToken() async => access;

  @override
  Future<void> saveToken(String token) async => access = token;

  @override
  Future<String?> getRefreshToken() async => refresh;

  @override
  Future<void> saveRefreshToken(String token) async => refresh = token;

  @override
  Future<void> saveTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    access = accessToken;
    if (refreshToken != null && refreshToken.trim().isNotEmpty) {
      refresh = refreshToken;
    }
  }

  @override
  Future<void> deleteToken() async {
    access = null;
    refresh = null;
  }
}

class _MemorySecureStorage extends FlutterSecureStorage {
  const _MemorySecureStorage(this.values);

  final Map<String, String> values;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }
}

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.respond);

  final Future<ResponseBody> Function(RequestOptions options, int index)
  respond;

  int calls = 0;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return respond(options, calls++);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(int status, Map<String, dynamic> body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

ResponseBody _ok() => _jsonResponse(200, {'success': true, 'data': []});

ResponseBody _unauthorized() => _jsonResponse(401, {'detail': 'Unauthorized'});

// ============================================================
// HARNESS
// ============================================================

void main() {
  late _MemoryTokenStorage storage;

  SessionRefresher installRefresher(
    RefreshExchange exchange, {
    void Function()? onExpired,
  }) {
    final refresher = SessionRefresher(
      tokenStorage: storage,
      exchange: exchange,
    );
    refresher.onSessionExpired = onExpired;
    SessionRefresher.instance = refresher;
    return refresher;
  }

  ApiClient buildClient(_ScriptedAdapter adapter) {
    final client = ApiClient(tokenStorage: storage);
    client.dio.httpClientAdapter = adapter;
    return client;
  }

  setUp(() {
    storage = _MemoryTokenStorage(access: 'old-access', refresh: 'refresh-1');
  });

  tearDown(() {
    SessionRefresher.instance = SessionRefresher();
  });

  // ============================================================
  // HAPPY PATH
  // ============================================================

  test('valid access token never triggers a refresh', () async {
    var refreshCalls = 0;
    installRefresher((_) async {
      refreshCalls++;
      return const RefreshExchangeResult.success(accessToken: 'unused');
    });

    final adapter = _ScriptedAdapter((options, _) async => _ok());
    final client = buildClient(adapter);

    final response = await client.dio.get('/farms');

    expect(response.statusCode, 200);
    expect(refreshCalls, 0);
    expect(adapter.calls, 1);
  });

  test('expired access token is silently refreshed and retried once', () async {
    var refreshCalls = 0;
    installRefresher((token) async {
      refreshCalls++;
      expect(token, 'refresh-1');
      return const RefreshExchangeResult.success(
        accessToken: 'new-access',
        refreshToken: 'refresh-2',
      );
    });

    final adapter = _ScriptedAdapter((options, index) async {
      return options.headers['Authorization'] == 'Bearer new-access'
          ? _ok()
          : _unauthorized();
    });
    final client = buildClient(adapter);

    final response = await client.dio.get('/farms');

    expect(response.statusCode, 200);
    expect(refreshCalls, 1);
    expect(adapter.calls, 2);
    // Rotated pair is persisted.
    expect(storage.access, 'new-access');
    expect(storage.refresh, 'refresh-2');
  });

  // ============================================================
  // CONCURRENCY
  // ============================================================

  test('simultaneous 401s share a single refresh exchange', () async {
    var refreshCalls = 0;
    final gate = Completer<RefreshExchangeResult>();

    installRefresher((_) {
      refreshCalls++;
      return gate.future;
    });

    final adapter = _ScriptedAdapter((options, index) async {
      return options.headers['Authorization'] == 'Bearer new-access'
          ? _ok()
          : _unauthorized();
    });
    final client = buildClient(adapter);

    final futures = [
      for (var i = 0; i < 4; i++) client.dio.get('/farms?page=$i'),
    ];

    // Let every request fail with 401 and join the in-flight refresh.
    for (var i = 0; i < 200 && refreshCalls == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(refreshCalls, 1);

    gate.complete(
      const RefreshExchangeResult.success(
        accessToken: 'new-access',
        refreshToken: 'refresh-2',
      ),
    );

    final responses = await Future.wait(futures);

    expect(responses.every((item) => item.statusCode == 200), isTrue);
    expect(refreshCalls, 1);
    expect(adapter.calls, 8);
  });

  // ============================================================
  // REJECTION
  // ============================================================

  test('rejected refresh clears the session and reports expiry', () async {
    var expired = 0;
    installRefresher(
      (_) async => const RefreshExchangeResult.rejected(),
      onExpired: () => expired++,
    );

    final adapter = _ScriptedAdapter((options, _) async => _unauthorized());
    final client = buildClient(adapter);

    await expectLater(client.dio.get('/farms'), throwsA(isA<DioException>()));

    expect(expired, 1);
    expect(storage.access, isNull);
    expect(storage.refresh, isNull);
    // No retry after a definitive rejection.
    expect(adapter.calls, 1);
  });

  // ============================================================
  // TRANSIENT FAILURES
  // ============================================================

  test(
    'temporary refresh failure keeps the session and does not logout',
    () async {
      var expired = 0;
      installRefresher(
        (_) async => const RefreshExchangeResult.transient(),
        onExpired: () => expired++,
      );

      final adapter = _ScriptedAdapter((options, _) async => _unauthorized());
      final client = buildClient(adapter);

      await expectLater(client.dio.get('/farms'), throwsA(isA<DioException>()));

      expect(expired, 0);
      expect(storage.access, 'old-access');
      expect(storage.refresh, 'refresh-1');
      expect(adapter.calls, 1);
    },
  );

  test('refresh HTTP classification: network error is transient', () async {
    final refresher = SessionRefresher(
      tokenStorage: storage,
      dio: Dio()
        ..httpClientAdapter = _ScriptedAdapter((options, _) async {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        }),
    );

    expect(await refresher.refresh(), SessionRefreshResult.transient);
    expect(storage.refresh, 'refresh-1');
  });

  test('refresh HTTP classification: 401 is a definitive rejection', () async {
    final refresher = SessionRefresher(
      tokenStorage: storage,
      dio: Dio()
        ..httpClientAdapter = _ScriptedAdapter(
          (options, _) async => _unauthorized(),
        ),
    );

    expect(await refresher.refresh(), SessionRefreshResult.rejected);
    expect(storage.refresh, isNull);
  });

  test('refresh HTTP classification: 500 is transient', () async {
    final refresher = SessionRefresher(
      tokenStorage: storage,
      dio: Dio()
        ..httpClientAdapter = _ScriptedAdapter(
          (options, _) async => _jsonResponse(500, {'detail': 'boom'}),
        ),
    );

    expect(await refresher.refresh(), SessionRefreshResult.transient);
    expect(storage.refresh, 'refresh-1');
  });

  test('refresh HTTP classification: 404 and 422 are transient', () async {
    for (final status in [400, 404, 422]) {
      storage
        ..access = 'old-access'
        ..refresh = 'refresh-1';
      final refresher = SessionRefresher(
        tokenStorage: storage,
        dio: Dio()
          ..httpClientAdapter = _ScriptedAdapter(
            (options, _) async => _jsonResponse(status, {'detail': 'nope'}),
          ),
      );

      expect(
        await refresher.refresh(),
        SessionRefreshResult.transient,
        reason: 'status $status must not end the session',
      );
      expect(storage.refresh, 'refresh-1');
    }
  });

  test(
    'refresh HTTP classification: explicit auth codes are definitive',
    () async {
      storage
        ..access = 'old-access'
        ..refresh = 'refresh-1';
      final refresher = SessionRefresher(
        tokenStorage: storage,
        dio: Dio()
          ..httpClientAdapter = _ScriptedAdapter(
            (options, _) async => _jsonResponse(401, {
              'success': false,
              'message': 'Invalid or expired session.',
              'code': 'refresh_token_expired',
            }),
          ),
      );

      expect(await refresher.refresh(), SessionRefreshResult.rejected);
      expect(storage.refresh, isNull);
    },
  );

  test('refresh HTTP classification: unknown codes stay transient', () async {
    final refresher = SessionRefresher(
      tokenStorage: storage,
      dio: Dio()
        ..httpClientAdapter = _ScriptedAdapter(
          (options, _) async => _jsonResponse(401, {
            'detail': {'code': 'gateway_auth_misconfigured'},
          }),
        ),
    );

    expect(await refresher.refresh(), SessionRefreshResult.transient);
    expect(storage.refresh, 'refresh-1');
  });

  // ============================================================
  // NO LOOPS / NO SESSION
  // ============================================================

  test('a retried request that fails again never refreshes twice', () async {
    var refreshCalls = 0;
    installRefresher((_) async {
      refreshCalls++;
      return const RefreshExchangeResult.success(
        accessToken: 'new-access',
        refreshToken: 'refresh-2',
      );
    });

    // Even with the new token the endpoint answers 401.
    final adapter = _ScriptedAdapter((options, _) async => _unauthorized());
    final client = buildClient(adapter);

    await expectLater(client.dio.get('/farms'), throwsA(isA<DioException>()));

    expect(refreshCalls, 1);
    expect(adapter.calls, 2);
  });

  test('no stored refresh token means no refresh attempt', () async {
    storage.refresh = null;
    var refreshCalls = 0;
    var expired = 0;
    installRefresher((_) async {
      refreshCalls++;
      return const RefreshExchangeResult.transient();
    }, onExpired: () => expired++);

    final adapter = _ScriptedAdapter((options, _) async => _unauthorized());
    final client = buildClient(adapter);

    await expectLater(client.dio.get('/farms'), throwsA(isA<DioException>()));

    expect(refreshCalls, 0);
    expect(expired, 0);
    expect(adapter.calls, 1);
  });

  // ============================================================
  // STORAGE
  // ============================================================

  test('logout cleanup removes both stored tokens', () async {
    final values = <String, String>{};
    final tokenStorage = TokenStorage(
      secureStorage: _MemorySecureStorage(values),
    );

    await tokenStorage.saveTokens(
      accessToken: 'access',
      refreshToken: 'refresh',
    );
    expect(await tokenStorage.getToken(), 'access');
    expect(await tokenStorage.getRefreshToken(), 'refresh');

    await tokenStorage.deleteToken();

    expect(await tokenStorage.getToken(), isNull);
    expect(await tokenStorage.getRefreshToken(), isNull);
  });
}
