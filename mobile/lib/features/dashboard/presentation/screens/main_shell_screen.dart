import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../ask_fm/ask_fm_screen.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../crops/data/crop_repository.dart';
import '../../../crops/presentation/screens/crops_tab.dart';
import '../../../crops/providers/crop_provider.dart';
import '../../../farm/data/farm_repository.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/presentation/screens/farm_tab.dart';
import '../../../farm/providers/farm_provider.dart';
import '../../../farmer/presentation/screens/profile_tab_screen.dart';
import '../../../notifications/presentation/screens/notification_centre_screen.dart';
import '../../../notifications/providers/notification_provider.dart';
import '../../../tasks/presentation/screens/tasks_dashboard_screen.dart';
import '../../../tasks/presentation/screens/activity_details_screen.dart';
import '../../../tasks/presentation/screens/farm_tasks_screen.dart';
import '../../../tasks/providers/task_provider.dart';
import '../../../weather/data/models/weather_repository.dart';
import '../../../weather/location_service.dart';
import '../../../weather/providers/weather_carousel_provider.dart';
import '../../../weather/providers/weather_provider.dart';

import '../../data/repositories/dashboard_repository.dart';
import '../../providers/dashboard_provider.dart';
import '../widgets/dashboard_icons.dart';
import 'home_tab.dart';

/// Primary farm coordinates for weather, if the farm has saved them.
WeatherFarmLocation? _farmWeatherLocation(FarmProvider farmProvider) {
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
}

class MainShellScreen extends StatelessWidget {
  const MainShellScreen({
    super.key,
    this.dashboardRepository,
    this.farmRepository,
    this.cropRepository,
    this.weatherRepository,
    this.locationService,
    this.useExistingProviders = false,
    this.initialTabIndex = 0,
  });

  /// Injectables for tests; production uses the real repositories.
  final DashboardRepository? dashboardRepository;
  final FarmRepository? farmRepository;
  final CropRepository? cropRepository;
  final WeatherRepository? weatherRepository;
  final LocationService? locationService;

  /// When true, session providers are supplied by an ancestor (the app
  /// root). This keeps tab state and pushed farm-detail routes on the
  /// same provider instances. Tests keep the default (false) so the
  /// shell remains self-contained.
  final bool useExistingProviders;

  /// Tab shown on first build (0 home, 1 farms, 2 crops, 3 tasks, 4 AI).
  final int initialTabIndex;

  @override
  Widget build(BuildContext context) {
    final content = _MainShellContent(
      loadProvidersOnOpen: useExistingProviders,
      farmRepository: farmRepository,
      initialTabIndex: initialTabIndex,
    );

    if (useExistingProviders) {
      return MultiProvider(
        providers: [
          Provider<WeatherRepository>.value(
            value: weatherRepository ?? context.read<WeatherRepository>(),
          ),
          Provider<LocationService>.value(
            value: locationService ?? context.read<LocationService>(),
          ),
          ChangeNotifierProvider<WeatherCarouselProvider>.value(
            value: context.read<WeatherCarouselProvider>(),
          ),
        ],
        child: content,
      );
    }

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<DashboardProvider>(
          create: (_) {
            final provider = DashboardProvider(
              repository: dashboardRepository ?? DashboardRepository(),
            );

            provider.loadDashboard();

            return provider;
          },
        ),
        ChangeNotifierProvider<FarmProvider>(
          create: (_) {
            final provider = FarmProvider(repository: farmRepository);

            provider.loadFarms();

            return provider;
          },
        ),
        ChangeNotifierProvider<CropProvider>(
          create: (_) {
            final provider = CropProvider(
              repository: cropRepository,
              farmRepository: farmRepository,
            );

            provider.loadCrops();

            return provider;
          },
        ),
        ChangeNotifierProvider<WeatherProvider>(
          create: (ctx) => WeatherProvider(
            weatherRepository: weatherRepository,
            locationService: locationService,
            farmLocationResolver: () async {
              // Resolve the sibling FarmProvider via the provider's own
              // creation context (which sits below the MultiProvider),
              // NOT the shell widget's context — a lookup from the
              // widget context walks upward and can never see the
              // providers created here.
              return _farmWeatherLocation(ctx.read<FarmProvider>());
            },
          ),
        ),

        // Tasks workspace state (self-contained shell mode / tests).
        // Production supplies one shared instance from the app root.
        ChangeNotifierProvider<TaskProvider>(create: (_) => TaskProvider()),

        ChangeNotifierProvider<NotificationProvider>(
          create: (_) => NotificationProvider(),
        ),

        // Shared instances for the weather carousel (same repository and
        // location service used by the rest of the shell, so test
        // injection and caching behave consistently).
        Provider<WeatherRepository>.value(
          value: weatherRepository ?? WeatherRepository(),
        ),
        Provider<LocationService>.value(
          value: locationService ?? const LocationService(),
        ),
        ChangeNotifierProvider<WeatherCarouselProvider>(
          create: (_) => WeatherCarouselProvider(
            repository: weatherRepository,
            locationService: locationService,
          ),
        ),
      ],
      child: content,
    );
  }
}

// ============================================================
// MAIN SHELL CONTENT
// ============================================================

class _MainShellContent extends StatefulWidget {
  const _MainShellContent({
    this.loadProvidersOnOpen = false,
    this.farmRepository,
    this.initialTabIndex = 0,
  });

  final FarmRepository? farmRepository;

  final bool loadProvidersOnOpen;
  final int initialTabIndex;

  @override
  State<_MainShellContent> createState() => _MainShellContentState();
}

class _MainShellContentState extends State<_MainShellContent>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  final _visited = <int>{0};

  late final List<Widget> _screens;
  TaskProvider? _tasks;
  ({String farmId, String cropId})? _cropTaskDestination;
  int _cropTaskOriginTab = 2;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tasks = context.read<TaskProvider>();
    if (identical(tasks, _tasks)) return;
    _tasks?.removeListener(_handleTaskDestination);
    _tasks = tasks..addListener(_handleTaskDestination);
  }

  void _handleTaskDestination() {
    final destination = _tasks?.cropTaskDestination;
    if (destination == null) return;
    _tasks!.clearCropTaskDestination();
    final shellRoute = ModalRoute.of(context);
    Navigator.of(context).popUntil((route) => route == shellRoute);
    setState(() {
      _cropTaskDestination = destination;
      _cropTaskOriginTab = _currentIndex == 3
          ? _cropTaskOriginTab
          : _currentIndex;
      _visited.add(3);
      _currentIndex = 3;
    });
  }

  void _closeCropTasks() {
    setState(() {
      _cropTaskDestination = null;
      _currentIndex = _cropTaskOriginTab;
      _visited.add(_cropTaskOriginTab);
    });
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTabIndex;
    _visited
      ..clear()
      ..add(_currentIndex);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final tasks = context.read<TaskProvider>();
      final state = WidgetsBinding.instance.lifecycleState;
      tasks.setForeground(state == null || state == AppLifecycleState.resumed);
      final user = context.read<AuthProvider?>()?.user;
      if (user == null) return;
      await tasks.bindAccount(user.id);
      if (mounted && tasks.accountId == user.id) await tasks.loadOverview();
    });

    // The shell's WeatherProvider is injected into HomeTab so the
    // device-location fallback (used when the dashboard has no
    // weather) resolves farms through the shell's provider wiring.
    _screens = [
      HomeTab(
        onOpenProfile: _openProfile,
        onOpenNotifications: _openNotifications,
        onFarmCreated: _refreshFarmList,
        onOpenFarms: () => _selectTab(1),
        onOpenTasks: () => _selectTab(3),
      ),
      FarmTab(
        onFarmCreated: _handleFarmCreated,
        onPrimaryChanged: _handleFarmCreated,
      ),
      const CropsTab(),
      TasksDashboardScreen(onOpenNotifications: _openNotifications),
      AskFMScreen(embedded: true, farmRepository: widget.farmRepository),
    ];

    if (widget.loadProvidersOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        context.read<FarmProvider>().loadFarms();
        context.read<CropProvider>().loadCrops();
        context.read<DashboardProvider>().loadDashboard();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    context.read<TaskProvider>().setForeground(
      state == AppLifecycleState.resumed,
    );
  }

  @override
  void dispose() {
    _tasks?.removeListener(_handleTaskDestination);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _selectTab(int index) {
    if (_currentIndex == index) {
      return;
    }

    HapticFeedback.selectionClick();

    setState(() {
      _visited.add(index);
      _currentIndex = index;
    });
  }

  void _refreshFarmList() {
    // Home already awaited the farm and dashboard refresh after creation.
    context.read<CropProvider>().refreshCrops();
    context.read<WeatherProvider>().reloadForFarmSwitch();
  }

  void _handleFarmCreated(FarmModel farm) {
    context.read<DashboardProvider>().refreshDashboard();
    context.read<CropProvider>().refreshCrops();
    context.read<WeatherProvider>().reloadForFarmSwitch();
  }

  void _openProfile() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ProfileTabScreen()));
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationCentreScreen(
          onOpenActivity: (activityId) async {
            final activity = await context
                .read<TaskProvider>()
                .loadActivityById(activityId);

            if (activity == null || !mounted) return;

            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ActivityDetailsScreen(activity: activity),
              ),
            );
          },
        ),
      ),
    );
  }

  static const List<_NavigationItem> _navigationItems = [
    _NavigationItem(
      id: 'home',
      icon: DashboardIconRole.navHomeOutlined,
      activeIcon: DashboardIconRole.navHomeFilled,
      labelKey: 'navHome',
    ),
    _NavigationItem(
      id: 'farms',
      icon: DashboardIconRole.navFarmsOutlined,
      activeIcon: DashboardIconRole.navFarmsFilled,
      labelKey: 'navFarms',
    ),
    _NavigationItem(
      id: 'crops',
      icon: DashboardIconRole.navCropsOutlined,
      activeIcon: DashboardIconRole.navCropsFilled,
      labelKey: 'navCrops',
    ),
    _NavigationItem(
      id: 'tasks',
      icon: DashboardIconRole.navTasksOutlined,
      activeIcon: DashboardIconRole.navTasksFilled,
      labelKey: 'navTasks',
    ),
    _NavigationItem(
      id: 'ask_ai',
      icon: DashboardIconRole.navAskAiOutlined,
      activeIcon: DashboardIconRole.navAskAiFilled,
      labelKey: 'navAskAi',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }

        // Android back from a secondary tab returns to Home instead of
        // closing the app.
        if (_currentIndex == 3 && _cropTaskDestination != null) {
          _closeCropTasks();
        } else {
          _selectTab(0);
        }
      },
      child: Scaffold(
        backgroundColor: context.colors.systemBackground,
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              // Offstage keeps each visited tab's state alive (scroll
              // positions, form input, providers) while skipping layout and
              // paint for the four hidden tabs. IndexedStack would lay out
              // every tab on each frame, including the 500-activity timeline.
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (var i = 0; i < _screens.length; i++)
                    Offstage(
                      offstage: i != _currentIndex,
                      child: TickerMode(
                        enabled: i == _currentIndex,
                        child: _visited.contains(i)
                            ? i == 3 && _cropTaskDestination != null
                                  ? FarmTasksScreen(
                                      key: ValueKey(_cropTaskDestination),
                                      farmId: _cropTaskDestination!.farmId,
                                      farmName: '',
                                      initialCropId:
                                          _cropTaskDestination!.cropId,
                                      onBack: _closeCropTasks,
                                    )
                                  : _screens[i]
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: _buildBottomNavigationBar(),
      ),
    );
  }

  // ==========================================================
  // BOTTOM NAVIGATION
  // ==========================================================

  Widget _buildBottomNavigationBar() {
    final tokens = context.dash;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        DashboardMetrics.navSideMargin,
        0,
        DashboardMetrics.navSideMargin,
        DashboardMetrics.navBottomOffset,
      ),
      // heightFactor/widthFactor = 1 shrink-wrap the bar to its content.
      // A plain Center here would expand to fill the whole bottom-nav
      // slot, collapsing the Scaffold body to 0 height.
      child: Center(
        heightFactor: 1,
        widthFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: RepaintBoundary(
            child: Container(
              height: DashboardMetrics.navHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(
                  DashboardMetrics.dockRadius,
                ),
                boxShadow: [
                  BoxShadow(
                    color: tokens.contactShadow,
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                  BoxShadow(
                    color: tokens.ambientShadow,
                    blurRadius: 30,
                    spreadRadius: -16,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  DashboardMetrics.dockRadius,
                ),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.glassFill,
                      borderRadius: BorderRadius.circular(
                        DashboardMetrics.dockRadius,
                      ),
                      border: Border.all(color: tokens.glassBorder, width: 0.5),
                    ),
                    child: Row(
                      children: List.generate(_navigationItems.length, (index) {
                        final item = _navigationItems[index];

                        return Expanded(
                          child: _buildNavigationItem(
                            item: item,
                            selected: _currentIndex == index,
                            onTap: () {
                              _selectTab(index);
                            },
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavigationItem({
    required _NavigationItem item,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = context.dash;
    final label = context.l10n.t(item.labelKey);

    final active = tokens.paddy;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: InkWell(
          key: Key('bottom_nav_${item.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: selected
                    ? active.withValues(alpha: tokens.isDark ? 0.22 : 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(
                  DashboardMetrics.pillRadius,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder:
                        (Widget child, Animation<double> animation) {
                          return ScaleTransition(
                            scale: animation,
                            child: FadeTransition(
                              opacity: animation,
                              child: child,
                            ),
                          );
                        },
                    child: DashboardGlyph(
                      selected ? item.activeIcon : item.icon,
                      key: ValueKey(selected),
                      size: 22,
                      color: selected ? active : tokens.inkTertiary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 180),
                    style: TextStyle(
                      color: selected ? active : tokens.inkSecondary,
                      fontSize: 10,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label, maxLines: 1, softWrap: false),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// NAVIGATION MODEL
// ============================================================

class _NavigationItem {
  final String id;
  final DashboardIconRole icon;
  final DashboardIconRole activeIcon;
  final String labelKey;

  const _NavigationItem({
    required this.id,
    required this.icon,
    required this.activeIcon,
    required this.labelKey,
  });
}

// ============================================================
// ASK FM TAB
// ============================================================
