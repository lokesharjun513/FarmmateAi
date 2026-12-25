import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';

/// Progress band used by the signature farm-card background fill.
enum FarmProgressBand { empty, orange, blue, green }

FarmProgressBand farmProgressBand(int? percentage) {
  if (percentage == null || percentage <= 0) return FarmProgressBand.empty;
  if (percentage < 25) return FarmProgressBand.orange;
  if (percentage < 65) return FarmProgressBand.blue;
  return FarmProgressBand.green;
}

Color farmProgressAccent(int? percentage, FarmMateColors colors) {
  switch (farmProgressBand(percentage)) {
    case FarmProgressBand.empty:
    case FarmProgressBand.orange:
      return colors.orange;
    case FarmProgressBand.blue:
      return colors.blue;
    case FarmProgressBand.green:
      return colors.green;
  }
}

/// The signature farm card: the whole background is the progress indicator.
///
/// The filled area grows left to right with a soft trailing fade, clipped to
/// the card radius. There is no separate progress bar. A farm with no
/// activities stays neutral and says "No activities planned" instead of
/// showing a misleading 0%.
class FarmProgressCard extends StatelessWidget {
  const FarmProgressCard({super.key, required this.farm, this.onTap});

  final FarmTaskSummaryModel farm;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final progress = farm.progress;

    final percentage = progress.percentage;
    final fraction = ((percentage ?? 0) / 100).clamp(0.0, 1.0);

    final accent = farmProgressAccent(percentage, colors);

    final areaLabel = _areaLabel(context);

    return Semantics(
      button: onTap != null,
      label: _semanticsLabel(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
        child: Material(
          color: colors.surface,
          child: PressScale(
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 132),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: fraction),
                  duration: FarmMotion.duration(context),
                  curve: FarmMotion.enter,
                  builder: (context, value, child) {
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: _ProgressFill(
                            fraction: value,
                            accent: accent,
                            colors: colors,
                          ),
                        ),
                        child!,
                      ],
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      farm.farmName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ),
                                  if (farm.isPrimary) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.fillSubtle,
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Text(
                                        l10n.t('primaryBadge'),
                                        style: TextStyle(
                                          color: colors.textSecondary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: colors.textTertiary,
                              size: 22,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          areaLabel.isEmpty
                              ? farm.cropLabel
                              : '${farm.cropLabel} · $areaLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              percentage == null
                                  ? '--'
                                  : FarmNumbers.of(context).percent(percentage),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -1.2,
                                height: 1,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Text(
                                  percentage == null
                                      ? l10n.t('noActivitiesPlanned')
                                      : l10n.t('activitiesDone', {
                                          'completed': progress.completed,
                                          'total': progress.total,
                                        }),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (progress.today > 0)
                              _CountChip(
                                icon: Icons.today_rounded,
                                label: l10n.t('countToday', {
                                  'count': progress.today,
                                }),
                                color: colors.green,
                                textColor: colors.textPrimary,
                              ),
                            if (progress.overdue > 0)
                              _CountChip(
                                icon: Icons.warning_amber_rounded,
                                label: l10n.t('countOverdue', {
                                  'count': progress.overdue,
                                }),
                                color: colors.orange,
                                textColor: colors.textPrimary,
                              ),
                            if (progress.skipped > 0)
                              _CountChip(
                                icon: Icons.remove_circle_outline_rounded,
                                label: l10n.t('countSkipped', {
                                  'count': progress.skipped,
                                }),
                                color: colors.textTertiary,
                                textColor: colors.textSecondary,
                              ),
                          ],
                        ),
                      ],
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

  String _areaLabel(BuildContext context) {
    final area = farm.landArea;

    if (area == null || area <= 0) return '';

    final unit = farm.landUnit ?? context.l10n.t('acres');

    final formatted = FarmNumbers.of(context).area(area);

    return '$formatted $unit';
  }

  String _semanticsLabel(BuildContext context) {
    final progress = farm.progress;
    final l10n = context.l10n;

    if (progress.percentage == null) {
      return '${farm.farmName}, ${l10n.t('noActivitiesPlanned')}';
    }

    return '${farm.farmName}, ${l10n.t('progressSemantics', {'percentage': progress.percentage, 'completed': progress.completed, 'total': progress.total, 'overdue': progress.overdue})}';
  }
}

class _ProgressFill extends StatelessWidget {
  const _ProgressFill({
    required this.fraction,
    required this.accent,
    required this.colors,
  });

  final double fraction;
  final Color accent;
  final FarmMateColors colors;

  @override
  Widget build(BuildContext context) {
    if (fraction <= 0) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 4,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.55),
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(FarmMateMetrics.cardRadius),
            ),
          ),
        ),
      );
    }

    final startOpacity = colors.isDark ? 0.46 : 0.34;
    final midOpacity = colors.isDark ? 0.22 : 0.16;

    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: fraction,
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                accent.withValues(alpha: startOpacity),
                accent.withValues(alpha: midOpacity),
                accent.withValues(alpha: 0),
              ],
              stops: const [0, 0.72, 1],
            ),
          ),
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.textColor,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
