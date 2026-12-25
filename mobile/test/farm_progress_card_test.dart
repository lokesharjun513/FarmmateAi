import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/tasks/presentation/widgets/farm_progress_card.dart';

import 'fake_task_services.dart';

Widget _wrap(Widget child, {ThemeData? theme, double width = 390}) {
  return MaterialApp(
    theme: theme ?? FarmMateTheme.light,
    home: Scaffold(
      body: Center(
        child: SizedBox(width: width, child: child),
      ),
    ),
  );
}

void main() {
  group('progress bands', () {
    test('null and zero are neutral', () {
      expect(farmProgressBand(null), FarmProgressBand.empty);
      expect(farmProgressBand(0), FarmProgressBand.empty);
    });

    test('orange 1-24', () {
      expect(farmProgressBand(1), FarmProgressBand.orange);
      expect(farmProgressBand(19), FarmProgressBand.orange);
      expect(farmProgressBand(24), FarmProgressBand.orange);
    });

    test('blue 25-64', () {
      expect(farmProgressBand(25), FarmProgressBand.blue);
      expect(farmProgressBand(50), FarmProgressBand.blue);
      expect(farmProgressBand(64), FarmProgressBand.blue);
    });

    test('green 65-100', () {
      expect(farmProgressBand(65), FarmProgressBand.green);
      expect(farmProgressBand(99), FarmProgressBand.green);
      expect(farmProgressBand(100), FarmProgressBand.green);
    });

    test('accent uses the muted FarmMate light palette', () {
      expect(
        farmProgressAccent(10, FarmMateColors.light),
        const Color(0xFFB66119),
      );
      expect(
        farmProgressAccent(50, FarmMateColors.light),
        const Color(0xFF276DA6),
      );
      expect(
        farmProgressAccent(80, FarmMateColors.light),
        const Color(0xFF34C759),
      );
      expect(
        farmProgressAccent(100, FarmMateColors.light),
        const Color(0xFF34C759),
      );
    });
  });

  testWidgets('renders percentage and fills half the background at 50%', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(FarmProgressCard(farm: farmFixture())));
    await tester.pumpAndSettle();

    expect(find.text('50%'), findsOneWidget);
    expect(find.text('2 of 4 activities done'), findsOneWidget);
    expect(find.text('North Field'), findsOneWidget);
    expect(find.text('1 today'), findsOneWidget);
    expect(find.text('1 overdue'), findsOneWidget);

    final fill = tester.widget<FractionallySizedBox>(
      find.byType(FractionallySizedBox).first,
    );

    expect(fill.widthFactor, closeTo(0.5, 0.001));
  });

  testWidgets('zero-activity farm never shows a misleading percentage', (
    tester,
  ) async {
    final farm = farmFixture(
      progress: progressFixture(
        total: 0,
        completed: 0,
        pending: 0,
        overdue: 0,
        today: 0,
        percentage: null,
        label: 'No activities planned',
      ),
      crops: const [],
    );

    await tester.pumpWidget(_wrap(FarmProgressCard(farm: farm)));
    await tester.pumpAndSettle();

    expect(find.text('--'), findsOneWidget);
    expect(find.text('No activities planned'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
    expect(find.byType(FractionallySizedBox), findsNothing);
  });

  testWidgets('100% fills the whole card width', (tester) async {
    final farm = farmFixture(
      progress: progressFixture(
        total: 2,
        completed: 2,
        pending: 0,
        overdue: 0,
        today: 0,
        percentage: 100,
        label: '100%',
      ),
    );

    await tester.pumpWidget(_wrap(FarmProgressCard(farm: farm)));
    await tester.pumpAndSettle();

    final fill = tester.widget<FractionallySizedBox>(
      find.byType(FractionallySizedBox).first,
    );

    expect(fill.widthFactor, closeTo(1.0, 0.001));
  });

  testWidgets('dark appearance renders with tuned palette', (tester) async {
    await tester.pumpWidget(
      _wrap(FarmProgressCard(farm: farmFixture()), theme: FarmMateTheme.dark),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('survives 320dp width and large text scaling', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
        child: _wrap(FarmProgressCard(farm: farmFixture()), width: 320),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('has an accessible semantic label', (tester) async {
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(_wrap(FarmProgressCard(farm: farmFixture())));
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel(RegExp('North Field, 50 percent complete')),
      findsOneWidget,
    );

    handle.dispose();
  });
}
