import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/auth/data/auth_error_mapper.dart';

DioException _responseError({int statusCode = 400, Object? data}) {
  final options = RequestOptions(path: '/auth/test');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: options,
      statusCode: statusCode,
      data: data,
    ),
  );
}

DioException _transportError(DioExceptionType type) {
  return DioException(
    requestOptions: RequestOptions(path: '/auth/test'),
    type: type,
  );
}

void main() {
  group('AuthErrorMapper structured codes', () {
    const expectations = <String, String>{
      'otp_incorrect': 'Incorrect verification code. Please try again.',
      'otp_expired': 'Your verification code has expired. Request a new code.',
      'otp_not_requested': 'Please request a verification code first.',
      'otp_max_attempts': 'Too many attempts. Request a new code.',
      'resend_cooldown': 'Please wait before requesting another code.',
      'invalid_credentials': 'Invalid email/mobile or password.',
      'reset_authorization_invalid':
          'Your password reset session has expired. Please restart the password reset process.',
    };

    for (final entry in expectations.entries) {
      test('maps ${entry.key}', () {
        final error = _responseError(data: {'code': entry.key});
        expect(AuthErrorMapper.fromDio(error), entry.value);
      });
    }

    test('reads a nested detail code', () {
      final error = _responseError(
        data: {
          'success': false,
          'detail': {'code': 'otp_expired'},
        },
      );
      expect(
        AuthErrorMapper.fromDio(error),
        'Your verification code has expired. Request a new code.',
      );
    });
  });

  group('AuthErrorMapper transport and fallback behavior', () {
    test('maps connection errors to network guidance', () {
      expect(
        AuthErrorMapper.fromDio(
          _transportError(DioExceptionType.connectionError),
        ),
        'Unable to connect. Check your internet connection.',
      );
    });

    test('maps every timeout variant to timeout guidance', () {
      for (final type in const [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        expect(
          AuthErrorMapper.fromDio(_transportError(type)),
          'The request timed out. Please try again.',
        );
      }
    });

    test('maps server failures to server guidance', () {
      expect(
        AuthErrorMapper.fromDio(
          _responseError(statusCode: 500, data: {'detail': 'boom'}),
        ),
        'Something went wrong. Please try again later.',
      );
    });

    test('maps unknown and malformed response payloads safely', () {
      for (final payload in <Object?>[
        null,
        'DioException [bad response]: raw trace',
        {'detail': 'raw provider stack trace'},
        {'code': 'unexpected_future_code'},
      ]) {
        expect(
          AuthErrorMapper.fromDio(
            _responseError(statusCode: 400, data: payload),
          ),
          'Unable to complete verification. Please try again.',
        );
      }
    });

    test('maps legacy safe details without leaking arbitrary messages', () {
      expect(
        AuthErrorMapper.fromDio(
          _responseError(data: {'detail': 'Invalid OTP'}),
        ),
        'Incorrect verification code. Please try again.',
      );
      expect(
        AuthErrorMapper.fromDio(
          _responseError(data: {'detail': 'Invalid email/mobile or password.'}),
        ),
        'Invalid email/mobile or password.',
      );
    });

    test('preserves AuthException messages and maps result codes', () {
      expect(
        AuthErrorMapper.messageFor(const AuthException('Already mapped.')),
        'Already mapped.',
      );
      expect(
        AuthErrorMapper.messageForResult({
          'status': 'error',
          'code': 'otp_max_attempts',
        }),
        'Too many attempts. Request a new code.',
      );
    });
  });
}
