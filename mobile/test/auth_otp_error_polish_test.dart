import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/screens/verify_email_otp_screen.dart';
import 'package:mobile/features/auth/presentation/screens/verify_otp_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:provider/provider.dart';

import 'auth_identifier_destination_test.dart' show buildHarness;
import 'auth_screens_test.dart' show FakeAuthProvider, setPhoneSize;

class _OtpErrorProvider extends FakeAuthProvider {
  Map<String, dynamic> verifyEmailResult = const {};
  Map<String, dynamic> verifyResetResult = const {};
  Map<String, dynamic> resendEmailResult = const {
    'success': true,
    'data': {'status': 'sent', 'delivery_status': 'queued'},
  };
  Map<String, dynamic> resendResetResult = const {
    'success': true,
    'data': {'status': 'sent', 'delivery_status': 'queued'},
  };

  @override
  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    return verifyEmailResult;
  }

  @override
  Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    return verifyResetResult;
  }

  @override
  Future<Map<String, dynamic>> resendEmailOtp({required String email}) async {
    return resendEmailResult;
  }

  @override
  Future<Map<String, dynamic>> resendResetOtp({required String email}) async {
    return resendResetResult;
  }
}

Widget _app(AuthProvider provider, Widget home) {
  return ChangeNotifierProvider<AuthProvider>.value(
    value: provider,
    child: MaterialApp(theme: AppTheme.lightTheme, home: home),
  );
}

void main() {
  testWidgets('email OTP errors map by code and clear on edit and resend', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = _OtpErrorProvider()
      ..verifyEmailResult = const {'status': 'error', 'code': 'otp_incorrect'};

    await tester.pumpWidget(
      _app(
        provider,
        const VerifyEmailOtpScreen(
          initialEmail: 'farmer@example.com',
          maskedEmail: 'fa****@example.com',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();

    expect(
      find.text('Incorrect verification code. Please try again.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '000001');
    await tester.pump();
    expect(
      find.text('Incorrect verification code. Please try again.'),
      findsNothing,
    );

    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();
    expect(
      find.text('Incorrect verification code. Please try again.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Resend code'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Incorrect verification code. Please try again.'),
      findsNothing,
    );
  });

  testWidgets('reset OTP errors map by code and clear on edit and resend', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = _OtpErrorProvider()
      ..verifyResetResult = const {'status': 'error', 'code': 'otp_expired'};

    await tester.pumpWidget(
      buildHarness(
        const VerifyOtpsScreen(
          initialEmail: 'farmer@example.com',
          maskedEmail: 'fa****@example.com',
        ),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '000000');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();

    expect(
      find.text('Your verification code has expired. Request a new code.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '000001');
    await tester.pump();
    expect(
      find.text('Your verification code has expired. Request a new code.'),
      findsNothing,
    );

    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();
    expect(
      find.text('Your verification code has expired. Request a new code.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Resend OTP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Your verification code has expired. Request a new code.'),
      findsNothing,
    );
  });
}
