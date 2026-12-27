import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/core/connectivity/network_settings.dart';
import 'package:mobile/shared/widgets/connection_required_screen.dart';
import 'package:mobile/shared/widgets/farm_mate_brand_tile.dart';
import 'package:mobile/shared/widgets/farmmate_journey_painting.dart';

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

Widget _app({
  required Widget home,
  Locale locale = const Locale('en'),
  bool dark = false,
  double textScale = 1,
  bool reduceMotion = false,
}) {
  return MaterialApp(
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
    home: home,
  );
}

void _useScreen(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

/// Bounded pumping for screens with a continuous Lottie loop.
Future<void> _pumpUI(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  testWidgets('success group is centered in the safe viewport', (tester) async {
    _useScreen(tester, const Size(390, 844));
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
    addTearDown(tester.view.resetPadding);
    await tester.pumpWidget(
      _app(
        home: const ConnectionRequiredScreen(
          problem: ConnectionProblem.serviceUnavailable,
          showFinalSuccessScene: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final logo = tester.getRect(find.byType(FarmMateBrandTile));
    final headline = tester.getRect(find.text('A Farmer Is Never Alone.'));
    final painting = tester.getSize(find.byType(FarmMateJourneyPainting));
    expect((logo.top + headline.bottom) / 2, closeTo((48 + 820) / 2, .5));
    expect(logo.center.dx, closeTo(195, .5));
    expect(painting.width, painting.height);
  });

  testWidgets('no network shows the branded headline and offline copy', (
    tester,
  ) async {
    _useScreen(tester, const Size(390, 844));

    var tried = 0;

    await tester.pumpWidget(
      _app(
        home: ConnectionRequiredScreen(
          problem: ConnectionProblem.noNetwork,
          onTryAgain: () => tried++,
          networkSettings: _FakeLauncher(false),
        ),
      ),
    );
    await _pumpUI(tester);

    expect(find.byKey(const Key('connection_required_screen')), findsOneWidget);
    expect(find.text('FarmMate AI'), findsOneWidget);
    expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
    expect(find.byType(FarmMateJourneyPainting), findsOneWidget);
    expect(
      find.text(
        "You're offline right now. We'll reconnect when your internet returns.",
      ),
      findsOneWidget,
    );
    expect(find.text('Network Settings'), findsOneWidget);
    // No unnecessary manual retry while offline.
    expect(find.byKey(const Key('connection_try_again')), findsNothing);

    await tester.tap(find.byKey(const Key('connection_network_settings')));
    await _pumpUI(tester);
    // Fallback guidance dialog appears when platform launcher fails.
    expect(find.text('Network settings'), findsOneWidget);
    await tester.tap(find.text('Try Again').last);
    await _pumpUI(tester);
    expect(tried, 0);
  });

  testWidgets('extended server failure is distinct from no internet', (
    tester,
  ) async {
    _useScreen(tester, const Size(390, 844));

    await tester.pumpWidget(
      _app(
        home: const ConnectionRequiredScreen(
          problem: ConnectionProblem.serviceUnavailable,
          statusMessage:
              'FarmMate is taking longer than expected. Please try again.',
          showManualRetry: true,
          networkSettings: PlatformNetworkSettingsLauncher(),
        ),
      ),
    );
    await _pumpUI(tester);

    expect(
      find.text('FarmMate is taking longer than expected. Please try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('connection_try_again')), findsOneWidget);
    expect(
      find.text(
        "You're offline right now. We'll reconnect when your internet returns.",
      ),
      findsNothing,
    );
    expect(find.text('Network Settings'), findsNothing);
  });

  testWidgets('checking state disables Try Again and shows progress', (
    tester,
  ) async {
    _useScreen(tester, const Size(390, 844));

    await tester.pumpWidget(
      _app(
        home: const ConnectionRequiredScreen(
          isChecking: true,
          showManualRetry: true,
          networkSettings: PlatformNetworkSettingsLauncher(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final button = tester.widget<FilledButton>(
      find.byKey(const Key('connection_try_again')),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Reconnecting...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('Network Settings opens the platform panel when available', (
    tester,
  ) async {
    _useScreen(tester, const Size(390, 844));

    final launcher = _FakeLauncher(true);
    var rechecked = 0;

    await tester.pumpWidget(
      _app(
        home: ConnectionRequiredScreen(
          networkSettings: launcher,
          onRecheck: () => rechecked++,
        ),
      ),
    );
    await _pumpUI(tester);

    await tester.tap(find.byKey(const Key('connection_network_settings')));
    await _pumpUI(tester);

    expect(launcher.calls, 1);
    expect(rechecked, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('renders localized copy in Telugu and Hindi', (tester) async {
    _useScreen(tester, const Size(390, 844));

    for (final locale in const [Locale('te'), Locale('hi')]) {
      await tester.pumpWidget(
        _app(
          locale: locale,
          home: const ConnectionRequiredScreen(
            networkSettings: PlatformNetworkSettingsLauncher(),
          ),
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
      expect(
        find.byKey(const Key('connection_network_settings')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('renders in dark mode with the dark surface', (tester) async {
    _useScreen(tester, const Size(390, 844));

    await tester.pumpWidget(
      _app(
        dark: true,
        home: const ConnectionRequiredScreen(
          networkSettings: PlatformNetworkSettingsLauncher(),
        ),
      ),
    );
    await _pumpUI(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('A Farmer Is Never Alone.'), findsOneWidget);
  });

  testWidgets('small screen at 2x text does not overflow', (tester) async {
    _useScreen(tester, const Size(320, 480));

    await tester.pumpWidget(
      _app(
        textScale: 2,
        home: const ConnectionRequiredScreen(
          networkSettings: PlatformNetworkSettingsLauncher(),
        ),
      ),
    );
    await _pumpUI(tester);
    await _pumpUI(tester);

    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('connection_network_settings')),
      findsOneWidget,
    );
  });

  testWidgets('exposes semantics for the heading and actions', (tester) async {
    _useScreen(tester, const Size(390, 844));
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      _app(
        reduceMotion: true,
        home: const ConnectionRequiredScreen(
          showManualRetry: true,
          networkSettings: PlatformNetworkSettingsLauncher(),
        ),
      ),
    );
    await _pumpUI(tester);

    final heading = tester.getSemantics(find.text('A Farmer Is Never Alone.'));
    expect(heading.label, 'A Farmer Is Never Alone.');
    expect(heading.flagsCollection.isHeader, isTrue);

    final button = tester.getSemantics(
      find.byKey(const Key('connection_try_again')),
    );
    expect(button.flagsCollection.isButton, isTrue);
    expect(button.label, contains('Try Again'));

    handle.dispose();
  });
}
