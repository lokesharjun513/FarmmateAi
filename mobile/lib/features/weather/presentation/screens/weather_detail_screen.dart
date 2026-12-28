import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../data/models/weather_model.dart';
import '../../data/models/weather_repository.dart';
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
      if (mounted) {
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
      if (mounted) {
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
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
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
        ],
      ),
    );
  }

  // ---- Hero section ----

  Widget _buildHero() {
    return WeatherHero(
      kind: weatherKindFrom(
        weatherCode: weather.weatherCode,
        weatherCondition: weather.weatherCondition,
      ),
      isDay: _isDaytime,
      temperature: weather.temperature,
      condition: weather.weatherCondition,
      feelsLike: weather.feelsLike,
      theme: theme,
      weatherCode: weather.weatherCode,
    );
  }

  // ---- Primary measurements ----

  Widget _buildPrimaryMeasurements(BuildContext context) {
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: WeatherGlassCard(
        theme: theme,
        padding: const EdgeInsets.symmetric(vertical: 12),
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final metrics = <Widget>[
              _PrimaryMetric(
                theme: theme,
                icon: Icons.water_drop_outlined,
                label: l10n.t('humidity'),
                value: weather.humidity == null
                    ? null
                    : FarmNumbers.of(context).whole(weather.humidity!),
                unit: weather.humidity != null ? '%' : '',
              ),
              _PrimaryMetric(
                theme: theme,
                icon: Icons.air_rounded,
                label: l10n.t('wind'),
                value: FarmNumbers.of(context).whole(weather.windSpeed),
                unit: 'km/h',
              ),
              _PrimaryMetric(
                theme: theme,
                icon: Icons.umbrella_rounded,
                label: l10n.t('rainChance'),
                value:
                    (weather.dailyRainProbability ?? weather.rainProbability) ==
                        null
                    ? null
                    : FarmNumbers.of(context).whole(
                        weather.dailyRainProbability ??
                            weather.rainProbability!,
                      ),
                unit:
                    (weather.dailyRainProbability ?? weather.rainProbability) !=
                        null
                    ? '%'
                    : '',
              ),
            ];
            if (constraints.maxWidth < 340 * scale) {
              return Column(
                children: [
                  for (var i = 0; i < metrics.length; i++) ...[
                    metrics[i],
                    if (i != metrics.length - 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Container(height: 1, color: theme.dividerColor),
                      ),
                  ],
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: metrics[0]),
                Container(width: 1, height: 52, color: theme.dividerColor),
                Expanded(child: metrics[1]),
                Container(width: 1, height: 52, color: theme.dividerColor),
                Expanded(child: metrics[2]),
              ],
            );
          },
        ),
      ),
    );
  }

  // ---- Additional conditions ----

  Widget _buildAdditionalConditions(BuildContext context) {
    final l10n = context.l10n;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final narrow = constraints.maxWidth < 360 * scale;

          Widget pressureCard() => _ConditionCard(
            theme: theme,
            icon: Icons.compress_rounded,
            label: l10n.t('pressure'),
            value: weather.pressure != null
                ? FarmNumbers.of(context).whole(weather.pressure!)
                : null,
            unit: weather.pressure != null ? 'mb' : '',
          );
          Widget uvCard() => _ConditionCard(
            theme: theme,
            icon: Icons.wb_sunny_outlined,
            label: l10n.t('uvIndex'),
            value: weather.uvIndex != null
                ? FarmNumbers.of(context).whole(weather.uvIndex!)
                : null,
            unit: '',
          );
          Widget visibilityCard() => _ConditionCard(
            theme: theme,
            icon: Icons.visibility_outlined,
            label: l10n.t('visibility'),
            value: weather.visibility != null
                ? FarmNumbers.of(context).whole(weather.visibility!)
                : null,
            unit: weather.visibility != null ? 'km' : '',
          );

          if (narrow) {
            return Column(
              children: [
                pressureCard(),
                const SizedBox(height: 8),
                uvCard(),
                const SizedBox(height: 8),
                visibilityCard(),
              ],
            );
          }

          if (constraints.maxWidth < 440 * scale) {
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(child: pressureCard()),
                    const SizedBox(width: 8),
                    Expanded(child: uvCard()),
                  ],
                ),
                const SizedBox(height: 8),
                visibilityCard(),
              ],
            );
          }

          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: pressureCard()),
                  const SizedBox(width: 8),
                  Expanded(child: uvCard()),
                  const SizedBox(width: 8),
                  Expanded(child: visibilityCard()),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // ---- Range metrics: high/low, wind direction, rainfall ----

  Widget _buildRangeMetrics(BuildContext context) {
    final l10n = context.l10n;
    final high = weather.dailyHigh;
    final low = weather.dailyLow;
    final windDirection = weather.windDirection;
    final rainfall = weather.precipitation;

    final cards = <Widget>[
      if (high != null || low != null)
        _ConditionCard(
          theme: theme,
          icon: Icons.thermostat_rounded,
          label: l10n.t('highLow'),
          value: [
            if (high != null) '${FarmNumbers.of(context).whole(high)}°',
            if (low != null) '${FarmNumbers.of(context).whole(low)}°',
          ].join(' / '),
          unit: '',
        ),
      if (windDirection != null)
        _WindDirectionCard(
          theme: theme,
          label: l10n.t('windDirection'),
          direction: windDirection,
        ),
      if (rainfall != null)
        _ConditionCard(
          theme: theme,
          icon: Icons.water_outlined,
          label: l10n.t('rainfall'),
          value: FarmNumbers.of(context).tenths(rainfall),
          unit: 'mm',
        ),
    ];

    if (cards.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final width = constraints.maxWidth;
          if (width < 360 * scale) {
            return Column(
              children: [
                for (final card in cards) ...[
                  card,
                  if (card != cards.last) const SizedBox(height: 8),
                ],
              ],
            );
          }

          // Three equal columns only when each localized label and value
          // have room. Otherwise wrap the third card onto its own row.
          final wrapLast = cards.length == 3 && width < 440 * scale;
          final row = Row(
            children: [
              for (final card in cards.take(wrapLast ? 2 : cards.length)) ...[
                if (card != cards.first) const SizedBox(width: 8),
                Expanded(child: card),
              ],
            ],
          );
          if (!wrapLast) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [row, const SizedBox(height: 8), cards.last],
          );
        },
      ),
    );
  }

  // ---- Hourly forecast ----

  Widget _buildHourlyForecast() {
    if (weather.hourlyForecast.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _HourlyForecastSection(
        theme: theme,
        timezone: weather.timezone,
        hours: weather.hourlyForecast,
        now: now,
      ),
    );
  }

  // ---- Daily forecast ----

  Widget _buildDailyForecast() {
    if (weather.dailyForecast.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: _DailyForecastSection(
        theme: theme,
        timezone: weather.timezone,
        days: weather.dailyForecast,
      ),
    );
  }

  // ---- Sun & Daylight ----

  Widget _buildSunSection() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SunDaylightCard(
        sunrise: weather.sunrise,
        sunset: weather.sunset,
        timezone: weather.timezone,
        theme: theme,
        now: now,
      ),
    );
  }

  // ---- Technical details (collapsed) ----

  Widget _buildTechnicalDetails(BuildContext context) {
    final l10n = context.l10n;
    final location = _trimLocationSuffix(weather.location);
    final providerLocation = weather.providerLocation;
    final showProvider =
        providerLocation != null &&
        providerLocation.trim().isNotEmpty &&
        providerLocation.trim() != location.trim();
    final hasCoords = weather.latitude != 0 || weather.longitude != 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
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
                label: l10n.t('fullAddress'),
                value: location,
                theme: theme,
              ),
              if (showProvider)
                _TechRow(
                  label: l10n.t('providerLocation'),
                  value: providerLocation,
                  theme: theme,
                ),
              if (hasCoords)
                _TechRow(
                  label: l10n.t('coordinates'),
                  value:
                      '${weather.latitude.toStringAsFixed(5)}°N, '
                      '${weather.longitude.toStringAsFixed(5)}°E',
                  theme: theme,
                ),
              _TechRow(
                label: l10n.t('timeZone'),
                value: weather.timezone ?? l10n.t('unknownLabel'),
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

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '$locationLabel · $fetchLabel',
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
      children: [
        _buildLocationHeader(context),
        const SizedBox(height: 20),
        _buildHero(),
        const SizedBox(height: 20),
        _buildPrimaryMeasurements(context),
        const SizedBox(height: 12),
        _buildAdditionalConditions(context),
        const SizedBox(height: 12),
        _buildRangeMetrics(context),
        const SizedBox(height: 20),
        _buildHourlyForecast(),
        _buildDailyForecast(),
        _buildSunSection(),
        const SizedBox(height: 14),
        _buildTechnicalDetails(context),
        const SizedBox(height: 12),
        _buildSourceSection(context),
        const SizedBox(height: 32),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Supporting widgets
// ---------------------------------------------------------------------------

class _PrimaryMetric extends StatelessWidget {
  const _PrimaryMetric({
    required this.theme,
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
  });

  final WeatherVisualTheme theme;
  final IconData icon;
  final String label;
  final String? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          icon,
          size: 20,
          color: theme.secondaryForeground.withValues(alpha: 0.85),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              text: value ?? '--',
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              children: [
                if (unit.isNotEmpty)
                  TextSpan(
                    text: ' $unit',
                    style: TextStyle(
                      color: theme.secondaryForeground,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: TextStyle(
            color: theme.secondaryForeground,
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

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

    final currentIndex = hours.indexWhere((hour) {
      final start = hour.time.toUtc();
      return !start.isAfter(nowUtc) &&
          nowUtc.isBefore(start.add(const Duration(hours: 1)));
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            context.l10n.t('hourlyForecast'),
            style: TextStyle(
              color: theme.primaryForeground,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 116,
          child: ListView.separated(
            key: const Key('weather_hourly_forecast'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: hours.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final hour = hours[index];
              final local = toFarmLocal(hour.time, timezone);
              final selected = index == currentIndex;

              return Container(
                width: 68,
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: selected ? 0.24 : 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: selected
                        ? theme.primaryForeground.withValues(alpha: 0.55)
                        : theme.dividerColor,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      selected
                          ? context.l10n.t('nowLabel')
                          : _hourLabel(local.hour),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.primaryForeground,
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    WeatherConditionIcon(
                      kind: weatherKindFrom(
                        weatherCode:
                            hour.weatherCode ??
                            CurrentWeatherModel.weatherCodeMissing,
                        weatherCondition: hour.weatherCondition,
                      ),
                      isDay: local.hour >= 6 && local.hour < 18,
                      size: 24,
                      color: theme.primaryForeground,
                      weatherCode: hour.weatherCode,
                      weatherCondition: hour.weatherCondition,
                    ),
                    Text(
                      '${FarmNumbers.of(context).whole(hour.temperature)}°',
                      style: TextStyle(
                        color: theme.primaryForeground,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      hour.rainProbability != null
                          ? FarmNumbers.of(
                              context,
                            ).percent(hour.rainProbability!)
                          : '--',
                      style: TextStyle(
                        color: theme.secondaryForeground,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DailyForecastSection extends StatelessWidget {
  const _DailyForecastSection({
    required this.theme,
    required this.timezone,
    required this.days,
  });

  final WeatherVisualTheme theme;
  final String? timezone;
  final List<DailyForecastModel> days;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.t('dailyForecast'),
            style: TextStyle(
              color: theme.primaryForeground,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          WeatherGlassCard(
            theme: theme,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            child: Column(
              children: [
                for (var index = 0; index < days.length; index++) ...[
                  _DailyForecastRow(
                    theme: theme,
                    day: days[index],
                    label: index == 0
                        ? context.l10n.t('today')
                        : _weekdayLabel(
                            toFarmLocal(days[index].date, timezone),
                          ),
                  ),
                  if (index != days.length - 1)
                    Divider(
                      height: 1,
                      thickness: 0.7,
                      color: theme.dividerColor,
                    ),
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
    required this.label,
  });

  final WeatherVisualTheme theme;
  final DailyForecastModel day;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.primaryForeground,
                fontSize: 14,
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
            size: 22,
            color: theme.primaryForeground,
            weatherCode:
                day.weatherCode ?? CurrentWeatherModel.weatherCodeMissing,
            weatherCondition: day.weatherCondition,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              day.weatherCondition,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: theme.secondaryForeground, fontSize: 13),
            ),
          ),
          if (day.rainProbability != null) ...[
            Text(
              FarmNumbers.of(context).percent(day.rainProbability!),
              style: TextStyle(color: theme.secondaryForeground, fontSize: 12),
            ),
            const SizedBox(width: 8),
          ],
          Text(
            '${FarmNumbers.of(context).whole(day.minTemperature)}° / ${FarmNumbers.of(context).whole(day.maxTemperature)}°',
            style: TextStyle(
              color: theme.primaryForeground,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String _hourLabel(int hour) {
  final normalized = hour % 24;
  final display = normalized % 12 == 0 ? 12 : normalized % 12;
  return '$display ${normalized < 12 ? 'AM' : 'PM'}';
}

String _weekdayLabel(DateTime local) {
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return names[local.weekday - 1];
}

class _ConditionCard extends StatelessWidget {
  const _ConditionCard({
    required this.theme,
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
  });

  final WeatherVisualTheme theme;
  final IconData icon;
  final String label;
  final String? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return WeatherGlassCard(
      theme: theme,
      padding: const EdgeInsets.all(14),
      borderRadius: const BorderRadius.all(Radius.circular(18)),
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: theme.secondaryForeground.withValues(alpha: 0.85),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      text: value ?? '--',
                      style: TextStyle(
                        color: theme.primaryForeground,
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      children: [
                        if (unit.isNotEmpty)
                          TextSpan(
                            text: ' $unit',
                            style: TextStyle(
                              color: theme.secondaryForeground,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 2,
                  style: TextStyle(
                    color: theme.secondaryForeground,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WindDirectionCard extends StatelessWidget {
  const _WindDirectionCard({
    required this.theme,
    required this.label,
    required this.direction,
  });

  final WeatherVisualTheme theme;
  final String label;
  final String direction;

  static const _bearings = <String, double>{
    'N': 0,
    'NNE': 22.5,
    'NE': 45,
    'ENE': 67.5,
    'E': 90,
    'ESE': 112.5,
    'SE': 135,
    'SSE': 157.5,
    'S': 180,
    'SSW': 202.5,
    'SW': 225,
    'WSW': 247.5,
    'W': 270,
    'WNW': 292.5,
    'NW': 315,
    'NNW': 337.5,
  };
  static const _aliases = <String, String>{
    'NORTH': 'N',
    'NORTHEAST': 'NE',
    'EAST': 'E',
    'SOUTHEAST': 'SE',
    'SOUTH': 'S',
    'SOUTHWEST': 'SW',
    'WEST': 'W',
    'NORTHWEST': 'NW',
  };

  @override
  Widget build(BuildContext context) {
    final displayDirection = direction.trim();
    final normalized = displayDirection.toUpperCase();
    final bearing = _bearings[normalized] ?? _bearings[_aliases[normalized]];
    return Semantics(
      key: const Key('weather_wind_compass'),
      label: '$label: $displayDirection',
      child: ExcludeSemantics(
        child: WeatherGlassCard(
          theme: theme,
          padding: const EdgeInsets.all(12),
          borderRadius: const BorderRadius.all(Radius.circular(18)),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                height: 38,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: theme.secondaryForeground.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: const SizedBox.expand(),
                    ),
                    Positioned(
                      top: 1,
                      child: Text(
                        'N',
                        style: TextStyle(
                          color: theme.secondaryForeground,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (bearing != null)
                      Transform.rotate(
                        angle: bearing * math.pi / 180,
                        child: Icon(
                          Icons.navigation_rounded,
                          size: 17,
                          color: theme.accent,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayDirection,
                      maxLines: 1,
                      style: TextStyle(
                        color: theme.primaryForeground,
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: 2,
                      style: TextStyle(
                        color: theme.secondaryForeground,
                        fontSize: 12,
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
