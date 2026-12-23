import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/dashboard/presentation/liquid/dashboard_section.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_crop_overview.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_header.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_view_models.dart';
import 'package:mobile/features/dashboard/presentation/liquid/press_scale.dart';

Widget _host(Widget child) {
  return MaterialApp(
    theme: FarmMateTheme.light,
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void _noop() {}

void main() {
  group('DashboardSection', () {
    testWidgets('groups heading, action and content in one bordered card', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          DashboardSection(
            key: const Key('section'),
            heading: 'Crop Overview',
            action: TextButton(
              onPressed: _noop,
              child: const Text('View Advice'),
            ),
            child: const Text('section content'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Crop Overview'), findsOneWidget);
      expect(find.text('View Advice'), findsOneWidget);
      expect(find.text('section content'), findsOneWidget);

      final container = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(const Key('section')),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = container.decoration! as BoxDecoration;

      expect(decoration.borderRadius, BorderRadius.circular(24));
      expect(decoration.border!.top.width, 1);
      expect(decoration.border!.top.color, const Color(0xFFDCE5DF));
      expect(container.padding, const EdgeInsets.all(16));
    });
  });

  group('PressScale', () {
    double scaleOf(WidgetTester tester) {
      return tester
          .widget<ScaleTransition>(find.byType(ScaleTransition))
          .scale
          .value;
    }

    testWidgets('shrinks on press and springs back on release', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: PressScale(child: SizedBox(width: 120, height: 80)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressScale)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      final pressed = scaleOf(tester);
      expect(pressed, lessThan(1));
      expect(pressed, greaterThanOrEqualTo(0.96));

      await gesture.up();
      await tester.pumpAndSettle();

      expect(scaleOf(tester), closeTo(1, 0.001));
    });

    testWidgets('does not animate when reduced motion is requested', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Center(
              child: PressScale(child: SizedBox(width: 120, height: 80)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PressScale)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));

      expect(scaleOf(tester), 1);

      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('Notification bell', () {
    testWidgets('shows the badge from real unread state and forwards taps', (
      tester,
    ) async {
      var taps = 0;

      await tester.pumpWidget(
        _host(
          LiquidHeader(
            farmerName: 'Test Farmer',
            initials: 'TF',
            unreadCount: 3,
            onProfile: _noop,
            onNotifications: () => taps++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_notification_badge')), findsOneWidget);

      await tester.tap(find.byKey(const Key('home_notification_button')));
      await tester.pumpAndSettle();

      expect(taps, 1);
    });

    testWidgets('does not invent a badge when everything is read', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          LiquidHeader(
            farmerName: 'Test Farmer',
            initials: 'TF',
            unreadCount: 0,
            onProfile: _noop,
            onNotifications: _noop,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_notification_badge')), findsNothing);
    });
  });

  group('Crop cards', () {
    testWidgets('keep equal dimensions across differing crop data', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          LiquidCropOverview(
            crops: const [
              CropCardView(
                id: 'full',
                name: 'Paddy',
                stage: 'Tillering',
                daysSinceSowing: 12,
                seasonLabel: 'Kharif 2026',
                progressPercentage: 38,
                variety: 'BPT 5204',
              ),
              CropCardView(
                id: 'sparse',
                name: 'A very long crop name that has to wrap onto two lines',
                stage: '',
                daysSinceSowing: null,
              ),
            ],
            onAddCrop: _noop,
            onViewAdvice: _noop,
            onCropTap: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pageWidth = tester
          .getSize(find.byKey(const Key('crop_overview_page_view')))
          .width;
      final full = tester.getSize(find.byKey(const Key('crop_card_full')));

      // Each card occupies the full inner content width of its section.
      expect(full.width, pageWidth);

      await tester.drag(
        find.byKey(const Key('crop_overview_page_view')),
        Offset(-pageWidth, 0),
      );
      await tester.pumpAndSettle();

      final sparse = tester.getSize(find.byKey(const Key('crop_card_sparse')));
      expect(sparse, full);
    });

    testWidgets('snaps pages and animates the pagination indicators', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          LiquidCropOverview(
            crops: const [
              CropCardView(
                id: 'first',
                name: 'Paddy',
                stage: 'Tillering',
                daysSinceSowing: 12,
              ),
              CropCardView(
                id: 'second',
                name: 'Groundnut',
                stage: 'Planned',
                daysSinceSowing: null,
              ),
            ],
            onAddCrop: _noop,
            onViewAdvice: _noop,
            onCropTap: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Indicator render sizes include the 3dp horizontal margin:
      // active 18+6 = 24, inactive 6+6 = 12.
      expect(
        tester.getSize(find.byKey(const Key('crop_page_indicator_0'))).width,
        24,
      );
      expect(
        tester.getSize(find.byKey(const Key('crop_page_indicator_1'))).width,
        12,
      );

      await tester.drag(
        find.byKey(const Key('crop_overview_page_view')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.byKey(const Key('crop_page_indicator_0'))).width,
        12,
      );
      expect(
        tester.getSize(find.byKey(const Key('crop_page_indicator_1'))).width,
        24,
      );
      expect(find.byKey(const Key('crop_card_second')), findsOneWidget);

      // Swiping back snaps to the first page again.
      await tester.drag(
        find.byKey(const Key('crop_overview_page_view')),
        const Offset(500, 0),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_card_first')), findsOneWidget);
    });

    testWidgets('pagination is hidden for a single crop', (tester) async {
      await tester.pumpWidget(
        _host(
          LiquidCropOverview(
            crops: const [
              CropCardView(
                id: 'only',
                name: 'Paddy',
                stage: 'Tillering',
                daysSinceSowing: 3,
              ),
            ],
            onAddCrop: _noop,
            onViewAdvice: _noop,
            onCropTap: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_page_indicator_0')), findsNothing);
      expect(find.byKey(const Key('crop_card_only')), findsOneWidget);
    });

    testWidgets('empty state renders without a carousel', (tester) async {
      await tester.pumpWidget(
        _host(
          LiquidCropOverview(
            crops: const [],
            onAddCrop: _noop,
            onViewAdvice: _noop,
            onCropTap: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_overview_page_view')), findsNothing);
      expect(find.byKey(const Key('home_plan_crop_button')), findsOneWidget);
    });

    testWidgets('long names at large text scale do not overflow', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: LiquidCropOverview(
              crops: const [
                CropCardView(
                  id: 'long',
                  name:
                      'Extraordinarily long crop name that absolutely must wrap and truncate',
                  stage: 'Land Preparation & Sowing',
                  daysSinceSowing: 1234,
                  seasonLabel: 'Kharif 2026',
                  progressPercentage: 99,
                  variety: 'A very long variety name',
                ),
              ],
              onAddCrop: _noop,
              onViewAdvice: _noop,
              onCropTap: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
