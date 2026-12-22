import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';

class FakeTokenStorage extends TokenStorage {
  @override
  Future<String?> getToken() async => 'test-token';
}

class CountingAdapter implements HttpClientAdapter {
  CountingAdapter();

  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': <dynamic>[]}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

FarmRepository buildRepositoryWith({required CountingAdapter adapter}) {
  final apiClient = ApiClient(tokenStorage: FakeTokenStorage());
  apiClient.dio.httpClientAdapter = adapter;
  return FarmRepository(apiClient: apiClient);
}

void main() {
  test('getFarms shares one HTTP call across 5 concurrent callers', () async {
    final adapter = CountingAdapter();
    final repo = buildRepositoryWith(adapter: adapter);

    // Simulate 5 widgets/screens triggering the same fetch at once.
    final futures = List.generate(5, (_) => repo.getFarms());

    await Future.wait(futures);

    expect(adapter.callCount, 1);
  });

  test('getFarms aftermath: sequential refresh triggers a fresh call', () async {
    final adapter = CountingAdapter();
    final repo = buildRepositoryWith(adapter: adapter);

    await repo.getFarms();
    expect(adapter.callCount, 1);

    // After completion the dedup slot is cleared, so a later call re-fetches.
    await repo.getFarms();
    expect(adapter.callCount, 2);
  });

  test('getFarms forceRefresh bypasses an in-flight dedup slot', () async {
    final adapter = CountingAdapter();
    final repo = buildRepositoryWith(adapter: adapter);

    // Fire a stale load and a forced load at the same moment.
    final results = await Future.wait<dynamic>([
      repo.getFarms(),
      repo.getFarms(forceRefresh: true),
    ]);

    expect(results, hasLength(2));

    // forceRefresh ignores the in-flight slot, so both hit the network.
    expect(adapter.callCount, 2);
  });
}
