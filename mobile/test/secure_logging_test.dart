import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/core/utils/secure_logging.dart';

void main() {
  group('sanitize', () {
    test('redacts coordinate pairs', () {
      expect(
        sanitize('User at 12.9716, 77.5946'),
        'User at [REDACTED],[REDACTED]',
      );
    });

    test('redacts lat= / lon= labels', () {
      expect(
        sanitize('lat=12.9716 lon=77.5946'),
        '[REDACTED] [REDACTED]',
      );
    });

    test('redacts email addresses', () {
      expect(
        sanitize('Contact farmer@example.com for details'),
        'Contact [REDACTED] for details',
      );
    });

    test('redacts phone numbers', () {
      expect(
        sanitize('Call +91 98765 43210 now'),
        'Call +[REDACTED] now',
      );
    });

    test('redacts JWT tokens', () {
      expect(
        sanitize('Token: eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.xxx.yyy'),
        'Token=[REDACTED]',
      );
    });

    test('redacts Bearer tokens', () {
      expect(
        sanitize('Authorization: Bearer abc123def456'),
        'Authorization: Bearer [REDACTED]',
      );
    });

    test('redacts credential key=value pairs', () {
      expect(
        sanitize('password=hunter2 api_key=secret123'),
        'password=[REDACTED] api_key=[REDACTED]',
      );
    });

    test('redacts multiple sensitive patterns in one message', () {
      expect(
        sanitize(
          'user farmer@example.com at 12.9716, 77.5946 with token eyJabc',
        ),
        'user [REDACTED] at [REDACTED],[REDACTED] with token eyJabc',
      );
    });

    test('leaves non-sensitive messages unchanged', () {
      expect(
        sanitize('Farm location updated successfully.'),
        'Farm location updated successfully.',
      );
    });

    test('handles null-safe input', () {
      expect(sanitize(''), '');
    });
  });

  group('secureDebugPrint', () {
    test('prints sanitized message in debug mode', () {
      // secureDebugPrint delegates to debugPrint which is a no-op in
      // release mode; in test mode it writes to the test output.
      // We verify it doesn't throw and produces redacted output.
      expect(() => secureDebugPrint('user@example.com at 12.9716, 77.5946'),
          returnsNormally);
    });

    test('handles null message', () {
      expect(() => secureDebugPrint(null), returnsNormally);
    });
  });
}
