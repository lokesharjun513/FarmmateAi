import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:mobile/shared/widgets/press_scale.dart';

void main() {
  for (final language in ['en', 'hi', 'te']) {
    test('Indian grouping and display precision in $language', () {
      final numbers = FarmNumbers.forLocale(Locale(language));
      expect(numbers.area(1234567.1251), '12,34,567.13');
      expect(numbers.area(10), '10');
      expect(numbers.percent(42.9), '43%');
      expect(numbers.tenths(3), '3.0');
      final amount = numbers.rupees(1234567.5, const TextStyle(fontSize: 20));
      expect(amount.toPlainText(), '₹12,34,567.50');
      expect(amount.children!.single.style!.fontSize, lessThan(20));
    });
  }

  testWidgets('nested actions shrink only once and release on drag', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Center(
          child: PressScale(
            child: PressScale(child: SizedBox.square(dimension: 100)),
          ),
        ),
      ),
    );
    final down = await t.startGesture(
      t.getCenter(find.byType(PressScale).last),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    Iterable<double> scales() => t
        .widgetList<ScaleTransition>(
          find.descendant(
            of: find.byType(PressScale).first,
            matching: find.byType(ScaleTransition),
          ),
        )
        .map((s) => s.scale.value);
    expect(scales(), [1, .96]);
    await down.moveBy(const Offset(0, 40));
    await t.pumpAndSettle();
    for (final scale in scales()) {
      expect(scale, closeTo(1, .001));
    }
    await down.up();
  });

  testWidgets('initial list stagger is skipped on return and reduced motion', (
    t,
  ) async {
    Widget list(bool reduced) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: ListView.builder(
          itemExtent: 100,
          itemCount: 50,
          itemBuilder: (_, i) => ListEntrance(index: i, child: Text('item $i')),
        ),
      ),
    );
    await t.pumpWidget(list(false));
    await t.pump(const Duration(milliseconds: 80));
    double alpha(int i) => t
        .widget<Opacity>(
          find
              .ancestor(
                of: find.text('item $i'),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(alpha(0), greaterThan(0));
    expect(alpha(4), 0);
    await t.pumpAndSettle();
    final scroll = t.state<ScrollableState>(find.byType(Scrollable)).position;
    scroll.jumpTo(1500);
    await t.pump();
    scroll.jumpTo(0);
    await t.pump();
    expect(
      find.ancestor(of: find.text('item 0'), matching: find.byType(Opacity)),
      findsNothing,
    );
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(list(true));
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
  });
}
