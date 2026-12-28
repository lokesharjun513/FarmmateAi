import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../../weather/data/models/weather_model.dart';
import '../../../weather/presentation/weather_condition_resolver.dart';
import '../../../weather/presentation/weather_theme_resolver.dart';
import '../../../weather/providers/weather_carousel_provider.dart';
import '../../../weather/widgets/meteocons_weather_icon.dart';
import 'press_scale.dart';
import 'weather_theme.dart';

/// Horizontally swipeable per-farm + current-location weather carousel.
///
/// Cards are keyed by stable farm/device identities, keep independent cached
/// state in [WeatherCarouselProvider], and only animate the active card's
/// Meteocons icon while visible, foregrounded and motion is allowed.
class LiquidWeatherCarousel extends StatefulWidget {
  const LiquidWeatherCarousel({
    super.key,
    required this.provider,
    this.clock,
    required this.onRefreshCard,
    required this.onRetryCard,
    required this.onOpenDetails,
    this.onOpenLocationSettings,
  });

  final WeatherCarouselProvider provider;
  final ValueListenable<DateTime>? clock;
  final void Function(int index) onRefreshCard;
  final void Function(int index) onRetryCard;
  final void Function(int index) onOpenDetails;
  final void Function(bool serviceDisabled)? onOpenLocationSettings;

  @override
  State<LiquidWeatherCarousel> createState() => _LiquidWeatherCarouselState();
}

class _LiquidWeatherCarouselState extends State<LiquidWeatherCarousel> {
  static const double _viewportFraction = 1.0;

  late PageController _pageController;
  int _currentIndex = 0;
  String? _selectedKey;
  int _locationsRevision = -1;
  bool _pageSyncScheduled = false;
  final _activeUnavailableCard = GlobalKey();
  double? _unavailableHeight;
  bool _heightReadScheduled = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = _clampIndex(widget.provider.activeIndex);
    _selectedKey =
        widget.provider.selectedKey ??
        (widget.provider.locations.isEmpty
            ? null
            : widget.provider.locations[_currentIndex].key);
    _locationsRevision = widget.provider.locationsRevision;
    _pageController = PageController(
      viewportFraction: _viewportFraction,
      initialPage: _currentIndex,
    );
    widget.provider.addListener(_handleProviderChanged);
    _scheduleSync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant LiquidWeatherCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      oldWidget.provider.removeListener(_handleProviderChanged);
      widget.provider.addListener(_handleProviderChanged);
      _scheduleSync();
    }
  }

  @override
  void dispose() {
    widget.provider.removeListener(_handleProviderChanged);
    _pageController.dispose();
    super.dispose();
  }

  void _handleProviderChanged() {
    if (!mounted) return;
    setState(() {});
    if (widget.provider.locationsRevision != _locationsRevision) {
      _locationsRevision = widget.provider.locationsRevision;
      _scheduleSync();
    }
  }

  int _clampIndex(int index) {
    final count = widget.provider.locations.length;
    if (count == 0) return 0;
    if (index < 0) return 0;
    if (index >= count) return count - 1;
    return index;
  }

  void _scheduleSync() {
    if (_pageSyncScheduled) return;
    _pageSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pageSyncScheduled = false;
      if (!mounted) return;
      _syncPageToSelection();
    });
  }

  void _loadCard(int index) {
    if (!TickerMode.valuesOf(context).enabled) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final locations = widget.provider.locations;
    if (locations.isEmpty || index < 0 || index >= locations.length) return;
    final data = widget.provider.cardData(index);
    if (data.location.isDeviceLocation &&
        !data.location.hasCoordinates &&
        !widget.provider.isDeviceLocationResolved) {
      unawaited(widget.provider.resolveDeviceLocation(prompt: false));
    } else if (data.location.hasCoordinates &&
        data.status == WeatherCardStatus.loading) {
      unawaited(widget.provider.loadCard(index));
    } else if (data.status == WeatherCardStatus.success) {
      unawaited(widget.provider.refreshActiveIfDue());
    }
  }

  void _syncPageToSelection() {
    final locations = widget.provider.locations;
    if (locations.isEmpty) {
      _selectedKey = null;
      return;
    }

    var targetIndex = _selectedKey == null
        ? -1
        : locations.indexWhere((loc) => loc.key == _selectedKey);
    if (targetIndex < 0) {
      targetIndex = _clampIndex(widget.provider.activeIndex);
      _selectedKey = locations[targetIndex].key;
    }
    targetIndex = targetIndex.clamp(0, locations.length - 1);

    if (_currentIndex != targetIndex) {
      setState(() => _currentIndex = targetIndex);
    }

    if (_pageController.hasClients) {
      final page = _pageController.page?.round();
      if (page != targetIndex) {
        _pageController.jumpToPage(targetIndex);
      }
    }
    if (widget.provider.activeIndex != targetIndex) {
      widget.provider.setActiveIndex(targetIndex, explicit: false);
    }
    _loadCard(targetIndex);
  }

  void _onPageChanged(int index) {
    final locations = widget.provider.locations;
    if (index < 0 || index >= locations.length) return;
    final key = locations[index].key;
    if (_currentIndex == index && _selectedKey == key) return;
    setState(() {
      _currentIndex = index;
      _selectedKey = key;
    });
    widget.provider.setActiveIndex(index);
    _loadCard(index);
  }

  void _readUnavailableHeight() {
    if (_heightReadScheduled) return;
    _heightReadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _heightReadScheduled = false;
      if (!mounted) return;
      final height = _activeUnavailableCard.currentContext?.size?.height;
      if (height != null && height != _unavailableHeight) {
        setState(() => _unavailableHeight = height);
      }
    });
  }

  bool _isLoading(WeatherCardData data) {
    return data.status == WeatherCardStatus.loading &&
        data.weather == null &&
        data.locationIssue == WeatherLocationIssue.none;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locations = widget.provider.locations;

    // Add room for accessibility text scaling without forcing a fixed-height
    // card to clip its content.
    final liveHeight =
        400.0 + (MediaQuery.textScalerOf(context).scale(1) - 1) * 28;

    if (locations.isEmpty) {
      return _WeatherSkeletonCard(height: liveHeight);
    }

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final activeIndex = _currentIndex.clamp(0, locations.length - 1);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: liveHeight),
          child: PageView.builder(
            key: const Key('home_weather_page_view'),
            controller: _pageController,
            physics: const BouncingScrollPhysics(parent: PageScrollPhysics()),
            itemCount: locations.length,
            onPageChanged: _onPageChanged,
            itemBuilder: (context, index) {
              final data = widget.provider.cardData(index);
              final isActive = index == activeIndex;
              final loading = _isLoading(data);
              final compact = data.weather == null && !loading;
              final pageHeight = liveHeight;
              Widget card = KeyedSubtree(
                key: ValueKey('weather_card_${data.location.key}'),
                child: loading
                    ? _WeatherSkeletonCard(
                        key: Key(
                          isActive
                              ? 'carousel_card_skeleton'
                              : 'carousel_card_skeleton_${data.location.key}',
                        ),
                        height: null,
                      )
                    : _WeatherCardSurface(
                        data: data,
                        index: index,
                        isActive: isActive,
                        animationsActive:
                            isActive && tickerEnabled && !reduceMotion,
                        clock: widget.clock,
                        onRefresh: () => widget.onRefreshCard(index),
                        onRetry: () => widget.onRetryCard(index),
                        onOpenDetails: () => widget.onOpenDetails(index),
                        onOpenLocationSettings: widget.onOpenLocationSettings,
                      ),
              );
              if (isActive && compact) {
                _readUnavailableHeight();
                card = NotificationListener<SizeChangedLayoutNotification>(
                  onNotification: (_) {
                    _readUnavailableHeight();
                    return true;
                  },
                  child: SizeChangedLayoutNotifier(
                    key: _activeUnavailableCard,
                    child: card,
                  ),
                );
              }
              // PageView fixes its cross-axis size. Let error pages lay out
              // naturally and use the active page's measured height above.
              return OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: compact ? 0 : pageHeight,
                maxHeight: compact ? double.infinity : pageHeight,
                child: card,
              );
            },
          ),
        ),
        if (locations.length > 1) ...[
          const SizedBox(height: 10),
          _CarouselIndicator(
            count: locations.length,
            activeIndex: activeIndex,
            reduceMotion: reduceMotion,
            semanticLabel: l10n.t('lwCarouselPage', {
              'current': activeIndex + 1,
              'count': locations.length,
            }),
          ),
        ],
      ],
    );
  }
}

// =====================================================================
// CARD SURFACE — compact premium weather card
// =====================================================================

class _WeatherCardSurface extends StatelessWidget {
  const _WeatherCardSurface({
    required this.data,
    required this.index,
    required this.isActive,
    required this.animationsActive,
    required this.clock,
    required this.onRefresh,
    required this.onRetry,
    required this.onOpenDetails,
    required this.onOpenLocationSettings,
  });

  final WeatherCardData data;
  final int index;
  final bool isActive;
  final bool animationsActive;
  final ValueListenable<DateTime>? clock;
  final VoidCallback onRefresh;
  final VoidCallback onRetry;
  final VoidCallback onOpenDetails;
  final void Function(bool serviceDisabled)? onOpenLocationSettings;

  Key _activeKey(String base) =>
      isActive ? Key(base) : Key('${base}_${data.location.key}');

  @override
  Widget build(BuildContext context) {
    final weather = data.weather;

    WeatherCardThemeEntry palette;
    if (weather == null) {
      palette = WeatherCardTheme.fallback;
    } else {
      final phase = WeatherThemeResolver.dayPhase(
        sunriseUtc: weather.sunrise,
        sunsetUtc: weather.sunset,
        ianaTimezone: weather.timezone,
        fetchedAt: weather.fetchedAt ?? data.fetchedAt,
        lastUpdated: weather.lastUpdated,
      );
      final facts = WeatherConditionResolver.resolve(
        weatherCode: weather.weatherCode,
        weatherCondition: weather.weatherCondition,
        isDay: phase != WeatherDayPhase.night,
      );
      palette = WeatherCardTheme.resolve(
        facts: facts,
        phase: phase,
        now: DateTime.now().toUtc(),
        sunrise: weather.sunrise,
        sunset: weather.sunset,
      );
    }

    return PressScale(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.gradient,
          ),
          border: Border.all(color: palette.border, width: 0.8),
          borderRadius: BorderRadius.circular(DashboardMetrics.cardRadius),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DashboardMetrics.cardRadius),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: _activeKey('home_weather_card'),
                  onTap: onOpenDetails,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Section A — farm information.
                        _CardHeader(
                          data: data,
                          activeKey: _activeKey,
                          onRefresh: onRefresh,
                          showRefresh: weather != null,
                          tint: palette.primaryText,
                        ),
                        const SizedBox(height: 4),
                        // Section B — current weather.
                        if (weather == null)
                          _UnavailableContent(
                            data: data,
                            activeKey: _activeKey,
                            onRetry: onRetry,
                            onOpenLocationSettings: onOpenLocationSettings,
                          )
                        else
                          _AvailableContent(
                            data: data,
                            weather: weather,
                            animationsActive: animationsActive,
                            index: index,
                            palette: palette,
                            clock: clock,
                          ),
                        const SizedBox(height: 4),
                        // Section C — weather metrics.
                        if (weather != null)
                          _MetricsRow(weather: weather, palette: palette),
                        const SizedBox(height: 4),
                        // Section D — sunrise / sunset.
                        if (weather != null)
                          _SunRow(weather: weather, palette: palette),
                        const SizedBox(height: 4),
                        // Section E — weather footer.
                        if (weather != null)
                          _WeatherFooter(
                            updated: weather.lastUpdated ?? data.fetchedAt,
                            clock: clock,
                            palette: palette,
                            onViewForecast: onOpenDetails,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Farm name, primary badge, location and compact refresh control.
class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.data,
    required this.activeKey,
    required this.onRefresh,
    required this.showRefresh,
    required this.tint,
  });

  final WeatherCardData data;
  final Key Function(String base) activeKey;
  final VoidCallback onRefresh;
  final Color tint;
  final bool showRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final loc = data.location;
    final refreshing = data.isRefreshing;

    final title = loc.isDeviceLocation
        ? l10n.t('lwCurrentLocation')
        : (loc.farmName?.trim().isNotEmpty == true
              ? loc.farmName!.trim()
              : l10n.t('lwFarmWeatherFallback'));

    final location = _secondaryLocation(loc, data.weather, l10n);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (loc.isDeviceLocation) ...[
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: l10n.t('lwCurrentLocation'),
              child: Icon(
                Icons.my_location_rounded,
                key: Key('weather_gps_indicator'),
                size: 18,
                color: tint,
              ),
            ),
          ),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tint,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        height: 1.15,
                      ),
                    ),
                  ),
                  if (loc.isPrimary && !loc.isDeviceLocation) ...[
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 72),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _PrimaryPill(label: l10n.t('lwPrimary')),
                      ),
                    ),
                  ],
                ],
              ),
              if (location.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  location,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tint.withValues(alpha: 0.82),
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    height: 1.25,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (showRefresh)
          _RefreshControl(
            key: activeKey('home_weather_refresh'),
            tooltip: l10n.t('lwRefresh'),
            onPressed: refreshing ? null : onRefresh,
            busy: refreshing,
            tint: tint,
          ),
      ],
    );
  }

  String _secondaryLocation(
    WeatherCarouselLocation loc,
    CurrentWeatherModel? weather,
    AppLocalizations l10n,
  ) {
    if (loc.isDeviceLocation) {
      final providerLocation = weather?.providerLocation?.trim() ?? '';
      if (providerLocation.isNotEmpty) return providerLocation;
      final label = loc.label.trim();
      if (label.isNotEmpty &&
          label != WeatherCarouselProvider.deviceLocationFallbackLabel) {
        return label;
      }
      final weatherLocation = weather?.location.trim() ?? '';
      if (weatherLocation.isNotEmpty) return weatherLocation;
      return l10n.t('lwLastKnownLocation');
    }

    final weatherLocation = weather?.location.trim() ?? '';
    final label = loc.label.trim();
    if (weatherLocation.isNotEmpty) return weatherLocation;
    if (label.isNotEmpty) return label;
    return '';
  }
}

/// Compact refresh control: 44dp visible icon inside a 48dp touch target,
/// rotating while busy.
class _RefreshControl extends StatefulWidget {
  const _RefreshControl({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.tint,
    this.busy = false,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Color tint;
  final bool busy;

  @override
  State<_RefreshControl> createState() => _RefreshControlState();
}

class _RefreshControlState extends State<_RefreshControl>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    if (widget.busy && widget.onPressed != null) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _RefreshControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldSpin = widget.busy && widget.onPressed != null;
    if (shouldSpin && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldSpin && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails _) {
    if (widget.onPressed == null) return;
    setState(() => _pressed = true);
  }

  void _handleTapCancel() {
    if (!_pressed) return;
    setState(() => _pressed = false);
  }

  void _handleTapUp(TapUpDetails _) {
    if (!_pressed) return;
    setState(() => _pressed = false);
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final enabled = widget.onPressed != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: PressScale(
              enabled: enabled,
              child: RotationTransition(
                turns: _controller,
                child: CustomPaint(
                  painter: _NeumorphicCirclePainter(
                    tint: widget.tint,
                    pressed: _pressed,
                    enabled: enabled,
                  ),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: widget.busy && !reduceMotion
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation(
                                  Colors.white,
                                ),
                              ),
                            )
                          : Icon(
                              Icons.refresh_rounded,
                              size: 22,
                              color: Colors.white.withValues(
                                alpha: enabled ? 1 : 0.55,
                              ),
                            ),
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
}

class _NeumorphicCirclePainter extends CustomPainter {
  const _NeumorphicCirclePainter({
    required this.tint,
    required this.pressed,
    required this.enabled,
  });

  final Color tint;
  final bool pressed;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final circle = Path()
      ..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.save();
    canvas.clipPath(circle);

    // Tinted base that sits naturally on the weather gradient.
    final base = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.95,
        colors: [
          Color.lerp(tint, Colors.white, pressed ? 0.12 : 0.24)!,
          Color.lerp(tint, Colors.black, pressed ? 0.30 : 0.20)!,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, base);

    // Dark inner shadow along the upper-left edge.
    final dark = Paint()
      ..color = Colors.black.withValues(alpha: pressed ? 0.24 : 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = pressed ? 7 : 5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 2),
      3.14159,
      1.5708,
      false,
      dark,
    );

    // Soft inner highlight along the lower-right edge.
    final light = Paint()
      ..color = Colors.white.withValues(alpha: pressed ? 0.20 : 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 2),
      0,
      1.5708,
      false,
      light,
    );

    canvas.restore();

    // Hairline rim.
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..color = Colors.white.withValues(alpha: enabled ? 0.30 : 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _NeumorphicCirclePainter oldDelegate) {
    return oldDelegate.tint != tint ||
        oldDelegate.pressed != pressed ||
        oldDelegate.enabled != enabled;
  }
}

/// Temperature, condition and feels-like (left); weather illustration (right).
class _AvailableContent extends StatelessWidget {
  const _AvailableContent({
    required this.data,
    required this.weather,
    required this.animationsActive,
    required this.index,
    required this.palette,
    required this.clock,
  });

  final WeatherCardData data;
  final CurrentWeatherModel weather;
  final bool animationsActive;
  final int index;
  final WeatherCardThemeEntry palette;
  final ValueListenable<DateTime>? clock;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    final facts = WeatherConditionResolver.resolve(
      weatherCode: weather.weatherCode,
      weatherCondition: weather.weatherCondition,
      isDay: true, // dayPhase already resolved in _WeatherCardSurface
    );
    final temperature = weather.hasTemperature ? weather.temperature : null;
    final condition = weather.weatherCondition.trim();
    final conditionKey = WeatherConditionResolver.localizationKey(
      facts.condition,
    );
    final conditionLabel = conditionKey != null
        ? l10n.t(conditionKey)
        : (condition.isNotEmpty ? condition : l10n.t('lwUnavailable'));
    final feelsLike = weather.feelsLike;
    final updated = weather.lastUpdated ?? data.fetchedAt;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Scale the weather illustration down on narrow screens so the
        // temperature + condition text on the left always has room.
        final iconSize =
            constraints.maxWidth.isFinite && constraints.maxWidth < 340
            ? 64.0
            : 96.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left: temperature, condition, feels-like, updated.
            Flexible(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  temperature != null
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${FarmNumbers.of(context).whole(temperature)}°C',
                            maxLines: 1,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 48,
                              letterSpacing: -1.5,
                              fontWeight: FontWeight.w300,
                            ),
                          ),
                        )
                      : Text(
                          l10n.t('lwUnavailable'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText.withValues(alpha: 0.8),
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                  const SizedBox(height: 2),
                  Text(
                    conditionLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  if (feelsLike != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      l10n.t('lwFeelsLike', {
                        'temp': FarmNumbers.of(context).whole(feelsLike),
                      }),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.primaryText.withValues(alpha: 0.82),
                        fontSize: 13,
                        height: 1.2,
                      ),
                    ),
                  ],
                  if (updated != null) ...[
                    const SizedBox(height: 2),
                    _UpdatedLabel(
                      builder: (now) => Text(
                        _relativeUpdated(updated, now, l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primaryText.withValues(alpha: 0.76),
                          fontSize: 11.5,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Right: weather illustration.
            Expanded(
              child: Center(
                child: MeteoconsWeatherIcon(
                  key: ValueKey('weather_main_icon_${data.location.key}'),
                  slug: facts.iconSlug,
                  size: iconSize,
                  animate: animationsActive,
                  active: animationsActive,
                  semanticLabel: conditionLabel,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  String _relativeUpdated(
    DateTime timestamp,
    DateTime now,
    AppLocalizations l10n,
  ) {
    final diff = now.difference(timestamp);
    if (diff.isNegative || diff.inMinutes < 1) {
      return l10n.t('lwUpdatedJustNow');
    }
    if (diff.inMinutes < 60) {
      return l10n.t('lwUpdatedMinutes', {'count': diff.inMinutes});
    }
    if (diff.inHours < 24) {
      return l10n.t('lwUpdatedHours', {'count': diff.inHours});
    }
    return l10n.t('lwUpdatedDays', {'count': diff.inDays});
  }
}

/// Relative update label driven by the dashboard clock so it stays current
/// without rebuilding the whole card.
class _UpdatedLabel extends StatelessWidget {
  const _UpdatedLabel({required this.builder});

  final Widget Function(DateTime) builder;

  @override
  Widget build(BuildContext context) {
    final clock = context
        .findAncestorWidgetOfExactType<LiquidWeatherCarousel>()
        ?.clock;
    if (clock == null) return builder(DateTime.now());
    return ValueListenableBuilder<DateTime>(
      valueListenable: clock,
      builder: (_, now, _) => builder(now),
    );
  }
}

/// Humidity, rain chance, wind speed — three equal metric cards.
class _MetricsRow extends StatelessWidget {
  const _MetricsRow({required this.weather, required this.palette});

  final CurrentWeatherModel weather;
  final WeatherCardThemeEntry palette;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final humidity = weather.humidity;
    final rainChance = weather.rainProbability;
    final windSpeed = weather.windSpeed;

    final windValue = windSpeed < 1
        ? l10n.t('lwCalm')
        : l10n.t('lwWindValue', {
            'value': FarmNumbers.of(context).whole(windSpeed),
          });

    return Row(
      children: [
        Expanded(
          child: _MetricChip(
            iconSlug: meteoconsHumiditySlug,
            label: l10n.t('lwHumidity'),
            value: humidity == null
                ? null
                : FarmNumbers.of(context).percent(humidity),
            unavailableLabel: l10n.t('lwUnavailable'),
            palette: palette,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricChip(
            iconSlug: meteoconsRaindropSlug,
            label: l10n.t('lwRainChance'),
            value: rainChance == null
                ? null
                : FarmNumbers.of(context).percent(rainChance),
            unavailableLabel: l10n.t('lwUnavailable'),
            palette: palette,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _MetricChip(
            iconSlug: meteoconsWindSlug,
            label: l10n.t('lwWind'),
            value: windValue,
            unavailableLabel: l10n.t('lwUnavailable'),
            palette: palette,
          ),
        ),
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.iconSlug,
    required this.label,
    required this.value,
    required this.unavailableLabel,
    required this.palette,
  });

  final String iconSlug;
  final String label;
  final String? value;
  final String unavailableLabel;
  final WeatherCardThemeEntry palette;

  @override
  Widget build(BuildContext context) {
    final display = value ?? unavailableLabel;
    return Semantics(
      container: true,
      label: '$label: $display',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: palette.metricSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border, width: 0.7),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MeteoconsWeatherIcon(slug: iconSlug, size: 16, animate: false),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.metricLabel,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                display,
                maxLines: 1,
                style: TextStyle(
                  color: palette.metricValue,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sunrise and sunset in a balanced horizontal layout.
class _SunRow extends StatelessWidget {
  const _SunRow({required this.weather, required this.palette});

  final CurrentWeatherModel weather;
  final WeatherCardThemeEntry palette;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final unavailable = l10n.t('lwUnavailable');
    final sunrise = weather.sunrise == null
        ? unavailable
        : _formatLocalTime(weather.sunrise!, weather.timezone);
    final sunset = weather.sunset == null
        ? unavailable
        : _formatLocalTime(weather.sunset!, weather.timezone);

    return Row(
      children: [
        Expanded(
          child: _SunItem(
            slug: meteoconsSunriseSlug,
            label: l10n.t('lwSunrise'),
            value: sunrise,
            unavailable: weather.sunrise == null,
            palette: palette,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _SunItem(
            slug: meteoconsSunsetSlug,
            label: l10n.t('lwSunset'),
            value: sunset,
            unavailable: weather.sunset == null,
            palette: palette,
          ),
        ),
      ],
    );
  }

  String _formatLocalTime(DateTime dt, String? timezone) {
    final local = toFarmLocal(dt.toUtc(), timezone);
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }
}

class _SunItem extends StatelessWidget {
  const _SunItem({
    required this.slug,
    required this.label,
    required this.value,
    required this.unavailable,
    required this.palette,
  });

  final String slug;
  final String label;
  final String value;
  final bool unavailable;
  final WeatherCardThemeEntry palette;

  @override
  Widget build(BuildContext context) {
    final labelSpan = TextSpan(
      text: '$label ',
      style: TextStyle(
        color: palette.secondaryText,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    );
    final valueSpan = TextSpan(
      text: value,
      style: TextStyle(
        color: unavailable ? palette.secondaryText : palette.primaryText,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Row(
        children: [
          MeteoconsWeatherIcon(slug: slug, size: 20, animate: false),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(children: <InlineSpan>[labelSpan, valueSpan]),
                maxLines: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Footer: "Updated N min ago" (left) and "View forecast" (right).
class _WeatherFooter extends StatelessWidget {
  const _WeatherFooter({
    required this.updated,
    required this.clock,
    required this.palette,
    required this.onViewForecast,
  });

  final DateTime? updated;
  final ValueListenable<DateTime>? clock;
  final WeatherCardThemeEntry palette;
  final VoidCallback onViewForecast;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (updated == null) return const SizedBox.shrink();
    final updatedTime = updated!;

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _UpdatedLabel(
          builder: (now) => Text(
            _relativeUpdated(updatedTime, now, l10n),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.primaryText.withValues(alpha: 0.72),
              fontSize: 11.5,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: onViewForecast,
          style: TextButton.styleFrom(
            foregroundColor: palette.primaryText,
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 85),
                child: Text(
                  l10n.t('lwViewForecast'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ],
          ),
        ),
      ],
    );
  }

  String _relativeUpdated(
    DateTime timestamp,
    DateTime now,
    AppLocalizations l10n,
  ) {
    final diff = now.difference(timestamp);
    if (diff.isNegative || diff.inMinutes < 1) {
      return l10n.t('lwUpdatedJustNow');
    }
    if (diff.inMinutes < 60) {
      return l10n.t('lwUpdatedMinutes', {'count': diff.inMinutes});
    }
    if (diff.inHours < 24) {
      return l10n.t('lwUpdatedHours', {'count': diff.inHours});
    }
    return l10n.t('lwUpdatedDays', {'count': diff.inDays});
  }
}

class _UnavailableContent extends StatelessWidget {
  const _UnavailableContent({
    required this.data,
    required this.activeKey,
    required this.onRetry,
    required this.onOpenLocationSettings,
  });

  final WeatherCardData data;
  final Key Function(String base) activeKey;
  final VoidCallback onRetry;
  final void Function(bool serviceDisabled)? onOpenLocationSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (title, hint) = _issueCopy(l10n, data);
    final showSettings =
        (data.locationIssue == WeatherLocationIssue.permissionDenied ||
            data.locationIssue ==
                WeatherLocationIssue.permissionDeniedForever ||
            data.locationIssue == WeatherLocationIssue.serviceDisabled) &&
        onOpenLocationSettings != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Icon(Icons.cloud_off_rounded, size: 20, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          hint,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.84),
            fontSize: 13,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              key: activeKey('carousel_retry_button'),
              onPressed: data.isRefreshing ? null : onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _retryForegroundColor(context),
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.refresh_rounded, size: 16),
                  const SizedBox(width: 6),
                  Text(l10n.t('lwRetry')),
                ],
              ),
            ),
            if (showSettings) const SizedBox(width: 8),
            if (showSettings)
              TextButton(
                key: activeKey('carousel_location_settings_button'),
                onPressed: () => onOpenLocationSettings!(
                  data.locationIssue == WeatherLocationIssue.serviceDisabled,
                ),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.10),
                  minimumSize: const Size(44, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(l10n.t('lwOpenSettings')),
              ),
          ],
        ),
      ],
    );
  }

  Color _retryForegroundColor(BuildContext context) {
    return context.dash.isDark ? context.dash.ink : const Color(0xFF101A2C);
  }

  (String, String) _issueCopy(AppLocalizations l10n, WeatherCardData data) {
    return switch (data.locationIssue) {
      WeatherLocationIssue.permissionDenied => (
        l10n.t('lwGpsDeniedTitle'),
        l10n.t('lwGpsDeniedHint'),
      ),
      WeatherLocationIssue.permissionDeniedForever => (
        l10n.t('lwGpsDeniedTitle'),
        l10n.t('lwGpsDeniedForeverHint'),
      ),
      WeatherLocationIssue.serviceDisabled => (
        l10n.t('lwGpsDisabledTitle'),
        l10n.t('lwGpsDisabledHint'),
      ),
      WeatherLocationIssue.missingCoordinates => (
        l10n.t('lwMissingCoordinatesTitle'),
        l10n.t('lwMissingCoordinatesHint'),
      ),
      WeatherLocationIssue.unavailable || WeatherLocationIssue.none => (
        _providerIssueTitle(l10n, data),
        _providerIssueHint(l10n, data),
      ),
    };
  }

  bool _isConfigIssue(WeatherCardData data) {
    final error = (data.errorMessage ?? '').toLowerCase();
    return error.contains('not configured') ||
        error.contains('api key') ||
        error.contains('missing provider') ||
        error.contains('provider disabled');
  }

  bool _isNetworkIssue(WeatherCardData data) {
    final error = (data.errorMessage ?? '').toLowerCase();
    return error.contains('connection') ||
        error.contains('network') ||
        error.contains('timeout') ||
        error.contains('unreachable');
  }

  String _providerIssueTitle(AppLocalizations l10n, WeatherCardData data) {
    if (_isConfigIssue(data)) return l10n.t('lwProviderNotConfigured');
    if (_isNetworkIssue(data)) return l10n.t('lwWeatherNetworkError');
    return l10n.t('lwWeatherUnavailable');
  }

  String _providerIssueHint(AppLocalizations l10n, WeatherCardData data) {
    if (_isConfigIssue(data)) return l10n.t('lwProviderNotConfiguredHint');
    if (_isNetworkIssue(data)) return l10n.t('lwWeatherNetworkErrorHint');
    return l10n.t('lwWeatherUnavailableHint');
  }
}

class _PrimaryPill extends StatelessWidget {
  const _PrimaryPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          height: 1.1,
        ),
      ),
    );
  }
}

class _WeatherSkeletonCard extends StatelessWidget {
  const _WeatherSkeletonCard({super.key, this.height});

  final double? height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(DashboardMetrics.cardRadius),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 120,
            height: 14,
            decoration: BoxDecoration(
              color: tokens.inkTertiary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(7),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: 160,
            height: 10,
            decoration: BoxDecoration(
              color: tokens.inkTertiary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          const Spacer(),
          Row(
            children: [
              Container(
                width: 100,
                height: 60,
                decoration: BoxDecoration(
                  color: tokens.inkTertiary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              const Spacer(),
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: tokens.inkTertiary.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            height: 40,
            decoration: BoxDecoration(
              color: tokens.inkTertiary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarouselIndicator extends StatelessWidget {
  const _CarouselIndicator({
    required this.count,
    required this.activeIndex,
    required this.reduceMotion,
    required this.semanticLabel,
  });

  final int count;
  final int activeIndex;
  final bool reduceMotion;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    return Semantics(
      key: const Key('carousel_pagination_indicator'),
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              key: Key('carousel_indicator_dot_$i'),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: i == activeIndex ? 22 : 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: i == activeIndex
                    ? tokens.paddy
                    : tokens.inkTertiary.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
        ],
      ),
    );
  }
}
