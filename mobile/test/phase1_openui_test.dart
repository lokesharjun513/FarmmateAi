import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/features/auth/presentation/screens/splash_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:provider/provider.dart';
import 'onboarding_lifecycle_test.dart' show FakeOnboardingAuthProvider;

import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/tasks/presentation/widgets/farm_progress_card.dart';
import 'fake_task_services.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/presentation/screens/weather_detail_screen.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';
import 'package:mobile/features/weather/weather_detail_context.dart';

class _Repo extends WeatherRepository {
  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) async => _sample;

  @override
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
    bool forceRefresh = false,
  }) async => (_sample, false);
}

final _sample = CurrentWeatherModel(
  location: 'Atmakur, Andhra Pradesh, India',
  latitude: 14.6,
  longitude: 79.6,
  providerLocation: 'Current Location',
  timezone: 'Asia/Kolkata',
  temperature: 28,
  hasTemperature: true,
  feelsLike: 29,
  humidity: 53,
  windSpeed: 17,
  windDirection: 'NE',
  pressure: 1013,
  visibility: 10,
  uvIndex: 4,
  weatherCode: 2,
  weatherCondition: 'Partly cloudy',
  rainProbability: 10,
  precipitation: 0,
  dailyHigh: 32,
  dailyLow: 22,
  sunrise: DateTime.utc(2026, 12, 8, 1, 3),
  sunset: DateTime.utc(2026, 12, 8, 11, 18),
  lastUpdated: DateTime.utc(2026, 12, 8, 8, 30),
  fetchedAt: DateTime.utc(2026, 12, 8, 8, 31),
);

Future<void> _pumpWeather(
  WidgetTester tester, {
  double scale = 1,
  String language = 'en',
}) async {
  tester.view.physicalSize = const Size(1080, 2280);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = _Repo();
  final ctx = WeatherDetailContext(
    latitude: 14.6,
    longitude: 79.6,
    label: 'Current Location',
    source: WeatherDetailSource.device,
  );
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: AppTheme.lightTheme,
        home: ChangeNotifierProvider(
          create: (_) => WeatherProvider(weatherRepository: repo),
          child: WeatherDetailScreen(initialContext: ctx, repository: repo),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _RestoringAuth extends FakeOnboardingAuthProvider {
  @override
  bool get isLoading => true;
}

void main() {
  testWidgets('welcome content is centered independently of the footer', (
    tester,
  ) async {
    final auth = _RestoringAuth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: MaterialApp(
          theme: FarmMateTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: const EdgeInsets.only(top: 50, bottom: 24),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const SplashScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final viewport = tester.getRect(find.byType(Scaffold));
    final group = tester.getRect(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Column),
          )
          .first,
    );
    expect(group.center.dx, closeTo(viewport.center.dx, .5));
    expect(group.center.dy, closeTo(viewport.center.dy + (50 - 24) / 2, .5));
  });

  for (final complete in [false, true]) {
    testWidgets(
      'settled splash routes once with reduced motion, profile=$complete',
      (tester) async {
        final auth = FakeOnboardingAuthProvider()..profileCreated = complete;
        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => const SplashScreen()),
            for (final path in ['/onboarding', '/dashboard'])
              GoRoute(path: path, builder: (_, _) => Text(path)),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ChangeNotifierProvider<AuthProvider>.value(
            value: auth,
            child: MaterialApp.router(
              routerConfig: router,
              theme: FarmMateTheme.light,
              builder: (_, child) => MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(complete ? '/dashboard' : '/onboarding'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final locale in {'hi': 'हवा की दिशा', 'te': 'గాలి దిశ'}.entries) {
    testWidgets('localized wind label at 200%: ${locale.key}', (tester) async {
      await _pumpWeather(tester, scale: 2, language: locale.key);
      expect(find.text(locale.value), findsOneWidget);
    });
  }
  testWidgets('weather header scrim responds to scrolling', (tester) async {
    await _pumpWeather(tester);
    Color header() =>
        tester.widget<SliverAppBar>(find.byType(SliverAppBar)).backgroundColor!;
    expect(header().a, 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    final scrolled = header();
    expect(scrolled.a, greaterThan(.9));
    final brightest = Color.alphaBlend(scrolled, Colors.white);
    expect(
      1.05 / (brightest.computeLuminance() + .05),
      greaterThanOrEqualTo(4.5),
    );
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 600,
        pixels: 0,
        viewportDimension: 360,
        axisDirection: AxisDirection.right,
        devicePixelRatio: 3,
      ),
      context: tester.element(find.byType(CustomScrollView)),
    ).dispatch(tester.element(find.byType(CustomScrollView)));
    await tester.pump();
    expect(header(), scrolled);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide weather detail lays out wind metrics in two columns', (
    tester,
  ) async {
    await _pumpWeather(tester);
    tester.view.physicalSize = const Size(2100, 3000);
    await tester.pumpAndSettle();
    final speed = tester.getCenter(find.text('Wind speed'));
    final gust = tester.getCenter(find.text('Wind gust'));
    final direction = tester.getCenter(find.text('Wind direction'));
    final degrees = tester.getCenter(find.text('Direction degrees'));
    expect(gust.dx, greaterThan(speed.dx));
    expect(gust.dy, closeTo(speed.dy, 1));
    expect(degrees.dx, greaterThan(direction.dx));
    expect(degrees.dy, closeTo(direction.dy, 1));
    expect(direction.dy, greaterThan(speed.dy));
  });

  for (final scale in [1.0, 1.4, 2.0]) {
    testWidgets('wind direction and metrics do not clip at $scale x', (
      tester,
    ) async {
      await _pumpWeather(tester, scale: scale);
      expect(find.text('Northeast'), findsOneWidget);
      expect(find.text('Wind direction'), findsOneWidget);
      final label = tester.renderObject<RenderParagraph>(
        find.text('Wind direction'),
      );
      expect(label.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'entrance eases out, exits slowly at first and reverses continuously',
    (tester) async {
      final controller = AnimationController(
        vsync: tester,
        duration: FarmMotion.standard,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(),
          child: FarmEntrance(animation: controller, child: const SizedBox()),
        ),
      );
      double opacity() => tester
          .widget<FadeTransition>(find.byType(FadeTransition))
          .opacity
          .value;
      controller.forward();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(opacity(), closeTo(FarmMotion.enter.transform(.5), .001));
      await tester.pumpAndSettle();
      controller.reverse();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final halfway = opacity();
      expect(halfway, closeTo(1 - FarmMotion.exit.transform(.5), .001));
      controller.forward();
      await tester.pump();
      expect(opacity(), closeTo(halfway, .001));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
    },
  );

  testWidgets('progress fill uses the 240 ms motion standard', (tester) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: FarmMateTheme.light,
        home: Scaffold(
          body: FarmProgressCard(farm: farmFixture(), onTap: () {}),
        ),
      ),
    );
    final builder = tester.widget<TweenAnimationBuilder<double>>(
      find.byType(TweenAnimationBuilder<double>),
    );
    expect(builder.duration, FarmMotion.standard);
    expect(builder.curve, FarmMotion.enter);
  });

  testWidgets('reduced motion disables progress tween', (tester) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: FarmMateTheme.light,
          home: Scaffold(body: FarmProgressCard(farm: farmFixture())),
        ),
      ),
    );
    final builder = tester.widget<TweenAnimationBuilder<double>>(
      find.byType(TweenAnimationBuilder<double>),
    );
    expect(builder.duration, Duration.zero);
  });
}
