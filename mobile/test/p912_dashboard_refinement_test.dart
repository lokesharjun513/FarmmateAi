import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/dashboard_tokens.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/dashboard/presentation/liquid/dashboard_atmosphere.dart';
import 'package:mobile/features/dashboard/presentation/screens/main_shell_screen.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:provider/provider.dart';

import 'fake_farm_repository.dart';
import 'home_dashboard_test.dart'
    show
        FakeDashboardRepository,
        FakeLocationService,
        FakeWeatherRepository,
        testDashboard,
        testFarmModel,
        testFarmWeather;

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

void _setPhoneSize(WidgetTester tester, {Size size = const Size(390, 844)}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

Widget _buildShell({
  List<FarmModel>? farms,
  FakeWeatherRepository? weatherRepository,
  LocationService? locationService,
}) {
  final authProvider = AuthProvider(
    onboardingProvider: OnboardingProvider(
      repository: _FakeOnboardingRepository(),
    ),
  );
  addTearDown(authProvider.dispose);

  return ChangeNotifierProvider<AuthProvider>.value(
    value: authProvider,
    child: MaterialApp(
      theme: FarmMateTheme.light,
      home: MainShellScreen(
        dashboardRepository: FakeDashboardRepository(
          dashboard: testDashboard(),
        ),
        farmRepository: FakeFarmRepository(farms: farms),
        weatherRepository:
            weatherRepository ??
            FakeWeatherRepository(() async => testFarmWeather()),
        locationService: locationService ?? FakeLocationService(null),
      ),
    ),
  );
}

void main() {
  testWidgets('composer clears the dock once and follows the keyboard', (
    tester,
  ) async {
    _setPhoneSize(tester, size: const Size(320, 680));
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(_buildShell());
    final ai = find.byKey(const Key('bottom_nav_ask_ai_raised'));
    final composer = find.byKey(const Key('ai_composer'));
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(ai).dy - tester.getBottomLeft(composer).dy,
      closeTo(14, .5),
    );
    await tester.enterText(
      find.byKey(const Key('ask_fm_input')),
      'Is it time\nto irrigate?',
    );
    tester.view.padding = FakeViewPadding.zero;
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(ai, findsNothing);
    expect(tester.getBottomLeft(composer).dy, inInclusiveRange(344, 356));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bottom_nav_home')));
    await tester.pumpAndSettle();
    await tester.tap(ai);
    await tester.pumpAndSettle();
    expect(find.text('Is it time\nto irrigate?'), findsOneWidget);
  });
  testWidgets(
    'navigation dock follows the approved order and raised geometry',
    (tester) async {
      _setPhoneSize(tester);
      tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWidget(_buildShell());
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byType(DashboardAtmosphere)),
        const Rect.fromLTWH(0, 0, 390, 844),
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('home_dashboard_scroll'))).dy,
        44,
      );
      final centers = [
        for (final id in ['home', 'farms', 'ask_ai', 'crops', 'tasks'])
          tester.getCenter(find.byKey(Key('bottom_nav_$id'))).dx,
      ];
      expect(centers, orderedEquals([...centers]..sort()));
      expect(centers.toSet().length, 5);

      final raised = find.byKey(const Key('bottom_nav_ask_ai_raised'));
      expect(tester.getSize(raised), const Size(56, 56));

      final barTop = tester
          .getRect(find.byKey(const Key('bottom_navigation_bar')))
          .top;
      final raisedRect = tester.getRect(raised);
      expect(raisedRect.top, closeTo(barTop - 24, 0.5));

      // The bar stays inside the 16dp side margins and is stadium-shaped.
      final screenWidth = tester.view.physicalSize.width;
      final barRect = tester.getRect(
        find.byKey(const Key('bottom_navigation_bar')),
      );
      expect(barRect.left, closeTo(16, 0.5));
      expect(barRect.right, closeTo(screenWidth - 16, 0.5));
      expect(barRect.height, greaterThanOrEqualTo(68));
      expect(barRect.bottom, 844 - 34);
    },
  );

  testWidgets('the whole raised Ask AI button is tappable, including its top', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(_buildShell());
    await tester.pumpAndSettle();

    final raised = find.byKey(const Key('bottom_nav_ask_ai_raised'));
    final rect = tester.getRect(raised);

    // Top edge: the part that protrudes above the bar.
    await tester.tapAt(Offset(rect.center.dx, rect.top + 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ask_fm_input')), findsOneWidget);

    await tester.tap(find.byKey(const Key('bottom_nav_home')));
    await tester.pumpAndSettle();

    // Left edge.
    await tester.tapAt(Offset(rect.left + 5, rect.center.dy));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ask_fm_input')), findsOneWidget);
  });

  testWidgets('weather refresh does not open details or duplicate requests', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final weatherRepository = FakeWeatherRepository(
      () async => testFarmWeather(),
    );
    await tester.pumpWidget(
      _buildShell(
        weatherRepository: weatherRepository,
        locationService: FakeLocationService(
          const LocationData(
            latitude: 14.6,
            longitude: 79.6,
            locationName: 'Village A, Nellore',
            village: 'Village A',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final before = weatherRepository.calls;
    await tester.tap(find.byKey(const Key('home_weather_refresh')));
    await tester.pumpAndSettle();

    expect(find.text('Weather Details'), findsNothing);
    expect(weatherRepository.calls - before, 1);
  });

  testWidgets('weather carousel shows one complete card per viewport', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(_buildShell());
    await tester.pumpAndSettle();

    final pageView = tester.getRect(
      find.byKey(const Key('home_weather_page_view')),
    );
    final activeCard = tester.getRect(
      find.byKey(const Key('home_weather_card')),
    );

    // The weather card sits directly on the page (it is the one section that
    // intentionally has no bordered parent container).
    expect(pageView.left, closeTo(16, 0.5));
    expect(activeCard.left, closeTo(pageView.left, 0.5));
    expect(activeCard.width, closeTo(pageView.width, 0.5));

    // Swiping keeps the next card at full viewport width.
    await tester.drag(
      find.byKey(const Key('home_weather_page_view')),
      const Offset(-360, 0),
    );
    await tester.pumpAndSettle();

    final nextCard = tester.getRect(find.byKey(const Key('home_weather_card')));
    expect(nextCard.width, closeTo(pageView.width, 0.5));
  });

  testWidgets('unavailable weather page fits its content and one retry', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(
      _buildShell(
        weatherRepository: FakeWeatherRepository(
          () async => throw Exception('Weather unavailable'),
        ),
        locationService: FakeLocationService(
          const LocationData(
            latitude: 14.6,
            longitude: 79.6,
            locationName: 'Village A',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final page = tester.getRect(
      find.byKey(const Key('home_weather_page_view')),
    );
    final card = tester.getRect(find.byKey(const Key('home_weather_card')));
    final retry = find.byKey(const Key('carousel_retry_button'));
    // Compact premium card fits its content rather than filling the page.
    expect(card.height, lessThan(page.height));
    expect(card.height, greaterThan(100));
    // Retry button sits near card bottom; compact layout shifts by a few px.
    expect(card.bottom - tester.getBottomLeft(retry).dy, closeTo(22, 2));
    expect(retry.hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('home_weather_refresh')), findsNothing);
  });

  testWidgets(
    'bottom clearance keeps the last farm card visible and tappable',
    (tester) async {
      _setPhoneSize(tester);
      await tester.pumpWidget(
        _buildShell(
          farms: [
            testFarmModel(id: 'farm-a', farmName: 'North Field'),
            testFarmModel(
              id: 'farm-b',
              farmName: 'Test farm',
              isPrimary: false,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('bottom_nav_farms')));
      await tester.pumpAndSettle();

      final scrollable = find
          .descendant(
            of: find.byKey(const Key('farm_tab_scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();

      final lastCard = find.byKey(const Key('farm_card_farm-b'));
      expect(lastCard, findsOneWidget);
      expect(lastCard.hitTestable(), findsOneWidget);

      final viewportHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final navTop = tester
          .getRect(find.byKey(const Key('bottom_navigation_bar')))
          .top;
      final cardRect = tester.getRect(lastCard);
      expect(cardRect.top, greaterThanOrEqualTo(0));
      expect(cardRect.bottom, lessThanOrEqualTo(navTop));
      expect(cardRect.bottom, lessThanOrEqualTo(viewportHeight));

      await tester.tap(find.byKey(const Key('farm_card_toggle_farm-b')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('farm_card_details_farm-b')), findsOneWidget);
    },
  );

  test('dashboard bottom clearance covers the floating navigation', () {
    final clearance = DashboardMetrics.dashboardBottomClearance(
      safeAreaBottom: 0,
    );
    expect(clearance, greaterThanOrEqualTo(100));
    expect(clearance, lessThanOrEqualTo(130));

    final expanded = DashboardMetrics.dashboardBottomClearance(
      safeAreaBottom: 34,
      textScale: 2,
    );
    expect(expanded, greaterThan(clearance + 34));
  });

  testWidgets('major dashboard sections are grouped in bordered containers', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(_buildShell());
    await tester.pumpAndSettle();

    final scrollable = find
        .descendant(
          of: find.byKey(const Key('home_dashboard_scroll')),
          matching: find.byType(Scrollable),
        )
        .first;

    // Weather and Ask FarmMate AI are the intentional exceptions: both keep
    // their original standalone design without a bordered parent container.
    expect(find.byKey(const Key('dashboard_section_weather')), findsNothing);
    expect(find.byKey(const Key('dashboard_section_ask_ai')), findsNothing);
    expect(find.byKey(const Key('home_weather_carousel')), findsOneWidget);

    for (final id in ['farms', 'crops', 'tasks']) {
      final section = find.byKey(Key('dashboard_section_$id'));
      await tester.scrollUntilVisible(section, 250, scrollable: scrollable);
      expect(section, findsOneWidget);

      if (id == 'crops') {
        // Advice status belongs to the Crop Overview parent container.
        expect(
          find.descendant(
            of: section,
            matching: find.byKey(const Key('home_advisor_strip')),
          ),
          findsOneWidget,
        );
      }
    }
  });

  testWidgets('dashboard clearance keeps the Ask AI card above the nav', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(_buildShell());
    await tester.pumpAndSettle();

    final scrollable = find
        .descendant(
          of: find.byKey(const Key('home_dashboard_scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();

    final askAi = tester.getRect(
      find.byKey(const Key('home_ask_farmmate_button')),
    );
    final navTop = tester
        .getRect(find.byKey(const Key('bottom_navigation_bar')))
        .top;

    expect(askAi.bottom, lessThanOrEqualTo(navTop));
  });
}
