import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import 'dashboard_icons.dart';
import 'dashboard_section_header.dart';

/// Quick action tiles: Add Crop, Add Farm, Farm Tasks, Ask AI.
/// Each tile navigates to an existing working screen — the callbacks
/// are provided by the dashboard (HomeTab).
///
/// Layout is responsive: a single 4-wide row at default text scales, and
/// a 2x2 grid at large text scales so each tile keeps readable
/// icon + label proportions instead of squeezing.
///
/// All four tiles share the same tinted icon container and one icon
/// family (via [DashboardGlyph]), so swapping in custom icon assets later
/// never changes the layout.
class DashboardQuickActions extends StatelessWidget {
  const DashboardQuickActions({
    super.key,
    required this.onAddCrop,
    required this.onAddFarm,
    required this.onActivities,
    required this.onAiAdvice,
  });

  final VoidCallback onAddCrop;
  final VoidCallback onAddFarm;
  final VoidCallback onActivities;
  final VoidCallback onAiAdvice;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    // At ~1.3x and above the labels no longer fit four-across without
    // shrinking, so tiles fall back to a 2x2 grid.
    final scalar = MediaQuery.textScalerOf(context);
    final useGrid = scalar.scale(12.5) >= 15;

    final tiles = <Widget>[
      _QuickActionTile(
        key: const Key('quick_action_add_crop'),
        icon: DashboardIconRole.quickAddCrop,
        label: l10n.t('addCrop'),
        onTap: onAddCrop,
      ),
      _QuickActionTile(
        key: const Key('quick_action_add_farm'),
        icon: DashboardIconRole.quickAddFarm,
        label: l10n.t('addFarm'),
        onTap: onAddFarm,
      ),
      _QuickActionTile(
        key: const Key('quick_action_activities'),
        icon: DashboardIconRole.quickTasks,
        label: l10n.t('farmTasks'),
        onTap: onActivities,
      ),
      _QuickActionTile(
        key: const Key('quick_action_ai_advice'),
        icon: DashboardIconRole.quickAskAi,
        label: l10n.t('askAiShort'),
        onTap: onAiAdvice,
      ),
    ];

    final body = !useGrid
        ? Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: tiles[i]),
              ],
            ],
          )
        : Column(
            children: [
              Row(
                children: [
                  for (var i = 0; i < 2; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: tiles[i]),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = 2; i < tiles.length; i++) ...[
                    if (i > 2) const SizedBox(width: 10),
                    Expanded(child: tiles[i]),
                  ],
                ],
              ),
            ],
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DashboardSectionHeader(title: l10n.t('quickActions')),
        const SizedBox(height: 12),
        body,
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final DashboardIconRole icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: colors.primaryAction.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: DashboardGlyph(
                  icon,
                  color: colors.primaryAction,
                  size: 25,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
