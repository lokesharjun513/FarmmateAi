// Synthetic, isolated Android entry point. Never use as a shipping target.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/features/ask_fm/ask_fm_screen.dart';
import 'package:mobile/features/ask_fm/data/ask_fm_repository.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/dashboard/data/models/dashboard_model.dart';
import 'package:mobile/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:mobile/features/dashboard/presentation/screens/main_shell_screen.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/presentation/screens/notification_centre_screen.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/tasks/presentation/screens/farm_tasks_screen.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:mobile/features/weather/providers/weather_carousel_provider.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest.dart' as tz;

import '../test/fake_farm_repository.dart';
import '../test/fake_notification_services.dart';
import '../test/fake_task_services.dart';

class _Offline extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('Offline profile');
}

class _Auth extends AuthProvider {
  _Auth()
    : super(
        onboardingProvider: OnboardingProvider(
          repository: OnboardingRepository(apiClient: ApiClient()),
        ),
      );
  @override
  UserModel get user => UserModel.fromJson({'id': 'fixture'});
}

class _Dashboard extends DashboardRepository {
  @override
  Future<DashboardModel> getDashboard({
    bool forceRefresh = false,
    double? latitude,
    double? longitude,
  }) async => DashboardModel.fromJson({
    'farmer': {'id': 'fixture', 'full_name': 'Test Farmer'},
    'farm_count': 20,
    'active_crop_count': 100,
    'advisor': {'available': true, 'summary': 'Check soil moisture.'},
    'stats': {'pending_tasks': 4, 'today_tasks': 3},
    'activities': List.generate(
      3,
      (i) => {
        'id': '$i',
        'title': 'Inspect field $i',
        'status': 'PENDING',
        'scheduled_date': '2026-12-19',
      },
    ),
    'weather': {},
    'ask_fm': {},
  });
}

class _Location extends LocationService {
  @override
  Future<DeviceLocationAccess> checkAccess() async =>
      DeviceLocationAccess.granted;
  @override
  Future<LocationData?> getCurrentLocation() async =>
      const LocationData(latitude: 15, longitude: 80, locationName: 'Fixture');
}

class _Weather extends WeatherRepository {
  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    String? location,
  }) async => CurrentWeatherModel(
    location: 'Fixture',
    latitude: latitude,
    longitude: longitude,
    temperature: 31,
    hasTemperature: true,
    feelsLike: 33,
    humidity: 64,
    windSpeed: 12.5,
    pressure: 1012,
    weatherCode: 1000,
    weatherCondition: 'Sunny',
    rainProbability: 20,
    sunrise: DateTime.utc(2026, 12, 19, 1),
    sunset: DateTime.utc(2026, 12, 19, 12),
    timezone: 'Asia/Kolkata',
  );
}

class _Chat extends AskFmRepository {
  @override
  Future<String> sendMessage(
    String message,
    String farmId, {
    String? language,
  }) async =>
      'Inspect soil moisture before irrigation. Check the field again in the evening.';
}

class _Crops extends CropRepository {
  @override
  Future<List<CropSeasonModel>> getCropSeasons(
    String farmId, {
    bool forceRefresh = false,
  }) async => List.generate(
    5,
    (i) => CropSeasonModel(
      id: '$farmId-$i',
      farmId: farmId,
      cropName: 'Paddy $i',
      cropVariety: 'BPT',
      season: FarmingSeason.kharif,
      year: 2026,
      sowingDate: DateTime(2026, 6),
      expectedHarvestDate: null,
      harvestedDate: null,
      landArea: 2.5,
      landUnit: 'Acres',
      status: CropSeasonStatus.active,
      isActive: true,
      notes: null,
      cancellationReason: null,
    ),
  );
}

final nav = GlobalKey<NavigatorState>();
GlobalKey? routeRoot;
final frames = <FrameTiming>[];
Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Element? find(bool Function(Element) match) {
  Element? result;
  void visit(Element e) {
    if (e.widget is Visibility && !(e.widget as Visibility).visible) return;
    if (result != null ||
        (e.widget is Offstage && (e.widget as Offstage).offstage)) {
      return;
    }
    if (match(e)) {
      result = e;
      return;
    }
    e.visitChildren(visit);
  }

  visit(
    routeRoot?.currentContext as Element? ??
        WidgetsBinding.instance.rootElement!,
  );
  return result;
}

Widget keyed(String key) => find((e) => e.widget.key == Key(key))!.widget;
Future<void> tab(String name) async {
  (keyed('bottom_nav_$name') as InkWell).onTap!();
  await wait(350);
}

Future<void> scroll([Axis axis = Axis.vertical]) async {
  final element =
      find(
            (e) =>
                e is StatefulElement &&
                e.state is ScrollableState &&
                (e.state as ScrollableState).position.axis == axis &&
                (e.state as ScrollableState).position.maxScrollExtent > 0,
          )
          as StatefulElement;
  final p = (element.state as ScrollableState).position;
  final end = (axis == Axis.horizontal ? p.viewportDimension : 1700.0).clamp(
    0.0,
    p.maxScrollExtent,
  );
  for (final target in [end, 0.0]) {
    await p.animateTo(
      target,
      duration: const Duration(milliseconds: 900),
      curve: Curves.linear,
    );
  }
}

Future<void> measure(String name, Future<void> Function() action) async {
  await wait(1150);
  frames.clear();
  await action().timeout(const Duration(seconds: 16));
  await wait(1150);
  if (frames.isEmpty) throw StateError('No frames: $name');
  String pct(int Function(FrameTiming) get) {
    final values = frames.map(get).toList()..sort();
    return [
      50,
      95,
      99,
    ].map((p) => values[(p * values.length / 100).ceil() - 1]).join('/');
  }

  debugPrint(
    'P53 $name n=${frames.length} ui=${pct((f) => f.buildDuration.inMicroseconds)} raster=${pct((f) => f.rasterDuration.inMicroseconds)} over16=${frames.where((f) => f.buildDuration.inMicroseconds > 16667 || f.rasterDuration.inMicroseconds > 16667).length} over8=${frames.where((f) => f.buildDuration.inMicroseconds > 8333 || f.rasterDuration.inMicroseconds > 8333).length}',
  );
}

Future<void> push(Widget child) async {
  final key = routeRoot = GlobalKey();
  unawaited(
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => KeyedSubtree(key: key, child: child),
      ),
    ),
  );
  await wait(650);
}

Future<void> main() async {
  final clock = Stopwatch()..start();
  HttpOverrides.global = _Offline();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.addTimingsCallback(frames.addAll);
  FlutterError.onError = (details) =>
      debugPrint('P53 ERROR ${details.exceptionAsString().split('\n').first}');
  tz.initializeTimeZones();
  final farms = FakeFarmRepository(
    farms: List.generate(
      20,
      (i) => FarmModel(
        id: 'farm-$i',
        farmerId: 'fixture',
        farmName: 'Field $i',
        state: 'Andhra Pradesh',
        district: 'Nellore',
        mandal: 'Kavali',
        village: 'Ramapuram',
        latitude: 14.0 + i / 100,
        longitude: 79.6,
        landArea: 10,
        landUnit: 'Acres',
        soilType: 'Loam',
        waterSource: 'Well',
        waterAvailability: 'Good',
        irrigationMethod: 'Drip',
        isPrimary: i == 0,
      ),
    ),
  );
  final tasks = FakeTaskRepository()
    ..timeline = timelineFixture(
      activities: List.generate(
        500,
        (i) => activityFixture(id: '$i', title: 'Inspect $i'),
      ),
    );
  final messages = FakeNotificationRepository()
    ..items = List.generate(
      1000,
      (i) => AppNotification(
        id: '$i',
        title: 'Reminder $i',
        message: 'Irrigation due',
        type: AppNotificationType.system,
        priority: 'HIGH',
        isRead: false,
        createdAt: DateTime(2026, 12, 19),
      ),
    );
  final weather = _Weather();
  final location = _Location();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
        ChangeNotifierProvider(create: (_) => FarmProvider(repository: farms)),
        ChangeNotifierProvider(
          create: (_) =>
              CropProvider(repository: _Crops(), farmRepository: farms),
        ),
        ChangeNotifierProvider(
          create: (_) => DashboardProvider(repository: _Dashboard()),
        ),
        ChangeNotifierProvider(
          create: (_) => TaskProvider(
            repository: tasks,
            offlineStore: FakeTaskOfflineStore(),
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => NotificationProvider(repository: messages),
        ),
        ChangeNotifierProvider(
          create: (_) => WeatherCarouselProvider(
            repository: weather,
            locationService: location,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => WeatherProvider(
            weatherRepository: weather,
            locationService: location,
          ),
        ),
        Provider<WeatherRepository>.value(value: weather),
        Provider<LocationService>.value(value: location),
      ],
      child: MaterialApp(
        navigatorKey: nav,
        theme: FarmMateTheme.light,
        home: MainShellScreen(
          useExistingProviders: true,
          farmRepository: farms,
        ),
      ),
    ),
  );
  try {
    await binding.waitUntilFirstFrameRasterized;
    debugPrint('P53 firstRasterMs=${clock.elapsedMilliseconds}');
    for (
      int i = 0;
      i < 25 &&
          find((e) => e.widget.key == const Key('home_weather_refresh')) ==
              null;
      i++
    ) {
      await binding.endOfFrame;
    }
    keyed('home_weather_refresh');
    debugPrint(
      'P53 controlsMs=${clock.elapsedMilliseconds} hz=${binding.platformDispatcher.views.first.display.refreshRate}',
    );
    await measure('home', scroll);
    await measure('weather', () => scroll(Axis.horizontal));
    await measure('tabs', () async {
      for (int i = 0; i < 3; i++) {
        for (final name in ['farms', 'crops', 'tasks', 'ask_ai', 'home']) {
          await tab(name);
        }
      }
    });
    await tab('farms');
    await measure('farms', scroll);
    await tab('crops');
    await measure('crops', scroll);
    await tab('home');
    await push(const FarmTasksScreen(farmId: 'farm-1', farmName: 'Field 1'));
    await measure('timeline', scroll);
    nav.currentState!.pop();
    await wait(550);
    await measure('notifications', () async {
      await push(const NotificationCentreScreen());
      await scroll();
    });
    nav.currentState!.pop();
    await wait(550);
    await push(AskFMScreen(repository: _Chat(), farmRepository: farms));
    await measure('chat', () async {
      for (int i = 0; i < 12; i++) {
        final input = keyed('ask_fm_input') as TextField;
        input.controller!.text = 'Irrigation question $i';
        input.onSubmitted!(input.controller!.text);
        await wait(260);
      }
    });
    nav.currentState!.pop();
    await wait(1500);
    debugPrint('P53 DONE');
  } catch (e, stack) {
    debugPrint('P53 FAILED $e $stack');
  }
}
