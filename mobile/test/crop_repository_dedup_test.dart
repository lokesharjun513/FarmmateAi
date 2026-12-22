import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';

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
    final requestPath = options.path;

    // getCropRecommendations expects {success, data:{...}} (an object),
    // the list endpoints expect {success, data:[...]}.
    final isObject = requestPath.contains('recommend');

    String? responseFarmId;
    if (isObject && options.data is Map) {
        responseFarmId = options.data['farm_id']?.toString();
    }

    final body = isObject
        ? {
            'success': true,
            'data': {
              'farm_id': responseFarmId ?? 'farm-1',
              'recommended_crops': [
                {
                  'crop_name': 'Rice',
                  'confidence': 85,
                  'reason': 'Suitable for the season',
                }
              ],
              'confidence_scores': <String, dynamic>{},
            }
          }
        : {'success': true, 'data': <dynamic>[]};

    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

CropRepository buildRepositoryWith({required CountingAdapter adapter}) {
  final apiClient = ApiClient(tokenStorage: FakeTokenStorage());
  apiClient.dio.httpClientAdapter = adapter;
  return CropRepository(apiClient: apiClient);
}

void main() {
  group('getCropSeasons', () {
    test('shares one HTTP call across concurrent callers for the same farm',
        () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait(List.generate(5, (_) => repo.getCropSeasons('farm-1')));

      expect(countingAdapter.callCount, 1);
    });

    test('different farms fetch independently', () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait([
        repo.getCropSeasons('farm-a'),
        repo.getCropSeasons('farm-b'),
      ]);

      expect(countingAdapter.callCount, 2);
    });
  });

  group('getCropRecommendations', () {
    test('shares one AI request across concurrent callers for the same farm',
        () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait(
        List.generate(10, (_) => repo.getCropRecommendations('farm-1')),
      );

      // One expensive AI call shared by all ten.
      expect(countingAdapter.callCount, 1);
    });

    test('different farms trigger separate AI requests', () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait([
        repo.getCropRecommendations('farm-a'),
        repo.getCropRecommendations('farm-b'),
      ]);

      expect(countingAdapter.callCount, 2);
    });

    test('same farm but different sowing dates get separate requests',
        () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait([
        repo.getCropRecommendations('farm-1', sowingDate: DateTime(2026, 1, 1)),
        repo.getCropRecommendations('farm-1', sowingDate: DateTime(2026, 6, 1)),
      ]);

      expect(countingAdapter.callCount, 2);
    });

    test('forceRefresh bypasses an in-flight dedup slot', () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait<dynamic>([
        repo.getCropRecommendations('farm-1'),
        repo.getCropRecommendations('farm-1', forceRefresh: true),
      ]);

      expect(countingAdapter.callCount, 2);
    });
  });

  group('getCropStages', () {
    test('shares one HTTP call across concurrent callers for the same season',
        () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait(
        List.generate(8, (_) => repo.getCropStages('season-1')),
      );

      expect(countingAdapter.callCount, 1);
    });

    test('different seasons fetch independently', () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait([
        repo.getCropStages('season-a'),
        repo.getCropStages('season-b'),
      ]);

      expect(countingAdapter.callCount, 2);
    });
  });

  group('getCropActivities', () {
    test('shares one HTTP call across concurrent callers for the same season',
        () async {
      final countingAdapter = CountingAdapter();
      final repo = buildRepositoryWith(adapter: countingAdapter);

      await Future.wait(
        List.generate(5, (_) => repo.getCropActivities('season-1')),
      );

      expect(countingAdapter.callCount, 1);
    });
  });
}
