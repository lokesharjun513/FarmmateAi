import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/core/connectivity/connection_experience_controller.dart';
import 'package:mobile/core/connectivity/connectivity_controller.dart';
import 'package:mobile/core/connectivity/connectivity_gate.dart';
import 'package:mobile/core/connectivity/connectivity_probe.dart';
import 'package:mobile/core/connectivity/startup_orchestrator.dart';
import 'package:mobile/core/connectivity/network_settings.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:provider/provider.dart';

class _FakeProbe implements ConnectivityProbe {
  int calls = 0;
  Future<ConnectivityState> Function() handler = () async =>
      ConnectivityState.ready;

  @override
  Future<ConnectivityState> probe() {
    calls++;
    return handler();
  }
}

class _ManualDelay {
  final waits = <Duration>[];
  final pending = <Completer<void>>[];

  Future<void> call(Duration duration) {
    waits.add(duration);
    final completer = Completer<void>();
    pending.add(completer);
    return completer.future;
  }

  void completeNext() {
    final completer = pending.removeAt(0);
    if (!completer.isCompleted) completer.complete();
  }
}

class _FakeLauncher implements NetworkSettingsLauncher {
  _FakeLauncher(this.result);

  final bool result;
  int calls = 0;

  @override
  Future<bool> open() async {
    calls++;
    return result;
  }
}

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

class _TestAuthProvider extends AuthProvider {
  _TestAuthProvider({
    AuthStatus initialStatus = AuthStatus.initial,
    bool transient = false,
  }) : _status = initialStatus,
       _error = transient
           ? 'Unable to connect. Check your internet connection.'
           : null,
       super(
         onboardingProvider: OnboardingProvider(
           repository: _FakeOnboardingRepository(),
         ),
       );

  AuthStatus _status;
  String? _error;
  int restoreCalls = 0;

  @override
  AuthStatus get status => _status;

  @override
  String? get errorMessage => _error;

  @override
  Future<void> checkAuthStatus() async {
    restoreCalls++;
    _error = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }

  void setStatus(AuthStatus value) {
    _status = value;
    if (value != AuthStatus.initial) _error = null;
    notifyListeners();
  }
}

/// Never completes, so a failing probe cannot spin an infinite retry loop in
/// a widget test (the reconnect delay is exercised explicitly elsewhere).
Future<void> _neverRetry(Duration _) => Completer<void>().future;

class _StatefulContent extends StatefulWidget {
  const _StatefulContent();

  @override
  State<_StatefulContent> createState() => _StatefulContentState();
}

class _StatefulContentState extends State<_StatefulContent> {
  final controller = TextEditingController();
  final scroll = ScrollController();
  int builds = 0;
  int taps = 0;

  @override
  Widget build(BuildContext context) {
    builds++;
    return Scaffold(
      body: ListView(
        key: const Key('preserved_scroll'),
        controller: scroll,
        children: [
          const SizedBox(height: 220),
          const Text('preserved route'),
          TextField(key: const Key('preserved_input'), controller: controller),
          TextButton(
            key: const Key('preserved_button'),
            onPressed: () => setState(() => taps++),
            child: Text('taps $taps'),
          ),
          for (var i = 0; i < 40; i++) SizedBox(height: 60, child: Text('$i')),
        ],
      ),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    scroll.dispose();
    super.dispose();
  }
}

Widget _app({
  required ConnectivityController connectivity,
  required ConnectionExperienceController experience,
  required AuthProvider auth,
  required Widget child,
  VoidCallback? onReconnected,
  NetworkSettingsLauncher? launcher,
}) {
  final orchestrator = StartupOrchestrator(
    connectivity: connectivity,
    experience: experience,
    permissionsReady: Future.value(),
    delay: (_) async {},
    reducedMotion: true,
  )..start();
  addTearDown(orchestrator.dispose);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ConnectivityController>.value(value: connectivity),
      ChangeNotifierProvider<ConnectionExperienceController>.value(
        value: experience,
      ),
      ChangeNotifierProvider<StartupOrchestrator>.value(value: orchestrator),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
    ],
    // Reduced motion keeps the Lottie and pulse controllers idle so these
    // gate-regression widget tests can settle deterministically.
    child: MaterialApp(
      theme: FarmMateTheme.light,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, childWidget) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: ConnectivityGate(
          orchestrator: orchestrator,
          onReconnected: onReconnected,
          networkSettings: launcher ?? _FakeLauncher(false),
          child: childWidget ?? const SizedBox.shrink(),
        ),
      ),
      home: child,
    ),
  );
}

ConnectionExperienceController _experience(
  ConnectivityController controller, {
  Future<void> Function(Duration)? delay,
}) {
  final experience = ConnectionExperienceController(
    connectivity: controller,
    delay: delay ?? _neverRetry,
  )..start();
  addTearDown(experience.dispose);
  return experience;
}

void _usePhone(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

void main() {
  testWidgets('startup without internet shows the connection experience', (
    tester,
  ) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.noNetwork;
    final controller = ConnectivityController(probe: probe, delay: _neverRetry);
    addTearDown(controller.dispose);
    final experience = _experience(controller);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);

    await controller.checkNow();
    await experience.retryNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
    expect(find.byKey(const Key('connection_required_screen')), findsOneWidget);
  });

  testWidgets('startup with a reachable backend renders the normal app', (
    tester,
  ) async {
    _usePhone(tester);
    final controller = ConnectivityController(
      probe: _FakeProbe(),
      delay: (_) async {},
    );
    addTearDown(controller.dispose);
    final experience = _experience(controller);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('app'), findsOneWidget);
    expect(find.byKey(const Key('connection_required_screen')), findsNothing);
  });

  testWidgets('Wi-Fi without service shows the service screen, not offline', (
    tester,
  ) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.serviceUnreachable;
    final controller = ConnectivityController(probe: probe, delay: _neverRetry);
    addTearDown(controller.dispose);
    final experience = _experience(controller);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
    expect(
      find.text(
        "You're offline right now. We'll reconnect when your internet returns.",
      ),
      findsNothing,
    );
    expect(find.byKey(const Key('connection_network_settings')), findsNothing);
  });

  testWidgets('backend unavailable maps to the service screen', (tester) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.backendUnavailable;
    final controller = ConnectivityController(probe: probe, delay: _neverRetry);
    addTearDown(controller.dispose);
    final experience = _experience(controller);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
  });

  testWidgets('manual Try Again restores the app when the probe succeeds', (
    tester,
  ) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.noNetwork;
    final controller = ConnectivityController(probe: probe, delay: _neverRetry);
    addTearDown(controller.dispose);
    final experience = ConnectionExperienceController(
      connectivity: controller,
      delay: _neverRetry,
      waitingBudget: Duration.zero,
    )..start();
    addTearDown(experience.dispose);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    probe.handler = () async => ConnectivityState.ready;
    await tester.tap(find.byKey(const Key('connection_try_again')));
    await tester.pumpAndSettle();

    expect(find.text('app'), findsOneWidget);
  });

  testWidgets('automatic reconnect restores the app once', (tester) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.noNetwork;
    final delay = _ManualDelay();
    final controller = ConnectivityController(probe: probe, delay: delay.call);
    addTearDown(controller.dispose);
    final experience = _experience(controller, delay: delay.call);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);
    var reconnected = 0;

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        onReconnected: () => reconnected++,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    probe.handler = () async => ConnectivityState.ready;
    delay.completeNext();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('app'), findsOneWidget);
    expect(reconnected, 1);
    expect(auth.restoreCalls, 1);
    expect(auth.status, AuthStatus.unauthenticated);
  });

  testWidgets('duplicate reconnect events do not repeat the reconnect work', (
    tester,
  ) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.noNetwork;
    final delay = _ManualDelay();
    final controller = ConnectivityController(probe: probe, delay: delay.call);
    addTearDown(controller.dispose);
    final experience = _experience(controller, delay: delay.call);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);
    var reconnected = 0;

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        onReconnected: () => reconnected++,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    probe.handler = () async => ConnectivityState.ready;
    controller.reportRequestSuccess();
    controller.reportRequestSuccess();
    await tester.pumpAndSettle();

    expect(reconnected, 1);
  });

  testWidgets(
    'mid-use loss preserves route, scroll, form and in-memory input',
    (tester) async {
      _usePhone(tester);
      final probe = _FakeProbe();
      final delay = _ManualDelay();
      final controller = ConnectivityController(
        probe: probe,
        delay: delay.call,
      );
      addTearDown(controller.dispose);
      final experience = _experience(controller, delay: delay.call);
      final auth = _TestAuthProvider(initialStatus: AuthStatus.authenticated);
      addTearDown(auth.dispose);

      await controller.checkNow();
      await tester.pumpWidget(
        _app(
          connectivity: controller,
          experience: experience,
          auth: auth,
          child: const _StatefulContent(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('preserved_input')),
        'unsent AI question',
      );
      await tester.drag(
        find.byKey(const Key('preserved_scroll')),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();

      final offsetBefore = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;

      probe.handler = () async => ConnectivityState.noNetwork;
      await experience.retryNow();
      await tester.pumpAndSettle();

      expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);

      // The underlying UI stays mounted but is inert: no new actions run
      // while the connection experience is shown.
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.canRequestFocus, isFalse);
      expect(field.focusNode.hasFocus, isFalse);
      final tapsBefore = tester
          .state<_StatefulContentState>(find.byType(_StatefulContent))
          .taps;
      await tester.tap(
        find.byKey(const Key('preserved_button')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(
        tester.state<_StatefulContentState>(find.byType(_StatefulContent)).taps,
        tapsBefore,
      );

      probe.handler = () async => ConnectivityState.ready;
      await controller.checkNow();
      await tester.pumpAndSettle();

      expect(find.text('preserved route'), findsOneWidget);
      expect(find.text('unsent AI question'), findsOneWidget);

      final offsetAfter = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      expect(offsetAfter, offsetBefore);
    },
  );

  testWidgets('Network Settings rechecks connectivity on app resume', (
    tester,
  ) async {
    _usePhone(tester);
    final probe = _FakeProbe()
      ..handler = () async => ConnectivityState.noNetwork;
    final delay = _ManualDelay();
    final controller = ConnectivityController(probe: probe, delay: delay.call);
    addTearDown(controller.dispose);
    final experience = _experience(controller, delay: delay.call);
    final auth = _TestAuthProvider();
    addTearDown(auth.dispose);
    final launcher = _FakeLauncher(true);

    await controller.checkNow();
    await experience.retryNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        launcher: launcher,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    final callsBefore = probe.calls;
    await tester.tap(find.byKey(const Key('connection_network_settings')));
    await tester.pumpAndSettle();

    expect(launcher.calls, 1);

    probe.handler = () async => ConnectivityState.ready;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    delay.completeNext();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(probe.calls, greaterThan(callsBefore));
  });

  testWidgets('a transient session-restore failure retries without re-login', (
    tester,
  ) async {
    _usePhone(tester);
    final controller = ConnectivityController(
      probe: _FakeProbe(),
      delay: (_) async {},
    );
    addTearDown(controller.dispose);
    final experience = _experience(controller);
    final auth = _TestAuthProvider(transient: true);
    addTearDown(auth.dispose);

    await controller.checkNow();
    await tester.pumpWidget(
      _app(
        connectivity: controller,
        experience: experience,
        auth: auth,
        child: const Text('app'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
    expect(find.byKey(const Key('connection_required_screen')), findsOneWidget);

    auth.setStatus(AuthStatus.initial);
    await tester.tap(find.byKey(const Key('connection_try_again')));
    await tester.pumpAndSettle();

    expect(auth.restoreCalls, 1);
  });

  testWidgets(
    'startup final success scene navigates with stable connectivity',
    (tester) async {
      _usePhone(tester);
      final probe = _FakeProbe()
        ..handler = () async => ConnectivityState.serviceUnreachable;
      final controller = ConnectivityController(
        probe: probe,
        autoRetry: false,
        delay: (_) async {},
      );
      addTearDown(controller.dispose);
      final experience = ConnectionExperienceController(
        connectivity: controller,
        delay: (_) => Completer<void>().future,
      )..start();
      addTearDown(experience.dispose);
      final auth = _TestAuthProvider();
      addTearDown(auth.dispose);
      final permissions = Completer<void>();
      final orchestrator = StartupOrchestrator(
        connectivity: controller,
        experience: experience,
        permissionsReady: permissions.future,
        delay: (_) async {},
      )..start();
      addTearDown(orchestrator.dispose);

      await controller.checkNow();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ConnectivityController>.value(
              value: controller,
            ),
            ChangeNotifierProvider<ConnectionExperienceController>.value(
              value: experience,
            ),
            ChangeNotifierProvider<StartupOrchestrator>.value(
              value: orchestrator,
            ),
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ],
          child: MaterialApp(
            theme: FarmMateTheme.light,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: ConnectivityGate(
              orchestrator: orchestrator,
              networkSettings: _FakeLauncher(false),
              child: const Text('app'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('connection_required_screen')), findsNothing);
      permissions.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const Key('connection_required_screen')),
        findsOneWidget,
      );

      probe.handler = () async => ConnectivityState.ready;
      await controller.checkNow();
      await tester.pumpAndSettle();

      expect(orchestrator.shouldNavigate, isTrue);
      expect(find.text('app'), findsOneWidget);
      expect(find.byKey(const Key('connection_required_screen')), findsNothing);
    },
  );
}
