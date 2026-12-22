import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/network/request_dedup.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/farmer/data/farmer_repository.dart';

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

Map<String, dynamic> farmerJson({
  bool onboardingCompleted = false,
  int profileCompletion = 20,
}) {
  return {
    'id': 'farmer-1',
    'user_id': 'user-1',
    'preferred_language': 'English',
    'experience_years': 2,
    'profile_completion': profileCompletion,
    'onboarding_completed': onboardingCompleted,
  };
}

FarmerRepository buildRepository(
  ResponseBody Function(RequestOptions options) handler, {
  void Function(RequestOptions options)? onRequest,
}) {
  final apiClient = ApiClient(tokenStorage: FakeTokenStorage());

  apiClient.dio.httpClientAdapter = FakeHttpAdapter((options) {
    onRequest?.call(options);
    return handler(options);
  });

  return FarmerRepository(apiClient: apiClient, dedup: RequestDedup());
}

void main() {
  test('getProfile returns null for a missing profile (404)', () async {
    final repository = buildRepository(
      (options) => jsonResponse(
        {'success': false, 'message': 'Farmer profile not found.'},
        statusCode: 404,
      ),
    );

    expect(await repository.getProfile(), isNull);
  });

  test('getProfile parses the authoritative onboarding flag', () async {
    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'message': 'Farmer profile retrieved successfully.',
        'data': farmerJson(
          onboardingCompleted: true,
          profileCompletion: 100,
        ),
      }),
    );

    final profile = await repository.getProfile();

    expect(profile, isNotNull);
    expect(profile!.onboardingCompleted, isTrue);
    expect(profile.profileCompletion, 100);
  });

  test('createProfile omits completion intent by default', () async {
    RequestOptions? captured;

    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'message': 'Farmer profile created successfully.',
        'data': farmerJson(),
      }, statusCode: 201),
      onRequest: (options) => captured = options,
    );

    await repository.createProfile(
      preferredLanguage: 'English',
      experienceYears: 2,
    );

    final body = captured!.data as Map<String, dynamic>;

    expect(body.containsKey('complete_onboarding'), isFalse);
  });

  test('createProfile sends completion intent and parses the result', () async {
    RequestOptions? captured;

    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'message': 'Farmer profile created successfully.',
        'data': farmerJson(
          onboardingCompleted: true,
          profileCompletion: 100,
        ),
      }, statusCode: 201),
      onRequest: (options) => captured = options,
    );

    final profile = await repository.createProfile(
      preferredLanguage: 'Telugu',
      experienceYears: 5,
      completeOnboarding: true,
    );

    final body = captured!.data as Map<String, dynamic>;

    expect(body['preferred_language'], 'Telugu');
    expect(body['experience_years'], 5);
    expect(body['complete_onboarding'], isTrue);
    expect(profile.onboardingCompleted, isTrue);
  });

  test('updateProfile sends completion intent idempotently', () async {
    RequestOptions? captured;

    final repository = buildRepository(
      (options) => jsonResponse({
        'success': true,
        'message': 'Farmer profile updated successfully.',
        'data': farmerJson(
          onboardingCompleted: true,
          profileCompletion: 100,
        ),
      }),
      onRequest: (options) => captured = options,
    );

    final profile = await repository.updateProfile(
      preferredLanguage: 'Hindi',
      experienceYears: 8,
      completeOnboarding: true,
    );

    final body = captured!.data as Map<String, dynamic>;

    expect(captured!.method, 'PATCH');
    expect(body['complete_onboarding'], isTrue);
    expect(profile.onboardingCompleted, isTrue);
  });

  test('createProfile maps 409 to a recoverable exception', () async {
    final repository = buildRepository(
      (options) => jsonResponse(
        {'success': false, 'message': 'Farmer profile already exists.'},
        statusCode: 409,
      ),
    );

    expect(
      () => repository.createProfile(
        preferredLanguage: 'English',
        experienceYears: 2,
        completeOnboarding: true,
      ),
      throwsA(isA<FarmerProfileAlreadyExistsException>()),
    );
  });

  test('server failures surface a friendly message, not a DioException',
      () async {
    final repository = buildRepository(
      (options) => jsonResponse(
        {'detail': 'Internal Server Error'},
        statusCode: 500,
      ),
    );

    try {
      await repository.getProfile();
      fail('expected an exception');
    } catch (error) {
      expect(error, isA<Exception>());
      expect(error.toString(), isNot(contains('DioException')));
      expect(error.toString(), isNot(contains('StackTrace')));
    }
  });
}
