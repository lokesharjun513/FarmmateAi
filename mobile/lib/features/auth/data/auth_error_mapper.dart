import 'package:dio/dio.dart';

class AuthException implements Exception {
  final String message;
  final String? code;

  const AuthException(this.message, {this.code});

  @override
  String toString() => message;
}

/// Central mapping from backend error codes and transport failures to
/// user-facing authentication messages.
///
/// Backend detail/message strings are never displayed directly unless they
/// match a known safe legacy value. This prevents raw Dio, HTTP, or server
/// internals from reaching the UI.
class AuthErrorMapper {
  static const incorrectOtp = 'Incorrect verification code. Please try again.';
  static const expiredOtp =
      'Your verification code has expired. Request a new code.';
  static const notRequestedOtp = 'Please request a verification code first.';
  static const maxAttemptsOtp = 'Too many attempts. Request a new code.';
  static const resendCooldown = 'Please wait before requesting another code.';
  static const networkUnavailable =
      'Unable to connect. Check your internet connection.';
  static const requestTimeout = 'The request timed out. Please try again.';
  static const serverError = 'Something went wrong. Please try again later.';
  static const unknownVerification =
      'Unable to complete verification. Please try again.';

  static const invalidCredentials = 'Invalid email/mobile or password.';
  static const emailAlreadyExists = 'Email already exists.';
  static const mobileAlreadyExists = 'Mobile number already exists.';
  static const resetAuthorizationInvalid =
      'Your password reset session has expired. Please restart the password reset process.';
  static const unauthorized = 'Please sign in again.';
  static const validationError = 'Please check the information you entered.';

  static String messageFor(
    Object error, {
    String unknownMessage = unknownVerification,
  }) {
    if (error is AuthException) {
      return error.message;
    }

    if (error is DioException) {
      return fromDio(error, unknownMessage: unknownMessage);
    }

    if (error is Map) {
      return messageForResponse(error, unknownMessage: unknownMessage);
    }

    final raw = error.toString().trim();
    if (raw.isEmpty) {
      return unknownMessage;
    }

    final directCode = messageForCode(_normalizeCode(raw));
    if (directCode != null) {
      return directCode;
    }

    return _legacyMessage(raw) ?? _friendlyMessage(raw) ?? unknownMessage;
  }

  static String fromDio(
    DioException error, {
    String unknownMessage = unknownVerification,
  }) {
    switch (error.type) {
      case DioExceptionType.connectionError:
        return networkUnavailable;
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return requestTimeout;
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
        break;
    }

    if (error.response != null) {
      final mapped = messageForResponse(
        error.response?.data,
        unknownMessage: unknownMessage,
      );
      if (mapped != unknownMessage) {
        return mapped;
      }

      final status = error.response?.statusCode ?? 0;
      if (status >= 500) {
        return serverError;
      }
      return unknownMessage;
    }

    if (error.type == DioExceptionType.cancel) {
      return unknownMessage;
    }

    if (error.type == DioExceptionType.badCertificate) {
      return networkUnavailable;
    }

    return unknownMessage;
  }

  static String messageForResponse(
    Object? data, {
    String unknownMessage = unknownVerification,
  }) {
    final code = extractCode(data);
    final mappedCode = messageForCode(code);
    if (mappedCode != null) {
      return mappedCode;
    }

    final legacy = _legacyDetail(data);
    if (legacy != null) {
      return legacy;
    }

    final friendly = _friendlyDetail(data);
    if (friendly != null) {
      return friendly;
    }

    return unknownMessage;
  }

  static String messageForResult(
    Object? result, {
    String unknownMessage = unknownVerification,
  }) {
    return messageForResponse(result, unknownMessage: unknownMessage);
  }

  static String? extractCode(Object? data) {
    if (data is! Map) {
      return null;
    }

    for (final key in const ['code', 'error_code', 'errorCode']) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) {
        return _normalizeCode(value);
      }
      if (value is int) {
        return value.toString();
      }
    }

    final detail = data['detail'];
    if (detail is Map) {
      final nested = extractCode(detail);
      if (nested != null) {
        return nested;
      }
    }

    final errors = data['errors'];
    if (errors is List) {
      for (final entry in errors) {
        final nested = extractCode(entry);
        if (nested != null) {
          return nested;
        }
      }
    }

    return null;
  }

  static String? messageForCode(String? code) {
    switch (code) {
      case 'otp_incorrect':
        return incorrectOtp;
      case 'otp_expired':
        return expiredOtp;
      case 'otp_not_requested':
        return notRequestedOtp;
      case 'otp_max_attempts':
        return maxAttemptsOtp;
      case 'resend_cooldown':
        return resendCooldown;
      case 'invalid_credentials':
        return invalidCredentials;
      case 'email_already_exists':
        return emailAlreadyExists;
      case 'mobile_already_exists':
        return mobileAlreadyExists;
      case 'reset_authorization_invalid':
        return resetAuthorizationInvalid;
      case 'unauthorized':
        return unauthorized;
      case 'validation_error':
        return validationError;
      case 'network_unavailable':
        return networkUnavailable;
      case 'request_timeout':
        return requestTimeout;
      case 'server_error':
        return serverError;
      default:
        return null;
    }
  }

  static String? _normalizeCode(String value) {
    return value.trim().toLowerCase();
  }

  static String? _legacyDetail(Object? data) {
    if (data is String) {
      return _legacyMessage(data);
    }
    if (data is! Map) {
      return null;
    }

    for (final key in const ['detail', 'message', 'error']) {
      final value = data[key];
      if (value is String) {
        final mapped = _legacyMessage(value);
        if (mapped != null) {
          return mapped;
        }
      } else if (value is Map) {
        final nested = _legacyDetail(value);
        if (nested != null) {
          return nested;
        }
      }
    }

    final errors = data['errors'];
    if (errors is List) {
      for (final entry in errors) {
        final mapped = _legacyDetail(entry);
        if (mapped != null) {
          return mapped;
        }
      }
    }

    return null;
  }

  static String? _legacyMessage(String value) {
    switch (value.trim()) {
      case 'Invalid OTP':
      case 'Invalid or expired verification code.':
        return incorrectOtp;
      case 'Invalid or expired reset authorization.':
        return resetAuthorizationInvalid;
      case 'Invalid email/mobile or password.':
        return invalidCredentials;
      case 'Email already exists.':
        return emailAlreadyExists;
      case 'Mobile number already exists.':
        return mobileAlreadyExists;
      case 'Authentication required.':
        return unauthorized;
      case 'Please wait before requesting another code.':
        return resendCooldown;
      default:
        return null;
    }
  }

  static String? _friendlyDetail(Object? data) {
    if (data is String) {
      return _friendlyMessage(data);
    }
    if (data is! Map) {
      return null;
    }

    for (final key in const ['detail', 'message']) {
      final value = data[key];
      if (value is String) {
        final mapped = _friendlyMessage(value);
        if (mapped != null) {
          return mapped;
        }
      }
    }
    return null;
  }

  static String? _friendlyMessage(String value) {
    const friendlyMessages = <String>{
      incorrectOtp,
      expiredOtp,
      notRequestedOtp,
      maxAttemptsOtp,
      resendCooldown,
      networkUnavailable,
      requestTimeout,
      serverError,
      unknownVerification,
      invalidCredentials,
      emailAlreadyExists,
      mobileAlreadyExists,
      resetAuthorizationInvalid,
      unauthorized,
      validationError,
    };
    final trimmed = value.trim();
    return friendlyMessages.contains(trimmed) ? trimmed : null;
  }
}
