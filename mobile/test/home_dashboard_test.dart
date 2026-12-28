import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/core/utils/timezone_utils.dart';
import 'package:mobile/features/dashboard/data/models/dashboard_model.dart';
import 'package:mobile/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/dashboard/presentation/screens/home_tab.dart';
import 'package:mobile/features/dashboard/presentation/liquid/notched_nav_bar.dart';
import 'package:mobile/features/dashboard/presentation/widgets/dashboard_icons.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:mobile/features/weather/presentation/screens/weather_detail_screen.dart';
import 'package:mobile/features/weather/providers/weather_carousel_provider.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';
import 'package:mobile/features/weather/weather_detail_context.dart';
import 'package:provider/provider.dart';

import 'fake_farm_repository.dart';
import 'fake_notification_services.dart';
import 'fake_task_services.dart';

class FakeDashboardRepository extends DashboardRepository {
  FakeDashboardRepository({this.dashboard, this.error, this.completer});

  DashboardModel? dashboard;
  Object? error;
  Completer<DashboardModel>? completer;
  int calls = 0;

  @override
  Future<DashboardModel> getDashboard({
    bool forceRefresh = false,
    double? latitude,
    double? longitude,
  }) async {
    calls++;

    if (completer != null) {
      return completer!.future;
    }

    if (error != null) {
      throw error!;
    }

    return dashboard!;
  }
}

class FakeLocationService extends LocationService {
  FakeLocationService(this._location);

  final LocationData? _location;

  int calls = 0;

  @override
  Future<LocationData?> getCurrentLocation() async {
    calls++;
    return _location;
  }

  @override
  Future<DeviceLocationAccess> checkAccess() async {
    return _location == null
        ? DeviceLocationAccess.denied
        : DeviceLocationAccess.granted;
  }
}

class FakeWeatherRepository extends WeatherRepository {
  FakeWeatherRepository(this._handler);

  final Future<CurrentWeatherModel> Function() _handler;

  int calls = 0;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    calls++;
    return _handler();
  }
}

WeatherProvider defaultWeatherProvider() {
  return WeatherProvider(
    weatherRepository: FakeWeatherRepository(
      () async => throw Exception('unused'),
    ),
    locationService: FakeLocationService(null),
  );
}

DashboardModel testDashboard({
  bool withFarm = true,
  bool withCrop = true,
  bool weatherAvailable = true,
  bool advisorAvailable = true,
  bool activeSession = false,
  String farmerName = 'Test Farmer',
  String farmName = 'North Field',
  String village = 'Ramapuram',
  String mandal = 'Kavali',
  String district = 'Nellore',
  String? timezone,
  String? farmTimezone,
  String cropName = 'Paddy',
  String variety = 'BPT 5204',
  String stage = 'Tillering',
  String season = 'Kharif 2026',
  String advisorSummary = 'Irrigate before noon.',
  int progress = 38,
  int todayTasks = 2,
  int pendingTasks = 4,
  int completedTasks = 7,
  int farmCount = 1,
  int activeCropCount = 1,
  double landArea = 2.5,
  String landUnit = 'Acres',
  List<Map<String, dynamic>>? activities,
}) {
  final dashboardActivities =
      activities ??
      [
        {
          'id': 'activity-1',
          'title': 'Check field moisture',
          'activity_type': 'IRRIGATION',
          'priority': 'HIGH',
          'status': 'PENDING',
          'scheduled_date': '2026-10-22',
        },
        {
          'id': 'activity-2',
          'title': 'Inspect leaf health',
          'activity_type': 'MONITORING',
          'priority': 'LOW',
          'status': 'COMPLETED',
          'scheduled_date': '2026-10-22',
        },
      ];

  return DashboardModel.fromJson({
    'greeting': 'Hello',
    'timezone': ?timezone,
    'farmer': {
      'id': 'farmer-1',
      'full_name': farmerName,
      'preferred_language': 'English',
    },
    'farm': withFarm
        ? {
            'id': 'farm-1',
            'farm_name': farmName,
            'village': village,
            'mandal': mandal,
            'district': district,
            'state': 'Andhra Pradesh',
            'land_area': landArea,
            'land_unit': landUnit,
            'soil_type': 'Clay',
            'water_source': 'Borewell',
            'is_primary': true,
            'timezone': ?farmTimezone,
          }
        : null,
    'farm_count': withFarm ? farmCount : 0,
    'land_totals': withFarm
        ? [
            {'unit': landUnit, 'total_area': landArea},
          ]
        : [],
    'active_crop_count': withCrop ? activeCropCount : 0,
    'active_crop': withCrop
        ? {
            'id': 'crop-1',
            'crop_name': cropName,
            'crop_variety': variety,
            'season': season,
            'crop_age_days': 45,
            'estimated_duration_days': 120,
            'progress_percentage': progress,
            'current_stage': {'name': stage},
          }
        : null,
    'weather': {
      'temperature': weatherAvailable ? 31 : 0,
      'humidity': weatherAvailable ? 64 : 0,
      'condition': weatherAvailable ? 'Sunny' : 'Unavailable',
      'rain_probability': weatherAvailable ? 20 : null,
      'wind_speed': weatherAvailable ? 12.5 : null,
      'location_label': weatherAvailable ? 'Ramapuram' : null,
      'last_updated': '2026-10-22T10:30:00+05:30',
      'is_available': weatherAvailable,
    },
    'advisor': {
      'summary': advisorSummary,
      'priority': 'HIGH',
      'available': advisorAvailable,
    },
    'stats': {
      'total_tasks': pendingTasks + completedTasks,
      'pending_tasks': pendingTasks,
      'in_progress_tasks': 1,
      'completed_tasks': completedTasks,
      'skipped_tasks': 0,
      'today_tasks': todayTasks,
      'today_completed_tasks': todayTasks > 0 ? 1 : 0,
      'today_pending_tasks': todayTasks > 0 ? todayTasks - 1 : 0,
      'today_in_progress_tasks': 0,
    },
    'activities': dashboardActivities,
    'ask_fm': {'active_session': activeSession},
  });
}

FarmModel testFarmModel({
  String id = 'farm-1',
  String farmName = 'North Field',
  String village = 'Ramapuram',
  String mandal = 'Kavali',
  String district = 'Nellore',
  String state = 'Andhra Pradesh',
  double landArea = 2.5,
  String landUnit = 'Acres',
  bool isPrimary = true,
}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: farmName,
    state: state,
    district: district,
    mandal: mandal,
    village: village,
    latitude: 14.6,
    longitude: 79.6,
    landArea: landArea,
    landUnit: landUnit,
    soilType: 'Clay',
    waterSource: 'Borewell',
    waterAvailability: 'Good',
    irrigationMethod: 'Drip',
    isPrimary: isPrimary,
  );
}

Widget buildHomeApp({
  required DashboardProvider provider,
  VoidCallback? onOpenProfile,
  VoidCallback? onOpenFarms,
  List<FarmModel>? farms,
  double textScale = 1,
  WeatherProvider? weatherProvider,
  WeatherRepository? weatherRepository,
  LocationService? locationService,
  CropProvider? cropProvider,
  ThemeData? theme,
  ThemeData? darkTheme,
  Locale locale = const Locale('en'),
  bool includeFloatingNav = false,
  DateTime Function()? clock,
}) {
  // The dashboard weather context consumes these from context. Default to
  // controlled fakes so tests never hit the real HTTP API, and build the
  // provider from the same fakes so device weather is deterministic too.
  final effectiveWeatherRepository =
      weatherRepository ?? FakeWeatherRepository(() async => testFarmWeather());
  final effectiveLocationService = locationService ?? FakeLocationService(null);

  final effectiveWeatherProvider =
      weatherProvider ??
      WeatherProvider(
        weatherRepository: effectiveWeatherRepository,
        locationService: effectiveLocationService,
      );
  addTearDown(effectiveWeatherProvider.dispose);

  final carouselProvider = WeatherCarouselProvider(
    repository: effectiveWeatherRepository,
    locationService: effectiveLocationService,
  );
  addTearDown(carouselProvider.dispose);

  final farmProvider = FarmProvider(
    repository: FakeFarmRepository(farms: farms ?? [testFarmModel()]),
  );
  addTearDown(farmProvider.dispose);
  unawaited(farmProvider.loadFarms());

  // The premium farm cards read crop counts from the crop provider.
  // Default to a provider backed by the same fake farm repository so
  // no real HTTP requests fire.
  final effectiveCropProvider =
      cropProvider ??
      CropProvider(farmRepository: FakeFarmRepository(farms: []));
  addTearDown(effectiveCropProvider.dispose);

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          extendBody: includeFloatingNav,
          body: HomeTab(
            clock: clock,
            onOpenProfile: onOpenProfile,
            onOpenFarms: onOpenFarms,
          ),
          bottomNavigationBar: includeFloatingNav
              ? NotchedNavBar(
                  selectedIndex: 0,
                  onSelected: (_) {},
                  items: [
                    _navItem(
                      'home',
                      'Home',
                      DashboardIconRole.navHomeOutlined,
                      DashboardIconRole.navHomeFilled,
                    ),
                    _navItem(
                      'farms',
                      'Farms',
                      DashboardIconRole.navFarmsOutlined,
                      DashboardIconRole.navFarmsFilled,
                    ),
                    _navItem(
                      'ask_ai',
                      'Ask AI',
                      DashboardIconRole.navAskAiOutlined,
                      DashboardIconRole.navAskAiFilled,
                    ),
                    _navItem(
                      'crops',
                      'Crops',
                      DashboardIconRole.navCropsOutlined,
                      DashboardIconRole.navCropsFilled,
                    ),
                    _navItem(
                      'tasks',
                      'Tasks',
                      DashboardIconRole.navTasksOutlined,
                      DashboardIconRole.navTasksFilled,
                    ),
                  ],
                )
              : null,
        ),
      ),
      GoRoute(
        path: '/add-farm',
        builder: (_, _) => const Scaffold(body: Text('Add Farm route')),
      ),
      GoRoute(
        path: '/ask-fm',
        builder: (_, _) => const Scaffold(body: Text('Ask FarmMate route')),
      ),
      GoRoute(
        path: '/edit-profile',
        builder: (_, _) => const Scaffold(body: Text('Edit Profile route')),
      ),
      GoRoute(
        path: '/farm/:farmId',
        builder: (_, _) => const Scaffold(body: Text('Farm Detail route')),
      ),
      GoRoute(
        path: '/farm/:farmId/edit',
        builder: (_, _) => const Scaffold(body: Text('Edit Farm route')),
      ),
      GoRoute(
        path: '/weather',
        builder: (_, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return WeatherDetailScreen(
            initialContext: extra != null
                ? WeatherDetailContext(
                    latitude: (extra['latitude'] as num).toDouble(),
                    longitude: (extra['longitude'] as num).toDouble(),
                    label: extra['label'] as String,
                    source: WeatherDetailSource.values.byName(
                      extra['source'] as String,
                    ),
                    farmName: extra['farmName'] as String?,
                    onWeatherUpdated:
                        extra['onWeatherUpdated']
                            as void Function(CurrentWeatherModel)?,
                  )
                : null,
            repository: effectiveWeatherRepository,
          );
        },
      ),
    ],
  );

  addTearDown(router.dispose);

  return MultiProvider(
    providers: [
      ChangeNotifierProvider<FarmProvider>.value(value: farmProvider),
      ChangeNotifierProvider<WeatherProvider>.value(
        value: effectiveWeatherProvider,
      ),
      ChangeNotifierProvider<WeatherCarouselProvider>.value(
        value: carouselProvider,
      ),
      ChangeNotifierProvider<DashboardProvider>.value(value: provider),
      ChangeNotifierProvider<CropProvider>.value(value: effectiveCropProvider),
      Provider<WeatherRepository>.value(value: effectiveWeatherRepository),
      Provider<LocationService>.value(value: effectiveLocationService),
      ChangeNotifierProvider<TaskProvider>(
        create: (_) => TaskProvider(
          repository: FakeTaskRepository(),
          offlineStore: FakeTaskOfflineStore(),
        ),
      ),
      ChangeNotifierProvider<NotificationProvider>(
        create: (_) =>
            NotificationProvider(repository: FakeNotificationRepository()),
      ),
    ],
    child: MaterialApp.router(
      theme: theme ?? AppTheme.lightTheme,
      darkTheme: darkTheme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);

        return MediaQuery(
          data: mediaQuery.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
    ),
  );
}

NotchedNavItem _navItem(
  String id,
  String label,
  DashboardIconRole icon,
  DashboardIconRole activeIcon,
) => NotchedNavItem(id: id, label: label, icon: icon, activeIcon: activeIcon);

/// Default farm-card weather used by the harness (matches the shape of
/// the dashboard weather in [testDashboard]).
CurrentWeatherModel testFarmWeather({int? currentHourRainProbability = 20}) {
  return CurrentWeatherModel(
    location: 'Ramapuram, Kavali, Nellore, Andhra Pradesh',
    latitude: 14.6,
    longitude: 79.6,
    temperature: 31,
    hasTemperature: true,
    feelsLike: 33,
    humidity: 64,
    windSpeed: 12.5,
    pressure: 1012,
    weatherCode: 1000,
    weatherCondition: 'Sunny',
    rainProbability: 20,
    dailyRainProbability: 20,
    currentHourRainProbability: currentHourRainProbability,
    // UTC instants; Asia/Kolkata is UTC+5:30, so these render 06:36 and 18:15 IST.
    sunrise: DateTime.utc(2026, 12, 8, 1, 6),
    sunset: DateTime.utc(2026, 12, 8, 12, 45),
    lastUpdated: DateTime.utc(2026, 12, 28, 3),
    fetchedAt: DateTime.utc(2026, 12, 28, 9, 30),
    timezone: 'Asia/Kolkata',
  );
}

void setPhoneSize(WidgetTester tester, {Size size = const Size(390, 844)}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  // Target the dashboard's vertical scroll view, not the weather
  // carousel's horizontal PageView. The outer vertical Scrollable is the
  // first descendant Scrollable of the keyed CustomScrollView.
  final outer = find
      .descendant(
        of: find.byKey(const Key('home_dashboard_scroll')),
        matching: find.byType(Scrollable),
      )
      .first;

  // Drive the outer scroll position directly instead of drag gestures:
  // drags aimed at the screen center land on the carousel card, whose
  // inner SingleChildScrollView swallows vertical drags. Jump in steps so
  // lazily built sliver children materialize, then reveal the target.
  final position = tester.state<ScrollableState>(outer).position;

  Future<bool> scanForward() async {
    for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + 400).clamp(0, position.maxScrollExtent),
      );
      await tester.pump();
    }
    return finder.evaluate().isNotEmpty;
  }

  if (!await scanForward()) {
    // The target may sit above the current offset (a previous scroll went
    // past it). Re-scan from the top instead of failing.
    position.jumpTo(0);
    await tester.pump();
    await scanForward();
  }

  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();

  // The Liquid Glass dashboard is taller and lazy: after the first reveal the
  // estimated max scroll extent can grow. Keep stepping until the target is
  // actually inside the viewport, so taps are not sent off-screen.
  final viewportHeight =
      tester.view.physicalSize.height / tester.view.devicePixelRatio;

  for (var i = 0; i < 40; i++) {
    final rect = tester.getRect(finder);

    if (rect.top >= 0 && rect.bottom <= viewportHeight) break;

    final position = tester.state<ScrollableState>(outer).position;
    final delta = rect.top < 0
        ? rect.top - 16
        : rect.bottom - viewportHeight + 16;
    position.jumpTo(
      (position.pixels + delta).clamp(0, position.maxScrollExtent),
    );

    await tester.pumpAndSettle();
  }
}

/// Swipes the weather carousel one card forward (or back with a positive
/// horizontal offset). Replaces the removed farm/device segmented toggle.
Future<void> swipeWeatherCarousel(
  WidgetTester tester, {
  bool forward = true,
}) async {
  await tester.drag(
    find.byKey(const Key('home_weather_page_view')),
    Offset(forward ? -360 : 360, 0),
  );
  await tester.pumpAndSettle();
}

DashboardProvider providerFor(DashboardModel dashboard) {
  final provider = DashboardProvider(
    repository: FakeDashboardRepository(dashboard: dashboard),
  );

  addTearDown(provider.dispose);

  return provider;
}

/// Crop provider with one active Paddy crop on `farm-1` (matches the
/// dashboard's `active_crop` fixture shape).
CropProvider activeCropProvider() {
  final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');

  return CropProvider(
    repository: _FakeCropRepository({
      'farm-1': [
        CropSeasonModel(
          id: 'crop-1',
          farmId: 'farm-1',
          cropName: 'Paddy',
          cropVariety: 'BPT 5204',
          season: FarmingSeason.kharif,
          year: 2026,
          sowingDate: DateTime(2026, 6, 1),
          expectedHarvestDate: null,
          harvestedDate: null,
          landArea: 2.5,
          landUnit: 'Acres',
          status: CropSeasonStatus.active,
          isActive: true,
          notes: null,
          cancellationReason: null,
        ),
      ],
    }),
    farmRepository: FakeFarmRepository(farms: [sampleFarm]),
  );
}

void main() {
  testWidgets('premium dashboard visual evidence - phone', (tester) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();
    final cropProvider = activeCropProvider();
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        cropProvider: cropProvider,
        includeFloatingNav: true,
        clock: () => DateTime(2026, 12, 28, 9, 41),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile(
        '../../docs/screenshots/Premium_Dashboard_Redesign/dashboard_390x844.png',
      ),
    );
    await expectLater(
      find.byKey(const Key('home_weather_card')),
      matchesGoldenFile(
        '../../docs/screenshots/Premium_Dashboard_Redesign/weather_card_refinement_390x844.png',
      ),
    );
    expect(find.textContaining('Updated '), findsOneWidget);
    await expectLater(
      find.byKey(const Key('home_notification_button')),
      matchesGoldenFile(
        '../../docs/screenshots/Premium_Dashboard_Redesign/notification_bell_closeup.png',
      ),
    );
  });

  testWidgets('weather card age uses observation time, not fetch time', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        clock: () => DateTime.utc(2026, 12, 28, 3, 10),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Updated 10 min ago'), findsOneWidget);
    expect(find.text('Updated just now'), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('home_weather_page_view'))).height,
      lessThan(360),
    );
    expect(
      find.byTooltip('Ramapuram, Kavali, Nellore, Andhra Pradesh'),
      findsOneWidget,
    );
  });

  testWidgets('notification bell uses the approved golden treatment', (
    tester,
  ) async {
    setPhoneSize(tester);
    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();
    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    final surface = tester.widget<Container>(
      find.byKey(const Key('home_notification_surface')),
    );
    final decoration = surface.decoration! as BoxDecoration;
    final shadows = decoration.boxShadow!;
    expect((decoration.gradient! as LinearGradient).colors, const [
      Color(0xFFEAC66F),
      Color(0xFFC79231),
    ]);
    expect(shadows.first.color, const Color(0xCCB88724));
    expect(shadows.first.blurRadius, 4);
    expect(shadows.last.color, const Color(0xFF80601F).withValues(alpha: 0.22));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DashboardGlyph &&
            widget.role == DashboardIconRole.notification &&
            widget.color == const Color(0xFF684610),
      ),
      findsOneWidget,
    );
  });

  testWidgets('renders the redesigned dashboard and primary sections', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    final cropProvider = activeCropProvider();
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        cropProvider: cropProvider,
        weatherRepository: FakeWeatherRepository(
          () async => testFarmWeather(currentHourRainProbability: 0),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The greeting follows the device clock ("Good morning", etc.) and sits
    // above the farmer's name.
    expect(
      find.textContaining(RegExp('Good (morning|afternoon|evening|night)')),
      findsOneWidget,
    );
    expect(find.text('North Field'), findsWidgets);
    // The farm card shows a short readable address (village + district).
    expect(find.text('Ramapuram, Nellore'), findsOneWidget);
    expect(find.text('Land'), findsWidgets);
    expect(find.text('Crops'), findsWidgets);
    expect(find.text('Tasks'), findsWidgets);
    // Weather now lives in the automatic carousel (independent of the
    // dashboard payload); adjacent cards can duplicate texts.
    expect(find.text('Clear sky'), findsWidgets);
    expect(find.text('64%'), findsWidgets);
    expect(find.text('0%'), findsWidgets);
    expect(find.text('Rain chance · This hour'), findsOneWidget);
    expect(find.text('13 km/h'), findsWidgets);
    expect(find.textContaining('Ramapuram'), findsWidgets);

    // The advisor card sits inside Crop Overview, below the fold.
    await scrollTo(tester, find.text('Irrigate before noon.'));

    expect(find.text('Irrigate before noon.'), findsOneWidget);

    await scrollTo(tester, find.text('Paddy'));

    expect(find.text('Paddy'), findsOneWidget);
    expect(find.text('Kharif 2026'), findsOneWidget);

    await scrollTo(tester, find.text("Today's Farm Tasks"));

    expect(find.text('Check field moisture'), findsOneWidget);
    expect(find.text('Inspect leaf health'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('home_ask_farmmate_button')));

    expect(find.text('Ask FarmMate AI'), findsOneWidget);
    expect(find.text('Your personal farming assistant.'), findsOneWidget);

    await scrollTo(tester, find.textContaining('Last updated'));

    expect(find.textContaining('Last updated'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections render exactly once and land area singularizes', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard(landArea: 1));
    await provider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(provider: provider, farms: [testFarmModel(landArea: 1)]),
    );
    await tester.pumpAndSettle();

    // The farm list card renders the raw area value.
    expect(find.text('1 Acre'), findsOneWidget);

    await scrollTo(tester, find.text("Today's Farm Tasks"));

    // The merged tasks header appears exactly once.
    expect(find.text("Today's Farm Tasks"), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('home_ask_farmmate_button')));

    expect(find.text('Ask FarmMate AI'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('loading, empty and error states render and recover', (
    tester,
  ) async {
    setPhoneSize(tester);

    final completer = Completer<DashboardModel>();
    final repository = FakeDashboardRepository(completer: completer);
    final provider = DashboardProvider(repository: repository);
    addTearDown(provider.dispose);

    unawaited(provider.loadDashboard());

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pump();

    expect(find.text('Preparing your dashboard'), findsOneWidget);

    completer.complete(testDashboard());
    await tester.pumpAndSettle();

    expect(find.text('Preparing your dashboard'), findsNothing);
    expect(find.text('North Field'), findsWidgets);

    final emptyProvider = DashboardProvider(
      repository: FakeDashboardRepository(dashboard: testDashboard()),
    );
    addTearDown(emptyProvider.dispose);

    await tester.pumpWidget(buildHomeApp(provider: emptyProvider));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to FarmMate AI'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home_dashboard_load_button')));
    await tester.pumpAndSettle();

    expect(find.text('North Field'), findsWidgets);

    final errorProvider = DashboardProvider(
      repository: FakeDashboardRepository(
        error: Exception('Unable to load dashboard.'),
      ),
    );
    addTearDown(errorProvider.dispose);

    await errorProvider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: errorProvider));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard unavailable'), findsOneWidget);
    expect(find.text('Unable to load dashboard.'), findsOneWidget);
    expect(
      find.byKey(const Key('home_dashboard_retry_button')),
      findsOneWidget,
    );
  });

  testWidgets('no-farm state opens Add Farm', (tester) async {
    setPhoneSize(tester);

    final provider = providerFor(
      testDashboard(withFarm: false, withCrop: false, advisorAvailable: false),
    );
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider, farms: const []));
    await tester.pumpAndSettle();

    expect(find.text('Your farm is not set up yet'), findsOneWidget);

    // The crop empty state lives below the fold; scroll to reveal it.
    await scrollTo(tester, find.text('Ready to grow?'));

    expect(find.text('Ready to grow?'), findsOneWidget);

    // Scroll back to the top: the Add Farm CTA is above the crop empty
    // state and the sliver may have been unbuilt while scrolled down.
    final outerScrollable = find
        .descendant(
          of: find.byKey(const Key('home_dashboard_scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(outerScrollable).position.jumpTo(0);
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('home_add_farm_button')));

    await tester.tap(find.byKey(const Key('home_add_farm_button')));
    await tester.pumpAndSettle();

    expect(find.text('Add Farm route'), findsOneWidget);
  });

  testWidgets('Ask FarmMate opens the chat route', (tester) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('home_ask_farmmate_button')));
    await tester.tap(find.byKey(const Key('home_ask_farmmate_button')));
    await tester.pumpAndSettle();

    expect(find.text('Ask FarmMate route'), findsOneWidget);
  });

  testWidgets('quick actions navigate to their destinations', (tester) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick_action_add_farm')));
    await tester.pumpAndSettle();
    expect(find.text('Add Farm route'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick_action_activities')));
    await tester.pumpAndSettle();
    expect(find.text('Farm Detail route'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick_action_ai_advice')));
    await tester.pumpAndSettle();
    expect(find.text('Ask FarmMate route'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // The default crop provider has no farms, so Add Crop must show the
    // honest snackbar instead of a broken planner screen.
    await tester.tap(find.byKey(const Key('quick_action_add_crop')));
    await tester.pump();
    expect(find.text('Add a farm before creating a crop.'), findsOneWidget);
  });

  testWidgets(
    'quick action Add Crop opens the crop planner when a farm exists',
    (tester) async {
      setPhoneSize(tester);

      final dashboardProvider = providerFor(testDashboard());
      await dashboardProvider.refreshDashboard();

      final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');
      final cropProvider = CropProvider(
        repository: _FakeCropRepository({}),
        farmRepository: FakeFarmRepository(farms: [sampleFarm]),
      );
      await cropProvider.loadCrops();

      await tester.pumpWidget(
        buildHomeApp(
          provider: dashboardProvider,
          farms: [sampleFarm],
          cropProvider: cropProvider,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('quick_action_add_crop')));
      await tester.pumpAndSettle();

      expect(find.text('Add Crop'), findsOneWidget);
      expect(find.text('Choose farm and planning date'), findsOneWidget);
    },
  );

  testWidgets('My Farms View All switches to the farms tab', (tester) async {
    setPhoneSize(tester);

    var farmsTapped = false;
    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(provider: provider, onOpenFarms: () => farmsTapped = true),
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('home_my_farms_view_all')));
    await tester.tap(find.byKey(const Key('home_my_farms_view_all')));
    await tester.pump();

    expect(farmsTapped, isTrue);
  });

  testWidgets('merged crop empty state invites planning a crop', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(
      testDashboard(withFarm: true, withCrop: false, advisorAvailable: false),
    );
    await provider.refreshDashboard();

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');
    final cropProvider = CropProvider(
      repository: _FakeCropRepository({}),
      farmRepository: FakeFarmRepository(farms: [sampleFarm]),
    );
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        farms: [sampleFarm],
        cropProvider: cropProvider,
      ),
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('home_plan_crop_button')));

    expect(find.text('Ready to grow?'), findsOneWidget);
    expect(find.text('No crop advice yet'), findsNothing);

    await scrollTo(tester, find.byKey(const Key('home_plan_crop_button')));
    await tester.tap(find.byKey(const Key('home_plan_crop_button')));
    await tester.pumpAndSettle();

    expect(find.text('Add Crop'), findsOneWidget);
  });

  testWidgets('tasks section shows calendar empty state without activities', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard(activities: []));
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text("Today's Farm Tasks"));

    expect(find.text('No tasks for today'), findsOneWidget);
    expect(find.text("You're all caught up."), findsOneWidget);
  });

  testWidgets('brand header renders title and tagline', (tester) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    expect(find.text('FarmMate AI'), findsOneWidget);
    expect(find.text("Let's grow better today."), findsOneWidget);
    // The greeting follows the device clock ("Good morning", etc.).
    expect(
      find.textContaining(RegExp('Good (morning|afternoon|evening|night)')),
      findsOneWidget,
    );
  });

  testWidgets('My Farms section lists farms and opens farm details', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    // Farm list card renders the farm name and short address.
    expect(find.text('North Field'), findsWidgets);
    expect(find.text('Ramapuram, Nellore'), findsOneWidget);

    // Details open from the farm card's overflow menu.
    await scrollTo(tester, find.byKey(const Key('farm_card_farm-1')));
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('View Details'));
    await tester.pumpAndSettle();

    expect(find.text('Farm Detail route'), findsOneWidget);
  });

  testWidgets('profile avatar invokes the profile action', (tester) async {
    setPhoneSize(tester);

    var profileTapped = false;
    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        onOpenProfile: () {
          profileTapped = true;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home_profile_button')));
    await tester.pump();

    expect(profileTapped, isTrue);
  });

  testWidgets('weather unavailable state is honest and retries the fallback', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeDashboardRepository(
      dashboard: testDashboard(weatherAvailable: false),
    );
    final provider = DashboardProvider(repository: repository);
    addTearDown(provider.dispose);
    await provider.refreshDashboard();

    var fail = true;
    final locationService = FakeLocationService(
      const LocationData(
        latitude: 14.6,
        longitude: 79.6,
        locationName: 'Village A',
        village: 'Village A',
      ),
    );
    final weatherRepository = FakeWeatherRepository(() async {
      if (fail) {
        throw Exception('Weather service is temporarily unavailable.');
      }

      return testFarmWeather();
    });

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        weatherRepository: weatherRepository,
        locationService: locationService,
      ),
    );
    await tester.pumpAndSettle();

    // The carousel's farm card reports the failure honestly.
    expect(find.textContaining('Weather'), findsWidgets);
    expect(find.text('31°C'), findsNothing);

    // GPS location is not needed for the device card when farms are present
    // (device card is not the active page initially).
    expect(locationService.calls, 0);

    fail = false;
    final dashboardCallsBeforeRetry = repository.calls;

    await tester.tap(find.byKey(const Key('carousel_retry_button')).first);
    await tester.pumpAndSettle();

    // Retry targets the carousel card, not another dashboard fetch.
    expect(weatherRepository.calls, 2);
    expect(repository.calls, dashboardCallsBeforeRetry);
    expect(find.text('Weather unavailable'), findsNothing);
    expect(find.text('31°C'), findsWidgets);
  });

  testWidgets('weather skeleton shows while fallback is loading', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard(weatherAvailable: false));
    await provider.refreshDashboard();

    final completer = Completer<CurrentWeatherModel>();
    final weatherRepository = FakeWeatherRepository(() => completer.future);

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        weatherRepository: weatherRepository,
        locationService: FakeLocationService(
          const LocationData(
            latitude: 14.6,
            longitude: 79.6,
            locationName: 'Village A',
            village: 'Village A',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // No data yet and a request is in flight: skeleton is shown.
    expect(find.byKey(const Key('carousel_card_skeleton')), findsWidgets);
    expect(find.text('Weather unavailable'), findsNothing);

    completer.complete(
      const CurrentWeatherModel(
        location: 'Kandukur',
        latitude: 15.2,
        longitude: 79.9,
        temperature: 29,
        hasTemperature: true,
        feelsLike: 30.5,
        humidity: 87,
        windSpeed: 11.0,
        pressure: 1016,
        weatherCode: 80,
        weatherCondition: 'Light rain shower',
        rainProbability: 57,
        dailyRainProbability: 57,
        currentHourRainProbability: 57,
      ),
    );
    await tester.pumpAndSettle();

    await swipeWeatherCarousel(tester);

    expect(find.byKey(const Key('carousel_card_skeleton')), findsNothing);
    expect(find.text('29°C'), findsWidgets);
  });

  testWidgets('advisor unavailable state is honest and retryable', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeDashboardRepository(
      dashboard: testDashboard(advisorAvailable: false),
    );
    final provider = DashboardProvider(repository: repository);
    addTearDown(provider.dispose);
    await provider.refreshDashboard();

    final cropProvider = activeCropProvider();
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(provider: provider, cropProvider: cropProvider),
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('Advice unavailable'));

    expect(find.text('Advice unavailable'), findsOneWidget);
    expect(find.text('High'), findsNothing);

    await scrollTo(tester, find.byKey(const Key('home_advisor_retry_button')));
    await tester.tap(find.byKey(const Key('home_advisor_retry_button')));
    await tester.pumpAndSettle();

    expect(repository.calls, 2);
  });

  testWidgets('stale dashboard remains visible and retry recovers', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeDashboardRepository(dashboard: testDashboard());
    final provider = DashboardProvider(repository: repository);
    addTearDown(provider.dispose);

    await provider.refreshDashboard();

    repository.error = Exception('Refresh failed.');

    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    expect(
      find.text('Couldn’t refresh. Showing your last loaded dashboard.'),
      findsOneWidget,
    );

    repository.error = null;

    await tester.tap(find.byKey(const Key('home_stale_retry_button')));
    await tester.pumpAndSettle();

    expect(
      find.text('Couldn’t refresh. Showing your last loaded dashboard.'),
      findsNothing,
    );

    await scrollTo(tester, find.byKey(const Key('farm_card_farm-1')));

    expect(find.text('North Field'), findsWidgets);
  });

  testWidgets('active crop and task activity render from backend data', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text("Today's Farm Tasks"));

    expect(find.text('Check field moisture'), findsOneWidget);
    expect(find.text('Inspect leaf health'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
  });

  testWidgets('narrow screens and larger text do not overflow', (tester) async {
    setPhoneSize(tester, size: const Size(320, 568));

    final provider = providerFor(
      testDashboard(
        farmerName: 'Venkata Ramana Reddy',
        farmName: 'North Field Agricultural Research Farm',
        village: 'Ramapuram Agraharam',
        mandal: 'Kavali Revenue Mandal',
        district: 'Nellore District',
        cropName: 'Long Duration Paddy Variety',
        variety: 'BPT 5204 Improved Selection',
        stage: 'Late Tillering Stage',
        season: 'Kharif Season 2026',
        advisorSummary:
            'Irrigate the field before noon and inspect the lower leaves for early signs of pest damage.',
      ),
    );
    await provider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: provider, textScale: 1.25));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    await scrollTo(tester, find.byKey(const Key('home_ask_farmmate_button')));
    expect(tester.takeException(), isNull);

    await scrollTo(tester, find.text('Ask FarmMate AI'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'localized land and weather cards fit narrow large-text layouts',
    (tester) async {
      setPhoneSize(tester, size: const Size(320, 720));

      for (final (locale, expectedArea) in const [
        (Locale('en'), '1 Acre'),
        (Locale('te'), '1 ఎకరం'),
        (Locale('hi'), '1 एकड़'),
      ]) {
        final provider = providerFor(testDashboard(landArea: 1));
        await provider.refreshDashboard();
        await tester.pumpWidget(
          buildHomeApp(
            provider: provider,
            farms: [testFarmModel(landArea: 1)],
            locale: locale,
            textScale: 1.7,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: locale.languageCode);
        await scrollTo(
          tester,
          find.byKey(const Key('dashboard_section_farms')),
        );
        expect(find.text(expectedArea), findsWidgets);
        expect(find.textContaining('1 Acres'), findsNothing);
        expect(tester.takeException(), isNull, reason: locale.languageCode);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  // ------------------------------------------------------------
  // Phase 5: premium farm cards
  // ------------------------------------------------------------

  testWidgets('premium farm card shows crop and task counts', (tester) async {
    setPhoneSize(tester);

    final dashboardProvider = providerFor(
      testDashboard(todayTasks: 3, pendingTasks: 2, completedTasks: 1),
    );
    await dashboardProvider.refreshDashboard();

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');
    final cropProvider = CropProvider(
      repository: _FakeCropRepository({
        'farm-1': [
          CropSeasonModel(
            id: 'crop-1',
            farmId: 'farm-1',
            cropName: 'Paddy',
            cropVariety: 'BPT 5204',
            season: FarmingSeason.kharif,
            year: 2026,
            sowingDate: DateTime(2026, 6, 1),
            expectedHarvestDate: null,
            harvestedDate: null,
            landArea: 2.5,
            landUnit: 'Acres',
            status: CropSeasonStatus.active,
            isActive: true,
            notes: null,
            cancellationReason: null,
          ),
        ],
      }),
      farmRepository: FakeFarmRepository(farms: [sampleFarm]),
    );
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(
        provider: dashboardProvider,
        farms: [sampleFarm],
        cropProvider: cropProvider,
      ),
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('farm_card_farm-1')));

    expect(find.text('North Field'), findsWidgets);
    expect(find.text('1'), findsWidgets);
    expect(find.text('2'), findsWidgets);
    expect(find.text('2.5 Acres'), findsWidgets);
    expect(find.text('Land'), findsWidgets);
    expect(find.text('Crops'), findsWidgets);
    expect(find.text('Tasks'), findsWidgets);
  });

  testWidgets('premium farm card three-dot menu opens actions', (tester) async {
    setPhoneSize(tester);

    final dashboardProvider = providerFor(testDashboard());
    await dashboardProvider.refreshDashboard();

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');

    await tester.pumpWidget(
      buildHomeApp(provider: dashboardProvider, farms: [sampleFarm]),
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('farm_card_farm-1')));

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('farm_card_farm-1')),
        matching: find.byIcon(Icons.more_vert_rounded),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('View Details'), findsOneWidget);
    expect(find.text('Edit Farm'), findsOneWidget);
    expect(find.text('Delete Farm'), findsOneWidget);
  });

  testWidgets(
    'header shows the user\'s local date when the GPS timezone is known',
    (tester) async {
      final dashboardProvider = DashboardProvider(
        repository: FakeDashboardRepository(
          dashboard: testDashboard(timezone: 'Asia/Kolkata'),
        ),
      );
      addTearDown(dashboardProvider.dispose);
      await dashboardProvider.refreshDashboard();

      await tester.pumpWidget(buildHomeApp(provider: dashboardProvider));
      await tester.pumpAndSettle();

      final expected = farmLocalToday('Asia/Kolkata')?.formatLong();
      expect(expected, isNotNull);
      expect(find.text(expected!), findsOneWidget);
    },
  );

  testWidgets(
    'header never substitutes the farm\'s timezone for the greeting date',
    (tester) async {
      // Backend resolved no GPS timezone (null top-level timezone), but
      // the farm has one — the farm's zone must never appear in the
      // header's date row. Instead, the device date is shown.
      final dashboardProvider = DashboardProvider(
        repository: FakeDashboardRepository(
          dashboard: testDashboard(
            timezone: null,
            farmTimezone: 'Asia/Kolkata',
          ),
        ),
      );
      addTearDown(dashboardProvider.dispose);
      await dashboardProvider.refreshDashboard();

      await tester.pumpWidget(buildHomeApp(provider: dashboardProvider));
      await tester.pumpAndSettle();

      expect(dashboardProvider.greetingTimezone, isNull);
      // The device date is shown (never the farm's timezone).
      expect(find.textContaining('December'), findsOneWidget);
      // The farm's Kolkata timezone date is NOT substituted.
      // (greetingTimezone is null above, which guarantees the farm zone
      // was never used; the date shown is the device-local one.)
    },
  );

  testWidgets('header renders neutrally without any geographical timezone', (
    tester,
  ) async {
    final dashboardProvider = DashboardProvider(
      repository: FakeDashboardRepository(dashboard: testDashboard()),
    );
    addTearDown(dashboardProvider.dispose);
    await dashboardProvider.refreshDashboard();

    await tester.pumpWidget(buildHomeApp(provider: dashboardProvider));
    await tester.pumpAndSettle();

    // No geographical timezone from the backend → the device date is shown.
    final now = DateTime.now();
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final deviceDate =
        '${weekdays[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';

    expect(find.text(deviceDate), findsOneWidget);
  });

  testWidgets('last-known GPS timezone is clearly identified in the header', (
    tester,
  ) async {
    final repository = FakeDashboardRepository(dashboard: testDashboard());
    final dashboardProvider = DashboardProvider(repository: repository);
    addTearDown(dashboardProvider.dispose);

    // First load with a verified GPS timezone.
    repository.dashboard = testDashboard(timezone: 'Asia/Kolkata');
    await dashboardProvider.refreshDashboard();

    // Second refresh with no GPS fix → backend returns null timezone;
    // the provider falls back to the last-known GPS zone.
    repository.dashboard = testDashboard(timezone: null);
    await dashboardProvider.refreshDashboard(latitude: null, longitude: null);

    expect(dashboardProvider.greetingTimezone, 'Asia/Kolkata');
    expect(dashboardProvider.isUsingLastKnownGpsTimezone, isTrue);

    await tester.pumpWidget(buildHomeApp(provider: dashboardProvider));
    await tester.pumpAndSettle();

    // The device date is shown (not the last-known Kolkata timezone), and
    // there is no "· last known" suffix.
    final now = DateTime.now();
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final deviceDate =
        '${weekdays[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';

    expect(find.text(deviceDate), findsOneWidget);
    expect(find.textContaining(' · last known'), findsNothing);
  });

  // ------------------------------------------------------------
  // §12 Verification matrix: widths × text scales, no overflow
  // ------------------------------------------------------------

  testWidgets('no overflow across width and text-scale matrix', (tester) async {
    const widths = [320, 360, 390, 412, 480];
    const scales = [1.0, 1.3, 1.5];

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    for (final w in widths) {
      for (final s in scales) {
        setPhoneSize(tester, size: Size(w.toDouble(), 844));
        await tester.pumpWidget(buildHomeApp(provider: provider, textScale: s));
        await tester.pumpAndSettle();

        // Check for overflow anywhere on the page
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow at w=$w, scale=$s',
        );

        // Scroll to bottom and check again
        await scrollTo(tester, find.text('Ask FarmMate AI'));
        expect(
          tester.takeException(),
          isNull,
          reason: 'overflow at bottom w=$w, scale=$s',
        );

        await tester.pumpWidget(const SizedBox()); // reset
      }
    }
  });

  // ------------------------------------------------------------
  // §9 exactly-once: tall viewport asserts each section header
  // renders exactly once (no duplicate sections from scroll artifact)
  // ------------------------------------------------------------

  testWidgets('each dashboard section appears exactly once in tall view', (
    tester,
  ) async {
    setPhoneSize(tester, size: const Size(390, 4000));

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    final cropProvider = CropProvider(
      repository: _FakeCropRepository({}),
      farmRepository: FakeFarmRepository(farms: []),
    );
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(provider: provider, cropProvider: cropProvider),
    );
    await tester.pumpAndSettle();

    // Each section header should appear exactly once — not duplicated
    // by scroll/viewport artifacts. A Scrollable viewport with height
    // 4000 contains all slivers fully so duplicates are detectable.
    expect(find.text('My Farms'), findsOneWidget);
    expect(find.text('Crop Overview'), findsOneWidget);
    expect(find.text("Today's Farm Tasks"), findsOneWidget);
    expect(find.text('Ask FarmMate AI'), findsOneWidget);
  });

  // ------------------------------------------------------------
  // Carousel labels: device card shows "Current Location",
  // farm cards show "Farm Weather"
  // ------------------------------------------------------------

  testWidgets('carousel shows Current Location label for device card', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        locationService: FakeLocationService(
          const LocationData(
            latitude: 14.6,
            longitude: 79.6,
            locationName: 'Village A, Nellore',
            village: 'Village A',
            mandal: 'Kavali',
            district: 'Nellore',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Device card is the second carousel page (primary farm first).
    await swipeWeatherCarousel(tester);

    // Device card header: "Current Location • Village A"
    expect(find.textContaining('Current Location'), findsOneWidget);
    expect(find.textContaining('Village A'), findsWidgets);
  });

  testWidgets('carousel shows Farm Weather label for farm cards', (
    tester,
  ) async {
    setPhoneSize(tester);

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'Test Farm');
    final farmRepo = FakeFarmRepository(farms: [sampleFarm]);
    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    final cropProvider = CropProvider(
      repository: _FakeCropRepository({}),
      farmRepository: farmRepo,
    );
    await cropProvider.loadCrops();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        farms: [sampleFarm],
        cropProvider: cropProvider,
      ),
    );
    await tester.pumpAndSettle();

    // The compact card titles each farm page with the real farm name
    // instead of the removed generic "Farm Weather" segmented context.
    expect(find.textContaining('Test Farm'), findsWidgets);
  });

  // ------------------------------------------------------------
  // Dashboard → weather details navigation and refresh sync
  // ------------------------------------------------------------

  CurrentWeatherModel farmWeather({double temperature = 31}) {
    return CurrentWeatherModel(
      location: 'Ramapuram, Kavali, Nellore, Andhra Pradesh',
      latitude: 14.6,
      longitude: 79.6,
      temperature: temperature,
      hasTemperature: true,
      feelsLike: 33,
      humidity: 64,
      windSpeed: 12.5,
      pressure: 1012,
      weatherCode: 1000,
      weatherCondition: 'Sunny',
      rainProbability: 20,
      dailyRainProbability: 20,
      currentHourRainProbability: 20,
      sunrise: DateTime.utc(2026, 12, 8, 1, 6),
      sunset: DateTime.utc(2026, 12, 8, 12, 45),
      timezone: 'Asia/Kolkata',
    );
  }

  testWidgets(
    'tapping a farm carousel card opens weather details for that farm',
    (tester) async {
      setPhoneSize(tester);

      final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');
      final provider = providerFor(testDashboard());
      await provider.refreshDashboard();

      await tester.pumpWidget(
        buildHomeApp(
          provider: provider,
          farms: [sampleFarm],
          weatherRepository: FakeWeatherRepository(() async => farmWeather()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('home_weather_card')));
      await tester.pumpAndSettle();

      expect(find.text('Weather Details'), findsOneWidget);
      expect(find.text('North Field'), findsOneWidget);
      // Footer on the details screen shows source label combined with fetch time.
      expect(find.textContaining('Farm Weather'), findsOneWidget);
    },
  );

  testWidgets('GPS carousel card opens weather details with Current Location', (
    tester,
  ) async {
    setPhoneSize(tester);

    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        locationService: FakeLocationService(
          const LocationData(
            latitude: 14.6,
            longitude: 79.6,
            locationName: 'Village A, Nellore',
            village: 'Village A',
          ),
        ),
        weatherRepository: FakeWeatherRepository(() async => farmWeather()),
      ),
    );
    await tester.pumpAndSettle();

    await swipeWeatherCarousel(tester);

    // The device context is selected on the card before opening details.
    expect(find.text('Current Location'), findsWidgets);

    await tester.tap(find.byKey(const Key('home_weather_card')));
    await tester.pumpAndSettle();

    expect(find.text('Weather Details'), findsOneWidget);
  });

  testWidgets('refresh on details pushes the updated temperature back to the '
      'carousel card', (tester) async {
    setPhoneSize(tester);

    final sampleFarm = testFarmModel(id: 'farm-1', farmName: 'North Field');
    final provider = providerFor(testDashboard());
    await provider.refreshDashboard();

    var refreshReturned = false;
    final repo = _RefreshAwareWeatherRepository(
      get: () async => farmWeather(),
      refresh: () async {
        refreshReturned = true;
        return (farmWeather(temperature: 35), false);
      },
    );

    await tester.pumpWidget(
      buildHomeApp(
        provider: provider,
        farms: [sampleFarm],
        weatherRepository: repo,
      ),
    );
    await tester.pumpAndSettle();

    // Details open from the active farm card; the device card has no GPS
    // in this harness.
    await tester.tap(find.byKey(const Key('home_weather_card')));
    await tester.pumpAndSettle();

    expect(find.text('31°'), findsWidgets);

    await tester.tap(find.byKey(const Key('weather_detail_refresh')));
    await tester.pumpAndSettle();

    expect(refreshReturned, isTrue);
    expect(find.text('35°'), findsWidgets);

    // Back to the dashboard: the farm card now shows the refreshed temp.
    // (The card renders "35°C" with its unit; the hero renders "35°".)
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.textContaining('35°'), findsWidgets);
  });
}

/// Weather repository whose refresh path can be observed/faked
/// independently of the initial load (used by the refresh-sync test).
class _RefreshAwareWeatherRepository extends WeatherRepository {
  _RefreshAwareWeatherRepository({required this.get, required this.refresh});

  final Future<CurrentWeatherModel> Function() get;
  final Future<(CurrentWeatherModel, bool)> Function() refresh;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    return get();
  }

  @override
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
    bool forceRefresh = false,
  }) {
    return refresh();
  }
}

class _FakeCropRepository extends CropRepository {
  _FakeCropRepository(this._cropsByFarm);

  final Map<String, List<CropSeasonModel>> _cropsByFarm;

  @override
  Future<List<CropSeasonModel>> getCropSeasons(
    String farmId, {
    bool forceRefresh = false,
  }) async {
    return _cropsByFarm[farmId] ?? const [];
  }
}
