import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../data/models/weather_model.dart';
import '../../data/models/weather_repository.dart';
import '../../presentation/weather_condition_resolver.dart';
import '../../presentation/weather_theme_resolver.dart';
import '../../presentation/weather_visual_theme.dart';
import '../../providers/weather_provider.dart';
import '../../weather_detail_context.dart';
import '../../widgets/live_location_clock.dart';
import '../../widgets/weather_glass_card.dart';
import '../../widgets/weather_icons.dart';
import '../../widgets/weather_widgets.dart';

/// Premium Weather Details screen — Phase 2.1 atmospheric glass UI.
///
/// Reached from a carousel card with a [WeatherDetailContext] (exact
/// location: farm or GPS) or, without one, from the standard
/// [WeatherProvider] chain. Renders the Apple-inspired dynamic weather
/// experience:
///
///   - Continuous mesh gradient background (LinearGradient + radial
///     highlights) across the full viewport — seamless during scrolling
///   - Minimal frosted-glass nav header: translucent circular back /
///     refresh controls, "Weather Details" title
///   - Compact location header: source chip, farm name, live local time,
///     short address — rendered directly on the atmospheric background
///   - Immersive side-by-side hero: large standalone icon / temperature +
///     condition + feels-like
///   - One frosted-glass panel with three equal measurement columns
///     (Humidity / Wind / Rain chance)
///   - Three equal glass cards for additional conditions (Pressure / UV /
///     Visibility), collapsing to 2-col or stacked on narrow screens
///   - Sun & Daylight premium card (golden sun-path arc)
///   - Expandable technical details at the bottom (collapsed by default)
///   - Source / freshness footer
///
/// Manual refresh force-bypasses the cache, keeps previous data visible
/// while in flight, distinguishes fresh / cached (rate-limited) /
/// failed outcomes, and pushes fresh results back to the originating
/// dashboard card via [WeatherDetailContext.onWeatherUpdated].
class WeatherDetailScreen extends StatefulWidget {
  const WeatherDetailScreen({
    super.key,
    this.initialContext,
    this.repository,
    this.now,
  });

  final WeatherDetailContext? initialContext;
  final WeatherRepository? repository;
  final DateTime Function()? now;

  @override
  State<WeatherDetailScreen> createState() => _WeatherDetailScreenState();
}

class _WeatherDetailScreenState extends State<WeatherDetailScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final WeatherRepository _detailRepository =
      widget.repository ?? WeatherRepository();

  late final AnimationController _spinController;

  /// Scroll-linked header scrim progress. A ValueNotifier avoids rebuilding
  /// the weather route on every scroll frame.
  final ValueNotifier<double> _headerScrim = ValueNotifier(0);

  DateTime Function() get _now => widget.now ?? utcNow;

  Timer? _phaseBoundaryTimer;

  int _requestId = 0;
  bool _isLoading = false;
  CurrentWeatherModel? _weather;
  String? _errorMessage;
  String? _refreshError;
  bool _lastRefreshWasStale = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    WidgetsBinding.instance.addObserver(this);
    ensureTimeZonesInitialized();
    _loadIfNeeded();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phaseBoundaryTimer?.cancel();
    _spinController.dispose();
    _headerScrim.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {});
    }
  }

  void _schedulePhaseBoundary(CurrentWeatherModel? weather) {
    _phaseBoundaryTimer?.cancel();
    _phaseBoundaryTimer = null;
    if (weather == null) return;

    final now = _now();
    final boundaries = <DateTime>[
      if (weather.sunrise != null) weather.sunrise!.toUtc(),
      if (weather.sunset != null) weather.sunset!.toUtc(),
      nextLocalMidnightUtc(now, weather.timezone),
    ].where((t) => t.isAfter(now)).toList()..sort();
    if (boundaries.isEmpty) return;

    _phaseBoundaryTimer = Timer(
      boundaries.first.difference(now) + const Duration(seconds: 1),
      () {
        if (mounted) setState(() {});
      },
    );
  }

  void _loadIfNeeded() {
    if (widget.initialContext != null) {
      _loadForContext(widget.initialContext!);
    } else {
      final provider = context.read<WeatherProvider>();
      if (!provider.hasWeather) {
        provider.loadCurrentWeather();
      }
    }
  }

  Future<void> _loadForContext(WeatherDetailContext ctx) async {
    if (_isLoading) return;

    if (!ctx.hasValidCoordinates) {
      setState(() {
        _weather = null;
        _isLoading = false;
        _errorMessage = 'updateFarmLocationForWeather';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _refreshError = null;
      _lastRefreshWasStale = false;
    });

    final requestId = ++_requestId;

    try {
      final weather = await _detailRepository.getCurrentWeather(
        latitude: ctx.latitude!,
        longitude: ctx.longitude!,
        location: ctx.label,
      );

      if (requestId != _requestId || !mounted) return;

      _weather = weather;
      _errorMessage = null;
      _schedulePhaseBoundary(weather);
    } catch (e) {
      if (requestId != _requestId || !mounted) return;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _refreshForContext(WeatherDetailContext ctx) async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
      _refreshError = null;
      _lastRefreshWasStale = false;
    });
    _spinController.repeat();

    final requestId = ++_requestId;

    try {
      final (weather, wasStale) = await _detailRepository.refreshCurrentWeather(
        latitude: ctx.latitude!,
        longitude: ctx.longitude!,
        location: ctx.label,
        forceRefresh: true,
      );

      if (requestId != _requestId || !mounted) return;

      _weather = weather;
      _errorMessage = null;
      _schedulePhaseBoundary(weather);
      _lastRefreshWasStale = wasStale;
      if (!wasStale) {
        ctx.onWeatherUpdated?.call(weather);
      }
    } catch (e) {
      if (requestId != _requestId || !mounted) return;
      _refreshError = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted && requestId == _requestId) {
        _spinController
          ..stop()
          ..value = 0;
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant WeatherDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.initialContext;
    final current = widget.initialContext;
    if (old?.latitude != current?.latitude ||
        old?.longitude != current?.longitude ||
        old?.source != current?.source ||
        old?.label != current?.label) {
      ++_requestId;
      _spinController
        ..stop()
        ..value = 0;
      _weather = null;
      _isLoading = false;
      _errorMessage = null;
      _refreshError = null;
      if (current != null) _loadForContext(current);
    }
  }

  WeatherVisualTheme _resolveTheme(CurrentWeatherModel? weather) {
    if (weather == null) {
      return WeatherVisualTheme.unknown;
    }
    final kind = weatherKindFrom(
      weatherCode: weather.weatherCode,
      weatherCondition: weather.weatherCondition,
    );
    final phase = WeatherThemeResolver.dayPhase(
      sunriseUtc: weather.sunrise,
      sunsetUtc: weather.sunset,
      ianaTimezone: weather.timezone,
      nowUtc: _now(),
      fetchedAt: weather.fetchedAt,
      lastUpdated: weather.lastUpdated,
    );
    return WeatherThemeResolver.resolve(kind, phase);
  }

  @override
  Widget build(BuildContext context) {
    final hasContext = widget.initialContext != null;
    final weather = hasContext
        ? _weather
        : context.watch<WeatherProvider>().weather;
    final theme = _resolveTheme(weather);
    final animate = !MediaQuery.disableAnimationsOf(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: theme.statusBarIconBrightness,
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: theme.statusBarIconBrightness,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // Layer 1: full-viewport continuous gradient (keyed so the
            // theme test can read LinearGradient colors).
            Positioned.fill(
              child: AnimatedContainer(
                key: const Key('weather_gradient_background'),
                duration: animate
                    ? FarmMotion.duration(context)
                    : Duration.zero,
                curve: FarmMotion.enter,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: theme.gradientColors,
                  ),
                ),
              ),
            ),
            // Layer 2: soft radial mesh highlights.
            Positioned.fill(
              child: CustomPaint(
                painter: _MeshPainter(colors: theme.gradientColors),
              ),
            ),
            // Layer 3: light contrast scrim (not a heavy black veil).
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: theme.scrimTopAlpha),
                      Colors.transparent,
                      Colors.black.withValues(
                        alpha: theme.scrimBottomAlpha * 0.25,
                      ),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
            // Content.
            NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth != 0 ||
                    notification.metrics.axis != Axis.vertical) {
                  return false;
                }
                if (notification is ScrollUpdateNotification ||
                    notification is ScrollStartNotification) {
                  final progress = FarmMotion.enter.transform(
                    (notification.metrics.pixels / 140).clamp(0.0, 1.0),
                  );
                  if ((_headerScrim.value - progress).abs() > 0.01) {
                    _headerScrim.value = progress;
                  }
                }
                return false;
              },
              child: CustomScrollView(
                slivers: [
                  _buildSliverAppBar(context, theme),
                  SliverSafeArea(
                    top: false,
                    sliver: SliverToBoxAdapter(
                      child: _buildBody(context, weather, theme),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSliverAppBar(BuildContext context, WeatherVisualTheme theme) {
    final hasContext = widget.initialContext != null;
    final provider = hasContext ? null : context.watch<WeatherProvider>();
    final refreshing = hasContext ? _isLoading : (provider?.isLoading ?? false);
    final l10n = context.l10n;
    final top = theme.gradientColors.first;
    final header = top.computeLuminance() > .15
        ? Color.alphaBlend(Colors.black38, top)
        : top;

    return ValueListenableBuilder<double>(
      valueListenable: _headerScrim,
      builder: (_, progress, _) => SliverAppBar(
        // Scroll-linked tinted scrim behind the title and glass controls:
        // prevents scrolled content from showing through, without blur.
        backgroundColor: header.withValues(alpha: 0.96 * progress),
        systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: theme.statusBarIconBrightness,
        ),
        surfaceTintColor: Colors.transparent,
        pinned: true,
        expandedHeight: 0,
        titleSpacing: 4,
        leading: _GlassIconButton(
          theme: theme,
          tooltip: l10n.t('back'),
          icon: Icons.arrow_back_rounded,
          onPressed: () => context.pop(),
        ),
        title: Text(
          l10n.t('weatherDetails'),
          style: TextStyle(
            color: theme.primaryForeground,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _GlassIconButton(
              theme: theme,
              buttonKey: const Key('weather_detail_refresh'),
              tooltip: refreshing
                  ? l10n.t('refreshingEllipsis')
                  : l10n.t('refreshWeather'),
              icon: Icons.refresh_rounded,
              iconChild: RotationTransition(
                turns: _spinController,
                child: Icon(
                  Icons.refresh_rounded,
                  size: 22,
                  color: theme.iconColor,
                ),
              ),
              onPressed: refreshing
                  ? null
                  : hasContext
                  ? () => _refreshForContext(widget.initialContext!)
                  : () => context.read<WeatherProvider>().loadCurrentWeather(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CurrentWeatherModel? weather,
    WeatherVisualTheme theme,
  ) {
    final hasContext = widget.initialContext != null;

    if (hasContext) {
      if (_isLoading && weather == null) {
        return _DetailSkeleton(theme: theme);
      }
      if (weather != null) {
        return _WeatherDetailContent(
          weather: weather,
          detailContext: widget.initialContext,
          theme: theme,
          refreshStale: _lastRefreshWasStale,
          refreshError: _refreshError,
          now: _now,
        );
      }
      return _buildEmpty(
        theme: theme,
        onRetry: () => _loadForContext(widget.initialContext!),
        errorMessage: _errorMessage == 'updateFarmLocationForWeather'
            ? context.l10n.t('farmNoLocationSaved')
            : _errorMessage,
      );
    }

    final provider = context.watch<WeatherProvider>();
    if (weather == null) {
      return _buildEmpty(
        theme: theme,
        onRetry: provider.isLoading
            ? null
            : () => provider.loadCurrentWeather(),
        isLoading: provider.isLoading,
        errorMessage: provider.errorMessage == 'updateFarmLocationForWeather'
            ? context.l10n.t('farmNoLocationSaved')
            : provider.errorMessage,
      );
    }

    return _WeatherDetailContent(
      weather: weather,
      provider: provider,
      theme: theme,
      now: _now,
    );
  }

  Widget _buildEmpty({
    required WeatherVisualTheme theme,
    VoidCallback? onRetry,
    bool isLoading = false,
    String? errorMessage,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 48),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: theme.glassSurface,
              shape: BoxShape.circle,
              border: Border.all(color: theme.glassBorder),
            ),
            child: Icon(
              Icons.cloud_off_rounded,
              size: 34,
              color: theme.iconColor,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            l10n.t('noWeatherData'),
            style: TextStyle(
              color: theme.primaryForeground,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.t('noWeatherDataHint'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.secondaryForeground,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            key: const Key('weather_detail_load_button'),
            onPressed: isLoading ? null : onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(
              isLoading ? l10n.t('loadingEllipsis') : l10n.t('loadWeather'),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF1C1C1E),
              disabledBackgroundColor: Colors.white.withValues(alpha: 0.6),
              disabledForegroundColor: const Color(0xFF636366),
            ),
          ),
          if (errorMessage != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.critical.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colors.critical.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 20,
                    color: colors.critical,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      errorMessage,
                      style: TextStyle(
                        color: colors.critical,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Background mesh painter
// ---------------------------------------------------------------------------

class _MeshPainter extends CustomPainter {
  const _MeshPainter({required this.colors});

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final longest = size.longestSide;

    void blob(Offset center, double radiusScale, Color color, double alpha) {
      final paint = Paint()
        ..shader = ui.Gradient.radial(center, longest * radiusScale, [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ]);
      canvas.drawRect(Offset.zero & size, paint);
    }

    // Three soft highlights from the current palette — positions are
    // fractions of the viewport so the mesh scales with any screen.
    blob(
      Offset(size.width * 0.85, size.height * 0.16),
      0.55,
      colors.length > 1 ? colors[1] : colors.first,
      0.45,
    );
    blob(
      Offset(size.width * 0.10, size.height * 0.52),
      0.60,
      colors.length > 2 ? colors[2] : colors.first,
      0.38,
    );
    blob(
      Offset(size.width * 0.78, size.height * 0.94),
      0.65,
      colors.first,
      0.42,
    );
  }

  @override
  bool shouldRepaint(_MeshPainter old) => old.colors != colors;
}

// ---------------------------------------------------------------------------
// Translucent header button
// ---------------------------------------------------------------------------

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.theme,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.buttonKey,
    this.iconChild,
  });

  final WeatherVisualTheme theme;
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final Key? buttonKey;
  final Widget? iconChild;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: iconChild ?? Icon(icon, size: 22, color: theme.iconColor),
      style: IconButton.styleFrom(
        backgroundColor: theme.glassSurface,
        side: BorderSide(color: theme.glassBorder),
        shape: const CircleBorder(),
        minimumSize: const Size(48, 48),
        fixedSize: const Size(48, 48),
        padding: EdgeInsets.zero,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Detail content
// ---------------------------------------------------------------------------

class _WeatherDetailContent extends StatelessWidget {
  const _WeatherDetailContent({
    required this.weather,
    required this.theme,
    this.provider,
    this.detailContext,
    this.refreshStale = false,
    this.refreshError,
    this.now,
  });

  final CurrentWeatherModel weather;
  final WeatherVisualTheme theme;
  final WeatherProvider? provider;
  final WeatherDetailContext? detailContext;
  final bool refreshStale;
  final String? refreshError;
  final DateTime Function()? now;

  bool get _isDaytime {
    final phase = WeatherThemeResolver.dayPhase(
      sunriseUtc: weather.sunrise,
      sunsetUtc: weather.sunset,
      ianaTimezone: weather.timezone,
      nowUtc: (now ?? utcNow)(),
      fetchedAt: weather.fetchedAt,
      lastUpdated: weather.lastUpdated,
    );
    return phase == WeatherDayPhase.day;
  }

  // ---- Location header (directly on background) ----

  Widget _buildLocationHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Farm / location name
          Text(
            _locationTitle(context),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.primaryForeground,
              fontSize: 27,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.5,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 6),
          // Live local time + date for selected weather location
          LiveLocationClock(timezone: weather.timezone, theme: theme, now: now),
          // Short address (farm cards only)
          if (_shortAddress().isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 14,
                  color: theme.secondaryForeground,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    _shortAddress(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.secondaryForeground,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (weather.lastUpdated != null) ...[
            const SizedBox(height: 5),
            Text(
              context.l10n.t('observedTime', {
                'time': formatWeatherTime(
                  weather.lastUpdated!,
                  weather.timezone,
                ),
              }),
              style: TextStyle(
                color: theme.secondaryForeground,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---- Hero section ----

  Widget _buildHero(BuildContext context) {
    final l10n = context.l10n;
    final condition = _localizedCondition(
      context,
      weather.weatherCode,
      weather.weatherCondition,
    );
    final today = _todayForecast;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: WeatherGlassCard(
        theme: theme,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          children: [
            WeatherConditionIcon(
              kind: weatherKindFrom(
                weatherCode: weather.weatherCode,
                weatherCondition: weather.weatherCondition,
              ),
              isDay: _isDaytime,
              size: 88,
              weatherCode: weather.weatherCode,
              weatherCondition: weather.weatherCondition,
            ),
            Text(
              '${FarmNumbers.of(context).whole(weather.temperature)}°',
              key: const Key('weather_current_temperature'),
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 80,
                height: 0.98,
                fontWeight: FontWeight.w300,
                letterSpacing: -4,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              condition,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (weather.feelsLike != null) ...[
              const SizedBox(height: 4),
              Text(
                l10n.t('feelsLikeTemp', {
                  'temp': FarmNumbers.of(context).whole(weather.feelsLike!),
                }),
                style: TextStyle(
                  color: theme.secondaryForeground,
                  fontSize: 13,
                ),
              ),
            ],
            if (today?.maxTemperature != null ||
                today?.minTemperature != null) ...[
              const SizedBox(height: 12),
              Text(
                '${l10n.t('high')}: ${_temperature(context, today?.maxTemperature)}   '
                '${l10n.t('low')}: ${_temperature(context, today?.minTemperature)}',
                style: TextStyle(
                  color: theme.secondaryForeground,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---- Precipitation analysis ----

  Widget _buildPrecipitationAnalysis(BuildContext context) {
    final hour = _currentHourForecast;
    final today = _todayForecast;
    final l10n = context.l10n;
    return _sectionCard(
      context,
      title: l10n.t('precipitationAnalysis'),
      child: Column(
        children: [
          _metricGrid(context, [
            _MetricData(
              l10n.t('currentHourRainChance'),
              _percent(context, weather.currentHourRainProbability),
            ),
            _MetricData(
              l10n.t('dailyRainChance'),
              _percent(
                context,
                today?.rainProbability ?? weather.dailyRainProbability,
              ),
            ),
            _MetricData(
              l10n.t('currentPrecipitation'),
              _millimetres(context, weather.precipitation),
            ),
            _MetricData(
              l10n.t('hourlyPrecipitation'),
              _millimetres(context, hour?.rainfallMm),
            ),
            _MetricData(
              l10n.t('dailyPrecipitation'),
              _millimetres(context, today?.rainfallMm),
            ),
            _MetricData(
              l10n.t('providerRainIndicator'),
              today?.willItRain == null
                  ? l10n.t('unavailable')
                  : l10n.t(today!.willItRain! ? 'yes' : 'no'),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.t('rainIndicatorDisclaimer'),
              style: TextStyle(color: theme.secondaryForeground, fontSize: 11),
            ),
          ),
          const SizedBox(height: 16),
          _RainProbabilityChart(
            theme: theme,
            hours: _next24Hours,
            timezone: weather.timezone,
            now: now,
          ),
        ],
      ),
    );
  }

  // ---- Wind analysis ----

  Widget _buildWindAnalysis(BuildContext context) {
    final l10n = context.l10n;
    return _sectionCard(
      context,
      title: l10n.t('windAnalysis'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final metrics = _metricGrid(context, [
            _MetricData(
              l10n.t('windSpeed'),
              _millimetres(context, weather.windSpeed, unit: 'km/h'),
            ),
            _MetricData(
              l10n.t('windGust'),
              _millimetres(context, weather.windGust, unit: 'km/h'),
            ),
            _MetricData(
              l10n.t('windDirection'),
              _localizedWindDirection(context, weather.windDirection),
            ),
            _MetricData(
              l10n.t('windDegrees'),
              weather.windDegree == null
                  ? l10n.t('unavailable')
                  : '${weather.windDegree}°',
            ),
          ]);
          final compass = _WindCompass(
            theme: theme,
            degrees: weather.windDegree,
            label: l10n.t('windDirection'),
          );
          if (constraints.maxWidth < 360) {
            return Column(
              children: [
                metrics,
                const SizedBox(height: 14),
                Center(child: compass),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: metrics),
              const SizedBox(width: 14),
              compass,
            ],
          );
        },
      ),
    );
  }

  // ---- Atmospheric conditions ----

  Widget _buildAtmosphericConditions(BuildContext context) {
    final today = _todayForecast;
    final l10n = context.l10n;
    return _sectionCard(
      context,
      title: l10n.t('atmosphericConditions'),
      child: _metricGrid(context, [
        _MetricData(l10n.t('humidity'), _percent(context, weather.humidity)),
        _MetricData(
          l10n.t('averageHumidity'),
          _percent(context, today?.averageHumidity),
        ),
        _MetricData(
          l10n.t('pressure'),
          _millimetres(context, weather.pressure, unit: 'mb'),
        ),
        _MetricData(
          l10n.t('visibility'),
          _millimetres(context, weather.visibility, unit: 'km'),
        ),
        _MetricData(
          l10n.t('cloudCover'),
          _percent(context, weather.cloudCover),
        ),
        _MetricData(
          l10n.t('uvIndex'),
          weather.uvIndex == null
              ? l10n.t('unavailable')
              : FarmNumbers.of(context).whole(weather.uvIndex!),
        ),
      ]),
    );
  }

  // ---- Temperature summary ----

  Widget _buildTemperatureSummary(BuildContext context) {
    final today = _todayForecast;
    final l10n = context.l10n;
    return _sectionCard(
      context,
      title: l10n.t('temperatureSummary'),
      child: _metricGrid(context, [
        _MetricData(
          l10n.t('dewPoint'),
          _temperature(context, weather.dewPoint),
        ),
        _MetricData(
          l10n.t('heatIndex'),
          _temperature(context, weather.heatIndex),
        ),
        _MetricData(
          l10n.t('windChill'),
          _temperature(context, weather.windChill),
        ),
        _MetricData(
          l10n.t('high'),
          _temperature(context, today?.maxTemperature ?? weather.dailyHigh),
        ),
        _MetricData(
          l10n.t('low'),
          _temperature(context, today?.minTemperature ?? weather.dailyLow),
        ),
        _MetricData(
          l10n.t('dailyAverageTemperature'),
          _temperature(context, today?.averageTemperature),
        ),
      ]),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required String title,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: WeatherGlassCard(
        theme: theme,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: theme.secondaryForeground,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }

  Widget _metricGrid(BuildContext context, List<_MetricData> metrics) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final twoColumnWidth = (constraints.maxWidth - 10) / 2;
        final columns = twoColumnWidth / scale < 85 ? 1 : 2;
        final tileWidth = columns == 1 ? constraints.maxWidth : twoColumnWidth;
        return Wrap(
          spacing: 10,
          runSpacing: 12,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: tileWidth,
                child: _WeatherMetricTile(theme: theme, metric: metric),
              ),
          ],
        );
      },
    );
  }

  String _percent(BuildContext context, num? value) => value == null
      ? context.l10n.t('unavailable')
      : FarmNumbers.of(context).percent(value);

  String _millimetres(BuildContext context, num? value, {String unit = 'mm'}) =>
      value == null
      ? context.l10n.t('unavailable')
      : '${FarmNumbers.of(context).tenths(value)} $unit';

  String _temperature(BuildContext context, num? value) => value == null
      ? context.l10n.t('unavailable')
      : '${FarmNumbers.of(context).whole(value)}°';

  DailyForecastModel? get _todayForecast {
    final localNow = toFarmLocal((now ?? utcNow)(), weather.timezone);
    for (final day in weather.dailyForecast) {
      final localDate = toFarmLocal(day.date, weather.timezone);
      if (localDate.year == localNow.year &&
          localDate.month == localNow.month &&
          localDate.day == localNow.day) {
        return day;
      }
    }
    return null;
  }

  HourlyForecastModel? get _currentHourForecast {
    final current = (now ?? utcNow)().toUtc();
    for (final hour in weather.hourlyForecast) {
      final start = hour.time.toUtc();
      if (!start.isAfter(current) &&
          current.isBefore(start.add(const Duration(hours: 1)))) {
        return hour;
      }
    }
    return null;
  }

  List<HourlyForecastModel> get _next24Hours {
    final current = (now ?? utcNow)().toUtc();
    final start = DateTime.utc(
      current.year,
      current.month,
      current.day,
      current.hour,
    );
    return weather.hourlyForecast
        .where((hour) => !hour.time.toUtc().isBefore(start))
        .take(24)
        .toList(growable: false);
  }

  // ---- Hourly forecast ----

  Widget _buildHourlyForecast() {
    return _HourlyForecastSection(
      theme: theme,
      timezone: weather.timezone,
      hours: weather.hourlyForecast,
      now: now,
    );
  }

  // ---- Daily forecast ----

  Widget _buildDailyForecast() {
    return _DailyForecastSection(
      theme: theme,
      timezone: weather.timezone,
      days: weather.dailyForecast,
      now: now,
    );
  }

  // ---- Sun & Daylight ----

  Widget _buildSunSection() {
    final today = _todayForecast;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: SunDaylightCard(
        sunrise: today?.sunrise ?? weather.sunrise,
        sunset: today?.sunset ?? weather.sunset,
        timezone: weather.timezone,
        theme: theme,
        now: now,
      ),
    );
  }

  Widget _buildMoonSection(BuildContext context) {
    final today = _todayForecast;
    final l10n = context.l10n;
    return _sectionCard(
      context,
      title: l10n.t('moonAndAstronomy'),
      child: Row(
        children: [
          _MoonPhaseIllustration(
            phase: today?.moonPhase ?? weather.moonPhase,
            illumination: today?.moonIllumination ?? weather.moonIllumination,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _localizedMoonPhase(
                    context,
                    today?.moonPhase ?? weather.moonPhase,
                  ),
                  style: TextStyle(
                    color: theme.primaryForeground,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.t('moonIlluminationValue', {
                    'value':
                        (today?.moonIllumination ?? weather.moonIllumination) ==
                            null
                        ? l10n.t('unavailable')
                        : FarmNumbers.of(context).percent(
                            today?.moonIllumination ??
                                weather.moonIllumination!,
                          ),
                  }),
                  style: TextStyle(
                    color: theme.secondaryForeground,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _MoonTime(
                      theme: theme,
                      label: l10n.t('moonrise'),
                      time: today?.moonrise ?? weather.moonrise,
                      timezone: weather.timezone,
                    ),
                    _MoonTime(
                      theme: theme,
                      label: l10n.t('moonset'),
                      time: today?.moonset ?? weather.moonset,
                      timezone: weather.timezone,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- Technical details (collapsed) ----

  Widget _buildTechnicalDetails(BuildContext context) {
    final l10n = context.l10n;
    final latitude = detailContext?.latitude ?? weather.latitude;
    final longitude = detailContext?.longitude ?? weather.longitude;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: WeatherGlassCard(
        theme: theme,
        padding: EdgeInsets.zero,
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('weather_detail_technical'),
            tilePadding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
            childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            iconColor: theme.secondaryForeground,
            collapsedIconColor: theme.secondaryForeground,
            textColor: theme.secondaryForeground,
            collapsedTextColor: theme.secondaryForeground,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(
              l10n.t('technicalDetails'),
              style: TextStyle(
                color: theme.secondaryForeground,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            children: [
              _TechRow(
                label: l10n.t('requestedFarmCoordinates'),
                value: '${latitude.toString()}°, ${longitude.toString()}°',
                theme: theme,
              ),
              _TechRow(
                label: l10n.t('providerResolvedLocation'),
                value: weather.providerLocation ?? l10n.t('unavailable'),
                theme: theme,
              ),
              if (weather.providerLatitude != null ||
                  weather.providerLongitude != null)
                _TechRow(
                  label: l10n.t('providerCoordinates'),
                  value:
                      '${weather.providerLatitude?.toString() ?? '--'}°, '
                      '${weather.providerLongitude?.toString() ?? '--'}°',
                  theme: theme,
                ),
              _TechRow(
                label: l10n.t('providerRegion'),
                value: weather.providerRegion ?? l10n.t('unavailable'),
                theme: theme,
              ),
              _TechRow(
                label: l10n.t('providerCountry'),
                value: weather.providerCountry ?? l10n.t('unavailable'),
                theme: theme,
              ),
              _TechRow(
                label: l10n.t('timeZone'),
                value: weather.timezone ?? l10n.t('unknownLabel'),
                theme: theme,
              ),
              _TechRow(
                label: l10n.t('providerObservation'),
                value: weather.lastUpdated == null
                    ? l10n.t('unavailable')
                    : formatWeatherTime(weather.lastUpdated!, weather.timezone),
                theme: theme,
              ),
              _TechRow(
                label: l10n.t('providerFetch'),
                value: weather.fetchedAt == null
                    ? l10n.t('unavailable')
                    : formatWeatherTime(weather.fetchedAt!, weather.timezone),
                theme: theme,
              ),
              _TechRow(
                label: l10n.t('dataProvider'),
                value: 'WeatherAPI',
                theme: theme,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- Source / freshness footer ----

  Widget _buildSourceSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final warningColor = colors.isDark
        ? colors.warning
        : Color.lerp(colors.warning, Colors.white, 0.35)!;
    final criticalColor = colors.isDark
        ? colors.critical
        : Color.lerp(colors.critical, Colors.white, 0.25)!;

    final ctxSource = detailContext?.source;
    final isFarm = ctxSource != null
        ? ctxSource == WeatherDetailSource.farm
        : provider?.source == WeatherSource.farm;
    final locationLabel = isFarm
        ? l10n.t('homeFarmWeather')
        : l10n.t('currentLocation');
    final fetchTime = weather.fetchedAt ?? weather.lastUpdated;
    final fetchLabel = fetchTime != null
        ? (weather.timezone != null
              ? l10n.t('fetchedTime', {
                  'time': formatWeatherTime(fetchTime, weather.timezone),
                })
              : l10n.t('fetchedTime', {'time': _formatRelative(fetchTime)}))
        : l10n.t('fetchedPlaceholder');
    final age = fetchTime == null
        ? null
        : (now ?? utcNow)().toUtc().difference(fetchTime.toUtc());
    final freshness = refreshStale
        ? l10n.t('staleData')
        : age == null
        ? l10n.t('unavailable')
        : age <= const Duration(minutes: 15)
        ? l10n.t('freshData')
        : l10n.t('cachedData');

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '$locationLabel · $fetchLabel · ${l10n.t('freshness')}: $freshness',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.secondaryForeground,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (refreshStale) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 16, color: warningColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.t('rateLimited'),
                    style: TextStyle(
                      color: warningColor,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (refreshError != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 16,
                  color: criticalColor,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.t('refreshFailed', {'error': refreshError}),
                    style: TextStyle(
                      color: criticalColor,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---- Source / location helpers ----

  String _locationTitle(BuildContext context) {
    final l10n = context.l10n;
    final ctxSource = detailContext?.source;
    if (ctxSource != null) {
      final farmName = detailContext?.farmName;
      if (ctxSource == WeatherDetailSource.farm &&
          farmName != null &&
          farmName.trim().isNotEmpty) {
        return farmName.trim();
      }
      final label = _trimLocationSuffix(detailContext!.label);
      return label.isNotEmpty ? label : l10n.t('homeFarmLocation');
    }
    final location = _trimLocationSuffix(weather.location);
    return location.isNotEmpty ? location : l10n.t('unknownLocation');
  }

  String _shortAddress() {
    if (detailContext?.source != WeatherDetailSource.farm) return '';
    final label = detailContext!.label.trim();
    if (label.isEmpty) return '';
    final parts = label
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length >= 3) {
      return '${parts.first}, ${parts[2]}';
    }
    return '';
  }

  static String _trimLocationSuffix(String location) {
    final trimmed = location.trim();
    if (trimmed.toLowerCase().endsWith(', india')) {
      return trimmed.substring(0, trimmed.length - 7).trim();
    }
    return trimmed;
  }

  String _formatRelative(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  // ---- Builder ----

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildLocationHeader(context),
        const SizedBox(height: 14),
        _buildHero(context),
        const SizedBox(height: 18),
        _buildHourlyForecast(),
        _buildDailyForecast(),
        _buildPrecipitationAnalysis(context),
        _buildWindAnalysis(context),
        _buildAtmosphericConditions(context),
        _buildTemperatureSummary(context),
        _buildSunSection(),
        _buildMoonSection(context),
        _buildTechnicalDetails(context),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _buildSourceSection(context),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Supporting widgets
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Forecasts
// ---------------------------------------------------------------------------

class _HourlyForecastSection extends StatelessWidget {
  const _HourlyForecastSection({
    required this.theme,
    required this.timezone,
    required this.hours,
    this.now,
  });

  final WeatherVisualTheme theme;
  final String? timezone;
  final List<HourlyForecastModel> hours;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final nowUtc = (now ?? utcNow)().toUtc();
    final currentStart = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
      nowUtc.hour,
    );
    final currentIndex = hours.indexWhere(
      (hour) => hour.time.toUtc().isAtSameMomentAs(currentStart),
    );
    final localToday = toFarmLocal(nowUtc, timezone);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeading(context, theme, 'hourlyForecast'),
          const SizedBox(height: 10),
          if (hours.isEmpty)
            _ForecastUnavailable(theme: theme)
          else
            SingleChildScrollView(
              key: const Key('weather_hourly_forecast'),
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.zero,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0; index < hours.length; index++) ...[
                      if (index > 0) const SizedBox(width: 8),
                      Builder(
                        builder: (context) {
                          final hour = hours[index];
                          final local = toFarmLocal(hour.time, timezone);
                          final selected = index == currentIndex;
                          final differentDay =
                              local.year != localToday.year ||
                              local.month != localToday.month ||
                              local.day != localToday.day;
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: Key(
                                'weather_hour_${hour.time.toUtc().toIso8601String()}',
                              ),
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => _showHourlyDetails(
                                context,
                                theme,
                                hour,
                                timezone,
                              ),
                              child: Container(
                                width: 70,
                                constraints: const BoxConstraints(
                                  minHeight: 136,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(
                                    alpha: selected ? 0.22 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: selected
                                        ? theme.primaryForeground.withValues(
                                            alpha: 0.55,
                                          )
                                        : theme.glassBorder,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      selected
                                          ? context.l10n.t('nowLabel')
                                          : _hourLabel(
                                              context,
                                              local,
                                              showDate: differentDay,
                                            ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: theme.primaryForeground,
                                        fontSize: 11,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    WeatherConditionIcon(
                                      kind: weatherKindFrom(
                                        weatherCode:
                                            hour.weatherCode ??
                                            CurrentWeatherModel
                                                .weatherCodeMissing,
                                        weatherCondition: hour.weatherCondition,
                                      ),
                                      isDay: local.hour >= 6 && local.hour < 18,
                                      size: 25,
                                      weatherCode: hour.weatherCode,
                                      weatherCondition: hour.weatherCondition,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      _temperatureValue(
                                        context,
                                        hour.temperature,
                                      ),
                                      style: TextStyle(
                                        color: theme.primaryForeground,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      hour.rainProbability == null
                                          ? context.l10n.t('unavailable')
                                          : FarmNumbers.of(
                                              context,
                                            ).percent(hour.rainProbability!),
                                      style: TextStyle(
                                        color: theme.secondaryForeground,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (hours.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                context.l10n.t('tapHourDetails'),
                style: TextStyle(
                  color: theme.secondaryForeground,
                  fontSize: 11,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DailyForecastSection extends StatelessWidget {
  const _DailyForecastSection({
    required this.theme,
    required this.timezone,
    required this.days,
    this.now,
  });

  final WeatherVisualTheme theme;
  final String? timezone;
  final List<DailyForecastModel> days;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final localNow = toFarmLocal((now ?? utcNow)(), timezone);
    final temperatures = days
        .expand((day) => [day.minTemperature, day.maxTemperature])
        .whereType<double>()
        .toList();
    final minimum = temperatures.isEmpty ? 0.0 : temperatures.reduce(math.min);
    final maximum = temperatures.isEmpty ? 0.0 : temperatures.reduce(math.max);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeading(context, theme, 'dailyForecast'),
          const SizedBox(height: 10),
          if (days.isEmpty)
            _ForecastUnavailable(theme: theme)
          else
            WeatherGlassCard(
              theme: theme,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(
                children: [
                  for (var index = 0; index < days.length; index++) ...[
                    _DailyForecastRow(
                      theme: theme,
                      day: days[index],
                      timezone: timezone,
                      isToday: _sameCalendarDay(
                        toFarmLocal(days[index].date, timezone),
                        localNow,
                      ),
                      minimum: minimum,
                      maximum: maximum,
                    ),
                    if (index != days.length - 1)
                      Divider(height: 1, color: theme.dividerColor),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DailyForecastRow extends StatelessWidget {
  const _DailyForecastRow({
    required this.theme,
    required this.day,
    required this.timezone,
    required this.isToday,
    required this.minimum,
    required this.maximum,
  });

  final WeatherVisualTheme theme;
  final DailyForecastModel day;
  final String? timezone;
  final bool isToday;
  final double minimum;
  final double maximum;

  @override
  Widget build(BuildContext context) {
    final local = toFarmLocal(day.date, timezone);
    final label = isToday
        ? context.l10n.t('today')
        : _weekdayLabel(context, local);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 62,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.primaryForeground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              WeatherConditionIcon(
                kind: weatherKindFrom(
                  weatherCode:
                      day.weatherCode ?? CurrentWeatherModel.weatherCodeMissing,
                  weatherCondition: day.weatherCondition,
                ),
                isDay: true,
                size: 23,
                weatherCode: day.weatherCode,
                weatherCondition: day.weatherCondition,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _localizedCondition(
                    context,
                    day.weatherCode,
                    day.weatherCondition,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.secondaryForeground,
                    fontSize: 12,
                  ),
                ),
              ),
              Text(
                '${_tempLabel(context, day.minTemperature)} / ${_tempLabel(context, day.maxTemperature)}',
                style: TextStyle(
                  color: theme.primaryForeground,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          _TemperatureRangeBar(
            theme: theme,
            low: day.minTemperature,
            high: day.maxTemperature,
            minimum: minimum,
            maximum: maximum,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 5,
            children: [
              _DailyMetric(
                theme: theme,
                label: context.l10n.t('dailyAverageTemperature'),
                value: _temperatureValue(context, day.averageTemperature),
              ),
              _DailyMetric(
                theme: theme,
                label: context.l10n.t('rainChance'),
                value: _percentValue(context, day.rainProbability),
              ),
              _DailyMetric(
                theme: theme,
                label: context.l10n.t('rainfall'),
                value: _millimetresValue(context, day.rainfallMm),
              ),
              _DailyMetric(
                theme: theme,
                label: context.l10n.t('averageHumidity'),
                value: _percentValue(context, day.averageHumidity),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricData {
  const _MetricData(this.label, this.value);
  final String label;
  final String value;
}

class _WeatherMetricTile extends StatelessWidget {
  const _WeatherMetricTile({required this.theme, required this.metric});
  final WeatherVisualTheme theme;
  final _MetricData metric;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${metric.label}: ${metric.value}',
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: theme.glassSurface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: theme.glassBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              metric.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 18,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 3),
            Text(
              metric.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.secondaryForeground, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemperatureRangeBar extends StatelessWidget {
  const _TemperatureRangeBar({
    required this.theme,
    required this.low,
    required this.high,
    required this.minimum,
    required this.maximum,
  });
  final WeatherVisualTheme theme;
  final double? low;
  final double? high;
  final double minimum;
  final double maximum;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final span = maximum - minimum;
        if (low == null || high == null || span <= 0) {
          return Container(
            height: 4,
            decoration: BoxDecoration(
              color: theme.glassBorder,
              borderRadius: BorderRadius.circular(3),
            ),
          );
        }
        final left = ((low! - minimum) / span).clamp(0.0, 1.0);
        final width = ((high! - low!) / span).clamp(0.02, 1.0 - left);
        return SizedBox(
          height: 5,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.glassBorder,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Positioned(
                left: constraints.maxWidth * left,
                width: math.max(2, constraints.maxWidth * width),
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.accent,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DailyMetric extends StatelessWidget {
  const _DailyMetric({
    required this.theme,
    required this.label,
    required this.value,
  });
  final WeatherVisualTheme theme;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Text(
    '$label $value',
    style: TextStyle(color: theme.secondaryForeground, fontSize: 11),
  );
}

class _ForecastUnavailable extends StatelessWidget {
  const _ForecastUnavailable({required this.theme});
  final WeatherVisualTheme theme;

  @override
  Widget build(BuildContext context) => WeatherGlassCard(
    theme: theme,
    padding: const EdgeInsets.all(16),
    child: Text(
      context.l10n.t('unavailable'),
      style: TextStyle(color: theme.secondaryForeground, fontSize: 13),
    ),
  );
}

Widget _sectionHeading(
  BuildContext context,
  WeatherVisualTheme theme,
  String key,
) => Text(
  context.l10n.t(key),
  style: TextStyle(
    color: theme.primaryForeground,
    fontSize: 15,
    fontWeight: FontWeight.w600,
  ),
);

class _RainProbabilityChart extends StatelessWidget {
  const _RainProbabilityChart({
    required this.theme,
    required this.hours,
    required this.timezone,
    required this.now,
  });
  final WeatherVisualTheme theme;
  final List<HourlyForecastModel> hours;
  final String? timezone;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final available = hours
        .where((hour) => hour.rainProbability != null)
        .toList();
    if (available.isEmpty) return _ForecastUnavailable(theme: theme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.t('hourlyRainChart'),
          style: TextStyle(color: theme.secondaryForeground, fontSize: 12),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 76,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var index = 0; index < hours.length; index++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              height: hours[index].rainProbability == null
                                  ? 0
                                  : math.max(
                                      2,
                                      48 * hours[index].rainProbability! / 100,
                                    ),
                              decoration: BoxDecoration(
                                color: theme.accent.withValues(
                                  alpha: hours[index].rainProbability == null
                                      ? 0
                                      : 0.85,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          index % 6 == 0
                              ? _hourLabel(
                                  context,
                                  toFarmLocal(hours[index].time, timezone),
                                  showDate: false,
                                )
                              : '',
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                            color: theme.secondaryForeground,
                            fontSize: 8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

void _showHourlyDetails(
  BuildContext context,
  WeatherVisualTheme theme,
  HourlyForecastModel hour,
  String? timezone,
) {
  final local = toFarmLocal(hour.time, timezone);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: theme.gradientColors.last,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _localizedDate(context, local),
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            for (final metric in [
              _MetricData(
                context.l10n.t('temperature'),
                _temperatureValue(context, hour.temperature),
              ),
              _MetricData(
                context.l10n.t('rainChance'),
                _percentValue(context, hour.rainProbability),
              ),
              _MetricData(
                context.l10n.t('precipitation'),
                _millimetresValue(context, hour.rainfallMm),
              ),
              _MetricData(
                context.l10n.t('humidity'),
                _percentValue(context, hour.humidity),
              ),
              _MetricData(
                context.l10n.t('windSpeed'),
                _millimetresValue(context, hour.windSpeed, unit: 'km/h'),
              ),
              _MetricData(
                context.l10n.t('windGust'),
                _millimetresValue(context, hour.windGust, unit: 'km/h'),
              ),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        metric.label,
                        style: TextStyle(color: theme.secondaryForeground),
                      ),
                    ),
                    Text(
                      metric.value,
                      style: TextStyle(
                        color: theme.primaryForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _WindCompass extends StatelessWidget {
  const _WindCompass({
    required this.theme,
    required this.degrees,
    required this.label,
  });
  final WeatherVisualTheme theme;
  final int? degrees;
  final String label;

  @override
  Widget build(BuildContext context) {
    final compass = degrees == null
        ? context.l10n.t('unavailable')
        : '$degrees°';
    return Semantics(
      key: const Key('weather_wind_compass'),
      label: '$label: $compass',
      child: ExcludeSemantics(
        child: SizedBox(
          width: 84,
          height: 84,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: theme.glassBorder),
                ),
              ),
              Positioned(
                top: 5,
                child: Text(
                  context.l10n.t('windNorth'),
                  style: TextStyle(
                    color: theme.secondaryForeground,
                    fontSize: 9,
                  ),
                ),
              ),
              if (degrees != null)
                Transform.rotate(
                  angle: degrees! * math.pi / 180,
                  child: Icon(
                    Icons.navigation_rounded,
                    color: theme.accent,
                    size: 30,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoonTime extends StatelessWidget {
  const _MoonTime({
    required this.theme,
    required this.label,
    required this.time,
    required this.timezone,
  });
  final WeatherVisualTheme theme;
  final String label;
  final DateTime? time;
  final String? timezone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(color: theme.secondaryForeground, fontSize: 11),
      ),
      const SizedBox(height: 2),
      Text(
        time == null
            ? context.l10n.t('unavailable')
            : formatSunTime(time!, timezone),
        style: TextStyle(
          color: theme.primaryForeground,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _MoonPhaseIllustration extends StatelessWidget {
  const _MoonPhaseIllustration({
    required this.phase,
    required this.illumination,
  });
  final String? phase;
  final int? illumination;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${_localizedMoonPhase(context, phase)}, ${illumination == null ? context.l10n.t('unavailable') : FarmNumbers.of(context).percent(illumination!)}',
    child: ExcludeSemantics(
      child: CustomPaint(
        key: const Key('weather_moon_phase'),
        size: const Size.square(62),
        painter: _MoonPainter(illumination: illumination, phase: phase),
      ),
    ),
  );
}

class _MoonPainter extends CustomPainter {
  const _MoonPainter({required this.illumination, required this.phase});
  final int? illumination;
  final String? phase;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(radius, radius);
    final disc = Paint()..color = const Color(0xFFF4EBD5);
    final shadow = Paint()..color = const Color(0xFF202638);
    final fraction = ((illumination ?? 50).clamp(0, 100)) / 100;
    final waxing = (phase ?? '').toLowerCase().startsWith('waxing');
    final shift = (fraction * 2 - 1) * radius * (waxing ? 1 : -1);
    canvas.drawCircle(center, radius * 0.82, disc);
    canvas.drawCircle(
      Offset(center.dx + shift, center.dy),
      radius * 0.82,
      shadow,
    );
    canvas.drawCircle(
      center,
      radius * 0.82,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x88FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_MoonPainter old) =>
      old.illumination != illumination || old.phase != phase;
}

String _temperatureValue(BuildContext context, num? value) => value == null
    ? context.l10n.t('unavailable')
    : '${FarmNumbers.of(context).whole(value)}\u00B0';

String _tempLabel(BuildContext context, num? value) =>
    _temperatureValue(context, value);

String _percentValue(BuildContext context, num? value) => value == null
    ? context.l10n.t('unavailable')
    : FarmNumbers.of(context).percent(value);

String _millimetresValue(
  BuildContext context,
  num? value, {
  String unit = 'mm',
}) => value == null
    ? context.l10n.t('unavailable')
    : '${FarmNumbers.of(context).tenths(value)} $unit';

bool _sameCalendarDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _localizedDate(BuildContext context, DateTime date) {
  try {
    return DateFormat('EEE, d MMM', context.l10n.languageCode).format(date);
  } catch (_) {
    return '${date.day}/${date.month}';
  }
}

String _hourLabel(
  BuildContext context,
  DateTime local, {
  required bool showDate,
}) {
  try {
    return DateFormat(
      showDate ? 'EEE j' : 'j',
      context.l10n.languageCode,
    ).format(local);
  } catch (_) {
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return '${showDate ? '${_weekdayLabel(context, local)} ' : ''}$hour ${local.hour < 12 ? 'AM' : 'PM'}';
  }
}

String _weekdayLabel(BuildContext context, DateTime local) {
  try {
    return DateFormat.E(context.l10n.languageCode).format(local);
  } catch (_) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[local.weekday - 1];
  }
}

String _localizedCondition(BuildContext context, int? code, String fallback) {
  final kind = WeatherConditionResolver.classify(
    weatherCode: code ?? CurrentWeatherModel.weatherCodeMissing,
    weatherCondition: fallback,
  );
  final key = WeatherConditionResolver.localizationKey(kind);
  return key == null ? fallback : context.l10n.t(key);
}

String _localizedWindDirection(BuildContext context, String? raw) {
  final direction = (raw ?? '').trim().toUpperCase();
  if (direction.isEmpty) return context.l10n.t('unavailable');
  final key = switch (direction) {
    'N' => 'windN',
    'NNE' => 'windNNE',
    'NE' => 'windNE',
    'ENE' => 'windENE',
    'E' => 'windE',
    'ESE' => 'windESE',
    'SE' => 'windSE',
    'SSE' => 'windSSE',
    'S' => 'windS',
    'SSW' => 'windSSW',
    'SW' => 'windSW',
    'WSW' => 'windWSW',
    'W' => 'windW',
    'WNW' => 'windWNW',
    'NW' => 'windNW',
    'NNW' => 'windNNW',
    _ => null,
  };
  return key == null ? direction : context.l10n.t(key);
}

String _localizedMoonPhase(BuildContext context, String? raw) {
  final key = switch ((raw ?? '').toLowerCase()) {
    'new moon' => 'moonNew',
    'waxing crescent' => 'moonWaxingCrescent',
    'first quarter' => 'moonFirstQuarter',
    'waxing gibbous' => 'moonWaxingGibbous',
    'full moon' => 'moonFull',
    'waning gibbous' => 'moonWaningGibbous',
    'last quarter' || 'third quarter' => 'moonLastQuarter',
    'waning crescent' => 'moonWaningCrescent',
    _ => null,
  };
  return key == null
      ? (raw?.isNotEmpty == true ? raw! : context.l10n.t('unavailable'))
      : context.l10n.t(key);
}

class _TechRow extends StatelessWidget {
  const _TechRow({
    required this.label,
    required this.value,
    required this.theme,
  });

  final String label;
  final String value;
  final WeatherVisualTheme theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(
                color: theme.secondaryForeground.withValues(alpha: 0.8),
                fontSize: 12.5,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Loading skeleton
// ---------------------------------------------------------------------------

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton({required this.theme});

  final WeatherVisualTheme theme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 72,
            decoration: BoxDecoration(
              color: theme.skeletonColor,
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          const SizedBox(height: 24),
          Container(
            height: 220,
            decoration: BoxDecoration(
              color: theme.skeletonColor,
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          const SizedBox(height: 24),
          Container(
            height: 150,
            decoration: BoxDecoration(
              color: theme.skeletonColor,
              borderRadius: BorderRadius.circular(22),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 110,
            decoration: BoxDecoration(
              color: theme.skeletonColor,
              borderRadius: BorderRadius.circular(22),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 180,
            decoration: BoxDecoration(
              color: theme.skeletonColor,
              borderRadius: BorderRadius.circular(22),
            ),
          ),
        ],
      ),
    );
  }
}
