import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'home_dashboard_test.dart';

void main() {
  testWidgets('carousel exposes page, metric and sun semantics', (tester) async {
    final handle = tester.ensureSemantics();

    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Weather card 1 of 2'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Humidity:')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Sunrise')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Sunset')), findsWidgets);

    handle.dispose();
  });

  testWidgets('carousel header actions meet the 48dp touch target', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    for (final key in ['home_weather_refresh', 'home_weather_details']) {
      final size = tester.getSize(find.byKey(Key(key)));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
  });
}
