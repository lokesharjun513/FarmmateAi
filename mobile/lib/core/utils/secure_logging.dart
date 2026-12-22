import 'package:flutter/foundation.dart';

/// Centralized secure logging for the FarmMate AI Flutter app.
///
/// All diagnostic output should route through [secureDebugPrint] so that
/// sensitive data (coordinates, credentials, personal identifiers, tokens)
/// is redacted before reaching the console/logs. Flutter's
/// [debugPrint] can also write to the device log in release builds,
/// which can be captured by logcat / Console.app — so redaction matters
/// even in development.
///
/// Redacted patterns:
///   - Latitude/longitude coordinate pairs
///   - Email addresses
///   - Mobile / phone numbers
///   - JWT / access / refresh tokens (including Bearer prefix)
///   - OTP / password / secret key=value pairs
final RegExp _coordPairRegex = RegExp(
  r'-?\d{1,3}\.\d{1,6}\s*,\s*-?\d{1,3}\.\d{1,6}',
);
final RegExp _latLongLabelRegex = RegExp(
  r'(lat(?:itude)?|lon(?:gitude)?|lng)\s*=?\s*-?\d+\.\d+',
  caseSensitive: false,
);
final RegExp _emailRegex = RegExp(
  r'\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b',
);
final RegExp _phoneRegex = RegExp(
  r'\b\+?\d{1,3}[-.\s]?\(?\d{1,4}\)?[-.\s]?\d{1,4}[-.\s]?\d{1,9}\b',
);
final RegExp _jwtRegex = RegExp(
  r'eyJ[A-Za-z0-9_\-]*\.[A-Za-z0-9_\-]*\.[A-Za-z0-9_\-]*',
);
final RegExp _bearerRegex = RegExp(r'Bearer\s+\S+', caseSensitive: false);
final RegExp _credKvRegex = RegExp(
  r'(password|otp|secret|access_token|refresh_token|token|api_key)\s*[:=]\s*\S+',
  caseSensitive: false,
);

const String _redacted = '[REDACTED]';

/// Redact sensitive substrings from [message] before logging.
String sanitize(String message) {
  var result = message;

  // Coordinate pairs: "12.9716, 77.5946" or "12.9716,77.5946"
  result = result.replaceAll(_coordPairRegex, '$_redacted,$_redacted');

  // lat= / lon= / lng= labels with numeric values
  result = result.replaceAll(_latLongLabelRegex, _redacted);

  // Email addresses
  result = result.replaceAll(_emailRegex, _redacted);

  // Phone / mobile numbers
  result = result.replaceAll(_phoneRegex, _redacted);

  // JWT / access / refresh tokens
  result = result.replaceAll(_jwtRegex, _redacted);

  // Bearer tokens
  result = result.replaceAll(_bearerRegex, 'Bearer $_redacted');

  // Credential key=value pairs
  result = result.replaceAllMapped(_credKvRegex, (match) {
    final key = match.group(1) ?? '';
    return '$key=$_redacted';
  });

  return result;
}

/// Print a diagnostic message with sensitive data redacted.
///
/// Only effective in debug mode (guarded by [kDebugMode]); callers should
/// still wrap with `if (kDebugMode)` when they want to avoid the string
/// formatting cost in release builds.
void secureDebugPrint(String? message) {
  if (!kDebugMode || message == null) return;
  debugPrint(sanitize(message));
}

/// Wrap a [debugPrint] call site: print [message] only in debug mode, with
/// sensitive data redacted.
void secureDebug(String? message) {
  if (kDebugMode) {
    secureDebugPrint(message);
  }
}
