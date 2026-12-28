import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/dashboard/presentation/liquid/notched_nav_bar.dart';
import 'package:mobile/features/dashboard/presentation/widgets/dashboard_icons.dart';
import 'package:mobile/features/dashboard/presentation/liquid/weather_theme.dart';
import 'package:mobile/features/weather/presentation/weather_condition_resolver.dart';
import 'package:mobile/features/weather/presentation/weather_theme_resolver.dart';

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

void main() {
  testWidgets('weather theme palette visual evidence', (tester) async {
    _phone(tester);
    const samples = [
      ('Clear · day', MeteoconsCondition.clear, WeatherDayPhase.day),
      ('Clear · night', MeteoconsCondition.clear, WeatherDayPhase.night),
      ('Partly cloudy', MeteoconsCondition.partlyCloudy, WeatherDayPhase.day),
      ('Overcast', MeteoconsCondition.overcast, WeatherDayPhase.day),
      ('Light rain', MeteoconsCondition.lightRain, WeatherDayPhase.day),
      ('Heavy rain', MeteoconsCondition.heavyRain, WeatherDayPhase.day),
      ('Thunderstorm', MeteoconsCondition.thunderstorms, WeatherDayPhase.night),
      ('Fog', MeteoconsCondition.fog, WeatherDayPhase.day),
      ('Sunrise', MeteoconsCondition.clear, WeatherDayPhase.day),
      ('Sunset', MeteoconsCondition.clear, WeatherDayPhase.day),
    ];
    final now = DateTime.utc(2026, 12, 28, 12);
    final sunrise = DateTime.utc(2026, 12, 28, 6);
    final sunset = DateTime.utc(2026, 12, 28, 18);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SafeArea(
            child: GridView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: samples.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisExtent: 150,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (context, index) {
                final sample = samples[index];
                final isSunrise = index == 8;
                final isSunset = index == 9;
                final palette = WeatherCardTheme.resolve(
                  facts: WeatherConditionFacts(
                    condition: sample.$2,
                    iconSlug: 'evidence',
                    isAnimated: false,
                  ),
                  phase: sample.$3,
                  now: isSunrise
                      ? sunrise.add(const Duration(minutes: 20))
                      : isSunset
                      ? sunset.subtract(const Duration(minutes: 20))
                      : now,
                  sunrise: sunrise,
                  sunset: sunset,
                );
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: palette.gradient,
                    ),
                    border: Border.all(color: palette.border),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Center(
                    child: Text(
                      sample.$1,
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(GridView),
      matchesGoldenFile(
        '../../docs/screenshots/Premium_Dashboard_Redesign/weather_themes_390x844.png',
      ),
    );
  });

  testWidgets('floating navigation visual evidence', (tester) async {
    _phone(tester);
    const items = [
      NotchedNavItem(
        id: 'home',
        label: 'Home',
        icon: DashboardIconRole.navHomeOutlined,
        activeIcon: DashboardIconRole.navHomeFilled,
      ),
      NotchedNavItem(
        id: 'farms',
        label: 'Farms',
        icon: DashboardIconRole.navFarmsOutlined,
        activeIcon: DashboardIconRole.navFarmsFilled,
      ),
      NotchedNavItem(
        id: 'ask_ai',
        label: 'Ask AI',
        icon: DashboardIconRole.navAskAiOutlined,
        activeIcon: DashboardIconRole.navAskAiFilled,
      ),
      NotchedNavItem(
        id: 'crops',
        label: 'Crops',
        icon: DashboardIconRole.navCropsOutlined,
        activeIcon: DashboardIconRole.navCropsFilled,
      ),
      NotchedNavItem(
        id: 'tasks',
        label: 'Tasks',
        icon: DashboardIconRole.navTasksOutlined,
        activeIcon: DashboardIconRole.navTasksFilled,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          extendBody: true,
          body: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFB8CCD9), Color(0xFFBBD6CA)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          bottomNavigationBar: NotchedNavBar(
            items: items,
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(NotchedNavBar),
      matchesGoldenFile(
        '../../docs/screenshots/Premium_Dashboard_Redesign/floating_navigation_390x844.png',
      ),
    );
  });
}
