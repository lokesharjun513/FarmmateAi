import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/dashboard_model.dart';
import 'dashboard_icons.dart';
import 'dashboard_section_header.dart';

/// "Today's Farm Tasks" section: scheduled activities for today with a
/// View All action, or a calendar empty state.
class DashboardTasksSection extends StatelessWidget {
  const DashboardTasksSection({
    super.key,
    required this.activities,
    required this.stats,
    required this.onViewAll,
  });

  final List<ActivityDashboard> activities;
  final DashboardStats stats;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final visibleActivities = activities.take(3).toList(growable: false);
    final canViewAll = activities.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DashboardSectionHeader(
          title: l10n.t('todaysFarmTasks'),
          subtitle: l10n.t('scheduledActivitiesToday'),
          trailing: TextButton(
            key: const Key('home_tasks_view_all'),
            onPressed: canViewAll ? onViewAll : null,
            style: TextButton.styleFrom(
              foregroundColor: canViewAll
                  ? colors.primaryAction
                  : colors.textSecondary.withValues(alpha: 0.55),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(
              l10n.t('viewAll'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (visibleActivities.isEmpty)
          const _EmptyState()
        else ...[
          _TaskProgress(stats: stats),
          const SizedBox(height: 10),
          Column(
            children: [
              for (final activity in visibleActivities) ...[
                _TaskTile(activity: activity),
                if (activity != visibleActivities.last)
                  const SizedBox(height: 10),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: DashboardGlyph(
              DashboardIconRole.tasksEmpty,
              color: colors.primaryAction,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('noTasksToday'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.t('allCaughtUp'),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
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

class _TaskProgress extends StatelessWidget {
  const _TaskProgress({required this.stats});

  final DashboardStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final percentage = stats.todayCompletionPercentage;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.t('doneToday', {
                    'done': stats.todayCompletedTasks,
                    'total': stats.todayTasks,
                  }),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                FarmNumbers.of(context).percent(percentage),
                style: TextStyle(
                  color: colors.primaryAction,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: stats.todayCompletionRate.clamp(0, 1),
              minHeight: 6,
              backgroundColor: colors.fillSubtle,
              color: colors.primaryAction,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _CountChip(
                label: l10n.t('pending'),
                count: stats.todayPendingTasks,
              ),
              if (stats.todayInProgressTasks > 0)
                _CountChip(
                  label: l10n.t('inProgress'),
                  count: stats.todayInProgressTasks,
                ),
              _CountChip(
                label: l10n.t('completed'),
                count: stats.todayCompletedTasks,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label $count',
        style: TextStyle(
          color: colors.primaryAction,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({required this.activity});

  final ActivityDashboard activity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final statusColor = activity.isCompleted
        ? colors.green
        : activity.isCancelled
        ? colors.critical
        : colors.textSecondary;

    // Category-specific roles: IRRIGATION, FERTILIZER, PEST, HARVEST.
    // Completed tasks keep the check icon regardless of category.
    final icon = activity.isCompleted
        ? DashboardIconRole.taskDone
        : _getTaskIcon(activity.activityType);
    final iconBg = activity.isCompleted
        ? colors.green.withValues(alpha: 0.12)
        : _getTaskIconBackground(activity.activityType, colors);
    final iconColor = activity.isCompleted
        ? colors.green
        : _getTaskIconColor(activity.activityType, colors);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: DashboardGlyph(icon, color: iconColor, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activity.title.trim().isEmpty
                      ? l10n.t('farmActivity')
                      : activity.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  activity.farmName != null &&
                          activity.farmName!.trim().isNotEmpty
                      ? '${activity.farmName} · ${activity.displayActivityType}'
                      : activity.displayActivityType,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            activity.displayStatus,
            style: TextStyle(
              color: statusColor,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// Category helpers: Mapping activityType to icon roles.
// Assumes activity.activityType string matches typical domain constants.
DashboardIconRole _getTaskIcon(String type) {
  final t = type.toLowerCase();
  if (t.contains('irrigation')) return DashboardIconRole.taskIrrigation;
  if (t.contains('fertilizer')) return DashboardIconRole.taskFertilizer;
  if (t.contains('pest')) return DashboardIconRole.taskPest;
  if (t.contains('harvest')) return DashboardIconRole.taskHarvest;
  return DashboardIconRole.taskDefault;
}

Color _getTaskIconBackground(String type, FarmMateColors colors) {
  final t = type.toLowerCase();
  if (t.contains('irrigation')) return colors.blue.withValues(alpha: 0.12);
  if (t.contains('fertilizer')) return colors.green.withValues(alpha: 0.12);
  if (t.contains('pest')) return colors.orange.withValues(alpha: 0.12);
  if (t.contains('harvest')) {
    return colors.primaryAction.withValues(alpha: 0.12);
  }
  return colors.fillSubtle;
}

Color _getTaskIconColor(String type, FarmMateColors colors) {
  final t = type.toLowerCase();
  if (t.contains('irrigation')) return colors.blue;
  if (t.contains('fertilizer')) return colors.green;
  if (t.contains('pest')) return colors.orange;
  if (t.contains('harvest')) return colors.primaryAction;
  return colors.textSecondary;
}
