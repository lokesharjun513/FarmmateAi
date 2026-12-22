import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/core/connectivity/network_settings.dart';
import 'package:mobile/shared/widgets/connection_required_screen.dart';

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
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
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

void main() {
  testWidgets('no network shows the required connection copy', (tester) async {
    _useScreen(tester, const Size(390, 844));

    var tried = 0;

    await tester.pumpWidget(
      _app(
        home: ConnectionRequiredScreen(
          onTryAgain: () => tried++,
          networkSettings: _FakeLauncher(false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("You're not connected"), findsOneWidget);
    expect(
      find.text(
        'Turn on mobile data or connect to Wi-Fi to continue using FarmMate AI.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Live weather · AI insights · Farm management'),
      findsOneWidget,
    );
    expect(
      find.text('Automatically reconnects when internet is available.'),
      findsOneWidget,
    );
    expect(find.text('Network Settings'), findsOneWidget);

    await tester.tap(find.byKey(const Key('connection_try_again')));
    expect(tried, 1);
  });

  testWidgets('service unavailable is distinct from no internet', (
    tester,
  ) async {
    _useScreen(tester, const Size(390, 844));

    await tester.pumpWidget(
      _app(
        home: ConnectionRequiredScreen(
          problem: ConnectionProblem.serviceUnavailable,
          networkSettings: _FakeLauncher(false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FarmMate AI is temporarily unavailable'), findsOneWidget);
    expect(
      find.textContaining('Your internet connection works'),
      findsOneWidget,
    );
    expect(find.text("You're not connected"), findsNothing);
    // The service screen does not offer network settings.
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
    expect(find.text('Checking connection...'), findsOneWidget);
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
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('connection_network_settings')));
    await tester.pumpAndSettle();

    expect(launcher.calls, 1);
    expect(rechecked, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Network Settings falls back to guidance when unavailable', (
    tester,
  ) async {
    _useScreen(tester, const Size(390, 844));

    final launcher = _FakeLauncher(false);
    var rechecked = 0;

    await tester.pumpWidget(
      _app(
        home: ConnectionRequiredScreen(
          networkSettings: launcher,
          onRecheck: () => rechecked++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('connection_network_settings')));
    await tester.pumpAndSettle();

    expect(launcher.calls, 1);
    expect(find.text('Network settings'), findsOneWidget);
    expect(find.textContaining('turn on mobile data or Wi-Fi'), findsOneWidget);

    await tester.tap(find.text('Try Again').last);
    await tester.pumpAndSettle();

    expect(rechecked, 1);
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
      await tester.pumpAndSettle();

      expect(find.text("You're not connected"), findsNothing);
      expect(
        find.text(
          'Turn on mobile data or connect to Wi-Fi to continue using FarmMate AI.',
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('connection_try_again')), findsOneWidget);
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
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text("You're not connected"), findsOneWidget);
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
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('connection_try_again')), findsOneWidget);
  });

  testWidgets('exposes semantics for the heading and actions', (tester) async {
    _useScreen(tester, const Size(390, 844));
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      _app(
        home: const ConnectionRequiredScreen(
          networkSettings: PlatformNetworkSettingsLauncher(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final heading = tester.getSemantics(find.text("You're not connected"));
    expect(heading.label, "You're not connected");
    expect(heading.flagsCollection.isHeader, isTrue);

    final button = tester.getSemantics(
      find.byKey(const Key('connection_try_again')),
    );
    expect(button.flagsCollection.isButton, isTrue);
    expect(button.label, contains('Try Again'));

    handle.dispose();
  });
}
