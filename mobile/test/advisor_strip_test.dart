import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/dashboard_tokens.dart';
import 'package:mobile/features/dashboard/data/models/dashboard_model.dart';
import 'package:mobile/features/dashboard/presentation/liquid/advisor_strip.dart';

AdvisorDashboard advisor({
  bool available = false,
  String summary = '',
  String? reason,
}) {
  return AdvisorDashboard(
    summary: summary,
    priority: 'HIGH',
    isAvailable: available,
    reason: reason,
  );
}

Widget wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData(extensions: const [DashboardTokens.light]),
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('no farm offers Add Farm instead of Retry', (tester) async {
    var added = false;
    await tester.pumpWidget(
      wrap(
        AdvisorStrip(
          advisor: advisor(reason: 'no_farm'),
          isRefreshing: false,
          onRetry: () {},
          onAddFarm: () => added = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add a farm to get AI advice'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await tester.tap(find.byKey(const Key('home_advisor_action_button')));
    expect(added, isTrue);
  });

  testWidgets('no active crop offers Add Crop', (tester) async {
    var added = false;
    await tester.pumpWidget(
      wrap(
        AdvisorStrip(
          advisor: advisor(reason: 'no_active_crop'),
          isRefreshing: false,
          onRetry: () {},
          onAddCrop: () => added = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add a crop to get AI advice'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    await tester.tap(find.byKey(const Key('home_advisor_action_button')));
    expect(added, isTrue);
  });

  testWidgets('available advice shows the summary', (tester) async {
    await tester.pumpWidget(
      wrap(
        AdvisorStrip(
          advisor: advisor(
            available: true,
            summary: 'Irrigate before noon.',
          ),
          isRefreshing: false,
          onRetry: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Irrigate before noon.'), findsOneWidget);
    expect(find.byKey(const Key('home_advisor_action_button')), findsNothing);
  });

  testWidgets('provider failure keeps Retry', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      wrap(
        AdvisorStrip(
          advisor: advisor(reason: 'unavailable'),
          isRefreshing: false,
          onRetry: () => retried = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Advice unavailable'), findsOneWidget);
    await tester.tap(find.byKey(const Key('home_advisor_retry_button')));
    expect(retried, isTrue);
  });

  testWidgets('refreshing without advice shows a loading state', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        AdvisorStrip(
          advisor: advisor(reason: 'unavailable'),
          isRefreshing: true,
          onRetry: () {},
        ),
      ),
    );
    // The loading spinner animates forever, so settle the route only.
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Preparing your advice…'), findsOneWidget);
    expect(find.byKey(const Key('home_advisor_action_button')), findsNothing);
  });
}
