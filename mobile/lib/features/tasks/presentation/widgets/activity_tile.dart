import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';

/// Localized display label for an activity status.
///
/// Stored enum values stay language-independent; only the visible label is
/// mapped here so the data models never depend on the UI locale.
String taskStatusLabel(
  BuildContext context,
  TaskActivityStatus status, {
  bool isOverdue = false,
}) {
  final l10n = context.l10n;

  return switch (status) {
    TaskActivityStatus.completed => l10n.t('completed'),
    TaskActivityStatus.skipped => l10n.t('skipped'),
    TaskActivityStatus.inProgress => l10n.t('inProgress'),
    TaskActivityStatus.pending =>
      isOverdue ? l10n.t('overdue') : l10n.t('upcoming'),
  };
}

/// Localized display label for a skip reason, or null when none was recorded.
String? taskSkipReasonLabel(BuildContext context, TaskSkipReason? reason) {
  if (reason == null) return null;

  final l10n = context.l10n;

  return switch (reason) {
    TaskSkipReason.rainOrWeather => l10n.t('skipReasonRain'),
    TaskSkipReason.notRequired => l10n.t('skipReasonNotRequired'),
    TaskSkipReason.resourcesUnavailable => l10n.t('skipReasonResources'),
    TaskSkipReason.labourUnavailable => l10n.t('skipReasonLabour'),
    TaskSkipReason.missedWindow => l10n.t('skipReasonMissedWindow'),
    TaskSkipReason.other => l10n.t('skipReasonOther'),
  };
}

/// Localized display label for an activity priority.
String taskPriorityLabel(BuildContext context, TaskPriority priority) {
  final l10n = context.l10n;

  return switch (priority) {
    TaskPriority.low => l10n.t('priorityLow'),
    TaskPriority.medium => l10n.t('priorityMedium'),
    TaskPriority.high => l10n.t('priorityHigh'),
    TaskPriority.critical => l10n.t('priorityCritical'),
  };
}

String _formatDate(BuildContext context, DateTime? value) {
  if (value == null) return '';

  return context.l10n.formatDate(value);
}

IconData activityTypeIcon(String type) {
  switch (type.toUpperCase()) {
    case 'IRRIGATION':
      return Icons.water_drop_outlined;
    case 'FERTILIZER':
      return Icons.compost_outlined;
    case 'SOWING':
      return Icons.grass_outlined;
    case 'HARVEST':
      return Icons.agriculture_outlined;
    case 'PEST_CONTROL':
    case 'SPRAYING':
      return Icons.pest_control_outlined;
    case 'WEEDING':
      return Icons.cleaning_services_outlined;
    case 'DISEASE_CHECK':
      return Icons.health_and_safety_outlined;
    case 'LAND_PREPARATION':
      return Icons.landscape_outlined;
    case 'NURSERY':
      return Icons.local_florist_outlined;
    case 'TRANSPLANTING':
      return Icons.swap_horiz_rounded;
    default:
      return Icons.checklist_rounded;
  }
}

class ActivityStatusBadge extends StatelessWidget {
  const ActivityStatusBadge({
    super.key,
    required this.status,
    this.isOverdue = false,
  });

  final TaskActivityStatus status;
  final bool isOverdue;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final label = taskStatusLabel(context, status, isOverdue: isOverdue);

    final (color, icon) = switch (status) {
      TaskActivityStatus.completed => (
        colors.green,
        Icons.check_circle_rounded,
      ),
      TaskActivityStatus.skipped => (
        colors.textTertiary,
        Icons.remove_circle_outline_rounded,
      ),
      TaskActivityStatus.inProgress => (
        colors.blue,
        Icons.play_circle_outline_rounded,
      ),
      TaskActivityStatus.pending =>
        isOverdue
            ? (colors.orange, Icons.warning_amber_rounded)
            : (colors.blue, Icons.schedule_rounded),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Timeline row for one activity.
///
/// Visual treatment:
/// - completed: muted background, completion icon, actual date;
/// - skipped: muted grey, skipped icon and visible reason;
/// - overdue: amber treatment, never faded;
/// - today: highlighted card;
/// - upcoming: neutral card.
class ActivityTile extends StatelessWidget {
  const ActivityTile({
    super.key,
    required this.activity,
    this.onTap,
    this.isToday = false,
    this.pendingOperation,
  });

  final FarmActivityItemModel activity;
  final VoidCallback? onTap;
  final bool isToday;

  /// The saved (not yet server-confirmed) change affecting this activity.
  ///
  /// Rendered as a subtle badge so an optimistic completion/skip/reschedule
  /// is never presented as a confirmed server state.
  final PendingTaskOperation? pendingOperation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final overdue = activity.isOverdue && activity.isOpen;
    final resolved = activity.isResolved;

    final Color background;
    final Color border;

    if (activity.isSkipped) {
      background = colors.surfaceSecondary;
      border = colors.separator;
    } else if (activity.isCompleted) {
      background = colors.surfaceSecondary;
      border = colors.separator;
    } else if (overdue) {
      background = colors.surface;
      border = colors.orange.withValues(alpha: 0.45);
    } else if (isToday || activity.isToday) {
      background = colors.surface;
      border = colors.green.withValues(alpha: 0.45);
    } else {
      background = colors.surface;
      border = colors.separator;
    }

    final titleColor = resolved ? colors.textSecondary : colors.textPrimary;

    final iconColor = activity.isSkipped
        ? colors.textTertiary
        : activity.isCompleted
        ? colors.green
        : overdue
        ? colors.orange
        : colors.primaryAction;

    return Semantics(
      button: onTap != null,
      label: _semanticsLabel(context),
      child: Opacity(
        // Resolved history is faded but still readable (never below
        // accessible contrast); overdue stays fully opaque.
        opacity: resolved ? 0.78 : 1,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(18),
          child: PressScale(
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: border, width: 0.9),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        activity.isCompleted
                            ? Icons.check_rounded
                            : activity.isSkipped
                            ? Icons.remove_rounded
                            : activityTypeIcon(activity.activityType),
                        color: iconColor,
                        size: 23,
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
                                  activity.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: titleColor,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    height: 1.25,
                                    decoration: activity.isSkipped
                                        ? TextDecoration.lineThrough
                                        : null,
                                    decorationColor: colors.textTertiary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              ActivityStatusBadge(
                                status: activity.status,
                                isOverdue: overdue,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              activity.cropName,
                              if ((activity.stageName ?? '').isNotEmpty)
                                activity.stageName!,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _Meta(
                                icon: Icons.event_outlined,
                                text: _formatDate(
                                  context,
                                  activity.isResolved
                                      ? activity.completedDate
                                      : activity.scheduledDate,
                                ),
                              ),
                              if (overdue)
                                _Meta(
                                  icon: Icons.warning_amber_rounded,
                                  text: activity.overdueDays == 1
                                      ? context.l10n.t('oneDayOverdue')
                                      : context.l10n.t('daysOverdue', {
                                          'count': activity.overdueDays,
                                        }),
                                  color: colors.orange,
                                ),
                              if (activity.isSkipped)
                                _Meta(
                                  icon: Icons.info_outline_rounded,
                                  text: [
                                    taskSkipReasonLabel(
                                          context,
                                          activity.skipReason,
                                        ) ??
                                        context.l10n.t('skipped'),
                                    if ((activity.skipReasonNote ?? '')
                                        .isNotEmpty)
                                      activity.skipReasonNote!,
                                  ].join(' · '),
                                  color: colors.textSecondary,
                                  maxWidth: 260,
                                ),
                              if (activity.priority.isCritical)
                                _Meta(
                                  icon: Icons.priority_high_rounded,
                                  text: context.l10n.t('critical'),
                                  color: colors.critical,
                                ),
                              if (pendingOperation != null)
                                _PendingSyncBadge(operation: pendingOperation!),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colors.textTertiary,
                      size: 22,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _semanticsLabel(BuildContext context) {
    final reason = taskSkipReasonLabel(context, activity.skipReason);

    final parts = <String>[
      activity.title,
      taskStatusLabel(
        context,
        activity.status,
        isOverdue: activity.isOverdue && activity.isOpen,
      ),
      activity.cropName,
      if (activity.isOverdue) context.l10n.t('overdue'),
      if (activity.isSkipped && reason != null)
        context.l10n.t('reasonValue', {'value': reason}),
      if (pendingOperation != null) _pendingLabel(context, pendingOperation!),
    ];

    return parts.join(', ');
  }
}

String _pendingLabel(BuildContext context, PendingTaskOperation operation) {
  final l10n = context.l10n;

  if (operation.status == PendingOperationStatus.conflict ||
      operation.conflictMessage != null) {
    return l10n.t('conflictBadge');
  }

  switch (operation.status) {
    case PendingOperationStatus.waitingAuth:
      return l10n.t('authBadge');
    case PendingOperationStatus.permanentFailure:
      return l10n.t('failedBadge');
    case PendingOperationStatus.pending:
    case PendingOperationStatus.syncing:
    case PendingOperationStatus.waitingRetry:
    case PendingOperationStatus.waitingDependency:
      return l10n.t('pendingBadge');
    case PendingOperationStatus.conflict:
      return l10n.t('conflictBadge');
    case PendingOperationStatus.confirmed:
      return l10n.t('synced');
  }
}

class _PendingSyncBadge extends StatelessWidget {
  const _PendingSyncBadge({required this.operation});

  final PendingTaskOperation operation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final IconData icon;
    final Color color;

    if (operation.status == PendingOperationStatus.conflict ||
        operation.conflictMessage != null) {
      icon = Icons.compare_arrows_rounded;
      color = colors.orange;
    } else {
      switch (operation.status) {
        case PendingOperationStatus.waitingAuth:
          icon = Icons.lock_clock_rounded;
          color = colors.orange;
        case PendingOperationStatus.permanentFailure:
          icon = Icons.error_outline_rounded;
          color = colors.critical;
        default:
          icon = Icons.schedule_rounded;
          color = colors.blue;
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            _pendingLabel(context, operation),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({
    required this.icon,
    required this.text,
    this.color,
    this.maxWidth,
  });

  final IconData icon;
  final String text;
  final Color? color;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effective = color ?? colors.textTertiary;

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: effective),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: effective,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.3,
            ),
          ),
        ),
      ],
    );

    if (maxWidth == null) {
      return child;
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: child,
    );
  }
}

class TaskSectionHeader extends StatelessWidget {
  const TaskSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.trailing,
  });

  final String title;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text(
              '$count',
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}
