import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/config/api_config.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/ask_fm/data/ask_fm_repository.dart';

class FakeTokenStorage extends TokenStorage {
  @override
  Future<String?> getToken() async => 'test-token';
}

class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(dynamic body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

AskFmRepository buildRepository(
  ResponseBody Function(RequestOptions options) handler, {
  void Function(RequestOptions options)? onRequest,
}) {
  final apiClient = ApiClient(tokenStorage: FakeTokenStorage());

  apiClient.dio.httpClientAdapter = FakeHttpAdapter((options) {
    onRequest?.call(options);
    return handler(options);
  });

  return AskFmRepository(apiClient: apiClient);
}

void main() {
  test('posts the question with the extended AI receive timeout', () async {
    RequestOptions? captured;

    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'message': 'AI response generated successfully.',
        'data': {'answer': 'Irrigate early.'},
      }),
      onRequest: (options) => captured = options,
    );

    final answer = await repository.sendMessage(
      'Should I irrigate?',
      'farm-1',
      language: 'English',
    );

    expect(answer, 'Irrigate early.');
    expect(captured!.path, ApiConfig.askFm);
    expect(captured!.data['message'], 'Should I irrigate?');
    expect(captured!.data['farm_id'], 'farm-1');
    expect(captured!.data['language'], 'English');
    expect(captured!.receiveTimeout, ApiConfig.aiRequestTimeout);
    expect(captured!.receiveTimeout, greaterThan(const Duration(seconds: 60)));
  });

  test('omits language when not supplied', () async {
    RequestOptions? captured;

    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'data': {'answer': 'Answer'},
      }),
      onRequest: (options) => captured = options,
    );

    await repository.sendMessage('Question', 'farm-1');

    expect(captured!.data.containsKey('language'), isFalse);
  });

  test('maps 502 to a friendly AI-unavailable message', () async {
    final repository = buildRepository(
      (options) => jsonResponse({
        'message': 'AI service is temporarily unavailable. Please try again.',
      }, statusCode: 502),
    );

    try {
      await repository.sendMessage('Question', 'farm-1');
      fail('expected an exception');
    } catch (error) {
      final message = error.toString();
      expect(message, contains('FarmMate AI is temporarily unavailable'));
      expect(message, isNot(contains('DioException')));
      expect(message, isNot(contains('402')));
      expect(message, isNot(contains('payment')));
    }
  });

  test('maps 429 to a friendly rate-limit message', () async {
    final repository = buildRepository(
      (options) => jsonResponse({}, statusCode: 429),
    );

    expect(
      () => repository.sendMessage('Question', 'farm-1'),
      throwsA(
        predicate(
          (error) => error.toString().contains('Too many questions right now'),
        ),
      ),
    );
  });

  test('rejects an empty AI answer without fabricating content', () async {
    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'data': {'answer': '   '},
      }),
    );

    expect(
      () => repository.sendMessage('Question', 'farm-1'),
      throwsA(
        predicate((error) => error.toString().contains('empty response')),
      ),
    );
  });
}
