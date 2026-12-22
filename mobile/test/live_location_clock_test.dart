import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/features/weather/presentation/weather_visual_theme.dart';
import 'package:mobile/features/weather/widgets/live_location_clock.dart';

DateTime _utc(int hour, int minute, [int second = 0]) =>
    DateTime.utc(2026, 12, 9, hour, minute, second);

Widget _host(String? timezone, {DateTime Function()? now}) => MaterialApp(
      home: LiveLocationClock(timezone: timezone, theme: WeatherVisualTheme.sunnyDay, now: now),
    );

void main() {
  testWidgets('renders IST time and long date for Asia/Kolkata', (tester) async {
    await tester.pumpWidget(_host('Asia/Kolkata', now: () => _utc(4, 53)));
    // 04:53Z -> 10:23 AM IST.
    expect(find.text('10:23 AM'), findsOneWidget);
    expect(find.text('Wednesday, 9 December'), findsOneWidget);
  });

  testWidgets('unknown timezone shows honest unavailable state', (tester) async {
    await tester.pumpWidget(_host(null));
    expect(find.text('Local time unavailable'), findsOneWidget);
  });

  testWidgets('updates automatically at the next minute boundary', (tester) async {
    // Track the fake test clock so pumping advances the displayed time.
    final startAt = tester.binding.clock.now();
    await tester.pumpWidget(_host('Asia/Kolkata', now: () => _utc(4, 53, 10).add(tester.binding.clock.now().difference(startAt))));
    expect(find.text('10:23 AM'), findsOneWidget);

    // Advance past the minute boundary (49.5s to the next minute).
    await tester.pump(const Duration(seconds: 50));
    expect(find.text('10:24 AM'), findsOneWidget);
  });

  testWidgets('timer is cancelled on dispose', (tester) async {
    await tester.pumpWidget(_host('Asia/Kolkata', now: () => _utc(4, 53, 10)));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
    // No exceptions from a timer firing after disposal.
    expect(tester.takeException(), isNull);
  });
}
