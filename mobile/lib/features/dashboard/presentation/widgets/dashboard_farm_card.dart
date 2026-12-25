import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../crops/providers/crop_provider.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../providers/dashboard_provider.dart';
import 'dashboard_icons.dart';

/// "My Farms" section header: title + farm count + View All action.
/// (The Add Farm CTA lives in the empty-state card, not here.)
class DashboardMyFarmsHeader extends StatelessWidget {
  const DashboardMyFarmsHeader({
    super.key,
    required this.farmCount,
    required this.onViewAll,
    this.summary,
  });

  final int farmCount;
  final VoidCallback onViewAll;
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTitleRow(context),
        if (summary != null) ...[
          const SizedBox(height: 4),
          Text(
            summary!,
            key: const Key('home_farm_summary'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w400,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTitleRow(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.t('myFarms'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (farmCount > 0) ...[
          // Flexible + FittedBox lets the trailing chip/button group
          // scale down gracefully on narrow screens / large text scales
          // (e.g. 320dp at 1.5x) instead of overflowing.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    farmCount == 1
                        ? l10n.t('farmCountOne', {'count': farmCount})
                        : l10n.t('farmCountMany', {'count': farmCount}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    key: const Key('home_my_farms_view_all'),
                    onPressed: onViewAll,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.primaryAction,
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      l10n.t('viewAll'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Minimal farm card used on the Home dashboard.
///
/// Compact composition: farm icon, name, location, primary indicator,
/// overflow menu, a thin divider, then land area / crop count / task
/// count in three equal columns. No photos, no nested colored metric
/// boxes.
class DashboardFarmCard extends StatelessWidget {
  const DashboardFarmCard({
    super.key,
    required this.farm,
    required this.onViewDetails,
    required this.onEditFarm,
    required this.onDeleteFarm,
  });

  final FarmModel farm;
  final VoidCallback onViewDetails;
  final VoidCallback onEditFarm;
  final VoidCallback onDeleteFarm;

  /// Short readable address: village + district (e.g., "Ramapuram,
  /// Nellore") when the label is the long "Village, Mandal, District,
  /// State" form; otherwise the label itself.
  String _locationText(BuildContext context) {
    final label = farm.locationLabel.trim();
    if (label.isEmpty) {
      return context.l10n.t('noLocationSet');
    }
    final parts = label
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length >= 3) {
      return '${parts.first}, ${parts[2]}';
    }
    return label;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    // Active crop count for this farm comes from the crop provider's
    // per-farm groups; pending task total is the dashboard's aggregate.
    final activeCrops = context
        .watch<CropProvider>()
        .groups
        .where((group) => group.farm.id == farm.id)
        .fold<int>(0, (sum, group) => sum + group.activeCropCount);
    final pendingTasks =
        context.watch<DashboardProvider>().dashboard?.stats.pendingTasks ?? 0;

    return PressScale(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('farm_card_${farm.id}'),
          borderRadius: BorderRadius.circular(20),
          onTap: onViewDetails,
          child: Ink(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.primaryAction.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: DashboardGlyph(
                          DashboardIconRole.farm,
                          color: colors.primaryAction,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    farm.farmName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                if (farm.isPrimary) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.t('primary'),
                                    style: TextStyle(
                                      color: colors.primaryAction,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                DashboardGlyph(
                                  DashboardIconRole.locationPin,
                                  color: colors.textSecondary,
                                  size: 13,
                                ),
                                const SizedBox(width: 3),
                                Expanded(
                                  child: Text(
                                    _locationText(context),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      PopupMenuButton<String>(
                        popUpAnimationStyle: FarmMotion.menu(context),
                        icon: DashboardGlyph(
                          DashboardIconRole.farmOverflow,
                          color: colors.textTertiary,
                          size: 20,
                        ),
                        onSelected: (value) {
                          switch (value) {
                            case 'view':
                              onViewDetails();
                              break;
                            case 'edit':
                              onEditFarm();
                              break;
                            case 'delete':
                              onDeleteFarm();
                              break;
                          }
                        },
                        itemBuilder: (ctx) => [
                          PopupMenuItem(
                            value: 'view',
                            child: Row(
                              children: [
                                DashboardGlyph(
                                  DashboardIconRole.farmView,
                                  size: 18,
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  l10n.t('viewDetails'),
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [
                                DashboardGlyph(
                                  DashboardIconRole.farmEdit,
                                  size: 18,
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  l10n.t('editFarm'),
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                DashboardGlyph(
                                  DashboardIconRole.farmDelete,
                                  size: 18,
                                  color: colors.critical,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  l10n.t('deleteFarm'),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: colors.critical,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, thickness: 0.6, color: colors.separator),
                  const SizedBox(height: 10),
                  // Three equal metric columns: land area | crops | tasks.
                  // Each column is Expanded + FittedBox so the trio scales
                  // down together on narrow screens / large text scales
                  // instead of overflowing (e.g. 320dp at 1.5x).
                  Row(
                    children: [
                      if (farm.landArea > 0) ...[
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _MetricColumn(
                              value: FarmNumbers.of(
                                context,
                              ).area(farm.landArea),
                              unit: farm.landUnit,
                              label: l10n.t('land'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _MetricColumn(
                            value: '$activeCrops',
                            label: l10n.t('crops'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _MetricColumn(
                            value: '$pendingTasks',
                            label: l10n.t('tasks'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({required this.value, required this.label, this.unit});

  final String value;
  final String label;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final valueText = unit == null ? value : '$value $unit';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          Text(
            valueText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
