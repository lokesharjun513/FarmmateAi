import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../../crops/data/models/crop_season_model.dart';
import '../../../crops/providers/crop_provider.dart';
import '../../../crops/providers/crop_recommendation_provider.dart';
import '../../../crops/presentation/screens/add_crop_screen.dart';
import '../../../crops/presentation/screens/crop_detail_screen.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/presentation/widgets/farm_delete_flow.dart';
import '../../../farm/providers/farm_provider.dart';
import '../../../notifications/providers/notification_provider.dart';
import '../../../tasks/data/models/task_models.dart';
import '../../../tasks/presentation/screens/farm_tasks_screen.dart';
import '../../../tasks/providers/task_provider.dart';
import '../../../weather/data/models/weather_model.dart';
import '../../../weather/providers/weather_carousel_provider.dart';
import '../../data/models/dashboard_model.dart';
import '../../providers/dashboard_provider.dart';
import 'dashboard_atmosphere.dart';
import 'liquid_ask_ai_card.dart';
import 'liquid_crop_overview.dart';
import 'liquid_farms_section.dart';
import 'liquid_header.dart';
import 'liquid_quick_actions.dart';
import 'liquid_sync_footer.dart';
import 'liquid_tasks_section.dart';
import 'liquid_view_models.dart';
import 'liquid_weather_card.dart';

/// Liquid Glass Home dashboard.
///
/// All visible values are mapped from the existing providers; this widget
/// owns only presentation state (timers, selected weather context) and never
/// duplicates farm/crop/task/weather sources of truth.
class LiquidDashboardScreen extends StatefulWidget {
  const LiquidDashboardScreen({
    super.key,
    this.onOpenProfile,
    this.onOpenNotifications,
    this.onFarmCreated,
    this.onOpenFarms,
    this.onOpenTasks,
  });

  final VoidCallback? onOpenProfile;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onFarmCreated;
  final VoidCallback? onOpenFarms;
  final VoidCallback? onOpenTasks;

  @override
  State<LiquidDashboardScreen> createState() => _LiquidDashboardScreenState();
}

class _LiquidDashboardScreenState extends State<LiquidDashboardScreen>
    with WidgetsBindingObserver {
  static const Duration _pollInterval = Duration(seconds: 60);
  static const Duration _weatherInterval = Duration(minutes: 10);

  Timer? _pollTimer;
  Timer? _weatherTimer;
  final _minute = ValueNotifier<DateTime>(DateTime.now());

  bool _foreground = true;
  final _weatherKey = GlobalKey();
  bool _tickerEnabled = true;
  bool _greetingLocationRequested = false;
  String? _weatherLocationsSignature;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bootstrap();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // IndexedStack children are wrapped in TickerMode by the shell, so
    // polling stops when the Home tab is not visible.
    final enabled =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);

    if (enabled != _tickerEnabled) {
      _tickerEnabled = enabled;
      _syncTimers();
      if (enabled && _foreground) _onVisible();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    _syncTimers();
    if (!wasForeground && _foreground && _tickerEnabled) {
      _onVisible();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _weatherTimer?.cancel();
    _minute.dispose();
    super.dispose();
  }

  // ============================================================
  // REFRESH POLICY
  // ============================================================

  Future<void> _bootstrap() async {
    final tasks = context.read<TaskProvider>();
    final notifications = context.read<NotificationProvider>();

    if (tasks.overview == null) {
      unawaited(tasks.loadOverview());
    }

    if (notifications.notifications.isEmpty) {
      unawaited(notifications.refreshBadge());
    }

    _syncTimers();
  }

  void _onVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_foreground || !_tickerEnabled) return;
      _minute.value = DateTime.now();
      _refreshChangedSchedule();
      unawaited(_refreshWeather());
      unawaited(_resolveDeviceForGreeting());
    });
  }

  void _refreshChangedSchedule() {
    if (!mounted || !_foreground || !_tickerEnabled) return;
    final provider = context.read<DashboardProvider>();
    if (!provider.needsRefresh) return;
    final fix = context.read<WeatherCarouselProvider>().deviceLocation;
    unawaited(
      provider.loadDashboard(
        latitude: fix?.latitude,
        longitude: fix?.longitude,
      ),
    );
  }

  /// Resolves device GPS once through the carousel provider and reuses its
  /// coordinates for the greeting timezone - one location resolution, not two.
  Future<void> _resolveDeviceForGreeting() async {
    final carousel = context.read<WeatherCarouselProvider>();
    final dashboard = context.read<DashboardProvider>();
    if (_greetingLocationRequested ||
        dashboard.greetingTimezone != null ||
        !dashboard.hasDashboard ||
        dashboard.isLoading) {
      return;
    }
    final resolved = await carousel.resolveDeviceLocation(prompt: false);

    if (!mounted ||
        !_foreground ||
        !_tickerEnabled ||
        _greetingLocationRequested) {
      return;
    }

    if (resolved == null) return;

    _greetingLocationRequested = true;

    if (dashboard.greetingTimezone != null || dashboard.isLoading) return;
    await dashboard.refreshDashboard(
      latitude: resolved.latitude,
      longitude: resolved.longitude,
    );
  }

  void _syncTimers() {
    final shouldRun = _foreground && _tickerEnabled && mounted;

    if (!shouldRun) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _weatherTimer?.cancel();
      _weatherTimer = null;
      return;
    }

    _pollTimer ??= Timer.periodic(_pollInterval, (_) {
      _minute.value = DateTime.now();
      unawaited(_pollFreshness());
    });
    _weatherTimer ??= Timer.periodic(
      _weatherInterval,
      (_) => _refreshWeather(timerTick: true),
    );
  }

  /// 60-second foreground polling of farms, crops, tasks and notifications.
  /// Weather is deliberately excluded (10-minute policy above).
  Future<void> _pollFreshness() async {
    if (!mounted) return;

    final farms = context.read<FarmProvider>();
    final crops = context.read<CropProvider>();
    final tasks = context.read<TaskProvider>();
    final notifications = context.read<NotificationProvider>();

    try {
      await Future.wait([
        farms.refreshFarms(),
        crops.refreshCrops(),
        tasks.loadOverview(forceRefresh: true),
        notifications.refreshBadge(),
      ]);
    } catch (_) {
      // Each provider keeps its previous data on failure.
    }
  }

  Future<void> _refreshWeather({bool timerTick = false}) async {
    if (!mounted || !_foreground || !_tickerEnabled) return;
    final box = _weatherKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    if (top + box.size.height <= 0 ||
        top >= MediaQuery.sizeOf(context).height) {
      return;
    }
    final carousel = context.read<WeatherCarouselProvider>();

    try {
      await carousel.refreshActiveIfDue(timerTick: timerTick);
    } catch (_) {
      // Cached weather stays visible.
    }
  }

  Future<void> _refreshAll() async {
    if (!mounted) return;

    final dashboard = context.read<DashboardProvider>();
    final farms = context.read<FarmProvider>();
    final crops = context.read<CropProvider>();
    final tasks = context.read<TaskProvider>();
    final notifications = context.read<NotificationProvider>();
    final carousel = context.read<WeatherCarouselProvider>();

    final location = carousel.deviceLocation;

    await Future.wait([
      dashboard.refreshDashboard(
        latitude: location?.latitude,
        longitude: location?.longitude,
      ),
      farms.refreshFarms(),
      crops.refreshCrops(),
      tasks.loadOverview(forceRefresh: true),
      notifications.load(forceRefresh: true),
      carousel.refreshVisible(force: true),
    ]);
  }

  // ============================================================
  // NAVIGATION / ACTIONS (preserved from the previous HomeTab)
  // ============================================================

  Future<void> _openAddFarm() async {
    final isFirstFarm = context.read<FarmProvider>().farms.isEmpty;

    final created = await context.push<bool>(
      '/add-farm',
      extra: {'isPrimary': isFirstFarm},
    );

    if (!mounted || created != true) return;

    await Future.wait([
      context.read<DashboardProvider>().refreshDashboard(),
      context.read<FarmProvider>().refreshFarms(),
    ]);

    if (!mounted) return;

    widget.onFarmCreated?.call();

    final l10n = context.l10n;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.read<DashboardProvider>().hasError
              ? l10n.t('farmAddedButRefreshFailed')
              : l10n.t('farmAdded'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openAddCrop() async {
    final provider = context.read<CropProvider>();

    if (provider.farms.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.t('homeAddFarmBeforeCrop'))),
        );
      return;
    }

    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MultiProvider(
          providers: [
            ChangeNotifierProvider<CropProvider>.value(value: provider),
            ChangeNotifierProvider<CropRecommendationProvider>(
              create: (_) => CropRecommendationProvider(),
            ),
          ],
          child: const AddCropScreen(),
        ),
      ),
    );

    if (!mounted) return;

    await provider.refreshCrops();
  }

  void _openAskFarmMate() {
    context.push('/ask-fm');
  }

  void _openActivities() {
    if (widget.onOpenTasks != null) {
      widget.onOpenTasks!();
      return;
    }

    final farms = context.read<FarmProvider>().farms;

    if (farms.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.t('addFarmToManageActivities'))),
        );
      return;
    }

    final primary = farms.where((farm) => farm.isPrimary).firstOrNull;

    context.push('/farm/${(primary ?? farms.first).id}');
  }

  void _openTask(TaskTileView task) {
    final farmId = task.farmId;

    if (farmId == null || farmId.isEmpty) {
      _openActivities();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            FarmTasksScreen(farmId: farmId, farmName: task.farmName),
      ),
    );
  }

  /// Syncs the carousel card list with the current farms: primary farm
  /// first, current location second, remaining farms in stable order.
  void _scheduleWeatherLocationsSync(List<FarmModel> farms) {
    final signature = farms
        .map(
          (farm) =>
              '${farm.id}|${farm.latitude}|${farm.longitude}|'
              '${farm.farmName}|${farm.isPrimary}|${farm.locationLabel}',
        )
        .join(';');
    if (signature == _weatherLocationsSignature) return;
    _weatherLocationsSignature = signature;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentFarms = context.read<FarmProvider>().farms;
      final carousel = context.read<WeatherCarouselProvider>();
      carousel.setLocations(
        deviceCard: const [
          WeatherCarouselLocation(
            key: 'device',
            label: WeatherCarouselProvider.deviceLocationFallbackLabel,
            isDeviceLocation: true,
          ),
        ],
        farmCards: [
          for (final farm in currentFarms)
            WeatherCarouselLocation(
              key: farm.id,
              latitude: farm.latitude,
              longitude: farm.longitude,
              label: farm.locationLabel,
              isPrimary: farm.isPrimary,
              farmName: farm.farmName,
            ),
        ],
      );
    });
  }

  void _openWeatherDetails(int index) {
    final carousel = context.read<WeatherCarouselProvider>();
    final locations = carousel.locations;
    if (index < 0 || index >= locations.length) return;

    final loc = locations[index];
    final weather = carousel.cardData(index).weather;
    final latitude = loc.latitude ?? weather?.latitude;
    final longitude = loc.longitude ?? weather?.longitude;
    final farmName = loc.isDeviceLocation ? null : loc.farmName;
    final label = loc.isDeviceLocation
        ? (weather?.location.trim().isNotEmpty == true
              ? weather!.location
              : loc.label)
        : (weather?.location.trim().isNotEmpty == true
              ? weather!.location
              : (farmName ?? loc.label));

    if (latitude == null || longitude == null) {
      if (loc.isDeviceLocation) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.l10n.t('lwGpsDeniedTitle'))),
          );
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.t('lwMissingCoordinatesTitle')),
            ),
          );
      }
      return;
    }

    context.push(
      '/weather',
      extra: {
        'latitude': latitude,
        'longitude': longitude,
        'label': label,
        'source': loc.isDeviceLocation ? 'device' : 'farm',
        'farmName': farmName,
        'onWeatherUpdated': (dynamic updated) {
          if (updated is CurrentWeatherModel) {
            carousel.updateCache(
              latitude: latitude,
              longitude: longitude,
              weather: updated,
            );
          }
        },
      },
    );
  }

  Future<void> _openLocationSettings(bool serviceDisabled) async {
    try {
      if (serviceDisabled) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {
      // Opening system settings is best-effort.
    }
  }

  Future<void> _openCropDetails(CropSeasonModel crop) async {
    final provider = context.read<CropProvider>();

    final group = provider.groups
        .where((g) => g.crops.any((c) => c.id == crop.id))
        .firstOrNull;

    if (group == null) return;

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          value: provider,
          child: CropDetailScreen(farm: group.farm, crop: crop),
        ),
      ),
    );

    if (!mounted) return;

    await provider.refreshCrops();
  }

  // ============================================================
  // VIEW-MODEL MAPPING
  // ============================================================

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return 'F';

    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();

    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  DateTime? _farmLocalToday(String? timezoneId) {
    if (timezoneId == null || timezoneId.trim().isEmpty) return null;

    try {
      final now = tz.TZDateTime.now(tz.getLocation(timezoneId));

      return DateTime(now.year, now.month, now.day);
    } catch (_) {
      return null;
    }
  }

  DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  List<FarmCardView> _farmCards(
    FarmProvider farms,
    CropProvider crops,
    TaskProvider tasks,
    DashboardStats stats,
  ) {
    final counts = <String, int>{};
    for (final group in crops.groups) {
      counts.update(
        group.farm.id,
        (n) => n + group.crops.length,
        ifAbsent: () => group.crops.length,
      );
    }
    final summaries = <String, FarmTaskSummaryModel>{
      for (final farm
          in tasks.overview?.farms ?? const <FarmTaskSummaryModel>[])
        farm.farmId: farm,
    };

    return [
      for (final farm in farms.farms)
        FarmCardView(
          id: farm.id,
          name: farm.farmName,
          location: [
            farm.village,
            farm.district,
          ].where((value) => value.trim().isNotEmpty).join(', '),
          isPrimary: farm.isPrimary,
          landLabel: _landLabel(farm),
          cropCount: counts[farm.id] ?? 0,
          taskCount: farm.isPrimary
              ? stats.pendingTasks
              : (summaries[farm.id]?.progress.total ?? 0),
          progressPercentage: summaries[farm.id]?.progress.percentage,
        ),
    ];
  }

  String _landLabel(FarmModel farm) {
    final area = farm.landArea <= 0 ? '0' : formatAreaNumber(farm.landArea);
    final unit = farm.landUnit.trim();
    final unitLabel = switch (unit.toLowerCase()) {
      'acres' => context.l10n.t('farmAcres'),
      'hectares' => context.l10n.t('farmHectares'),
      _ => unit,
    };

    return '$area $unitLabel';
  }

  String _statusLabel(CropSeasonStatus status) {
    return switch (status) {
      CropSeasonStatus.planned => context.l10n.t('statusPlanned'),
      CropSeasonStatus.active => context.l10n.t('statusActive'),
      CropSeasonStatus.harvested => context.l10n.t('statusHarvested'),
      CropSeasonStatus.cancelled => context.l10n.t('statusCancelled'),
    };
  }

  String _seasonLabel(FarmingSeason season) {
    return switch (season) {
      FarmingSeason.kharif => context.l10n.t('seasonKharif'),
      FarmingSeason.rabi => context.l10n.t('seasonRabi'),
      FarmingSeason.zaid => context.l10n.t('seasonZaid'),
    };
  }

  List<CropCardView> _cropCards(
    CropProvider crops,
    TaskProvider tasks,
    ActiveCrop? activeCrop,
  ) {
    final summaries = <String, CropTaskSummaryModel>{
      for (final farm
          in tasks.overview?.farms ?? const <FarmTaskSummaryModel>[])
        for (final crop in farm.crops) crop.cropSeasonId: crop,
    };

    final result = <CropCardView>[];

    for (final group in crops.groups) {
      final today = _farmLocalToday(group.farm.timezone);

      for (final crop in group.crops) {
        if (crop.status == CropSeasonStatus.harvested ||
            crop.status == CropSeasonStatus.cancelled) {
          continue;
        }

        final summary = summaries[crop.id];

        result.add(
          CropCardView(
            id: crop.id,
            name: crop.cropName,
            variety: crop.cropVariety,
            stage: summary?.stageName ?? _statusLabel(crop.status),
            seasonLabel: '${_seasonLabel(crop.season)} ${crop.year}',
            daysSinceSowing: today
                ?.difference(_dateOnly(crop.sowingDate))
                .inDays,
            progressPercentage: summary?.progress.percentage,
          ),
        );

        if (result.length >= 6) return result;
      }
    }

    if (result.isEmpty && activeCrop != null) {
      result.add(
        CropCardView(
          id: activeCrop.id,
          name: activeCrop.cropName,
          variety: activeCrop.cropVariety,
          stage: activeCrop.stage,
          seasonLabel: activeCrop.hasSeason ? activeCrop.season : null,
          daysSinceSowing: activeCrop.hasAge ? activeCrop.cropAgeDays : null,
          // The backend value here is biological/schedule-age progress,
          // not activity completion, so it is not shown as plan progress.
          progressPercentage: null,
        ),
      );
    }

    return result;
  }

  List<TaskTileView> _taskTiles(DashboardModel dashboard) {
    return [
      for (final activity in dashboard.activities.take(3))
        TaskTileView(
          id: activity.id,
          title: activity.title,
          farmName: activity.farmName ?? '',
          farmId: activity.farmId,
          status: activity.status,
          timeLabel: null,
        ),
    ];
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final colors = context.colors;
    final l10n = context.l10n;

    final dashboardProvider = context.read<DashboardProvider>();
    context.select(
      (DashboardProvider p) =>
          (p.dashboard, p.isInitialLoading, p.errorMessage, p.lastUpdated),
    );
    if (context.select((DashboardProvider p) => p.needsRefresh)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _refreshChangedSchedule(),
      );
    }
    final dashboard = dashboardProvider.dashboard;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: tokens.isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: tokens.background,
        child: Stack(
          children: [
            const Positioned.fill(child: DashboardAtmosphere()),
            Positioned.fill(
              child: RefreshIndicator(
                color: tokens.paddy,
                backgroundColor: tokens.glassFill,
                onRefresh: _refreshAll,
                // These glass surfaces occupy disjoint layout slots. Share the
                // backdrop input; floating navigation remains a separate layer.
                child: BackdropGroup(
                  child: _buildScroll(
                    context,
                    dashboardProvider,
                    dashboard,
                    tokens,
                    colors,
                    l10n,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScroll(
    BuildContext context,
    DashboardProvider dashboardProvider,
    DashboardModel? dashboard,
    DashboardTokens tokens,
    FarmMateColors colors,
    AppLocalizations l10n,
  ) {
    final carousel = context.read<WeatherCarouselProvider>();

    final bottomPadding = 70 + 26 + MediaQuery.paddingOf(context).bottom + 40;

    if (dashboardProvider.isInitialLoading) {
      return _sliverList(bottomPadding, [
        const _HeaderSkeleton(),
        const SizedBox(height: 14),
        Text(
          l10n.t('preparingDashboard'),
          style: TextStyle(
            color: tokens.ink,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          l10n.t('loadingFarmInfo'),
          style: TextStyle(color: tokens.inkSecondary, fontSize: 12),
        ),
        const SizedBox(height: 18),
        GlassSkeleton(height: 220, tokens: tokens),
        const SizedBox(height: 16),
        GlassSkeleton(height: 92, tokens: tokens),
        const SizedBox(height: 16),
        GlassSkeleton(height: 160, tokens: tokens),
      ]);
    }

    if (dashboardProvider.hasError && dashboard == null) {
      return _sliverList(bottomPadding, [
        const _HeaderSkeleton(),
        const SizedBox(height: DashboardMetrics.sectionGap),
        _GlassMessageCard(
          icon: Icons.cloud_off_rounded,
          iconColor: colors.critical,
          title: l10n.t('dashboardUnavailable'),
          message:
              dashboardProvider.errorMessage ?? l10n.t('somethingWentWrong'),
          actionLabel: l10n.t('tryAgain'),
          actionKey: const Key('home_dashboard_retry_button'),
          onAction: dashboardProvider.isLoading
              ? null
              : () => dashboardProvider.refreshDashboard(),
        ),
      ]);
    }

    if (dashboard == null) {
      return _sliverList(bottomPadding, [
        const _HeaderSkeleton(),
        const SizedBox(height: DashboardMetrics.sectionGap),
        _GlassMessageCard(
          icon: Icons.agriculture_rounded,
          iconColor: colors.primaryAction,
          title: l10n.t('welcomeToFarmMate'),
          message: l10n.t('loadDashboardHint'),
          actionLabel: l10n.t('loadDashboard'),
          actionKey: const Key('home_dashboard_load_button'),
          onAction: dashboardProvider.isLoading
              ? null
              : () => dashboardProvider.refreshDashboard(),
        ),
      ]);
    }

    final name = dashboard.farmer.fullName;

    final greetingTimezone = dashboardProvider.greetingTimezone;
    if (greetingTimezone == null && !_greetingLocationRequested) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _foreground && _tickerEnabled) {
          unawaited(_resolveDeviceForGreeting());
        }
      });
    }

    final dateLabel = greetingTimezone == null
        ? null
        : '${farmLocalToday(greetingTimezone)?.formatLong() ?? ""}'
              '${dashboardProvider.isUsingLastKnownGpsTimezone ? " · ${l10n.t('lastKnown')}" : ""}';

    final taskTiles = _taskTiles(dashboard);

    final landSummary = dashboard.landTotals.isEmpty
        ? ''
        : dashboard.landTotals.map((total) => total.label).join(' + ');

    return _sliverList(
      bottomPadding,
      [
        Builder(
          builder: (context) => LiquidHeader(
            farmerName: name,
            initials: _initials(name),
            unreadCount: context.select<NotificationProvider, int>(
              (p) => p.unreadCount,
            ),
            onProfile: () => widget.onOpenProfile?.call(),
            onNotifications: () => widget.onOpenNotifications?.call(),
          ),
        ),
        if (dashboardProvider.hasError) ...[
          const SizedBox(height: 12),
          _StaleBanner(onRetry: _refreshAll),
        ],
        const SizedBox(height: 18),
        LiquidGreeting(name: name, dateLabel: dateLabel),
        const SizedBox(height: 22),
        KeyedSubtree(
          key: const Key('home_weather_carousel'),
          child: Builder(
            builder: (context) {
              _scheduleWeatherLocationsSync(
                context.select((FarmProvider p) => p.farms),
              );
              return LiquidWeatherCarousel(
                key: _weatherKey,
                clock: _minute,
                provider: carousel,
                onRefreshCard: (index) {
                  carousel.refreshCard(index);
                },
                onRetryCard: (index) {
                  carousel.retry(index);
                },
                onOpenDetails: _openWeatherDetails,
                onOpenLocationSettings: _openLocationSettings,
              );
            },
          ),
        ),
        const SizedBox(height: DashboardMetrics.sectionGap),
        LiquidQuickActions(
          onAddCrop: _openAddCrop,
          onAddFarm: _openAddFarm,
          onTasks: _openActivities,
          onAskAi: _openAskFarmMate,
        ),
        const SizedBox(height: DashboardMetrics.sectionGap),
      ],
      farmsSliver: Builder(
        builder: (context) {
          final farms = context.watch<FarmProvider>();
          context.select((CropProvider p) => p.groups);
          context.select((TaskProvider p) => p.overview);
          return LiquidFarmsSection(
            asSliver: true,
            farms: _farmCards(
              farms,
              context.read<CropProvider>(),
              context.read<TaskProvider>(),
              dashboard.stats,
            ),
            landSummary: landSummary,
            isLoading: farms.isLoading && farms.farms.isEmpty,
            onViewAll: () => widget.onOpenFarms?.call(),
            onAddFarm: _openAddFarm,
            onFarmTap: (id) => context.push('/farm/$id'),
            onEditFarm: (id) => context.push('/farm/$id/edit'),
            onDeleteFarm: (id) {
              final farm = farms.farms
                  .where((item) => item.id == id)
                  .firstOrNull;

              if (farm != null) {
                confirmDeleteFarm(context, farm);
              }
            },
            onSetPrimary: (id) {
              farms.setPrimary(id);
            },
          );
        },
      ),
      belowFarms: [
        const SizedBox(height: DashboardMetrics.sectionGap),
        Builder(
          builder: (context) {
            context.select((CropProvider p) => p.groups);
            context.select((TaskProvider p) => p.overview);
            final crops = context.read<CropProvider>();
            return LiquidCropOverview(
              crops: _cropCards(
                crops,
                context.read<TaskProvider>(),
                dashboard.activeCrop,
              ),
              isRefreshing: false,
              hasError: dashboardProvider.hasError,
              onRetry: () => dashboardProvider.refreshDashboard(),
              onAddCrop: _openAddCrop,
              onViewAdvice: _openAskFarmMate,
              onCropTap: (id) {
                final crop = crops.groups
                    .expand((group) => group.crops)
                    .where((item) => item.id == id)
                    .firstOrNull;

                if (crop != null) {
                  _openCropDetails(crop);
                }
              },
            );
          },
        ),
        const SizedBox(height: 14),
        Builder(
          builder: (context) => _AdvisorStrip(
            advisor: dashboard.advisor,
            isRefreshing: context.select(
              (DashboardProvider p) => p.isRefreshing,
            ),
            onRetry: () => dashboardProvider.refreshDashboard(),
          ),
        ),
        const SizedBox(height: DashboardMetrics.sectionGap),
        Builder(
          builder: (context) => LiquidTasksSection(
            tasks: taskTiles,
            todayCount: dashboard.stats.todayTasks,
            completedCount: dashboard.stats.todayCompletedTasks,
            onViewAll: _openActivities,
            onTaskTap: _openTask,
            hasLoaded: true,
            hasError: dashboardProvider.hasError,
            isOffline: context.select((TaskProvider p) => p.isOffline),
            onRetry: () => dashboardProvider.refreshDashboard(),
          ),
        ),
        const SizedBox(height: DashboardMetrics.sectionGap),
        LiquidAskAiCard(onTap: _openAskFarmMate),
        const SizedBox(height: 22),
        Builder(
          builder: (context) => LiquidSyncFooter(
            lastUpdated: dashboardProvider.lastUpdated,
            isStale: dashboardProvider.hasError,
            isOffline: context.select((TaskProvider p) => p.isOffline),
            onRetry: _refreshAll,
          ),
        ),
      ],
    );
  }

  Widget _sliverList(
    double bottomPadding,
    List<Widget> children, {
    Widget? farmsSliver,
    List<Widget> belowFarms = const [],
  }) {
    return CustomScrollView(
      key: const Key('home_dashboard_scroll'),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverList.list(children: children),
              ?farmsSliver,
              if (belowFarms.isNotEmpty) SliverList.list(children: belowFarms),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================
// GLASS SKELETON / MESSAGE
// ============================================================

class GlassSkeleton extends StatelessWidget {
  const GlassSkeleton({super.key, required this.height, required this.tokens});

  final double height;
  final DashboardTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: tokens.glassFill,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: tokens.glassBorder, width: 0.5),
      ),
    );
  }
}

class _HeaderSkeleton extends StatelessWidget {
  const _HeaderSkeleton();

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: tokens.glassFill,
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        const SizedBox(width: 12),
        Container(
          width: 120,
          height: 14,
          decoration: BoxDecoration(
            color: tokens.glassFill,
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      ],
    );
  }
}

class _AdvisorStrip extends StatelessWidget {
  const _AdvisorStrip({
    required this.advisor,
    required this.isRefreshing,
    required this.onRetry,
  });

  final AdvisorDashboard advisor;
  final bool isRefreshing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    final available = advisor.hasRecommendation;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: tokens.glassFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.glassBorder, width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            available ? Icons.auto_awesome_rounded : Icons.info_outline_rounded,
            size: 18,
            color: available ? tokens.paddy : tokens.inkTertiary,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (available)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          advisor.summary,
                          style: TextStyle(
                            color: tokens.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.paddy.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          advisor.priority.isEmpty
                              ? ''
                              : advisor.priority[0] +
                                    advisor.priority.substring(1).toLowerCase(),
                          style: TextStyle(
                            color: tokens.paddy,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  Text(
                    l10n.t('adviceUnavailable'),
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.t('adviceUnavailableSummary'),
                    style: TextStyle(
                      color: tokens.inkSecondary,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!available)
            TextButton(
              key: const Key('home_advisor_retry_button'),
              onPressed: isRefreshing ? null : onRetry,
              child: Text(l10n.t('retryShort')),
            ),
        ],
      ),
    );
  }
}

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: tokens.turmeric.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 17, color: tokens.turmeric),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.t('couldNotRefreshDashboard'),
              style: TextStyle(color: tokens.ink, fontSize: 11.5, height: 1.35),
            ),
          ),
          TextButton(
            key: const Key('home_stale_retry_button'),
            onPressed: () {
              onRetry();
            },
            child: Text(l10n.t('retryShort')),
          ),
        ],
      ),
    );
  }
}

class _GlassMessageCard extends StatelessWidget {
  const _GlassMessageCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.actionKey,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String message;
  final String actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: tokens.glassFill,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: tokens.glassBorder, width: 0.5),
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 30),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.ink,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.inkSecondary,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: actionKey,
            onPressed: onAction,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.paddy,
              foregroundColor: Colors.white,
              minimumSize: const Size(160, 46),
              shape: const StadiumBorder(),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
