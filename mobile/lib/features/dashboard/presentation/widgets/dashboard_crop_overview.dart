import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/dashboard_model.dart';
import '../../../crops/data/models/crop_season_model.dart';
import '../../../crops/providers/crop_provider.dart';
import 'dashboard_icons.dart';
import 'dashboard_section_header.dart';

/// The "Crop Overview" section on the Home dashboard.
/// Shows active crops (plus the FarmMate advice block when there is an
/// active crop), or a single merged empty state inviting the user to
/// start a crop season.
class DashboardCropOverview extends StatelessWidget {
  const DashboardCropOverview({
    super.key,
    required this.onTapPlanCrop,
    required this.onTapCropDetails,
    required this.onTapAdvice,
    this.advisor,
    this.isRefreshing = false,
    this.onRetryAdvisor,
  });

  final VoidCallback onTapPlanCrop;
  final void Function(CropSeasonModel) onTapCropDetails;
  final VoidCallback onTapAdvice;
  final AdvisorDashboard? advisor;
  final bool isRefreshing;
  final Future<void> Function()? onRetryAdvisor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Consumer<CropProvider>(
      builder: (context, cropProvider, _) {
        final activeCrops = cropProvider.crops
            .where((crop) => crop.status == CropSeasonStatus.active)
            .toList(growable: false);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DashboardSectionHeader(
              title: l10n.t('cropOverview'),
              trailing: TextButton(
                key: const Key('home_crop_overview_view_all'),
                onPressed: onTapAdvice,
                style: TextButton.styleFrom(
                  foregroundColor: colors.primaryAction,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  l10n.t('viewAdvice'),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (activeCrops.isNotEmpty) ...[
              _ActiveCropList(crops: activeCrops, onTapCrop: onTapCropDetails),
              if (advisor != null) ...[
                const SizedBox(height: 12),
                _AdviceCard(
                  advisor: advisor!,
                  isRefreshing: isRefreshing,
                  onRetry: onRetryAdvisor,
                ),
              ],
            ] else
              _EmptyState(onTapPlanCrop: onTapPlanCrop),
          ],
        );
      },
    );
  }
}

/// FarmMate advisor summary — shown below active crops.
class _AdviceCard extends StatelessWidget {
  const _AdviceCard({
    required this.advisor,
    required this.isRefreshing,
    required this.onRetry,
  });

  final AdvisorDashboard advisor;
  final bool isRefreshing;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final unavailable = !advisor.isAvailable;

    final String title;
    final String summary;

    if (unavailable) {
      title = l10n.t('adviceUnavailable');
      summary = l10n.t('adviceUnavailableSummary');
    } else {
      title = l10n.t('farmMateAdvice');
      summary = advisor.hasRecommendation
          ? advisor.summary
          : l10n.t('noRecommendationNow');
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(
          alpha: colors.isDark ? 0.14 : 0.08,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DashboardGlyph(
                DashboardIconRole.cropAdvice,
                color: colors.primaryAction,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.primaryAction,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            summary,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 12.5,
              height: 1.5,
            ),
          ),
          if (unavailable && onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('home_advisor_retry_button'),
              onPressed: isRefreshing ? null : () => onRetry!(),
              style: TextButton.styleFrom(
                foregroundColor: colors.primaryAction,
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: isRefreshing
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.primaryAction,
                      ),
                    )
                  : DashboardGlyph(
                      DashboardIconRole.weatherRefresh,
                      size: 16,
                      color: colors.primaryAction,
                    ),
              label: Text(
                isRefreshing ? l10n.t('retrying') : l10n.t('tryAgain'),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActiveCropList extends StatelessWidget {
  const _ActiveCropList({required this.crops, required this.onTapCrop});

  final List<CropSeasonModel> crops;
  final void Function(CropSeasonModel) onTapCrop;

  @override
  Widget build(BuildContext context) {
    // Preview the first two active crops; any extras are reachable via
    // the farm crop screens / View Advice.
    final preview = crops.take(2).toList(growable: false);

    return Column(
      children: [
        for (final crop in preview) ...[
          _CropPreviewTile(crop: crop, onTap: () => onTapCrop(crop)),
          if (crop != preview.last) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _CropPreviewTile extends StatelessWidget {
  const _CropPreviewTile({required this.crop, required this.onTap});

  final CropSeasonModel crop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('home_active_crop_${crop.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.primaryAction.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: DashboardGlyph(
                    DashboardIconRole.cropPlaceholder,
                    color: colors.primaryAction,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        crop.cropName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${crop.season.label} ${crop.year}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                DashboardGlyph(
                  DashboardIconRole.weatherChevronRight,
                  color: colors.textTertiary,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty state shown when there are no active crops. Compact card with a
/// simple crop icon, short copy and a solid primary "+ Add Crop" button
/// (full-width below 360dp).
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onTapPlanCrop});

  final VoidCallback onTapPlanCrop;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 360;
          final button = FilledButton.icon(
            key: const Key('home_plan_crop_button'),
            onPressed: onTapPlanCrop,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primaryAction,
              foregroundColor: colors.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              minimumSize: const Size(48, 48),
            ),
            icon: DashboardGlyph(
              DashboardIconRole.add,
              size: 20,
              color: colors.onAccent,
            ),
            label: Text(
              l10n.t('addCrop'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          );

          final content = Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.primaryAction.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: DashboardGlyph(
                  DashboardIconRole.cropPlaceholder,
                  color: colors.primaryAction,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.t('readyToGrow'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.t('addCropHint'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [content, const SizedBox(height: 14), button],
            );
          }

          return Row(
            children: [
              Expanded(child: content),
              const SizedBox(width: 12),
              Align(alignment: Alignment.centerLeft, child: button),
            ],
          );
        },
      ),
    );
  }
}
