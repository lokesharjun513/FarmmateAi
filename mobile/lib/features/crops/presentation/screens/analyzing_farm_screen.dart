import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../providers/crop_provider.dart';
import '../../providers/crop_recommendation_provider.dart';
import '../crop_creation_outcome.dart';
import '../crop_form_utils.dart';
import 'crop_create_screen.dart';
import 'recommended_crops_screen.dart';

/// Screen 03 - Analyzing Your Farm.
///
/// Starts the existing AI crop recommendation request exactly once when the
/// screen opens, shows a calm analyzing state, and on success hands the
/// results to [RecommendedCropsScreen]. The farm and planned sowing date are
/// fixed for the whole request and never change here.
class AnalyzingFarmScreen extends StatefulWidget {
  const AnalyzingFarmScreen({
    super.key,
    required this.farm,
    required this.sowingDate,
    required this.provider,
    required this.cropProvider,
  });

  final FarmModel farm;
  final DateTime sowingDate;
  final CropRecommendationProvider provider;
  final CropProvider cropProvider;

  @override
  State<AnalyzingFarmScreen> createState() => _AnalyzingFarmScreenState();
}

enum _AnalysisPhase { idle, loading, success, error, empty }

class _AnalyzingFarmScreenState extends State<AnalyzingFarmScreen> {
  bool _requestStarted = false;
  bool _navigatedToResults = false;
  bool _navigatedAway = false;

  _AnalysisPhase get _phase {
    final provider = widget.provider;

    if (provider.isInitialLoading) {
      return _AnalysisPhase.loading;
    }

    if (provider.hasLoaded && provider.recommendedCrops.isNotEmpty) {
      return _AnalysisPhase.success;
    }

    if (provider.hasError) {
      return _AnalysisPhase.error;
    }

    if (provider.hasLoaded && provider.recommendedCrops.isEmpty) {
      return _AnalysisPhase.empty;
    }

    return _AnalysisPhase.idle;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _startRequest();
    });
  }

  /// Starts the recommendation request exactly once per screen lifetime.
  void _startRequest() {
    if (_requestStarted || _navigatedAway) {
      return;
    }

    _requestStarted = true;

    widget.provider.loadRecommendations(
      widget.farm.id,
      plannedSowingDate: widget.sowingDate,
    );
  }

  /// Retry after an error or a canceled run. Always re-fires with this
  /// screen's farm and date (the provider may have been cleared).
  void _retry() {
    if (_navigatedAway) {
      return;
    }

    _requestStarted = true;

    widget.provider.loadRecommendations(
      widget.farm.id,
      plannedSowingDate: widget.sowingDate,
      forceRefresh: true,
    );
  }

  Future<void> _goToResults() async {
    if (_navigatedToResults || !mounted) {
      return;
    }

    _navigatedToResults = true;

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RecommendedCropsScreen(
          farm: widget.farm,
          sowingDate: widget.sowingDate,
          provider: widget.provider,
          cropProvider: widget.cropProvider,
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    // Chain the outcome upward: `true` means a crop season was saved.
    // Otherwise return to Screen 02 with farm + date preserved.
    Navigator.of(context).pop(result == true);
  }

  Future<void> _enterManually() async {
    if (_navigatedAway || !mounted) {
      return;
    }

    // Invalidate any in-flight request so a late AI response cannot
    // navigate away while the manual flow is open.
    widget.provider.clear();
    _navigatedAway = true;

    final cropProvider = widget.cropProvider;

    final outcome = await Navigator.of(context).push<CropCreationOutcome>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          value: cropProvider,
          child: CropCreateScreen(
            farm: widget.farm,
            initialCropName: '',
            initialSowingDate: widget.sowingDate,
          ),
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    if (outcome?.cropWasSaved ?? false) {
      Navigator.of(context).pop(true);
      return;
    }

    // Returned without saving: come back to the analyzing screen in the
    // idle (canceled) state so the user can try again.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _navigatedAway = false;
      _requestStarted = false;
    });
  }

  void _handleBack() {
    if (_navigatedAway) {
      return;
    }

    // Cancel/invalidate any pending request when leaving this screen.
    widget.provider.clear();
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final phase = _phase;

    if (phase == _AnalysisPhase.success) {
      // Navigate once the results are ready. Guarded so rebuilds from the
      // provider cannot double-navigate.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _goToResults();
      });
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _handleBack();
        }
      },
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        appBar: AppBar(
          backgroundColor: colors.systemBackground,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            key: const Key('analyzing_back_button'),
            onPressed: _handleBack,
            icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
          ),
          title: Text(
            context.l10n.t('analyzingTitle'),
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
              final currentPhase = _phase;

              if (currentPhase == _AnalysisPhase.success) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _goToResults();
                });
              }

              return SingleChildScrollView(
                key: const Key('analyzing_scroll'),
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  FarmMateMetrics.screenMargin,
                  8,
                  FarmMateMetrics.screenMargin,
                  24,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _RobotIllustration(),
                        const SizedBox(height: 18),
                        _AnalysisStatusCard(
                          phase: currentPhase,
                          onRetry: _retry,
                          onChooseManually: _enterManually,
                        ),
                        const SizedBox(height: 18),
                        _FarmSummaryCard(
                          farm: widget.farm,
                          sowingDate: widget.sowingDate,
                        ),
                        const SizedBox(height: 20),
                        // The manual entry stays available while the
                        // request is in flight (spec: usable during the
                        // request).
                        SizedBox(
                          height: 50,
                          child: OutlinedButton.icon(
                            key: const Key('analyzing_manual_entry_button'),
                            onPressed: _enterManually,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.primaryAction,
                              backgroundColor: Colors.transparent,
                              side: BorderSide(
                                color: colors.primaryAction,
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(
                              context.l10n.t('analyzingEnterManually'),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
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

/// Premium AI robot illustration.
///
/// IMPORTANT: the required illustration asset
/// `assets/images/ai/farmmate_ai_robot.webp` does not exist in this repo, so
/// this widget draws a procedural placeholder (mint blob, white robot head,
/// glowing teal eyes, leaf sprout). It is NOT the reference artwork. Swap
/// `_RobotIllustration`'s body for the bundled WebP once the asset is added.
class _RobotIllustration extends StatelessWidget {
  const _RobotIllustration();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const Key('analyzing_robot_illustration'),
      width: 184,
      height: 184,
      child: CustomPaint(painter: _RobotPainter()),
    );
  }
}

class _RobotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final robotGreen = const Color(0xFF075E35);
    final mint = const Color(0xFFE7F2E8);
    final mintDeep = const Color(0xFFD6EBD8);
    final faceDark = const Color(0xFF0C2E22);
    final teal = const Color(0xFF14B8A6);

    // ---- Soft organic mint background blob (overlapping circles) ----
    final blobPaint = Paint()..color = mint;
    canvas.drawCircle(center.translate(-34, -18), 40, blobPaint);
    canvas.drawCircle(center.translate(34, -18), 40, blobPaint);
    canvas.drawCircle(center.translate(-42, 22), 36, blobPaint);
    canvas.drawCircle(center.translate(42, 22), 36, blobPaint);
    canvas.drawCircle(center.translate(0, 30), 44, blobPaint);
    canvas.drawCircle(center.translate(0, -2), 46, blobPaint);

    final blobDeepPaint = Paint()..color = mintDeep;
    canvas.drawCircle(center.translate(0, 34), 34, blobDeepPaint);

    // ---- White robot head ----
    final headRect = Rect.fromCenter(
      center: center.translate(0, 8),
      width: 92,
      height: 84,
    );
    final headPath = Path()
      ..addRRect(RRect.fromRectAndRadius(headRect, const Radius.circular(30)));

    // Soft shadow under the head.
    final shadowPaint = Paint()..color = Colors.black.withValues(alpha: 0.06);
    canvas.drawPath(headPath.shift(const Offset(0, 4)), shadowPaint);

    canvas.drawPath(headPath, Paint()..color = Colors.white);

    // ---- Dark digital face panel ----
    final faceRect = Rect.fromCenter(
      center: center.translate(0, 12),
      width: 46,
      height: 40,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(faceRect, const Radius.circular(12)),
      Paint()..color = faceDark,
    );

    // ---- Glowing teal eyes ----
    final eyeGlowPaint = Paint()..color = teal.withValues(alpha: 0.35);
    final eyePaint = Paint()..color = teal;

    for (final dx in [-13.0, 13.0]) {
      final eyeCenter = center.translate(dx, 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: eyeCenter, width: 18, height: 18),
          const Radius.circular(9),
        ),
        eyeGlowPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: eyeCenter, width: 11, height: 15),
          const Radius.circular(5.5),
        ),
        eyePaint,
      );
    }

    // ---- Mouth ----
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center.translate(0, 30),
          width: 16,
          height: 4.5,
        ),
        const Radius.circular(2.25),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );

    // ---- Leaf sprout on the head ----
    final stem = Path()
      ..moveTo(center.dx, center.dy - 34)
      ..cubicTo(
        center.dx - 2,
        center.dy - 44,
        center.dx + 2,
        center.dy - 48,
        center.dx,
        center.dy - 54,
      );
    canvas.drawPath(
      stem,
      Paint()
        ..color = robotGreen
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );

    final leafPaint = Paint()..color = const Color(0xFF3AA76C);
    final leftLeaf = Path()
      ..moveTo(center.dx - 1, center.dy - 46)
      ..cubicTo(
        center.dx - 18,
        center.dy - 54,
        center.dx - 24,
        center.dy - 46,
        center.dx - 20,
        center.dy - 36,
      )
      ..cubicTo(
        center.dx - 12,
        center.dy - 40,
        center.dx - 4,
        center.dy - 42,
        center.dx - 1,
        center.dy - 46,
      )
      ..close();
    canvas.drawPath(leftLeaf, leafPaint);

    final rightLeaf = Path()
      ..moveTo(center.dx + 1, center.dy - 46)
      ..cubicTo(
        center.dx + 18,
        center.dy - 54,
        center.dx + 24,
        center.dy - 46,
        center.dx + 20,
        center.dy - 36,
      )
      ..cubicTo(
        center.dx + 12,
        center.dy - 40,
        center.dx + 4,
        center.dy - 42,
        center.dx + 1,
        center.dy - 46,
      )
      ..close();
    canvas.drawPath(rightLeaf, leafPaint);

    // ---- Sparkles ----
    final sparklePaint = Paint()..color = robotGreen.withValues(alpha: 0.5);
    final sparkles = [
      Offset(center.dx - 62, center.dy - 44),
      Offset(center.dx + 64, center.dy - 30),
      Offset(center.dx - 58, center.dy + 42),
      Offset(center.dx + 60, center.dy + 40),
    ];

    for (final sparkle in sparkles) {
      canvas.drawCircle(sparkle, 3, sparklePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Status area below the robot: heading, description, spinner, or the
/// error / empty / idle cards.
class _AnalysisStatusCard extends StatelessWidget {
  const _AnalysisStatusCard({
    required this.phase,
    required this.onRetry,
    required this.onChooseManually,
  });

  final _AnalysisPhase phase;
  final VoidCallback onRetry;
  final VoidCallback onChooseManually;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    switch (phase) {
      case _AnalysisPhase.loading:
        return Column(
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: colors.primaryAction,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.t('analyzingInProgress'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.t('analyzingInProgressBody'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
        );

      case _AnalysisPhase.error:
        return _AnalysisMessageCard(
          key: const Key('analyzing_error'),
          title: l10n.t('analyzingErrorTitle'),
          message: l10n.t('analyzingErrorMessage'),
          primaryLabel: l10n.t('analyzingTryAgain'),
          primaryIcon: Icons.refresh_rounded,
          onPrimary: onRetry,
          secondaryLabel: l10n.t('analyzingEnterManually'),
          onSecondary: onChooseManually,
        );

      case _AnalysisPhase.empty:
        return _AnalysisMessageCard(
          key: const Key('analyzing_empty'),
          title: l10n.t('analyzingEmptyTitle'),
          message: l10n.t('analyzingEmptyMessage'),
          primaryLabel: l10n.t('analyzingTryAgain'),
          primaryIcon: Icons.refresh_rounded,
          onPrimary: onRetry,
          secondaryLabel: l10n.t('analyzingEnterManually'),
          onSecondary: onChooseManually,
        );

      case _AnalysisPhase.idle:
        return _AnalysisMessageCard(
          key: const Key('analyzing_idle'),
          title: l10n.t('analyzingIdleTitle'),
          message: l10n.t('analyzingIdleMessage'),
          primaryLabel: l10n.t('analyzingTryAgain'),
          primaryIcon: Icons.play_arrow_rounded,
          onPrimary: onRetry,
          secondaryLabel: l10n.t('analyzingEnterManually'),
          onSecondary: onChooseManually,
        );

      case _AnalysisPhase.success:
        // Rendered only transiently before navigation to the results screen.
        return const SizedBox.shrink();
    }
  }
}

class _AnalysisMessageCard extends StatelessWidget {
  const _AnalysisMessageCard({
    super.key,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
  });

  final String title;
  final String message;
  final String primaryLabel;
  final IconData primaryIcon;
  final VoidCallback onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              key: const Key('analyzing_retry_button'),
              onPressed: onPrimary,
              icon: Icon(primaryIcon, size: 18),
              label: Text(
                primaryLabel,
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
              key: const Key('analyzing_status_manual_button'),
              onPressed: onSecondary,
              child: Text(secondaryLabel),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fixed summary of the selected farm and planned sowing date.
class _FarmSummaryCard extends StatelessWidget {
  const _FarmSummaryCard({required this.farm, required this.sowingDate});

  final FarmModel farm;
  final DateTime sowingDate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('analyzing_farm_summary'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.t('analyzingSelectedFarm').toUpperCase(),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.fillSubtle,
                ),
                child: Center(
                  child: Text(
                    _initials(farm.farmName),
                    style: TextStyle(
                      color: colors.primaryAction,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      farm.farmName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _shortLocation(farm),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _SummaryPill(
                          icon: Icons.landscape_outlined,
                          label: _areaLabel(farm),
                        ),
                        if (farm.soilType != null &&
                            farm.soilType!.trim().isNotEmpty)
                          _SummaryPill(
                            icon: Icons.layers_outlined,
                            label: farm.soilType!.trim(),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: colors.separator),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.event_rounded, color: colors.primaryAction, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.t('plannedSowingDate', {
                    'date': formatDate(sowingDate),
                  }),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();

    if (parts.isEmpty) {
      return 'F';
    }

    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }

    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  static String _shortLocation(FarmModel farm) {
    final parts = <String>[
      if (farm.village.trim().isNotEmpty) farm.village.trim(),
      if (farm.mandal.trim().isNotEmpty) farm.mandal.trim(),
    ];

    return parts.isEmpty ? farm.district.trim() : parts.join(' · ');
  }

  static String _areaLabel(FarmModel farm) {
    final unit = farm.landUnit.trim();
    final area = farm.landArea;
    final text = area == area.roundToDouble()
        ? area.toInt().toString()
        : area.toString();

    return '$text $unit';
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.primaryAction, size: 13),
          const SizedBox(width: 5),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
