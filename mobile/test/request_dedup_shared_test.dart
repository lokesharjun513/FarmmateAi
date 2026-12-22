import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/network/request_dedup.dart';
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
  group('RequestDedup shared instance (cross-provider)', () {
    test('is shared across repository instances', () async {
      final adapter = CountingAdapter();
      final apiClientA = ApiClient(tokenStorage: FakeTokenStorage())
        ..dio.httpClientAdapter = adapter;
      final apiClientB = ApiClient(tokenStorage: FakeTokenStorage())
        ..dio.httpClientAdapter = adapter;
      final repoA = FarmRepository(apiClient: apiClientA);
      final repoB = FarmRepository(apiClient: apiClientB);

      // Two separate repository instances share the same dedup slot.
      await Future.wait([repoA.getFarms(), repoB.getFarms()]);

      expect(adapter.callCount, 1);
    });

    test('clearAll drops every in-flight slot (session isolation)', () async {
      final adapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: adapter);

      // Start an in-flight request but do not await it yet.
      final inFlight = repo.getFarms();

      // Clear all slots — the in-flight future still makes its HTTP call,
      // and a new call after clearAll also makes a fresh HTTP call.
      RequestDedup.clearAll();

      // A new call after clearAll starts a fresh HTTP operation.
      await repo.getFarms();

      // 2 total: the original in-flight call + the new call after clearAll.
      expect(adapter.callCount, 2);

      // Await the original in-flight request.
      await inFlight;
    });

    test('same key shares one slot even across separate calls', () async {
      final adapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: adapter);

      final future1 = repo.getFarms();

      // Allow the microtask queue to register the dedup slot.
      await Future<void>.delayed(Duration.zero);

      // Same key — should share the existing slot, not create a new one.
      final future2 = repo.getFarms();

      await Future.wait([future1, future2]);
      expect(adapter.callCount, 1);
    });
  });

  group('RequestDedup completion ordering', () {
    test('all concurrent callers await the same completion', () async {
      final adapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: adapter);

      final results = <int>[];
      final futures = List.generate(5, (_) async {
        await repo.getFarms();
        results.add(adapter.callCount);
      });

      await Future.wait(futures);

      // All 5 callers see the same call count (one HTTP call).
      expect(results, [1, 1, 1, 1, 1]);
      expect(adapter.callCount, 1);
    });
  });
}
