import 'dart:async';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/core/connectivity/connection_experience_controller.dart';
import 'package:mobile/core/connectivity/connection_status_message.dart';
import 'package:mobile/core/connectivity/connectivity_controller.dart';
import 'package:mobile/core/connectivity/connectivity_gate.dart';
import 'package:mobile/core/connectivity/connectivity_probe.dart';
import 'package:mobile/core/connectivity/startup_orchestrator.dart';
import 'package:mobile/core/connectivity/network_settings.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/shared/widgets/farmmate_journey_painting.dart';
import 'package:mobile/shared/widgets/leaf_loading_icons.dart';
import 'package:provider/provider.dart';

class _FakeProbe implements ConnectivityProbe {
  int calls = 0;
  int maxConcurrent = 0;
  bool _inFlight = false;
  Future<ConnectivityState> Function() handler = () async =>
      ConnectivityState.ready;

  @override
  Future<ConnectivityState> probe() async {
    calls++;
    if (_inFlight) maxConcurrent++;
    _inFlight = true;
    try {
      return await handler();
    } finally {
      _inFlight = false;
    }
  }
}

/// Deterministic fake clock and timer queue for retry tests.
class _FakeTimers {
  DateTime now = DateTime(2026, 12, 26, 6);
  final waits = <Duration>[];
  final _pending = <({Duration wait, Completer<void> done})>[];

  Future<void> delay(Duration duration) {
    waits.add(duration);
    final done = Completer<void>();
    _pending.add((wait: duration, done: done));
    return done.future;
  }

  Future<void> advanceToNextRetry() async {
    if (_pending.isEmpty) {
      throw StateError('No scheduled retry to advance');
    }
    final next = _pending.removeAt(0);
    now = now.add(next.wait);
    if (!next.done.isCompleted) next.done.complete();
    // Yield microtasks only: Future.delayed(Duration.zero) is gated by the
    // widget tester's fake async clock and would never complete here.
    for (var i = 0; i < 24; i++) {
      await null;
    }
  }

  /// Advances time without firing pending waits (used for paused/cancelled
  /// timers while backgrounded or after the automatic budget has expired).
  Future<void> advanceSeconds(int seconds) async {
    now = now.add(Duration(seconds: seconds));
    _pending.clear();
    await null;
  }
}

class _FakeLauncher implements NetworkSettingsLauncher {
  @override
  Future<bool> open() async => false;
}

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

class _TestAuthProvider extends AuthProvider {
  _TestAuthProvider()
    : super(
        onboardingProvider: OnboardingProvider(
          repository: _FakeOnboardingRepository(),
        ),
      );

  int restoreCalls = 0;

  @override
  AuthStatus get status => AuthStatus.authenticated;

  @override
  Future<void> checkAuthStatus() async {
    restoreCalls++;
    notifyListeners();
  }
}

class _Harness {
  _Harness._(
    this.probe,
    this.timers,
    this.controller,
    this.experience,
    this.auth,
  );

  final _FakeProbe probe;
  final _FakeTimers timers;
  final ConnectivityController controller;
  final ConnectionExperienceController experience;
  final _TestAuthProvider auth;

  factory _Harness({
    Future<ConnectivityState> Function()? handler,
    Duration waitingBudget = const Duration(seconds: 120),
  }) {
    final probe = _FakeProbe();
    if (handler != null) probe.handler = handler;
    final timers = _FakeTimers();
    final controller = ConnectivityController(
      probe: probe,
      autoRetry: false,
      delay: (_) async {},
    );
    final experience = ConnectionExperienceController(
      connectivity: controller,
      now: () => timers.now,
      delay: timers.delay,
      waitingBudget: waitingBudget,
    );
    return _Harness._(
      probe,
      timers,
      controller,
      experience,
      _TestAuthProvider(),
    );
  }

  void dispose() {
    experience.dispose();
    controller.dispose();
    auth.dispose();
  }
}

Widget _connectionApp({
  required ConnectionExperienceController experience,
  required ConnectivityController controller,
  required AuthProvider auth,
  Locale locale = const Locale('en'),
  bool dark = false,
  double textScale = 1,
  bool reduceMotion = false,
  WidgetBuilder? animationBuilder,
}) {
  final orchestrator = StartupOrchestrator(
    connectivity: controller,
    experience: experience,
    permissionsReady: Future.value(),
    delay: (_) async {},
    reducedMotion: reduceMotion,
  )..start();
  addTearDown(orchestrator.dispose);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ConnectivityController>.value(value: controller),
      ChangeNotifierProvider<ConnectionExperienceController>.value(
        value: experience,
      ),
      ChangeNotifierProvider<StartupOrchestrator>.value(value: orchestrator),
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
    ],
    child: MaterialApp(
      theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: ConnectivityGate(
        orchestrator: orchestrator,
        networkSettings: _FakeLauncher(),
        animationBuilder: animationBuilder,
        child: const Text('app content'),
      ),
    ),
  );
}

/// Bounded pumping for screens with continuous (Lottie / pulse) animations;
/// pumpAndSettle never settles while a seamless loop is running.
Future<void> _pumpUI(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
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
  group('Bundled cinematic WebP assets', () {
    Future<ui.Codec> codecFor(String asset) async {
      final data = await rootBundle.load(asset);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return ui.instantiateImageCodec(bytes);
    }

    test(
      'story plays once sequentially and sunrise waiting frame is static',
      () async {
        final story = await codecFor(FarmMateJourneyPainting.storyAsset);
        expect(story.frameCount, FarmMateJourneyPainting.storyFrameCount);
        expect(story.repetitionCount, 0); // play once, hold final frame
        for (var i = 0; i < story.frameCount; i++) {
          final frame = await story.getNextFrame();
          expect(frame.image.width, 306);
          expect(frame.image.height, 306);
          expect(frame.duration, const Duration(milliseconds: 650));
          frame.image.dispose();
        }
        story.dispose();

        final sunrise = await codecFor(FarmMateJourneyPainting.sunriseAsset);
        expect(sunrise.frameCount, 1);
        final frame = await sunrise.getNextFrame();
        expect(frame.image.width, 306);
        expect(frame.image.height, 306);
        frame.image.dispose();
        sunrise.dispose();
      },
    );

    test('assets are small enough for offline bundling', () async {
      final story = await rootBundle.load(FarmMateJourneyPainting.storyAsset);
      final sunrise = await rootBundle.load(
        FarmMateJourneyPainting.sunriseAsset,
      );
      expect(story.lengthInBytes, lessThan(500 * 1024));
      expect(sunrise.lengthInBytes, lessThan(120 * 1024));
      expect(story.lengthInBytes + sunrise.lengthInBytes, lessThan(814106));
    });
  });

  group('Health and readiness probe', () {
    Future<ConnectivityState> probeWith(
      int healthStatus,
      Object healthData, {
      int? readyStatus,
      Object? readyData,
    }) {
      final dio = DioForTest(healthStatus, healthData, readyStatus, readyData);
      return BackendConnectivityProbe(dio: dio.dio).probe();
    }

    test('requires both liveness and readiness to declare ready', () async {
      expect(
        await probeWith(
          200,
          {'status': 'healthy'},
          readyStatus: 200,
          readyData: {'status': 'ready'},
        ),
        ConnectivityState.ready,
      );
      expect(
        await probeWith(
          200,
          {'status': 'healthy'},
          readyStatus: 503,
          readyData: {'status': 'not_ready'},
        ),
        ConnectivityState.backendUnavailable,
      );
      expect(
        await probeWith(200, {'status': 'healthy'}, readyStatus: 302),
        ConnectivityState.serviceUnreachable,
      );
      expect(
        await probeWith(200, '<html>captive portal</html>'),
        ConnectivityState.serviceUnreachable,
      );
      expect(await probeWith(503, ''), ConnectivityState.backendUnavailable);
    });
  });

  group('Connection status messages', () {
    const l10n = AppLocalizations(Locale('en'));

    test('follows elapsed waiting bands', () {
      const state = ConnectionExperienceState.waitingForBackendReadiness;
      expect(
        connectionStatusMessage(
          state: state,
          elapsed: Duration.zero,
          l10n: l10n,
        ),
        'Connecting to FarmMate...',
      );
      expect(
        connectionStatusMessage(
          state: state,
          elapsed: const Duration(seconds: 5),
          l10n: l10n,
        ),
        'Preparing your farm assistant...',
      );
      expect(
        connectionStatusMessage(
          state: state,
          elapsed: const Duration(seconds: 15),
          l10n: l10n,
        ),
        'Getting everything ready for you...',
      );
      expect(
        connectionStatusMessage(
          state: state,
          elapsed: const Duration(seconds: 30),
          l10n: l10n,
        ),
        'Thank you for your patience...',
      );
      expect(
        connectionStatusMessage(
          state: state,
          elapsed: const Duration(seconds: 60),
          l10n: l10n,
        ),
        "Still connecting. We're here with you.",
      );
      expect(
        connectionStatusMessage(
          state: state,
          elapsed: const Duration(seconds: 120),
          l10n: l10n,
        ),
        'FarmMate is taking longer than expected. Please try again.',
      );
    });

    test('real states override elapsed message', () {
      expect(
        connectionStatusMessage(
          state: ConnectionExperienceState.internetUnavailable,
          elapsed: const Duration(seconds: 70),
          l10n: l10n,
        ),
        "You're offline right now. We'll reconnect when your internet returns.",
      );
    });
  });

  group('ConnectionExperienceController', () {
    test('immediate backend availability reports backendReady', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);

      await harness.controller.checkNow();
      harness.experience.start();

      expect(harness.experience.state, ConnectionExperienceState.backendReady);
      expect(harness.probe.calls, 1);
      expect(harness.timers.waits, isEmpty);
    });

    test('delayed readiness recovers automatically with 2s backoff', () async {
      var fail = true;
      final harness = _Harness(
        handler: () async => fail
            ? ConnectivityState.serviceUnreachable
            : ConnectivityState.ready,
      );
      addTearDown(harness.dispose);

      await harness.controller.checkNow();
      harness.experience.start();
      expect(harness.timers.waits.first, const Duration(seconds: 2));

      fail = false;
      await harness.timers.advanceToNextRetry();

      expect(harness.experience.state, ConnectionExperienceState.backendReady);
      expect(harness.probe.calls, 2);
    });

    test('retry intervals are 2, 4, 8, then capped at 10 seconds', () async {
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);

      await harness.controller.checkNow();
      harness.experience.start();
      for (var i = 0; i < 7; i++) {
        await harness.timers.advanceToNextRetry();
      }

      expect(harness.timers.waits.take(7).toList(), const [
        Duration(seconds: 2),
        Duration(seconds: 4),
        Duration(seconds: 8),
        Duration(seconds: 10),
        Duration(seconds: 10),
        Duration(seconds: 10),
        Duration(seconds: 10),
      ]);
    });

    test(
      'simulated 30s cold start waits through status bands then recovers',
      () async {
        final harness = _Harness();
        addTearDown(harness.dispose);
        final startedAt = harness.timers.now;
        harness.probe.handler = () async =>
            harness.timers.now.difference(startedAt) >=
                const Duration(seconds: 30)
            ? ConnectivityState.ready
            : ConnectivityState.serviceUnreachable;

        await harness.controller.checkNow();
        harness.experience.start();
        expect(
          connectionStatusMessage(
            state: harness.experience.state,
            elapsed: harness.experience.elapsed,
            l10n: const AppLocalizations(Locale('en')),
          ),
          'Connecting to FarmMate...',
        );

        final seen = <String>{};
        while (harness.experience.state !=
            ConnectionExperienceState.backendReady) {
          seen.add(
            connectionStatusMessage(
              state: harness.experience.state,
              elapsed: harness.experience.elapsed,
              l10n: const AppLocalizations(Locale('en')),
            ),
          );
          await harness.timers.advanceToNextRetry();
        }
        expect(seen, contains('Preparing your farm assistant...'));
        expect(seen, contains('Getting everything ready for you...'));
        expect(
          harness.timers.now.difference(startedAt).inSeconds,
          greaterThanOrEqualTo(30),
        );
        expect(
          harness.experience.state,
          ConnectionExperienceState.backendReady,
        );
      },
    );

    test(
      'simulated 60s and 90s cold starts stay patient and recover',
      () async {
        for (final recoveryAt in [60, 90]) {
          final harness = _Harness();
          addTearDown(harness.dispose);
          final startedAt = harness.timers.now;
          harness.probe.handler = () async =>
              harness.timers.now.difference(startedAt) >=
                  Duration(seconds: recoveryAt)
              ? ConnectivityState.ready
              : ConnectivityState.serviceUnreachable;

          await harness.controller.checkNow();
          harness.experience.start();
          final seenMessages = <String>{};
          while (harness.experience.state !=
              ConnectionExperienceState.backendReady) {
            seenMessages.add(
              connectionStatusMessage(
                state: harness.experience.state,
                elapsed: harness.experience.elapsed,
                l10n: const AppLocalizations(Locale('en')),
              ),
            );
            await harness.timers.advanceToNextRetry();
          }
          if (recoveryAt == 60) {
            expect(seenMessages, contains('Thank you for your patience...'));
          } else {
            expect(
              seenMessages,
              contains("Still connecting. We're here with you."),
            );
          }
          expect(
            harness.experience.state,
            ConnectionExperienceState.backendReady,
          );
        }
      },
    );

    test('a single DNS hint does not claim the internet is offline', () async {
      var calls = 0;
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.probe.handler = () async {
        calls++;
        return calls == 1
            ? ConnectivityState.noNetwork
            : ConnectivityState.serviceUnreachable;
      };

      await harness.controller.checkNow();
      harness.experience.start();
      expect(
        harness.experience.state,
        ConnectionExperienceState.connectingToServer,
      );
      expect(
        harness.experience.state,
        isNot(ConnectionExperienceState.internetUnavailable),
      );

      for (var i = 0; i < 2; i++) {
        await harness.timers.advanceToNextRetry();
      }
      expect(
        harness.experience.state,
        ConnectionExperienceState.waitingForBackendReadiness,
      );
    });

    test(
      'internet disconnection requires repeated evidence and recovers',
      () async {
        var offline = true;
        final harness = _Harness();
        addTearDown(harness.dispose);
        harness.probe.handler = () async =>
            offline ? ConnectivityState.noNetwork : ConnectivityState.ready;

        await harness.controller.checkNow();
        harness.experience.start();
        expect(
          harness.experience.state,
          isNot(ConnectionExperienceState.internetUnavailable),
        );

        await harness.timers.advanceToNextRetry();
        expect(
          harness.experience.state,
          ConnectionExperienceState.internetUnavailable,
        );

        offline = false;
        await harness.timers.advanceToNextRetry();
        expect(
          harness.experience.state,
          ConnectionExperienceState.backendReady,
        );
      },
    );

    test('extended server failure ends automatic waiting after 120s', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.probe.handler = () async => ConnectivityState.serviceUnreachable;

      await harness.controller.checkNow();
      harness.experience.start();
      while (harness.experience.state !=
          ConnectionExperienceState.extendedServerFailure) {
        await harness.timers.advanceToNextRetry();
      }
      final callsAtExpiry = harness.probe.calls;
      await harness.timers.advanceSeconds(60);

      expect(
        harness.experience.state,
        ConnectionExperienceState.extendedServerFailure,
      );
      expect(harness.probe.calls, callsAtExpiry);
    });

    test('manual retry resets the budget and recovers', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.probe.handler = () async => ConnectivityState.serviceUnreachable;

      await harness.controller.checkNow();
      harness.experience.start();
      while (harness.experience.state !=
          ConnectionExperienceState.extendedServerFailure) {
        await harness.timers.advanceToNextRetry();
      }
      harness.probe.handler = () async => ConnectivityState.ready;
      await harness.experience.retryNow();

      expect(harness.experience.state, ConnectionExperienceState.backendReady);
      expect(harness.experience.elapsed, Duration.zero);
    });

    test('duplicate requests never overlap', () async {
      final gate = Completer<ConnectivityState>();
      final harness = _Harness();
      addTearDown(harness.dispose);
      harness.probe.handler = () => gate.future;

      final first = harness.controller.checkNow();
      final second = harness.controller.checkNow();
      harness.experience.start();
      expect(harness.probe.calls, 1);

      gate.complete(ConnectivityState.ready);
      await Future.wait([first, second]);
      expect(harness.probe.maxConcurrent, 0);
      expect(harness.experience.state, ConnectionExperienceState.backendReady);
    });

    test('background pauses retries and foreground resumes them', () async {
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);

      await harness.controller.checkNow();
      harness.experience.start();
      harness.experience.setForeground(false);
      await harness.timers.advanceSeconds(60);
      expect(harness.probe.calls, 1);

      harness.experience.setForeground(true);
      await harness.timers.advanceToNextRetry();
      expect(harness.probe.calls, 2);
    });

    test('disposal cancels outstanding connection checks', () async {
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      await harness.controller.checkNow();
      harness.experience.start();
      harness.experience.dispose();
      harness.controller.dispose();
      harness.auth.dispose();
      await harness.timers.advanceSeconds(120);
      expect(harness.probe.calls, 1);
    });
  });

  group('Branded connection screen', () {
    testWidgets('shows official logo, headline, painting and leaf loading', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
        ),
      );
      await _pumpUI(tester);

      expect(
        find.byKey(const Key('connection_required_screen')),
        findsOneWidget,
      );
      expect(find.text('FarmMate AI'), findsOneWidget);
      expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
      expect(find.byType(FarmMateJourneyPainting), findsOneWidget);
      expect(find.byType(LeafLoadingIcons), findsOneWidget);
      expect(find.byKey(const Key('connection_try_again')), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(find.textContaining('Retrying in'), findsNothing);
      final scaffold = tester.widget<Scaffold>(
        find.byKey(const Key('connection_required_screen')),
      );
      expect(scaffold.backgroundColor, Colors.white);
    });

    testWidgets('extended failure shows the friendly message and retry', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
        waitingBudget: Duration.zero,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
        ),
      );
      await _pumpUI(tester);

      expect(
        find.text('FarmMate is taking longer than expected. Please try again.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('connection_try_again')), findsOneWidget);
    });

    testWidgets('offline shows the required copy and network settings', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.noNetwork,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();
      await harness.timers.advanceToNextRetry();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
        ),
      );
      await _pumpUI(tester);

      expect(
        find.text(
          "You're offline right now. We'll reconnect when your internet returns.",
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('connection_network_settings')),
        findsOneWidget,
      );
      expect(find.text('Connected to FarmMate AI.'), findsNothing);
    });

    testWidgets('localized in Telugu and Hindi', (tester) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      for (final locale in const [Locale('te'), Locale('hi')]) {
        await tester.pumpWidget(
          _connectionApp(
            experience: harness.experience,
            controller: harness.controller,
            auth: harness.auth,
            locale: locale,
          ),
        );
        await _pumpUI(tester);

        expect(find.text('A Farmer Is Never Alone.'), findsNothing);
        expect(
          find.text(
            locale.languageCode == 'te'
                ? 'రైతు ఎప్పుడూ ఒంటరి కాదు.'
                : 'किसान कभी अकेला नहीं होता।',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('renders in light and dark themes without overflow', (
      tester,
    ) async {
      _usePhone(tester, const Size(320, 568));
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      for (final dark in [false, true]) {
        await tester.pumpWidget(
          _connectionApp(
            experience: harness.experience,
            controller: harness.controller,
            auth: harness.auth,
            dark: dark,
            textScale: 1.5,
          ),
        );
        await _pumpUI(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
      }
    });

    testWidgets('reduced motion shows the static sunrise immediately', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
          reduceMotion: true,
        ),
      );
      await _pumpUI(tester);

      final animation = tester.state<FarmMateJourneyPaintingState>(
        find.byType(FarmMateJourneyPainting),
      );
      expect(animation.isAnimating, isFalse);
      expect(animation.isStoryComplete, isTrue);
    });

    testWidgets('painting failure shows the static sunrise fallback', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
          animationBuilder: (_) =>
              FarmMateJourneyPainting(bundle: _FailingAssetBundle()),
        ),
      );
      await _pumpUI(tester);

      expect(
        find.byKey(const Key('farmmate_sunrise_fallback')),
        findsOneWidget,
      );
      expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('background pauses and foreground resumes the animation', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
        ),
      );
      await _pumpUI(tester);

      final animation = tester.state<FarmMateJourneyPaintingState>(
        find.byType(FarmMateJourneyPainting),
      );
      expect(animation.isAnimating, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(animation.isAnimating, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(animation.isAnimating, isTrue);
      addTearDown(() {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      });
    });

    testWidgets('story plays once then reveals headline and leaf loaders', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
        ),
      );
      await _pumpUI(tester);
      final painting = tester.state<FarmMateJourneyPaintingState>(
        find.byType(FarmMateJourneyPainting),
      );
      expect(painting.isAnimating, isTrue);
      expect(painting.isStoryComplete, isFalse);

      await tester.pump(FarmMateJourneyPainting.storyDuration);
      await _pumpUI(tester);

      expect(painting.isStoryComplete, isTrue);
      expect(painting.isAnimating, isFalse);
      expect(find.byType(LeafLoadingIcons), findsOneWidget);
      expect(find.text('Connecting to FarmMate...'), findsOneWidget);
    });

    testWidgets('session is preserved through a connection outage', (
      tester,
    ) async {
      _usePhone(tester);
      final harness = _Harness(
        handler: () async => ConnectivityState.serviceUnreachable,
      );
      addTearDown(harness.dispose);
      await harness.controller.checkNow();
      harness.experience.start();

      await tester.pumpWidget(
        _connectionApp(
          experience: harness.experience,
          controller: harness.controller,
          auth: harness.auth,
        ),
      );
      await _pumpUI(tester);

      expect(harness.auth.status, AuthStatus.authenticated);
      expect(harness.auth.restoreCalls, 0);
      expect(find.text('app content'), findsOneWidget);
    });
  });
}

class _FailingAssetBundle extends AssetBundle {
  bool _isManifest(String key) =>
      key.startsWith('AssetManifest') || key.startsWith('FontManifest');

  @override
  Future<ByteData> load(String key) => _isManifest(key)
      ? rootBundle.load(key)
      : Future<ByteData>.error(StateError('Asset missing: $key'));

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) => _isManifest(key)
      ? rootBundle.loadStructuredData<T>(key, parser)
      : Future<T>.error(StateError('Asset missing: $key'));

  @override
  String toString() => 'FailingAssetBundle';
}

/// Builds Dio responses without a network socket for the probe contract test.
class DioForTest {
  DioForTest(
    this.healthStatus,
    this.healthData,
    this.readyStatus,
    this.readyData,
  );

  final int healthStatus;
  final Object healthData;
  final int? readyStatus;
  final Object? readyData;
  late final dio = Dio()
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final ready = options.path.endsWith('/health/ready');
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: ready ? (readyStatus ?? healthStatus) : healthStatus,
              data: ready ? (readyData ?? healthData) : healthData,
            ),
          );
        },
      ),
    );
}
