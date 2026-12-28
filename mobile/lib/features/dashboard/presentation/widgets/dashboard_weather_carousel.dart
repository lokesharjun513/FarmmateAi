import 'package:mobile/shared/farm_numbers.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/providers/farm_provider.dart';
import '../../../weather/data/models/weather_model.dart';
import '../../../weather/data/models/weather_repository.dart';
import '../../../weather/location_service.dart';
import '../../../weather/providers/weather_carousel_provider.dart';
import '../../../weather/weather_detail_context.dart';
import '../../../weather/widgets/weather_widgets.dart';
import 'dashboard_icons.dart';

/// Automatic weather carousel.
///
/// Shows a device-location (GPS) card plus one card for each farm with
/// saved coordinates (primary first). Each card loads its own weather
/// through [WeatherCarouselProvider] (coordinate-keyed cache + dedup +
/// stale guard). Auto-scrolls every 5s, pauses while the user drags and
/// resumes after 8s of inactivity, respects reduced-motion, and stops
/// when the app is backgrounded.
///
/// State is public via [DashboardWeatherCarouselState] so the dashboard
/// can reuse the resolved GPS fix on refresh (`deviceCard`) and reload
/// every card (`loadAll`).
class DashboardWeatherCarousel extends StatefulWidget {
  const DashboardWeatherCarousel({super.key});

  @override
  State<DashboardWeatherCarousel> createState() =>
      DashboardWeatherCarouselState();
}

class DashboardWeatherCarouselState extends State<DashboardWeatherCarousel>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  late final WeatherCarouselProvider _provider;
  late final PageController _pageController;

  late final LocationService _locationService;
  bool _deviceResolved = false;
  bool _hasDeviceCard = false;
  WeatherCarouselLocation? _deviceCard;

  Timer? _autoScrollTimer;
  Timer? _resumeTimer;
  bool _userInteracting = false;
  bool _lifecyclePaused = false;
  int _lastFarmHash = -1;

  static const Duration _autoScrollInterval = Duration(seconds: 5);
  static const Duration _scrollTransition = Duration(milliseconds: 500);
  static const Duration _resumeAfterInteraction = Duration(seconds: 8);
  static const int _initialPageMultiple = 5000;

  /// Content-driven carousel height. A representative card is laid out
  /// offstage (unconstrained height) and measured after the frame; the
  /// PageView then sizes itself to the real content height, so it grows
  /// with text scale and never clips.
  ///
  /// The bootstrap value is set on the first build from the current text
  /// scale so the very first frame can never overflow before the
  /// offstage measure tightens it (skeleton ≈ 225dp, worst-case content
  /// ≈ 256dp at 1.0x).
  double _carouselHeight = 0;
  final GlobalKey _measureKey = GlobalKey();

  /// The resolved GPS device card (when location permission is granted).
  /// The dashboard reuses its coordinates when refreshing the backend.
  WeatherCarouselLocation? get deviceCard => _deviceCard;

  /// Keep the carousel mounted when scrolled out of the lazy sliver's
  /// viewport so it never re-resolves GPS/reloads weather on scroll-back.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _locationService = context.mounted
        ? context.read<LocationService>()
        : const LocationService();
    _provider = WeatherCarouselProvider(
      repository: context.mounted ? context.read<WeatherRepository>() : null,
    );
    _pageController = PageController(viewportFraction: 0.88);
    WidgetsBinding.instance.addObserver(this);
    _resolveDeviceLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoScrollTimer?.cancel();
    _resumeTimer?.cancel();
    _pageController.dispose();
    _provider.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached;
    if (paused == _lifecyclePaused) {
      return;
    }
    _lifecyclePaused = paused;
    if (paused) {
      _autoScrollTimer?.cancel();
    } else {
      _startAutoScroll();
    }
  }

  // ------------------------------------------------------------
  // Device location (GPS) — denial must never affect farm cards.
  // ------------------------------------------------------------

  Future<void> _resolveDeviceLocation() async {
    if (_deviceResolved) {
      return;
    }
    _deviceResolved = true;

    LocationData? loc;
    try {
      loc = await _locationService.getCurrentLocation();
    } catch (_) {
      loc = null; // GPS disabled — omit the device card.
    }

    if (!mounted) {
      return;
    }

    if (loc != null) {
      _deviceCard = WeatherCarouselLocation(
        key: 'device',
        latitude: loc.latitude,
        longitude: loc.longitude,
        label: _deviceLabel(loc),
        isDeviceLocation: true,
      );
      _hasDeviceCard = true;
    }

    _syncLocations(context.read<FarmProvider>().farms);
  }

  String _deviceLabel(LocationData loc) {
    final village = loc.village?.trim();
    if (village != null && village.isNotEmpty) return village;
    final mandal = loc.mandal?.trim();
    if (mandal != null && mandal.isNotEmpty) return mandal;
    final name = loc.locationName.trim();
    if (name.isNotEmpty && name != 'Current Location') return name;
    return context.l10n.t('currentLocation');
  }

  static String _villageName(String label) {
    final trimmed = label.trim();
    final commaIdx = trimmed.indexOf(',');
    if (commaIdx > 0) {
      return trimmed.substring(0, commaIdx).trim();
    }
    return trimmed;
  }

  // ------------------------------------------------------------
  // Location list sync (farm edits/deletes/GPS resolve).
  // ------------------------------------------------------------

  void _syncLocations(List<FarmModel> farms) {
    final hash = Object.hashAll([
      if (_hasDeviceCard && _deviceCard != null)
        Object.hash('device', _deviceCard!.latitude, _deviceCard!.longitude),
      for (final f in farms)
        Object.hash(f.id, f.isPrimary, f.latitude, f.longitude),
    ]);
    if (hash == _lastFarmHash) {
      return;
    }
    _lastFarmHash = hash;

    final farmCards = <WeatherCarouselLocation>[
      for (final f in farms)
        if (f.latitude != null && f.longitude != null)
          WeatherCarouselLocation(
            key: f.id,
            latitude: f.latitude!,
            longitude: f.longitude!,
            label: f.locationLabel.trim().isEmpty
                ? f.farmName
                : f.locationLabel,
            isPrimary: f.isPrimary,
            farmName: f.farmName,
          ),
    ]..sort((a, b) => (b.isPrimary ? 1 : 0) - (a.isPrimary ? 1 : 0));

    _provider.setLocations(
      deviceCard: _hasDeviceCard && _deviceCard != null
          ? [_deviceCard!]
          : const [],
      farmCards: farmCards,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) {
        return;
      }

      final initialPage = _clampedInitialPage(_provider.locations.length);
      _pageController.jumpToPage(initialPage);
    });

    _startAutoScroll();
  }

  /// Public: reloads every card (used by pull-to-refresh).
  Future<void> loadAll() => _provider.load();

  // ------------------------------------------------------------
  // Auto-scroll control
  // ------------------------------------------------------------

  bool get _motionReduced => MediaQuery.disableAnimationsOf(context);

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    if (_motionReduced || _lifecyclePaused) {
      return;
    }
    if (_provider.locations.length < 2) {
      return;
    }
    // Don't auto-scroll if only one page is actually rendered
    if (_pageController.hasClients &&
        _pageController.position.maxScrollExtent == 0) {
      return;
    }

    _autoScrollTimer = Timer.periodic(_autoScrollInterval, (_) {
      if (!mounted || _userInteracting || _lifecyclePaused) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      if (!_pageController.hasClients) {
        return;
      }
      final next = _pageController.page!.round() + 1;
      _pageController.animateToPage(
        next,
        duration: _scrollTransition,
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _setUserInteracting(bool value) {
    if (_userInteracting == value) {
      return;
    }
    _userInteracting = value;
    if (value) {
      _resumeTimer?.cancel();
      _autoScrollTimer?.cancel();
    } else {
      _startAutoScroll();
    }
  }

  void _scheduleResume() {
    _resumeTimer?.cancel();
    _resumeTimer = Timer(_resumeAfterInteraction, () {
      if (mounted) {
        _setUserInteracting(false);
      }
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _setUserInteracting(true);
    } else if (notification is ScrollEndNotification && _userInteracting) {
      _scheduleResume();
    }
    return false;
  }

  // ------------------------------------------------------------
  // Build
  // ------------------------------------------------------------

  Widget _buildCard(int index) {
    final data = _provider.cardData(index);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _provider.loadCard(index);
      }
    });

    switch (data.status) {
      case WeatherCardStatus.loading:
        return const _CarouselSkeleton();
      case WeatherCardStatus.error:
        return _CarouselErrorCard(
          message: data.errorMessage ?? context.l10n.t('weatherUnavailable'),
          onRetry: () => _provider.retry(index),
        );
      case WeatherCardStatus.success:
        final weather = data.weather;
        if (weather == null) {
          return const _CarouselSkeleton();
        }
        return _CarouselContentCard(
          display: _DisplayWeather.fromCurrent(weather),
          isPrimary: data.location.isPrimary,
          isDeviceLocation: data.location.isDeviceLocation,
          isCached: data.isCached,
          isStale: data.isStale,
          farmName: data.location.farmName,
          onRefresh: () => _provider.retry(index),
          onTap: () => context.push(
            '/weather',
            extra: {
              'latitude': data.location.latitude,
              'longitude': data.location.longitude,
              'label': data.location.label,
              'source': data.location.isDeviceLocation
                  ? WeatherDetailSource.device.name
                  : WeatherDetailSource.farm.name,
              'farmName': data.location.farmName,
              'onWeatherUpdated': (CurrentWeatherModel refreshed) {
                _provider.updateCache(
                  latitude: data.location.latitude,
                  longitude: data.location.longitude,
                  weather: refreshed,
                );
              },
            },
          ),
          villageLabel: _villageName(data.location.label),
        );
    }
  }

  /// A representative card laid out offstage to measure the content
  /// height. Stack sizes to the tallest child, covering skeleton,
  /// content (worst-case: long condition, sun metric, freshness),
  /// and empty states — so no real variant overflows.
  Widget _measureProbe() {
    return Stack(
      children: [
        // Skeleton (tallest in practice)
        _CarouselSkeleton(),
        // Success content with worst-case wrapping (5 metric rows +
        // freshness line + Primary/Stale badges + long address)
        _CarouselContentCard(
          display: _DisplayWeather(
            temperature: 34,
            humidity: 100,
            condition: 'Light rain shower',
            rainProbability: 100,
            windSpeed: 1,
            locationLabel: 'Ramapuram, Kavali, Nellore, Andhra Pradesh, India',
            lastUpdated: DateTime.now(),
            sunrise: DateTime(2026, 12, 8, 6, 15),
            sunset: DateTime(2026, 12, 8, 18, 45),
            timezone: 'Asia/Kolkata',
          ),
          isPrimary: true,
          isDeviceLocation: false,
          isCached: false,
          isStale: true,
          onTap: () {},
          onRefresh: () {},
          farmName: 'Green Acres Long Farm Name',
          villageLabel: 'Ramapuram, Kavali, Nellore, Andhra Pradesh, India',
        ),
        // Empty/unavailable state
        _CarouselUnavailableCard(onRetry: () {}),
        // Error state
        _CarouselErrorCard(
          message: context.l10n.t('weatherUnavailable'),
          onRetry: () {},
        ),
      ],
    );
  }

  /// Clamps the initial page to a valid range for the given location count.
  /// Prevents jump animation artifacts when there's only 1 location.
  int _clampedInitialPage(int locationCount) {
    if (locationCount <= 1) return 0;
    return locationCount * _initialPageMultiple;
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final ctx = _measureKey.currentContext;
      if (ctx == null) {
        return;
      }
      final height = ctx.size?.height;
      if (height != null && (height - _carouselHeight).abs() > 0.5) {
        setState(() => _carouselHeight = height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final farms = context.watch<FarmProvider>().farms;
    _syncLocations(farms);

    final missingLocationFarms = farms
        .where(
          (farm) =>
              farm.latitude == null ||
              farm.longitude == null ||
              !farm.latitude!.isFinite ||
              !farm.longitude!.isFinite ||
              farm.latitude! < -90 ||
              farm.latitude! > 90 ||
              farm.longitude! < -180 ||
              farm.longitude! > 180,
        )
        .toList(growable: false);

    return ListenableBuilder(
      listenable: _provider,
      builder: (context, _) {
        final n = _provider.locations.length;
        final showEmpty = n == 0;
        final pages = showEmpty ? 1 : n;
        final activeIndex = _provider.activeIndex % pages;

        if (_carouselHeight == 0) {
          _carouselHeight = 260 * MediaQuery.textScalerOf(context).scale(1.15);
        }

        _scheduleMeasure();

        return Stack(
          children: [
            Column(
              children: [
                SizedBox(
                  height: _carouselHeight,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleScrollNotification,
                    child: PageView.builder(
                      controller: _pageController,
                      key: const Key('home_weather_carousel'),
                      // Infinite paging only with 2+ locations; a single
                      // location would otherwise loop the same card.
                      itemCount: showEmpty || n < 2 ? 1 : null,
                      padEnds: false,
                      onPageChanged: (index) {
                        if (!showEmpty) {
                          _provider.setActiveIndex(index % n);
                        }
                      },
                      itemBuilder: (context, index) {
                        if (showEmpty) {
                          return _CarouselUnavailableCard(
                            onRetry: () {
                              _deviceResolved = false;
                              _resolveDeviceLocation();
                            },
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: _buildCard(index % n),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                // Hide dots when there's nothing to page between.
                if (pages > 1)
                  _PaginationIndicator(
                    key: const Key('carousel_pagination_indicator'),
                    count: pages,
                    activeIndex: activeIndex,
                  ),
                if (missingLocationFarms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton.icon(
                      key: const Key('carousel_update_farm_location'),
                      onPressed: () {
                        context.push(
                          '/farm/${missingLocationFarms.first.id}/edit',
                        );
                      },
                      icon: const Icon(Icons.location_off_outlined, size: 16),
                      label: Text(
                        missingLocationFarms.length == 1
                            ? context.l10n.t('farmsNeedLocationOne', {
                                'count': missingLocationFarms.length,
                              })
                            : context.l10n.t('farmsNeedLocationMany', {
                                'count': missingLocationFarms.length,
                              }),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: context.colors.textSecondary,
                        minimumSize: const Size(48, 36),
                      ),
                    ),
                  ),
              ],
            ),
            // Offstage measuring copy (positioned so it adds no space).
            Positioned(
              left: 0,
              top: 0,
              child: Offstage(
                offstage: true,
                child: UnconstrainedBox(
                  child: SizedBox(
                    key: _measureKey,
                    // Match the real card width: carousel lives inside
                    // SliverPadding(16), viewportFraction 0.88, and each
                    // item carries right:10 padding.
                    width: (MediaQuery.sizeOf(context).width - 32) * 0.88 - 10,
                    child: _measureProbe(),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CarouselSkeleton extends StatelessWidget {
  const _CarouselSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('carousel_card_skeleton'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _weatherCardColor(colors),
        borderRadius: BorderRadius.circular(24),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SkeletonLine(width: 13, height: 13),
              SizedBox(width: 6),
              Expanded(child: _SkeletonLine(width: 80, height: 10)),
              _SkeletonLine(width: 40, height: 10),
            ],
          ),
          SizedBox(height: 10),
          _SkeletonLine(width: 140, height: 16),
          SizedBox(height: 10),
          Row(
            children: [
              _SkeletonLine(width: 90, height: 42),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SkeletonLine(width: 110, height: 13),
                    SizedBox(height: 5),
                    _SkeletonLine(width: 70, height: 10),
                  ],
                ),
              ),
              SizedBox(width: 12),
              _SkeletonTile(),
            ],
          ),
          SizedBox(height: 12),
          _SkeletonDivider(),
          SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _SkeletonChip()),
              SizedBox(width: 8),
              Expanded(child: _SkeletonChip()),
              SizedBox(width: 8),
              Expanded(child: _SkeletonChip()),
            ],
          ),
          SizedBox(height: 12),
          _SkeletonDivider(),
          SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _SkeletonChip()),
              SizedBox(width: 8),
              Expanded(child: _SkeletonChip()),
            ],
          ),
        ],
      ),
    );
  }
}

class _CarouselErrorCard extends StatelessWidget {
  const _CarouselErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.separator),
      ),
      child: Row(
        children: [
          const _IconTile(icon: DashboardIconRole.weatherUnavailable),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  l10n.t('weatherUnavailable'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            key: const Key('carousel_retry_button'),
            onPressed: onRetry,
            tooltip: l10n.t('retryWeather'),
            icon: DashboardGlyph(
              DashboardIconRole.weatherRefresh,
              color: colors.primaryAction,
              size: 21,
            ),
          ),
        ],
      ),
    );
  }
}

class _CarouselUnavailableCard extends StatelessWidget {
  const _CarouselUnavailableCard({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      key: const Key('carousel_empty'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.separator),
      ),
      child: Row(
        children: [
          const _IconTile(icon: DashboardIconRole.weatherUnavailable),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  l10n.t('weatherUnavailable'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.t('enableLocationHint'),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: onRetry,
            tooltip: l10n.t('tryLocationAgain'),
            icon: DashboardGlyph(
              DashboardIconRole.weatherLocationDevice,
              color: colors.primaryAction,
              size: 21,
            ),
          ),
        ],
      ),
    );
  }
}

class _CarouselContentCard extends StatelessWidget {
  const _CarouselContentCard({
    required this.display,
    required this.isPrimary,
    required this.isDeviceLocation,
    required this.isCached,
    required this.isStale,
    required this.onTap,
    required this.onRefresh,
    required this.villageLabel,
    this.farmName,
  });

  final _DisplayWeather display;
  final bool isPrimary;
  final bool isDeviceLocation;
  final bool isCached;
  final bool isStale;
  final VoidCallback onTap;
  final VoidCallback onRefresh;
  final String villageLabel;

  /// Actual farm name (farm cards). GPS/device cards show their resolved
  /// location name instead.
  final String? farmName;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final address = _trimIndia(villageLabel.trim());
    final title = isDeviceLocation
        ? (address.isNotEmpty ? address : l10n.t('currentLocation'))
        : ((farmName != null && farmName!.trim().isNotEmpty)
              ? farmName!.trim()
              : (address.isNotEmpty ? address : l10n.t('farmFallback')));
    final showAddress = !isDeviceLocation && address.isNotEmpty;
    final titleLabel = isDeviceLocation
        ? l10n.t('currentLocation')
        : l10n.t('homeFarmWeather');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _weatherCardColor(colors),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: location role label + chevron
              Row(
                children: [
                  DashboardGlyph(
                    isDeviceLocation
                        ? DashboardIconRole.weatherLocationDevice
                        : DashboardIconRole.weatherLocationFarm,
                    color: Colors.white70,
                    size: 13,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      titleLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  if (isPrimary)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        l10n.t('primary'),
                        style: TextStyle(
                          color: colors.isDark ? colors.green : colors.onAccent,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  InkWell(
                    key: const Key('carousel_card_refresh'),
                    onTap: onRefresh,
                    borderRadius: BorderRadius.circular(12),
                    child: const Padding(
                      padding: EdgeInsets.all(3),
                      child: DashboardGlyph(
                        DashboardIconRole.weatherRefresh,
                        color: Colors.white70,
                        size: 16,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const DashboardGlyph(
                    DashboardIconRole.weatherChevronRight,
                    color: Colors.white70,
                    size: 18,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              // Title: actual farm name (or GPS location name)
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
              if (showAddress) ...[
                const SizedBox(height: 3),
                Row(
                  children: [
                    const DashboardGlyph(
                      DashboardIconRole.locationPin,
                      color: Colors.white70,
                      size: 12,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              // Temperature + condition + weather icon
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Flexible + FittedBox lets the temperature scale down
                  // gracefully on narrow screens / large text scales
                  // instead of overflowing (e.g. 320dp at 1.3x).
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        display.hasTemperature
                            ? '${FarmNumbers.of(context).whole(display.temperature)}°C'
                            : '--',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.8,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          display.condition,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            height: 1.25,
                          ),
                        ),
                        if (display.feelsLike != null)
                          Text(
                            l10n.t('feelsLikeTemp', {
                              'temp': FarmNumbers.of(
                                context,
                              ).whole(display.feelsLike!),
                            }),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 11.5,
                              height: 1.3,
                            ),
                          ),
                        if (display.lastUpdated != null)
                          Text(
                            l10n.t('updatedAgo', {
                              'time': _relativeTime(display.lastUpdated!, l10n),
                            }),
                            style: TextStyle(
                              color: isStale
                                  ? Color.lerp(
                                      colors.orange,
                                      Colors.white,
                                      0.45,
                                    )!
                                  : Colors.white.withValues(alpha: 0.75),
                              fontSize: 12,
                              fontWeight: isStale
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  DashboardGlyph(
                    _weatherIcon(display.weatherCode, display.condition),
                    color: Colors.white,
                    size: 32,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const _CardDivider(),
              const SizedBox(height: 14),
              // Metrics: humidity | rain chance | wind — three equal
              // columns, inline units, no per-metric containers.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _WeatherMetricRow(
                      icon: DashboardIconRole.metricHumidity,
                      label: l10n.t('humidity'),
                      value: display.humidity != null
                          ? FarmNumbers.of(context).percent(display.humidity!)
                          : '--',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _WeatherMetricRow(
                      icon: DashboardIconRole.metricRainChance,
                      label: l10n.t('rainChanceThisHour'),
                      value: display.rainProbability != null
                          ? FarmNumbers.of(
                              context,
                            ).percent(display.rainProbability!)
                          : '--',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _WeatherMetricRow(
                      icon: DashboardIconRole.metricWind,
                      label: l10n.t('wind'),
                      value: display.windSpeed != null
                          ? _windLabel(display.windSpeed!, l10n)
                          : '--',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const _CardDivider(),
              const SizedBox(height: 14),
              // Sunrise / sunset in one compact row with gold accents
              Row(
                children: [
                  if (display.sunrise != null) ...[
                    Expanded(
                      child: _WeatherMetricRow(
                        icon: DashboardIconRole.metricSunrise,
                        iconColor: colors.orange.withValues(alpha: 0.9),
                        label: l10n.t('sunrise'),
                        value: _formatSunTime(
                          display.sunrise!,
                          display.timezone,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  if (display.sunset != null) ...[
                    Expanded(
                      child: _WeatherMetricRow(
                        icon: DashboardIconRole.metricSunset,
                        iconColor: colors.orange.withValues(alpha: 0.9),
                        label: l10n.t('sunset'),
                        value: _formatSunTime(
                          display.sunset!,
                          display.timezone,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 1,
      width: double.infinity,
      child: DecoratedBox(decoration: BoxDecoration(color: Color(0x1AFFFFFF))),
    );
  }
}

class _PaginationIndicator extends StatelessWidget {
  const _PaginationIndicator({
    super.key,
    required this.count,
    required this.activeIndex,
  });

  final int count;
  final int activeIndex;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == activeIndex ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == activeIndex
                  ? colors.primaryAction
                  : colors.primaryAction.withValues(alpha: 0.20),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    );
  }
}

String _trimIndia(String label) {
  final trimmed = label.trim();
  if (trimmed.toLowerCase().endsWith(', india')) {
    return trimmed.substring(0, trimmed.length - 7).trim();
  }
  return trimmed;
}

/// Dark weather surface for the carousel card: a deepened brand green in the
/// light appearance, elevated neutral surface in dark (never an inversion of
/// the white text palette drawn on top of it).
Color _weatherCardColor(FarmMateColors colors) => colors.isDark
    ? colors.surfaceSecondary
    : Color.lerp(colors.primaryAction, Colors.black, 0.30)!;

String _relativeTime(DateTime dt, AppLocalizations l10n) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return l10n.t('justNow');
  if (diff.inMinutes < 60) {
    return l10n.t('minutesAgo', {'count': diff.inMinutes});
  }
  if (diff.inHours < 24) {
    return l10n.t('hoursAgo', {'count': diff.inHours});
  }
  return l10n.t('daysAgo', {'count': diff.inDays});
}

/// Formats a UTC instant in the observation's IANA timezone.
///
/// Shares [formatSunTime] with the Weather Details screen so sunrise /
/// sunset render identically on both surfaces (the raw-offset bug that
/// showed 12:54 AM on the dashboard and 6:24 AM in details).
String _formatSunTime(DateTime dt, String? timezone) {
  return formatSunTime(dt, timezone);
}

class _DisplayWeather {
  const _DisplayWeather({
    required this.temperature,
    this.hasTemperature = true,
    required this.humidity,
    required this.condition,
    this.weatherCode = CurrentWeatherModel.weatherCodeMissing,
    required this.rainProbability,
    this.windSpeed,
    this.feelsLike,
    this.locationLabel,
    this.lastUpdated,
    this.sunrise,
    this.sunset,
    this.timezone,
  });

  final double temperature;
  final bool hasTemperature;
  final int? humidity;
  final String condition;
  final int weatherCode;
  final int? rainProbability;
  final double? windSpeed;
  final double? feelsLike;
  final String? locationLabel;
  final DateTime? lastUpdated;
  final DateTime? sunrise;
  final DateTime? sunset;

  /// IANA timezone of the observation (e.g. "Asia/Kolkata"). All times
  /// (lastUpdated, sunrise, sunset) are UTC instants that must render in
  /// this zone — never the device zone (see timezone_utils.dart).
  final String? timezone;

  factory _DisplayWeather.fromCurrent(CurrentWeatherModel weather) {
    return _DisplayWeather(
      temperature: weather.temperature,
      hasTemperature: weather.hasTemperature,
      humidity: weather.humidity,
      condition: weather.weatherCondition,
      weatherCode: weather.weatherCode,
      rainProbability: weather.currentHourRainProbability,
      windSpeed: weather.windSpeed,
      feelsLike: weather.feelsLike,
      locationLabel: weather.location,
      lastUpdated: weather.fetchedAt ?? weather.lastUpdated,
      sunrise: weather.sunrise,
      sunset: weather.sunset,
      timezone: weather.timezone,
    );
  }
}

class _WeatherMetricRow extends StatelessWidget {
  const _WeatherMetricRow({
    required this.icon,
    required this.label,
    required this.value,
    this.iconColor,
  });

  final DashboardIconRole icon;
  final String label;
  final String value;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final Color effectiveIconColor = iconColor ?? Colors.white70;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Value above supporting label, inline units.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DashboardGlyph(icon, color: effectiveIconColor, size: 13),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

String _windLabel(double kmh, AppLocalizations l10n) {
  if (kmh < 1) {
    return l10n.t('calm');
  }
  return '${kmh.round()} km/h';
}

class _SkeletonTile extends StatelessWidget {
  const _SkeletonTile();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.30),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(6),
      ),
    );
  }
}

class _SkeletonDivider extends StatelessWidget {
  const _SkeletonDivider();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 1,
      width: double.infinity,
      child: DecoratedBox(decoration: BoxDecoration(color: Color(0x24FFFFFF))),
    );
  }
}

class _SkeletonChip extends StatelessWidget {
  const _SkeletonChip();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final DashboardIconRole icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DashboardGlyph(icon, color: colors.primaryAction, size: 21),
    );
  }
}

DashboardIconRole _weatherIcon(int code, String condition) {
  // WMO code families take precedence over free-text matching.
  if (code >= 95) {
    return DashboardIconRole.weatherStorm;
  }

  if (code >= 71 && code <= 77 || code == 85 || code == 86) {
    return DashboardIconRole.weatherSnow;
  }

  if (code >= 51 && code <= 67 || code >= 80 && code <= 82) {
    return DashboardIconRole.weatherRain;
  }

  if (code == 45 || code == 48) {
    return DashboardIconRole.weatherFog;
  }

  if (code == 2) {
    return DashboardIconRole.weatherCloudy;
  }

  if (code == 3) {
    return DashboardIconRole.weatherCloudy;
  }

  if (code == 0 || code == 1) {
    return DashboardIconRole.weatherClear;
  }

  // Fallback for providers without a WMO code: conservative text match.
  final value = condition.toLowerCase();

  if (value.contains('thunder') || value.contains('storm')) {
    return DashboardIconRole.weatherStorm;
  }

  if (value.contains('snow') ||
      value.contains('sleet') ||
      value.contains('blizzard') ||
      value.contains('ice')) {
    return DashboardIconRole.weatherSnow;
  }

  if (value.contains('rain') ||
      value.contains('drizzle') ||
      value.contains('shower')) {
    return DashboardIconRole.weatherRain;
  }

  if (value.contains('fog') ||
      value.contains('mist') ||
      value.contains('haze') ||
      value.contains('dust') ||
      value.contains('sand')) {
    return DashboardIconRole.weatherFog;
  }

  if (value.contains('cloud') || value.contains('overcast')) {
    return DashboardIconRole.weatherCloudy;
  }

  if (value.contains('clear') || value.contains('sun')) {
    return DashboardIconRole.weatherClear;
  }

  // Never silently claim clear weather for an unknown condition.
  return DashboardIconRole.weatherUnavailable;
}
