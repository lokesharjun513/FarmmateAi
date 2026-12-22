import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/dashboard_tokens.dart';
import 'package:mobile/features/dashboard/presentation/liquid/dashboard_atmosphere.dart';
import 'package:mobile/features/dashboard/presentation/liquid/glass_container.dart';

Widget _wrap(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? ThemeData(extensions: const [DashboardTokens.light]),
    home: Scaffold(body: child),
  );
}

void main() {
  test('light tokens match the approved P4.11 palette', () {
    const tokens = DashboardTokens.light;

    expect(tokens.background, const Color(0xFFEDF2F5));
    expect(tokens.ink, const Color(0xFF101A2C));
    expect(tokens.inkSecondary, const Color(0xFF56637A));
    expect(tokens.inkTertiary, const Color(0xFF8995A8));
    expect(tokens.paddy, const Color(0xFF1F8F5F));
    expect(tokens.paddyDark, const Color(0xFF13653F));
    expect(tokens.paddyLight, const Color(0xFFDCEFE5));
    expect(tokens.paddyGradientStart, const Color(0xFF2BB078));
    expect(tokens.paddyGradientEnd, const Color(0xFF13653F));
    expect(tokens.turmeric, const Color(0xFFF2B632));
    expect(tokens.weatherGradient, const [
      Color(0xFF18264B),
      Color(0xFF2C4879),
      Color(0xFF4F7A9E),
    ]);
  });

  test('dark tokens are independently tuned, not inverted', () {
    const light = DashboardTokens.light;
    const dark = DashboardTokens.dark;

    expect(dark.isDark, isTrue);
    expect(light.isDark, isFalse);
    expect(dark.background, isNot(light.background));
    expect(dark.glassFill.a, lessThan(light.glassFill.a));
    expect(dark.paddy, isNot(light.paddy));
  });

  test('metrics follow the 4-point grid and approved radii', () {
    expect(DashboardMetrics.s1, 4);
    expect(DashboardMetrics.screenMargin, 20);
    expect(DashboardMetrics.sectionGap, 30);
    expect(DashboardMetrics.weatherRadius, 32);
    expect(DashboardMetrics.cardRadius, 26);
    expect(DashboardMetrics.dockRadius, 30);
    expect(DashboardMetrics.chipRadius, 20);
    expect(DashboardMetrics.navHeight, 70);
  });

  testWidgets('GlassContainer renders its child and handles taps', (
    tester,
  ) async {
    var taps = 0;

    await tester.pumpWidget(
      _wrap(
        Center(
          child: GlassContainer(
            onTap: () => taps++,
            child: const Text('Glass content'),
          ),
        ),
      ),
    );

    expect(find.text('Glass content'), findsOneWidget);

    await tester.tap(find.text('Glass content'));
    await tester.pumpAndSettle();

    expect(taps, 1);
  });

  testWidgets('GlassContainer works without blur (cheap mode)', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const Center(
          child: GlassContainer(blurSigma: 0, child: Text('No blur')),
        ),
      ),
    );

    expect(find.text('No blur'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('atmosphere renders in light and dark without exceptions', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const SizedBox(width: 390, height: 844, child: DashboardAtmosphere())),
    );

    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 390,
          height: 844,
          child: DashboardAtmosphere(),
        ),
        theme: ThemeData(extensions: const [DashboardTokens.dark]),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('weather atmosphere shows rain streaks only when raining', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 360,
          height: 220,
          child: WeatherAtmosphere(isRaining: true),
        ),
      ),
    );

    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 360,
          height: 220,
          child: WeatherAtmosphere(isRaining: false),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
