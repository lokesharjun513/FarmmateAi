import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import 'glass_container.dart';
import 'liquid_farms_section.dart';
import 'liquid_view_models.dart';
import 'press_scale.dart';

/// "Crop Overview" section: header, non-blocking refresh/error states, an
/// illustrated empty state and a horizontal strip of glass crop cards.
///
/// Progress is always the schedule/plan completion supplied by the view
/// model - never a biological health score.
class LiquidCropOverview extends StatelessWidget {
  const LiquidCropOverview({
    super.key,
    required this.crops,
    required this.onAddCrop,
    required this.onViewAdvice,
    required this.onCropTap,
    this.isRefreshing = false,
    this.hasError = false,
    this.onRetry,
  });

  final List<CropCardView> crops;
  final VoidCallback onAddCrop;
  final VoidCallback onViewAdvice;
  final ValueChanged<String> onCropTap;
  final bool isRefreshing;
  final bool hasError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LiquidSectionHeader(
          title: l10n.t('lfCropOverview'),
          actionLabel: l10n.t('lfViewAdvice'),
          onAction: onViewAdvice,
        ),
        if (isRefreshing) ...[
          const SizedBox(height: DashboardMetrics.s2),
          Row(
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tokens.paddy,
                ),
              ),
              const SizedBox(width: DashboardMetrics.s2),
              Expanded(
                child: Text(
                  l10n.t('lfRefreshing'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardType.caption(tokens.inkTertiary),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: DashboardMetrics.s3),
        if (hasError) ...[
          _CropErrorCard(onRetry: onRetry),
          if (crops.isNotEmpty) const SizedBox(height: DashboardMetrics.s3),
        ],
        if (!hasError && crops.isEmpty)
          _EmptyCropsCard(onAddCrop: onAddCrop)
        else if (crops.isNotEmpty)
          _CropCardList(crops: crops, onCropTap: onCropTap),
      ],
    );
  }
}

class _CropCardList extends StatefulWidget {
  const _CropCardList({required this.crops, required this.onCropTap});

  final List<CropCardView> crops;
  final ValueChanged<String> onCropTap;

  @override
  State<_CropCardList> createState() => _CropCardListState();
}

class _CropCardListState extends State<_CropCardList> {
  final PageController _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final crops = widget.crops;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          // Every page shares the same bounded height, so cards keep equal
          // heights regardless of their data.
          height: _CropCard.heightFor(context),
          child: PageView.builder(
            key: const Key('crop_overview_page_view'),
            controller: _controller,
            physics: const BouncingScrollPhysics(),
            onPageChanged: (index) => setState(() => _page = index),
            itemCount: crops.length,
            itemBuilder: (context, index) {
              final crop = crops[index];

              return _CropCard(
                key: Key('crop_card_${crop.id}'),
                crop: crop,
                onTap: () => widget.onCropTap(crop.id),
              );
            },
          ),
        ),
        if (crops.length > 1) ...[
          const SizedBox(height: DashboardMetrics.s2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < crops.length; i++)
                AnimatedContainer(
                  key: Key('crop_page_indicator_$i'),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  width: i == _page ? 18 : 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: i == _page
                        ? tokens.paddy
                        : tokens.inkTertiary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CropCard extends StatelessWidget {
  const _CropCard({super.key, required this.crop, required this.onTap});

  final CropCardView crop;
  final VoidCallback onTap;

  /// Bounded page height shared by every card. Slots scale with the system
  /// text size and a small slack absorbs rounding.
  static double heightFor(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final textColumn = 44 * scale + 2 + 16 * scale + 2 + 16 * scale;
    final row = textColumn > 40 ? textColumn : 40.0;
    const padding = DashboardMetrics.s4 * 2;
    final pill = 24 * scale;
    final days = 18 * scale;
    final progressLabel = 16 * scale;
    final progress = progressLabel + 6 + 7;

    return padding +
        row +
        DashboardMetrics.s3 +
        pill +
        DashboardMetrics.s2 +
        days +
        (DashboardMetrics.s3 + 2) +
        progress +
        6;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    // Reserved slots scale with the system font size, so every card grows by
    // the same amount and stays identical in size.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final variety = crop.variety?.trim() ?? '';
    final season = (crop.seasonLabel ?? '').trim();
    final stage = crop.stage.trim();
    final days = _sowingDays(crop.daysSinceSowing);

    return PressScale(
      child: _CropCardSurface(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _CropIconTile(),
                const SizedBox(width: DashboardMetrics.s2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Two-line title slot: short names leave the space
                      // reserved instead of pulling the rows below upward.
                      SizedBox(
                        height: 44 * scale,
                        child: Text(
                          crop.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: DashboardType.cardTitle(tokens.ink),
                        ),
                      ),
                      const SizedBox(height: 2),
                      SizedBox(
                        height: 16 * scale,
                        child: Text(
                          variety,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DashboardType.caption(tokens.inkSecondary),
                        ),
                      ),
                      const SizedBox(height: 2),
                      SizedBox(
                        height: 16 * scale,
                        child: Text(
                          season,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DashboardType.caption(tokens.inkTertiary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: DashboardMetrics.s3),
            SizedBox(
              height: 24 * scale,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _StagePill(
                  label: stage.isEmpty ? l10n.t('lfStageUnknown') : stage,
                ),
              ),
            ),
            const SizedBox(height: DashboardMetrics.s2),
            SizedBox(
              height: 18 * scale,
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 15,
                    color: tokens.inkTertiary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      days == 1
                          ? l10n.t('lfDaySinceSowing')
                          : l10n.t('lfDaysSinceSowing', {'count': days}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardType.caption(tokens.inkSecondary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DashboardMetrics.s3 + 2),
            _PlanProgress(percentage: crop.progressPercentage),
          ],
        ),
      ),
    );
  }
}

class _CropCardSurface extends StatelessWidget {
  const _CropCardSurface({required this.child, required this.onTap});

  final Widget child;
  final VoidCallback onTap;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final isDark = tokens.isDark;

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: isDark
              ? tokens.glassFill
              : Colors.white.withValues(alpha: 0.92),
          borderRadius: _radius,
          border: Border.all(
            color: isDark ? tokens.glassBorder : const Color(0xFFD5E2D9),
            width: 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: _radius,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(19),
            child: CustomPaint(
              foregroundPainter: _InnerShadowPainter(isDark: isDark),
              child: Padding(
                padding: const EdgeInsets.all(DashboardMetrics.s4),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Genuine inset shadow: a blurred stroke drawn inside the clipped card
/// bounds. Weighted to the lower-right for the shadow and the upper-left for
/// the highlight, both barely visible.
class _InnerShadowPainter extends CustomPainter {
  const _InnerShadowPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(19),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    final shadow = Paint()
      ..color = isDark ? const Color(0x33000000) : const Color(0x0D22352A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    canvas.save();
    canvas.translate(1.5, 1.5);
    canvas.drawRRect(rrect, shadow);
    canvas.restore();

    final highlight = Paint()
      ..color = isDark ? const Color(0x14FFFFFF) : const Color(0x66FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

    canvas.save();
    canvas.translate(-1.5, -1.5);
    canvas.drawRRect(rrect, highlight);
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InnerShadowPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

class _CropIconTile extends StatelessWidget {
  const _CropIconTile();

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: tokens.paddy.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExcludeSemantics(
        child: Icon(Icons.eco_outlined, color: tokens.paddy, size: 22),
      ),
    );
  }
}

class _StagePill extends StatelessWidget {
  const _StagePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.paddy.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DashboardType.caption(
          tokens.paddy,
        ).copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Plan completion only. A missing value is labelled honestly as
/// "No plan progress" instead of inventing a score - the track stays empty,
/// only its space is reserved so cards keep identical heights.
class _PlanProgress extends StatelessWidget {
  const _PlanProgress({required this.percentage});

  final int? percentage;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final value = percentage?.clamp(0, 100).toInt();

    final label = value == null
        ? l10n.t('lfNoPlanProgress')
        : l10n.t('lfPlanProgress');
    final percentLabel = value == null
        ? null
        : l10n.t('lfProgressValue', {
            'value': FarmNumbers.of(context).whole(value),
          });

    return Semantics(
      label: percentLabel == null ? label : '$label $percentLabel',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 16 * scale,
            child: Row(
              children: [
                if (value == null) ...[
                  Icon(
                    Icons.hourglass_empty_rounded,
                    size: 15,
                    color: tokens.inkTertiary,
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DashboardType.caption(
                      value == null ? tokens.inkTertiary : tokens.inkSecondary,
                    ),
                  ),
                ),
                if (percentLabel != null) ...[
                  const SizedBox(width: DashboardMetrics.s2),
                  Text(
                    percentLabel,
                    style: DashboardType.numeric(
                      tokens.ink,
                      size: 13,
                      weight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 7,
            child: value == null
                ? const SizedBox.shrink()
                : ClipRRect(
                    borderRadius: BorderRadius.circular(
                      DashboardMetrics.pillRadius,
                    ),
                    child: LinearProgressIndicator(
                      value: value / 100,
                      minHeight: 7,
                      backgroundColor: tokens.paddy.withValues(alpha: 0.14),
                      valueColor: AlwaysStoppedAnimation<Color>(tokens.paddy),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCropsCard extends StatelessWidget {
  const _EmptyCropsCard({required this.onAddCrop});

  final VoidCallback onAddCrop;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return GlassContainer(
      blurSigma: 0,
      shadows: false,
      borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 96,
            child: CustomPaint(painter: _CropRowsPainter(tokens: tokens)),
          ),
          const SizedBox(height: DashboardMetrics.s3),
          Text(
            l10n.t('lfReadyToGrow'),
            style: DashboardType.cardTitle(
              tokens.ink,
            ).copyWith(fontSize: 19, letterSpacing: -0.3),
          ),
          const SizedBox(height: DashboardMetrics.s1),
          Text(
            l10n.t('lfAddCropHint'),
            style: DashboardType.body(tokens.inkSecondary),
          ),
          const SizedBox(height: DashboardMetrics.s4),
          KeyedSubtree(
            key: const Key('home_plan_crop_button'),
            child: _PillButton(
              icon: Icons.add_rounded,
              label: l10n.t('lfAddCrop'),
              onTap: onAddCrop,
            ),
          ),
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final foreground = tokens.isDark ? tokens.background : Colors.white;

    return PressScale(
      child: Material(
        color: tokens.paddy,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: foreground),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CropErrorCard extends StatelessWidget {
  const _CropErrorCard({required this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return GlassContainer(
      blurSigma: 0,
      shadows: false,
      borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
      padding: const EdgeInsets.all(DashboardMetrics.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.turmeric.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: ExcludeSemantics(
              child: Icon(
                Icons.error_outline_rounded,
                size: 20,
                color: tokens.ink,
              ),
            ),
          ),
          const SizedBox(width: DashboardMetrics.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.t('lfCropsError'),
                  style: DashboardType.cardTitle(tokens.ink),
                ),
                const SizedBox(height: DashboardMetrics.s1),
                Text(
                  l10n.t('lfCropsErrorHint'),
                  style: DashboardType.body(tokens.inkSecondary),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: DashboardMetrics.s2),
                  TextButton(
                    key: const Key('home_advisor_retry_button'),
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.paddy,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      l10n.t('lfRetry'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

/// Sowing date can be unknown (unresolved farm timezone) or in the future;
/// both are clamped to 0 instead of showing a negative day count.
int _sowingDays(int? value) => value != null && value > 0 ? value : 0;

/// Seedling rows over soft field bands.
class _CropRowsPainter extends CustomPainter {
  const _CropRowsPainter({required this.tokens});

  final DashboardTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final groundY = h * 0.72;

    canvas.drawCircle(
      Offset(w * 0.82, h * 0.20),
      h * 0.12,
      Paint()..color = tokens.turmeric.withValues(alpha: 0.8),
    );

    for (var i = 0; i < 3; i++) {
      final y = groundY - h * 0.10 + i * h * 0.12;
      final band = Path()
        ..moveTo(-w * 0.02, y)
        ..quadraticBezierTo(w * 0.5, y - h * 0.08, w * 1.02, y + h * 0.02)
        ..lineTo(w * 1.02, h)
        ..lineTo(-w * 0.02, h)
        ..close();
      canvas.drawPath(
        band,
        Paint()
          ..color = tokens.paddy.withValues(
            alpha: (tokens.isDark ? 0.12 : 0.08) * (i + 1),
          ),
      );
    }

    final rowPaint = Paint()
      ..color = tokens.paddyDark.withValues(alpha: tokens.isDark ? 0.45 : 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 4; i++) {
      final y = groundY + i * h * 0.07;
      final row = Path()..moveTo(w * 0.06, y);
      row.quadraticBezierTo(w * 0.5, y - h * 0.03, w * 0.94, y);
      canvas.drawPath(row, rowPaint);
    }

    final stem = Paint()
      ..color = tokens.paddyDark
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final leaf = Paint()..color = tokens.paddy.withValues(alpha: 0.9);

    for (var i = 0; i < 4; i++) {
      final x = w * (0.20 + i * 0.19);
      final baseY = groundY - h * 0.02;
      final topY = baseY - h * (i.isEven ? 0.22 : 0.18);

      canvas.drawLine(Offset(x, baseY), Offset(x, topY), stem);

      canvas.save();
      canvas.translate(x, topY + h * 0.05);
      canvas.rotate(-0.6);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: w * 0.08, height: h * 0.07),
        leaf,
      );
      canvas.restore();

      canvas.save();
      canvas.translate(x, topY + h * 0.09);
      canvas.rotate(0.6);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: w * 0.08, height: h * 0.07),
        leaf,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CropRowsPainter oldDelegate) =>
      oldDelegate.tokens != tokens;
}
