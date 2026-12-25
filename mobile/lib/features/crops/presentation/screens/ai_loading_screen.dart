import 'dart:async';
import 'dart:math' as math;

import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../providers/crop_recommendation_provider.dart';
import '../crop_form_utils.dart';

/// Screen 02 (refresh variant): dedicated full-screen AI loading experience
/// shown while a Re-recommend request runs.
///
/// Fires the existing [CropRecommendationProvider.loadRecommendations] with
/// `forceRefresh: true` exactly once, shows a calm animated AI illustration
/// with rotating informational status messages (the backend returns a single
/// synchronous response, so these are NOT progress stages), and pops itself
/// when fresh recommendations arrive. On failure it turns into an error card;
/// the previous recommendations are untouched in the provider, so the results
/// screen behind keeps showing them.
///
/// Only pops - it never pushes a second results screen, so the original
/// [RecommendedCropsScreen] stays the single instance in the navigation stack.
class RecommendationRefreshScreen extends StatefulWidget {
  const RecommendationRefreshScreen({
    super.key,
    required this.farm,
    required this.sowingDate,
    required this.provider,
  });

  final FarmModel farm;
  final DateTime sowingDate;
  final CropRecommendationProvider provider;

  @override
  State<RecommendationRefreshScreen> createState() =>
      _RecommendationRefreshScreenState();
}

class _RecommendationRefreshScreenState
    extends State<RecommendationRefreshScreen>
    with TickerProviderStateMixin {
  /// Informational rotating messages. The backend endpoint returns one
  /// synchronous response (no progress events), so these are explicitly NOT
  /// stages and carry no percentages. Keys are resolved at build time so the
  /// rotation itself stays context-free.
  static const List<String> _statusMessageKeys = [
    'aiRefreshReviewingFarm',
    'aiRefreshEvaluatingCrops',
    'aiRefreshSeasonWater',
    'aiRefreshPreparingResults',
  ];

  late final AnimationController _rotation;
  late final AnimationController _pulse;
  late final AnimationController _sparkle;

  Timer? _messageTimer;
  int _messageIndex = 0;
  bool _requestStarted = false;
  bool _popping = false;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    );
    _sparkle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_requestStarted) {
        _requestStarted = true;
        widget.provider.loadRecommendations(
          widget.farm.id,
          plannedSowingDate: widget.sowingDate,
          forceRefresh: true,
        );
      }
    });

    // Stop the animation loop as soon as the request finishes (success or
    // error): no infinite CPU/battery burn on a static screen.
    widget.provider.addListener(_onProviderChanged);
  }

  void _onProviderChanged() {
    if (!mounted) {
      return;
    }
    if (!widget.provider.isLoading) {
      _stopAnimations();
    }
  }

  bool _animationsStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_animationsStarted) {
      return;
    }
    _animationsStarted = true;
    _startAnimations();
  }

  void _stopAnimations() {
    _messageTimer?.cancel();
    _messageTimer = null;
    _rotation.stop();
    _pulse.stop();
    _sparkle.stop();
  }

  void _startAnimations() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      return;
    }
    _rotation.repeat();
    _pulse.repeat(reverse: true);
    _sparkle.repeat();
    _messageTimer ??= Timer.periodic(const Duration(milliseconds: 2600), (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _messageIndex = (_messageIndex + 1) % _statusMessageKeys.length;
      });
    });
  }

  void _retry() {
    _requestStarted = true;
    _startAnimations();
    widget.provider.loadRecommendations(
      widget.farm.id,
      plannedSowingDate: widget.sowingDate,
      forceRefresh: true,
    );
  }

  void _popWithResult(bool result) {
    if (_popping || !mounted) {
      return;
    }
    _popping = true;
    Navigator.of(context).pop(result);
  }

  @override
  void dispose() {
    widget.provider.removeListener(_onProviderChanged);
    _messageTimer?.cancel();
    _rotation.dispose();
    _pulse.dispose();
    _sparkle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return PopScope(
      canPop: !_popping,
      child: Scaffold(
        key: const Key('recommendation_refresh_screen'),
        backgroundColor: colors.systemBackground,
        appBar: AppBar(
          key: const Key('recommendation_refresh_app_bar'),
          backgroundColor: colors.systemBackground,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.fillSubtle,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                key: const Key('recommendation_refresh_back_button'),
                padding: EdgeInsets.zero,
                onPressed: () => Navigator.of(context).pop(false),
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: colors.textPrimary,
                  size: 21,
                ),
              ),
            ),
          ),
          title: Text(
            l10n.t('aiRefreshTitle'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          centerTitle: false,
        ),
        body: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: widget.provider,
            builder: (context, _) {
              final provider = widget.provider;
              final isLoading = provider.isLoading;
              final failed = provider.hasError;
              final hasFreshResults =
                  provider.hasLoaded && provider.recommendedCrops.isNotEmpty;

              // Pop only when the refresh request we started has finished with
              // fresh results. On the very first build _requestStarted is still
              // false, so the pre-existing recommendations must NOT trigger a
              // pop (they would close the screen before the request runs).
              final refreshCompleted =
                  _requestStarted && !isLoading && !failed && hasFreshResults;

              if (refreshCompleted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _popWithResult(true);
                });
              }

              final reduceMotion =
                  MediaQuery.maybeDisableAnimationsOf(context) ?? false;

              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: SingleChildScrollView(
                    key: const Key('recommendation_refresh_scroll'),
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(
                      FarmMateMetrics.screenMargin,
                      8,
                      FarmMateMetrics.screenMargin,
                      24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (isLoading) ...[
                          const SizedBox(height: 8),
                          AnimatedBuilder(
                            animation: Listenable.merge(
                              reduceMotion
                                  ? const <Listenable>[]
                                  : [_rotation, _pulse, _sparkle],
                            ),
                            builder: (context, _) {
                              return _AiChipIllustration(
                                rotation: reduceMotion
                                    ? 0
                                    : _rotation.value * 2 * math.pi,
                                pulse: reduceMotion ? 0.6 : _pulse.value,
                                sparkle: reduceMotion ? 0.5 : _sparkle.value,
                              );
                            },
                          ),
                          const SizedBox(height: 24),
                          Text(
                            l10n.t('aiRefreshGenerating'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.t('aiRefreshGeneratingBody'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 22),
                          _FarmContextCard(
                            farmName: widget.farm.farmName,
                            sowingDate: widget.sowingDate,
                          ),
                          const SizedBox(height: 20),
                          _StatusMessageRotator(
                            messageIndex: _messageIndex,
                            messages: [
                              for (final key in _statusMessageKeys) l10n.t(key),
                            ],
                          ),
                        ] else ...[
                          // A failed OR empty refresh keeps the previous
                          // recommendations in the provider, so both failure
                          // modes share one recovery card.
                          _RefreshStatusCard(
                            key: const Key('recommendation_refresh_error'),
                            title: failed
                                ? l10n.t('aiRefreshFailedTitle')
                                : l10n.t('aiRefreshEmptyTitle'),
                            message: l10n.t('aiRefreshStillAvailable'),
                            onRetry: _retry,
                            onBack: () => _popWithResult(false),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Compact card repeating the farm context during the refresh.
class _FarmContextCard extends StatelessWidget {
  const _FarmContextCard({required this.farmName, required this.sowingDate});

  final String farmName;
  final DateTime sowingDate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('recommendation_refresh_farm_card'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.landscape_rounded,
                color: colors.primaryAction,
                size: 16,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  farmName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Icon(
                Icons.calendar_today_outlined,
                color: colors.textSecondary,
                size: 13,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  context.l10n.t('plannedSowingDate', {
                    'date': formatDate(sowingDate),
                  }),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One rotating informational message with an indeterminate indicator.
class _StatusMessageRotator extends StatelessWidget {
  const _StatusMessageRotator({
    required this.messageIndex,
    required this.messages,
  });

  final int messageIndex;
  final List<String> messages;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final index = messageIndex.clamp(0, messages.length - 1);

    return Container(
      key: const Key('recommendation_refresh_messages'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: colors.primaryAction,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: FarmMotion.duration(context),
              switchInCurve: FarmMotion.enter,
              switchOutCurve: FarmMotion.exit.flipped,
              child: Text(
                messages[index],
                key: ValueKey<int>(index),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Error / empty state card with recovery actions.
class _RefreshStatusCard extends StatelessWidget {
  const _RefreshStatusCard({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
    required this.onBack,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        children: [
          Icon(Icons.wb_cloudy_outlined, color: colors.warning, size: 32),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              key: const Key('recommendation_refresh_retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                l10n.t('aiRefreshTryAgain'),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: TextButton(
              key: const Key('recommendation_refresh_back'),
              onPressed: onBack,
              child: Text(l10n.t('aiRefreshBack')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Premium animated AI illustration: pulsing glow, slowly rotating dashed
/// ring, AI chip with a sparkle glyph, leaves and floating sparkles.
/// Procedural (no image assets, no animation package) and token-coloured so it
/// stays legible in light and dark mode.
class _AiChipIllustration extends StatelessWidget {
  const _AiChipIllustration({
    required this.rotation,
    required this.pulse,
    required this.sparkle,
  });

  final double rotation;
  final double pulse;
  final double sparkle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return SizedBox(
      key: const Key('recommendation_refresh_illustration'),
      width: 200,
      height: 200,
      child: CustomPaint(
        painter: _AiChipPainter(
          rotation: rotation,
          pulse: pulse,
          sparkle: sparkle,
          primary: colors.primaryAction,
          chip: colors.isDark ? colors.surfaceSecondary : colors.primaryAction,
          accent: colors.orange,
          teal: colors.blue,
          leaf: colors.green,
          onChip: colors.onAccent,
        ),
      ),
    );
  }
}

class _AiChipPainter extends CustomPainter {
  _AiChipPainter({
    required this.rotation,
    required this.pulse,
    required this.sparkle,
    required this.primary,
    required this.chip,
    required this.accent,
    required this.teal,
    required this.leaf,
    required this.onChip,
  });

  final double rotation;
  final double pulse;
  final double sparkle;
  final Color primary;
  final Color chip;
  final Color accent;
  final Color teal;
  final Color leaf;
  final Color onChip;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // ---- Pulsing glow behind the chip ----
    final glowRadius = 52.0 + pulse * 14;
    final glowPaint = Paint()
      ..color = primary.withValues(alpha: 0.10 + pulse * 0.05);
    canvas.drawCircle(center, glowRadius, glowPaint);
    canvas.drawCircle(
      center,
      glowRadius + 10,
      Paint()..color = primary.withValues(alpha: 0.08 * (1 - pulse * 0.4)),
    );

    // ---- Rotating dashed outer ring ----
    final ringPaint = Paint()
      ..color = primary.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    const dashCount = 26;
    const dashLength = 7.0;
    const ringRadius = 82.0;
    const gapAngle = (2 * math.pi) / dashCount;
    for (var i = 0; i < dashCount; i++) {
      final startAngle = rotation + i * gapAngle;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: ringRadius),
        startAngle,
        (dashLength / ringRadius).clamp(0.0, gapAngle * 0.72),
        false,
        ringPaint,
      );
    }

    // ---- Inner subtle static ring ----
    canvas.drawCircle(
      center,
      66,
      Paint()
        ..color = primary.withValues(alpha: 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // ---- AI chip ----
    final chipRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 88, height: 88),
      const Radius.circular(26),
    );
    canvas.drawRRect(chipRect, Paint()..color = chip);

    // Chip border glow highlight.
    canvas.drawRRect(
      chipRect.deflate(3),
      Paint()
        ..color = onChip.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Sparkle (4-point star) glyph on the chip.
    final sparklePaint = Paint()..color = accent;
    final sx = center.dx;
    final sy = center.dy;
    final d = 16.0;
    final path = Path()
      ..moveTo(sx, sy - d)
      ..quadraticBezierTo(sx + d * 0.22, sy - d * 0.22, sx + d, sy)
      ..quadraticBezierTo(sx + d * 0.22, sy + d * 0.22, sx, sy + d)
      ..quadraticBezierTo(sx - d * 0.22, sy + d * 0.22, sx - d, sy)
      ..quadraticBezierTo(sx - d * 0.22, sy - d * 0.22, sx, sy - d)
      ..close();
    canvas.drawPath(path, sparklePaint);

    // Two tiny circuit pins on the right edge.
    final pinPaint = Paint()
      ..color = teal.withValues(alpha: 0.85)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx + 41, center.dy - 10),
      Offset(center.dx + 48, center.dy - 10),
      pinPaint,
    );
    canvas.drawLine(
      Offset(center.dx + 41, center.dy + 10),
      Offset(center.dx + 48, center.dy + 10),
      pinPaint,
    );

    // ---- Leaves at the ring base ----
    final leafPaint = Paint()..color = leaf;
    final leafCenter = center.translate(0, 74);
    for (final dir in [-1.0, 1.0]) {
      final leafPath = Path()
        ..moveTo(leafCenter.dx, leafCenter.dy)
        ..quadraticBezierTo(
          leafCenter.dx + dir * 22,
          leafCenter.dy - 8,
          leafCenter.dx + dir * 30,
          leafCenter.dy + 6,
        )
        ..quadraticBezierTo(
          leafCenter.dx + dir * 16,
          leafCenter.dy + 12,
          leafCenter.dx,
          leafCenter.dy,
        )
        ..close();
      canvas.drawPath(leafPath, leafPaint);
    }

    // ---- Floating sparkles (rise + fade with the sparkle animation) ----
    final floatT = (sparkle * 2 * math.pi) + 1.57;
    final sparkleDots = [
      Offset(center.dx - 78, center.dy - 52),
      Offset(center.dx + 80, center.dy - 34),
      Offset(center.dx - 70, center.dy + 46),
      Offset(center.dx + 72, center.dy + 40),
    ];
    for (var i = 0; i < sparkleDots.length; i++) {
      final phase = floatT + i * 1.2;
      final alpha = ((phase + math.pi) % (2 * math.pi)) - math.pi;
      final opacity = (1 - alpha.abs() / math.pi).clamp(0.0, 0.7);
      final rise = math.sin(phase) * 3.0;
      final dot = sparkleDots[i] + Offset(0, -rise);
      canvas.drawCircle(
        dot,
        3,
        Paint()..color = primary.withValues(alpha: opacity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AiChipPainter oldDelegate) {
    return oldDelegate.rotation != rotation ||
        oldDelegate.pulse != pulse ||
        oldDelegate.sparkle != sparkle ||
        oldDelegate.primary != primary ||
        oldDelegate.chip != chip;
  }
}
