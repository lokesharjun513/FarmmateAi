import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/auth/data/models/auth_response.dart';
import 'package:mobile/features/auth/presentation/screens/verify_email_otp_screen.dart';
import 'package:mobile/features/auth/presentation/screens/verify_otp_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:provider/provider.dart';

import 'auth_screens_test.dart' show FakeAuthProvider, setPhoneSize;

class RecordingAuthProvider extends FakeAuthProvider {
  final List<String> resendEmailIdentifiers = [];
  final List<String> verifyEmailIdentifiers = [];
  final List<String> resendResetIdentifiers = [];
  final List<String> verifyResetIdentifiers = [];

  Map<String, dynamic> resendEmailResult = const {
    'success': true,
    'data': {'status': 'sent', 'delivery_status': 'queued'},
  };
  Map<String, dynamic> verifyEmailResult = const {
    'status': 'error',
    'detail': 'Invalid OTP',
  };
  Map<String, dynamic> resendResetResult = const {
    'success': true,
    'data': {'status': 'sent', 'delivery_status': 'queued'},
  };
  Map<String, dynamic> verifyResetResult = const {
    'status': 'error',
    'detail': 'Invalid OTP',
  };

  @override
  Future<Map<String, dynamic>> resendEmailOtp({required String email}) async {
    resendEmailIdentifiers.add(email);
    return resendEmailResult;
  }

  @override
  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    verifyEmailIdentifiers.add(email);
    return verifyEmailResult;
  }

  @override
  Future<Map<String, dynamic>> resendResetOtp({required String email}) async {
    resendResetIdentifiers.add(email);
    return resendResetResult;
  }

  @override
  Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    verifyResetIdentifiers.add(email);
    return verifyResetResult;
  }
}

Widget buildHarness(Widget home, AuthProvider provider) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => home,
      ),
    ],
  );
  return ChangeNotifierProvider<AuthProvider>.value(
    value: provider,
    child: MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
    ),
  );
}

void main() {
  test('LoginData parses server masked email and delivery channel', () {
    final data = LoginData.fromJson({
      'access_token': '',
      'token_type': 'bearer',
      'verification_required': true,
      'delivery_channel': 'email',
      'masked_email': 'us****@gmail.com',
    });

    expect(data.verificationRequired, isTrue);
    expect(data.deliveryChannel, 'email');
    expect(data.maskedEmail, 'us****@gmail.com');
  });

  testWidgets('email verification displays server masked email, not mobile', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyEmailOtpScreen(
          initialEmail: '9876543210',
          maskedEmail: 'us****@gmail.com',
        ),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('us****@gmail.com'), findsOneWidget);
    expect(find.textContaining('9876543210'), findsNothing);
  });

  testWidgets('mobile verification without masked metadata uses safe fallback', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyEmailOtpScreen(initialEmail: '9876543210'),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Enter the verification code sent to your registered email.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('9876543210'), findsNothing);
  });

  testWidgets('mobile value is never rendered as an email destination', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyEmailOtpScreen(
          initialEmail: '9876543210',
          maskedEmail: '9876543210',
        ),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('9876543210'), findsNothing);
    expect(
      find.text(
        'Enter the verification code sent to your registered email.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('password reset verification with mobile uses safe fallback', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyOtpsScreen(initialEmail: '9876543210'),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Enter the verification code sent to your registered email.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('9876543210'), findsNothing);
  });

  testWidgets('email OTP resend preserves mobile identifier on failure', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider()
      ..resendEmailResult = const {
        'success': true,
        'data': {'status': 'sent', 'delivery_status': 'failed'},
      };

    await tester.pumpWidget(
      buildHarness(
        const VerifyEmailOtpScreen(
          initialEmail: '9876543210',
          maskedEmail: 'us****@gmail.com',
        ),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Resend code'));
    await tester.pumpAndSettle();

    expect(provider.resendEmailIdentifiers, ['9876543210']);
    expect(
      find.text(
        "We couldn't send the verification code. Please try again later.",
      ),
      findsOneWidget,
    );
    expect(
      find.text('Verification code sent to us****@gmail.com.'),
      findsNothing,
    );
    expect(
      find.text('Verification code sent to your registered email.'),
      findsNothing,
    );
  });

  testWidgets('verification OTP uses original mobile identifier', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyEmailOtpScreen(
          initialEmail: '9876543210',
          maskedEmail: 'us****@gmail.com',
        ),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();

    expect(provider.verifyEmailIdentifiers, ['9876543210']);
  });

  testWidgets('reset OTP resend reports disabled delivery without success', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider()
      ..resendResetResult = const {
        'success': true,
        'data': {'status': 'sent', 'delivery_status': 'disabled'},
      };

    await tester.pumpWidget(
      buildHarness(
        const VerifyOtpsScreen(initialEmail: '9876543210'),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Resend OTP'));
    await tester.pumpAndSettle();

    expect(provider.resendResetIdentifiers, ['9876543210']);
    expect(
      find.text(
        'Email delivery is currently unavailable. Please try again later.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Reset code sent to your registered email.'),
      findsNothing,
    );
  });

  testWidgets('reset OTP verification uses original mobile identifier', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyOtpsScreen(initialEmail: '9876543210'),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pump();
    await tester.tap(find.text('Verify Code'));
    await tester.pumpAndSettle();

    expect(provider.verifyResetIdentifiers, ['9876543210']);
  });

  testWidgets('reset OTP screen displays masked email when server provides it', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = RecordingAuthProvider();

    await tester.pumpWidget(
      buildHarness(
        const VerifyOtpsScreen(
          initialEmail: '9876543210',
          maskedEmail: 'fa****@example.com',
        ),
        provider,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('fa****@example.com'), findsOneWidget);
    expect(find.textContaining('9876543210'), findsNothing);
  });
}
