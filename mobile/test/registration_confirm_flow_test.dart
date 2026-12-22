import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/screens/confirm_email_screen.dart';
import 'package:mobile/features/auth/presentation/screens/register_screen.dart';
import 'package:mobile/features/auth/presentation/screens/verify_email_otp_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:provider/provider.dart';

import 'auth_screens_test.dart' show FakeAuthProvider, setPhoneSize;

class FlowAuthProvider extends FakeAuthProvider {
  RegistrationDraft? _draft;
  String? _maskedEmail;
  String? _deliveryStatus;
  bool registerResult = true;
  bool verifyResult = true;
  bool authenticated = false;
  bool farmerProfile = false;
  int registerCalls = 0;
  int verifyCalls = 0;
  int resendEmailCalls = 0;

  @override
  bool get isAuthenticated => authenticated;

  @override
  bool get hasFarmerProfile => farmerProfile;

  @override
  RegistrationDraft? get registrationDraft => _draft;

  @override
  String? get registrationDeliveryStatus => _deliveryStatus;

  @override
  String? get registrationMaskedEmail => _maskedEmail;

  @override
  void saveRegistrationDraft({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) {
    _draft = RegistrationDraft(
      fullName: fullName,
      mobile: mobile,
      email: email,
      password: password,
    );
    _maskedEmail = null;
    _deliveryStatus = null;
    notifyListeners();
  }

  @override
  void requestRegistrationEmailEdit() {
    _draft = _draft?.copyWith(focusEmail: true);
    notifyListeners();
  }

  @override
  void clearRegistrationDraft() {
    _draft = null;
    _maskedEmail = null;
    _deliveryStatus = null;
    notifyListeners();
  }

  @override
  Future<bool> register({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) async {
    registerCalls++;
    if (!registerResult) {
      errorMessage = 'Email is already registered.';
      notifyListeners();
      return false;
    }
    _draft = null;
    _maskedEmail = 'fa****@example.com';
    _deliveryStatus = 'accepted';
    errorMessage = null;
    notifyListeners();
    return true;
  }

  @override
  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    verifyCalls++;
    if (!verifyResult) {
      return {'status': 'error', 'detail': 'Invalid OTP'};
    }
    authenticated = true;
    _draft = null;
    _maskedEmail = null;
    _deliveryStatus = null;
    notifyListeners();
    return {
      'success': true,
      'data': {'access_token': 'token', 'token_type': 'bearer'},
    };
  }

  @override
  Future<Map<String, dynamic>> resendEmailOtp({
    required String email,
  }) async {
    resendEmailCalls++;
    return {
      'success': true,
      'data': {'status': 'sent', 'delivery_status': 'queued'},
    };
  }
}

Widget buildFlowApp({
  required AuthProvider provider,
  String initialLocation = '/register',
}) {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/confirm-email',
        builder: (context, state) => const ConfirmEmailScreen(),
      ),
      GoRoute(
        path: '/verify-email-otp',
        builder: (context, state) {
          final args = state.extra as Map<String, dynamic>?;
          return VerifyEmailOtpScreen(
            initialEmail: args?['login_identifier']?.toString() ?? '',
            maskedEmail: args?['masked_email']?.toString(),
            deliveryStatus: args?['delivery_status']?.toString(),
            initialCodeSent: args?['code_sent'] != false,
          );
        },
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const Scaffold(
          body: Center(child: Text('Login Route')),
        ),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const Scaffold(
          body: Center(child: Text('Onboarding Route')),
        ),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const Scaffold(
          body: Center(child: Text('Dashboard Route')),
        ),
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

FlowAuthProvider providerWithDraft() {
  final provider = FlowAuthProvider();
  provider.saveRegistrationDraft(
    fullName: 'Test Farmer',
    mobile: '9876543210',
    email: 'farmer@example.com',
    password: 'Password123!',
  );
  return provider;
}

void main() {
  testWidgets(
    'register submit defers OTP until Confirm Email and restores details on Change email',
    (tester) async {
      setPhoneSize(tester);
      final provider = FlowAuthProvider();
      await tester.pumpWidget(
        buildFlowApp(provider: provider, initialLocation: '/register'),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Test Farmer');
      await tester.enterText(fields.at(1), '9876543210');
      await tester.enterText(fields.at(2), 'farmer@example.com');
      await tester.enterText(fields.at(3), 'Password123!');
      await tester.enterText(fields.at(4), 'Password123!');

      await tester.ensureVisible(find.text('Create account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();

      expect(provider.registerCalls, 0);
      expect(find.text('Confirm your email'), findsOneWidget);
      expect(
        find.text(
          "Is this the correct email address? We'll send a 6-digit verification code to this email.",
        ),
        findsOneWidget,
      );
      expect(find.text('farmer@example.com'), findsOneWidget);
      expect(find.text('Send OTP'), findsOneWidget);
      expect(find.text('No verification code has been sent yet.'), findsOneWidget);
      expect(provider.registrationDraft?.password, 'Password123!');

      await tester.tap(find.text('Change email'));
      await tester.pumpAndSettle();

      expect(find.text('Create your account'), findsOneWidget);
      expect(provider.registrationDraft?.focusEmail, isTrue);
      final restored = find.byType(TextFormField);
      expect(
        tester.widget<TextFormField>(restored.at(0)).controller?.text,
        'Test Farmer',
      );
      expect(
        tester.widget<TextFormField>(restored.at(2)).controller?.text,
        'farmer@example.com',
      );
      expect(provider.registerCalls, 0);
    },
  );

  testWidgets('Confirm Email Send OTP creates account once and opens OTP', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = providerWithDraft();
    await tester.pumpWidget(
      buildFlowApp(provider: provider, initialLocation: '/confirm-email'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send OTP'));
    await tester.pumpAndSettle();

    expect(provider.registerCalls, 1);
    expect(provider.registrationDraft, isNull);
    expect(find.text('fa****@example.com'), findsOneWidget);
    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.text('Resend code'), findsOneWidget);
  });

  testWidgets('Confirm Email failure keeps recoverable draft', (tester) async {
    setPhoneSize(tester);
    final provider = providerWithDraft()..registerResult = false;
    await tester.pumpWidget(
      buildFlowApp(provider: provider, initialLocation: '/confirm-email'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send OTP'));
    await tester.pumpAndSettle();

    expect(provider.registerCalls, 1);
    expect(find.text('Confirm your email'), findsOneWidget);
    expect(find.text('Email is already registered.'), findsWidgets);
    expect(provider.registrationDraft?.email, 'farmer@example.com');
  });

  testWidgets(
    'unverified existing login requires explicit Send code then verifies into onboarding',
    (tester) async {
      setPhoneSize(tester);
      final provider = FlowAuthProvider();
      await tester.pumpWidget(
        buildFlowApp(provider: provider, initialLocation: '/register'),
      );
      await tester.pumpAndSettle();

      final router = GoRouter.of(tester.element(find.byType(RegisterScreen)));
      router.go(
        '/verify-email-otp',
        extra: {
          'login_identifier': '9876543210',
          'masked_email': 'fa****@example.com',
          'code_sent': false,
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('fa****@example.com'), findsOneWidget);
      expect(find.text('Send code'), findsOneWidget);
      expect(find.text('Resend code'), findsNothing);
      expect(provider.resendEmailCalls, 0);
      expect(find.textContaining('9876543210'), findsNothing);

      await tester.enterText(find.byType(TextField), '123456');
      await tester.pump();
      await tester.tap(find.text('Verify Code'));
      await tester.pumpAndSettle();

      expect(provider.verifyCalls, 1);
      expect(find.text('Onboarding Route'), findsOneWidget);
    },
  );

  testWidgets('created account verification screen cannot change email', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = providerWithDraft();
    await tester.pumpWidget(
      buildFlowApp(provider: provider, initialLocation: '/confirm-email'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send OTP'));
    await tester.pumpAndSettle();

    expect(find.text('Change email'), findsNothing);
    expect(find.text('Back to login'), findsOneWidget);

    await tester.tap(find.text('Back to login'));
    await tester.pumpAndSettle();

    expect(find.text('Login Route'), findsOneWidget);
    expect(provider.registrationDraft, isNull);
    expect(provider.registrationMaskedEmail, isNull);
  });

  testWidgets('failed verification delivery warning is visible', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = FlowAuthProvider();
    await tester.pumpWidget(
      buildFlowApp(provider: provider, initialLocation: '/register'),
    );
    await tester.pumpAndSettle();

    final router = GoRouter.of(tester.element(find.byType(RegisterScreen)));
    router.go(
      '/verify-email-otp',
      extra: {
        'login_identifier': 'fa****@example.com',
        'masked_email': 'fa****@example.com',
        'delivery_status': 'failed',
        'code_sent': true,
      },
    );
    await tester.pumpAndSettle();

    expect(
      find.text("We couldn't send the verification code. Please try again later."),
      findsOneWidget,
    );
  });
}
