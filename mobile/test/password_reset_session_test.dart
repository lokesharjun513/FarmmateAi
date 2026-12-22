import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/screens/set_new_password_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:provider/provider.dart';

import 'auth_screens_test.dart' show FakeAuthProvider, setPhoneSize;

/// Deterministic clock: the widget reads time only through this.
class FakeClock {
  FakeClock(this.current);

  DateTime current;

  DateTime call() => current;

  void advance(Duration duration) {
    current = current.add(duration);
  }
}

final DateTime _base = DateTime.utc(2026, 1, 1, 12);

String expiryFrom(DateTime base, Duration offset) =>
    base.add(offset).toUtc().toIso8601String();

Widget buildResetApp(String expiresAt, {DateTime Function()? now}) {
  final router = GoRouter(
    initialLocation: '/set-new-password',
    routes: [
      GoRoute(
        path: '/set-new-password',
        builder: (context, state) => SetNewPasswordScreen(
          resetToken: 'token',
          expiresAt: expiresAt,
          now: now ?? DateTime.now,
        ),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const Scaffold(
          body: Center(child: Text('Forgot Password Route')),
        ),
      ),
      GoRoute(
        path: '/password-changed',
        builder: (context, state) => const Scaffold(
          body: Center(child: Text('Password Changed Route')),
        ),
      ),
    ],
  );

  return ChangeNotifierProvider<AuthProvider>.value(
    value: FakeAuthProvider(),
    child: MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
    ),
  );
}

ElevatedButton changePasswordButton(WidgetTester tester) {
  return tester.widget<ElevatedButton>(
    find.widgetWithText(ElevatedButton, 'Change Password'),
  );
}

void main() {
  testWidgets('valid reset session shows countdown, ticks and expires', (
    tester,
  ) async {
    setPhoneSize(tester);
    final clock = FakeClock(_base);
    await tester.pumpWidget(
      buildResetApp(
        expiryFrom(_base, const Duration(minutes: 10)),
        now: clock.call,
      ),
    );
    await tester.pump();

    expect(
      find.text('Password reset session expires in 10:00'),
      findsOneWidget,
    );
    expect(changePasswordButton(tester).onPressed, isNotNull);

    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Password reset session expires in 09:59'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('expired reset session disables submit and offers restart', (
    tester,
  ) async {
    setPhoneSize(tester);
    final clock = FakeClock(_base);
    await tester.pumpWidget(
      buildResetApp(
        expiryFrom(_base, const Duration(seconds: 2)),
        now: clock.call,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Password reset session expires in'),
      findsOneWidget,
    );

    clock.advance(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    expect(find.text('Password reset session has expired.'), findsOneWidget);
    expect(changePasswordButton(tester).onPressed, isNull);

    await tester.tap(find.text('Restart password reset'));
    await tester.pumpAndSettle();
    expect(find.text('Forgot Password Route'), findsOneWidget);
  });

  testWidgets('missing or malformed expiry is treated as expired safely', (
    tester,
  ) async {
    setPhoneSize(tester);
    await tester.pumpWidget(buildResetApp('not-a-timestamp'));
    await tester.pumpAndSettle();

    expect(find.text('Password reset session has expired.'), findsOneWidget);
    expect(changePasswordButton(tester).onPressed, isNull);
  });

  testWidgets('resume recalculates remaining time against UTC expiry', (
    tester,
  ) async {
    setPhoneSize(tester);
    final clock = FakeClock(_base);
    await tester.pumpWidget(
      buildResetApp(
        expiryFrom(_base, const Duration(seconds: 1)),
        now: clock.call,
      ),
    );
    await tester.pump();

    expect(
      tester.widget<Text>(
        find.textContaining('Password reset session expires in'),
      ),
      isNotNull,
    );

    // The clock moves past the UTC expiry while the app is backgrounded.
    clock.advance(const Duration(seconds: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.text('Password reset session has expired.'), findsOneWidget);
    expect(changePasswordButton(tester).onPressed, isNull);
  });
}
