import 'package:mobile/app/theme/farm_motion.dart';
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodChannel, SystemChrome, SystemUiMode, SystemUiOverlayStyle;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';

import 'app/router/app_router.dart';
import 'app/theme/farmmate_theme.dart';
import 'app/theme/theme_mode_provider.dart';
import 'app/localization/app_localizations.dart';
import 'app/localization/locale_provider.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/network/api_client.dart';
import 'core/startup_permissions.dart';
import 'core/offline/offline_cache_store.dart';
import 'core/connectivity/connection_experience_controller.dart';
import 'core/connectivity/connectivity_controller.dart';
import 'core/connectivity/connectivity_gate.dart';
import 'core/connectivity/connectivity_probe.dart';
import 'core/connectivity/startup_orchestrator.dart';

import 'features/notifications/data/device_token_repository.dart';
import 'features/notifications/providers/notification_provider.dart';
import 'features/notifications/services/local_notifications_service.dart';
import 'features/notifications/services/notification_navigation.dart';
import 'features/notifications/services/push_message.dart';
import 'features/notifications/services/push_messaging_client.dart';
import 'features/notifications/services/push_notification_service.dart';

// ============================================================
// AUTH
// ============================================================

import 'features/auth/data/auth_repository.dart';
import 'features/auth/providers/auth_provider.dart';

// ============================================================
// ONBOARDING
// ============================================================

import 'features/onboarding/data/onboarding_repository.dart';
import 'features/onboarding/providers/onboarding_provider.dart';

// ============================================================
// WEATHER
// ============================================================

import 'features/weather/location_service.dart';
import 'features/weather/meteocons_license.dart';
import 'features/weather/providers/weather_carousel_provider.dart';
import 'features/weather/providers/weather_provider.dart';
import 'features/weather/data/models/weather_repository.dart';

// ============================================================
// FARMS / CROPS
// ============================================================

import 'features/farm/data/farm_repository.dart';
import 'features/farm/providers/farm_provider.dart';
import 'features/crops/data/crop_repository.dart';
import 'features/crops/providers/crop_provider.dart';

// ============================================================
// DASHBOARD
// ============================================================

import 'features/dashboard/providers/dashboard_provider.dart';
import 'features/dashboard/data/repositories/dashboard_repository.dart';
import 'features/tasks/providers/task_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:intl/date_symbol_data_local.dart';

Future<void> _initializePush(PushNotificationService service) async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (error) {
    debugPrint('Firebase initialization skipped/failed: ${error.runtimeType}');
  }
  try {
    if (await service.initialize()) {
      try {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      } catch (_) {
        // Background message handling is optional.
      }
    }
  } catch (error) {
    // Push is optional: a plugin/platform failure must never block startup.
    debugPrint('Push initialization skipped/failed: ${error.runtimeType}');
  }
}

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Edge-to-edge on Android 13+ (target SDK 36): let app backgrounds extend
  // behind the status and navigation bars; routes supply contrast styles.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  registerMeteoconsLicense();
  final themeModeProvider = ThemeModeProvider();
  final localeProvider = LocaleProvider();
  final appearance = Future.wait([
    themeModeProvider.load(),
    localeProvider.load(),
  ]);

  // Load the embedded IANA timezone database once, up front, so
  // farm-local date/time rendering works anywhere in the app.
  try {
    tzdata.initializeTimeZones();
  } catch (error) {
    debugPrint('Timezone initialization failed: ${error.runtimeType}');
  }

  // Locale-specific date/number symbols for English, Telugu and Hindi.
  try {
    await initializeDateFormatting();
  } catch (error) {
    debugPrint('Date formatting initialization failed: ${error.runtimeType}');
  }

  // ============================================================
  // SHARED API CLIENT / CONNECTIVITY
  // ============================================================

  // Automatic retries are owned by the connection experience controller
  // (bounded 2/4/8/10s schedule with an overall ~120s waiting budget).
  final connectivity = ConnectivityController(
    probe: BackendConnectivityProbe(),
    autoRetry: false,
  );
  final connectionExperience = ConnectionExperienceController(
    connectivity: connectivity,
  );
  connectivity.start();

  final apiClient = ApiClient(
    onReachable: connectivity.reportRequestSuccess,
    onUnreachable: connectivity.reportRequestFailure,
  );

  // ============================================================
  // PUSH NOTIFICATIONS
  // ============================================================

  final pushNotificationService = PushNotificationService(
    deviceRepository: DeviceTokenRepository(apiClient: apiClient),
  );

  WidgetsBinding.instance.addObserver(
    _PushLifecycleObserver(pushNotificationService),
  );

  // Start once, even if invalid-session cleanup precedes the first frame.
  late final Future<void> pushReady = _initializePush(pushNotificationService);

  // ============================================================
  // ONBOARDING REPOSITORY
  // ============================================================

  final onboardingRepository = OnboardingRepository(apiClient: apiClient);

  // ============================================================
  // ONBOARDING PROVIDER
  // ============================================================

  final onboardingProvider = OnboardingProvider(
    repository: onboardingRepository,
  );

  // ============================================================
  // AUTH REPOSITORY
  // ============================================================

  final authRepository = AuthRepository(apiClient: apiClient);

  // ============================================================
  // AUTH PROVIDER
  // ============================================================

  final authProvider = AuthProvider(
    authRepository: authRepository,
    onboardingProvider: onboardingProvider,
    onBeforeLogout: () async {
      await pushReady;
      await pushNotificationService.unregisterCurrentDevice();
    },
  );

  OfflineCacheStore.shared.bindAccountProvider(() => authProvider.user?.id);

  // ============================================================
  // WEATHER REPOSITORY
  // ============================================================

  final weatherRepository = WeatherRepository(apiClient: apiClient);
  const locationService = LocationService();

  // ============================================================
  // FARM / CROP REPOSITORIES AND PROVIDERS
  //
  // These live at the app root so every route (tabs, farm details,
  // edit farm) shares one session-scoped instance. Clearing them on
  // logout therefore clears every screen.
  // ============================================================

  final farmRepository = FarmRepository(apiClient: apiClient);
  final cropRepository = CropRepository(apiClient: apiClient);

  final farmProvider = FarmProvider(repository: farmRepository);
  final cropProvider = CropProvider(
    repository: cropRepository,
    farmRepository: farmRepository,
  );

  // ============================================================
  // WEATHER PROVIDER
  // ============================================================

  final weatherProvider = WeatherProvider(
    weatherRepository: weatherRepository,
    locationService: locationService,
    farmLocationResolver: () async {
      final farms = farmProvider.farms;

      if (farms.isEmpty) {
        return null;
      }

      final primary = farms.where((farm) => farm.isPrimary).firstOrNull;
      final target = primary ?? farms.first;

      final latitude = target.latitude;
      final longitude = target.longitude;

      if (latitude == null || longitude == null) {
        return null;
      }

      return WeatherFarmLocation(
        latitude: latitude,
        longitude: longitude,
        label: target.locationLabel,
      );
    },
  );

  final weatherCarouselProvider = WeatherCarouselProvider(
    repository: weatherRepository,
    locationService: locationService,
  );

  // ============================================================
  // DASHBOARD REPOSITORY
  // ============================================================

  final dashboardRepository = DashboardRepository(apiClient: apiClient);

  // ============================================================
  // DASHBOARD PROVIDER
  // ============================================================

  final dashboardProvider = DashboardProvider(repository: dashboardRepository);

  // ============================================================
  // APPEARANCE / TASKS
  // ============================================================

  final notificationProvider = NotificationProvider();

  final localNotificationsService = FlutterLocalNotificationsService();

  final localReminderSync = LocalReminderSync(
    service: localNotificationsService,
  );

  final taskProvider = TaskProvider(
    canStartMutation: () async =>
        connectivity.isReady &&
        await connectivity.checkNow() == ConnectivityState.ready,
    onScheduleChanged: () {
      dashboardProvider.invalidateSchedule();
      cropProvider.refreshAfterTaskChange();
    },
    localReminderSync: localReminderSync,
    preferencesReader: () => notificationProvider.preferences,
    preferencesLoader: () => notificationProvider.loadPreferences(),
    translate: (key, [values]) => AppLocalizations(
      Locale(localeProvider.languageCode),
    ).t(key, values ?? const {}),
  );

  // ============================================================
  // CHECK AUTHENTICATION
  //
  // Connectivity is confirmed against the configured backend first. When it
  // is not reachable the stored session is left untouched (no forced
  // re-login) and the connectivity gate shows the connection experience.
  // ============================================================

  final restored = () async {
    await connectivity.checkNow();
    connectionExperience.start();
    if (!connectivity.isReady) return;
    await authProvider.checkAuthStatus();
  }();
  await appearance;
  // Only the public splash can render during restoration. Preserve cold links.
  if (binding.platformDispatcher.defaultRouteName != '/') await restored;

  // ============================================================
  // START APPLICATION
  // ============================================================

  final permissionsReady = Completer<void>();
  final welcomeReady = Completer<void>();
  if (binding.platformDispatcher.defaultRouteName != '/') {
    welcomeReady.complete();
  }
  final startupOrchestrator = StartupOrchestrator(
    connectivity: connectivity,
    experience: connectionExperience,
    permissionsReady: permissionsReady.future,
  )..start();
  final startup = Future.wait([
    restored,
    permissionsReady.future,
  ]).then<void>((_) {});
  final router = createRouter(
    authProvider,
    restoration: startup,
    onWelcomeShown: () {
      if (!welcomeReady.isCompleted) welcomeReady.complete();
    },
  );
  final messengerKey = GlobalKey<ScaffoldMessengerState>();

  final notificationNavigation = NotificationNavigationController();
  notificationNavigation.attach(
    navigator: _GoRouterNotificationNavigator(router),
    authListenable: authProvider,
    authSnapshot: () => NotificationAuthSnapshot(
      isAuthenticated: authProvider.isAuthenticated,
      hasFarmerProfile: authProvider.hasFarmerProfile,
      isRestoring:
          authProvider.status == AuthStatus.initial ||
          authProvider.status == AuthStatus.loading,
      accountId: authProvider.user?.id,
    ),
    restoration: startup,
  );

  try {
    await localNotificationsService.initialize(
      onTap: (payload) =>
          unawaited(notificationNavigation.handleLocalPayload(payload)),
    );
  } catch (error) {
    // Reminders are best-effort; the app still starts without them.
    debugPrint('Local notification setup failed: ${error.runtimeType}');
  }

  void openNotification(PushMessage message) {
    unawaited(notificationNavigation.handlePush(message));
  }

  pushNotificationService.foregroundMessages.listen((message) {
    final messenger = messengerKey.currentState;

    if (messenger == null) {
      return;
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message.body.isEmpty ? message.title : message.body,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => openNotification(message),
          ),
        ),
      );
  });

  pushNotificationService.openedMessages.listen((message) {
    openNotification(message);
  });

  final statusBarTopDp = ValueNotifier<double?>(null);

  runApp(
    FarmMateApp(
      permissionsReady: permissionsReady,
      welcomeReady: welcomeReady.future,
      authProvider: authProvider,
      onboardingProvider: onboardingProvider,
      weatherProvider: weatherProvider,
      weatherRepository: weatherRepository,
      locationService: locationService,
      weatherCarouselProvider: weatherCarouselProvider,
      dashboardProvider: dashboardProvider,
      farmProvider: farmProvider,
      cropProvider: cropProvider,
      taskProvider: taskProvider,
      notificationProvider: notificationProvider,
      themeModeProvider: themeModeProvider,
      localeProvider: localeProvider,
      connectivity: connectivity,
      connectionExperience: connectionExperience,
      startupOrchestrator: startupOrchestrator,
      statusBarTopDp: statusBarTopDp,
      router: router,
      scaffoldMessengerKey: messengerKey,
    ),
  );

  binding.addPostFrameCallback((_) async {
    // Some OEMs (e.g. ColorOS) add the camera cutout safe inset on top of the
    // status-bar inset in MediaQuery.padding.top. Query the actual top edge
    // of the safe content area so foreground content applies it once.
    try {
      final dp = await const MethodChannel(
        'farmmate/insets',
      ).invokeMethod<double>('statusBarTopDp');
      if (dp != null && dp > 0) statusBarTopDp.value = dp;
    } catch (error) {
      debugPrint('Status bar inset query unavailable: ${error.runtimeType}');
    }
    try {
      await Future.wait([pushReady, startup]);
    } catch (error) {
      debugPrint('Post-startup initialization failed: ${error.runtimeType}');
      return;
    }
    pushNotificationService.bind(
      authListenable: authProvider,
      isAuthenticated: () => authProvider.isAuthenticated,
    );
    unawaited(pushNotificationService.syncAuthState());
    unawaited(pushNotificationService.handleInitialMessage());

    // Cold start from a local notification tap: the plugin response is
    // only available after initialization.
    try {
      final launchPayload = await localNotificationsService.launchPayload();
      if (launchPayload != null) {
        await notificationNavigation.handleLocalPayload(launchPayload);
      }
    } catch (error) {
      debugPrint(
        'Unable to read notification launch payload: ${error.runtimeType}',
      );
    }
  });
}

/// Re-checks notification permission and token registration when the app
/// returns to the foreground (the user may have enabled notifications in
/// system settings while it was backgrounded).
class _PushLifecycleObserver extends WidgetsBindingObserver {
  _PushLifecycleObserver(this._service);

  final PushNotificationService _service;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_service.registerCurrentDevice());
    }
  }
}

// ============================================================
// FARM MATE APP
// ============================================================

class FarmMateApp extends StatelessWidget {
  const FarmMateApp({
    super.key,
    required this.permissionsReady,
    this.welcomeReady,
    required this.authProvider,
    required this.onboardingProvider,
    required this.weatherProvider,
    required this.weatherRepository,
    required this.locationService,
    required this.weatherCarouselProvider,
    required this.dashboardProvider,
    required this.farmProvider,
    required this.cropProvider,
    required this.taskProvider,
    required this.notificationProvider,
    required this.themeModeProvider,
    required this.localeProvider,
    required this.connectivity,
    required this.connectionExperience,
    required this.startupOrchestrator,
    required this.statusBarTopDp,
    required this.router,
    required this.scaffoldMessengerKey,
  });

  final Completer<void> permissionsReady;
  final Future<void>? welcomeReady;
  final AuthProvider authProvider;
  final OnboardingProvider onboardingProvider;
  final WeatherProvider weatherProvider;
  final WeatherRepository weatherRepository;
  final LocationService locationService;
  final WeatherCarouselProvider weatherCarouselProvider;
  final DashboardProvider dashboardProvider;
  final FarmProvider farmProvider;
  final CropProvider cropProvider;
  final TaskProvider taskProvider;
  final NotificationProvider notificationProvider;
  final ThemeModeProvider themeModeProvider;
  final LocaleProvider localeProvider;
  final ConnectivityController connectivity;
  final ConnectionExperienceController connectionExperience;
  final StartupOrchestrator startupOrchestrator;
  final ValueNotifier<double?> statusBarTopDp;
  final GoRouter router;
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // ========================================================
        // AUTH
        // ========================================================
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),

        // ========================================================
        // ONBOARDING
        // ========================================================
        ChangeNotifierProvider<OnboardingProvider>.value(
          value: onboardingProvider,
        ),

        // ========================================================
        // WEATHER
        // ========================================================
        ChangeNotifierProvider<WeatherProvider>.value(value: weatherProvider),

        Provider<WeatherRepository>.value(value: weatherRepository),
        Provider<LocationService>.value(value: locationService),
        ChangeNotifierProvider<WeatherCarouselProvider>.value(
          value: weatherCarouselProvider,
        ),

        // ========================================================
        // DASHBOARD
        // ========================================================
        ChangeNotifierProvider<DashboardProvider>.value(
          value: dashboardProvider,
        ),

        // ========================================================
        // FARMS / CROPS (shared by tabs and pushed farm routes)
        // ========================================================
        ChangeNotifierProvider<FarmProvider>.value(value: farmProvider),

        ChangeNotifierProvider<CropProvider>.value(value: cropProvider),

        // ========================================================
        // TASKS / APPEARANCE
        // ========================================================
        ChangeNotifierProvider<TaskProvider>.value(value: taskProvider),

        ChangeNotifierProvider<NotificationProvider>.value(
          value: notificationProvider,
        ),

        ChangeNotifierProvider<ThemeModeProvider>.value(
          value: themeModeProvider,
        ),

        ChangeNotifierProvider<LocaleProvider>.value(value: localeProvider),

        // ========================================================
        // CONNECTIVITY
        // ========================================================
        ChangeNotifierProvider<ConnectivityController>.value(
          value: connectivity,
        ),

        ChangeNotifierProvider<ConnectionExperienceController>.value(
          value: connectionExperience,
        ),

        ChangeNotifierProvider<StartupOrchestrator>.value(
          value: startupOrchestrator,
        ),
      ],

      // ==========================================================
      // APP
      // ==========================================================
      child: ValueListenableBuilder<double?>(
        valueListenable: statusBarTopDp,
        builder: (context, statusTop, _) => Consumer2<ThemeModeProvider, LocaleProvider>(
          builder: (context, appearance, language, _) {
            return MaterialApp.router(
              themeAnimationCurve: FarmMotion.enter,
              themeAnimationDuration: FarmMotion.duration(context),
              debugShowCheckedModeBanner: false,
              title: 'FarmMate AI',
              theme: FarmMateTheme.light,
              darkTheme: FarmMateTheme.dark,
              themeMode: appearance.mode,
              locale: language.locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              scaffoldMessengerKey: scaffoldMessengerKey,
              routerConfig: router,
              builder: (context, child) {
                // Resolve from the app's ThemeMode, not the enclosing theme:
                // MaterialApp's own theme is not visible in its builder yet.
                final brightness = switch (appearance.mode) {
                  ThemeMode.system => MediaQuery.platformBrightnessOf(context),
                  ThemeMode.dark => Brightness.dark,
                  ThemeMode.light => Brightness.light,
                };
                 // Use the larger of the status bar and cutout, without adding
                 // them together. Preserve Flutter's lateral insets in landscape.
                var query = MediaQuery.of(context);
                if (statusTop != null &&
                    query.orientation == Orientation.portrait &&
                    query.padding.top > statusTop) {
                  query = query.copyWith(
                    padding: query.padding.copyWith(top: statusTop),
                    viewPadding: query.viewPadding.copyWith(top: statusTop),
                  );
                }
                return MediaQuery(
                  data: query,
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: FarmMateTheme.systemBars(brightness),
                    child: StartupPermissionGate(
                      ready: permissionsReady,
                      welcomeReady: welcomeReady,
                      child: ConnectivityGate(
                        orchestrator: startupOrchestrator,
                        onReconnected: () {
                          unawaited(taskProvider.onConnectivityRestored());
                          unawaited(notificationProvider.refreshBadge());
                          // Existing throttle decides whether weather actually refreshes.
                          unawaited(
                            weatherCarouselProvider.refreshActiveIfDue(),
                          );
                          if (dashboardProvider.hasDashboard) {
                            unawaited(dashboardProvider.refreshDashboard());
                          }
                          if (farmProvider.hasLoaded) {
                            unawaited(farmProvider.refreshFarms());
                          }
                          if (cropProvider.hasLoaded) {
                            unawaited(cropProvider.refreshCrops());
                          }
                        },
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _GoRouterNotificationNavigator implements NotificationRouteNavigator {
  _GoRouterNotificationNavigator(this._router);

  final GoRouter _router;

  @override
  void go(String location) => _router.go(location);
}
