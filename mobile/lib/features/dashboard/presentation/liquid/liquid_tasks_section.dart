import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../widgets/dashboard_icons.dart';
import 'glass_container.dart';
import 'liquid_view_models.dart';
import 'press_scale.dart';

/// "Today's Farm Tasks" section.
///
/// Shows at most three supplied [TaskTileView]s with their real status. The
/// trailing completion control never mutates anything locally: it forwards
/// the task to [onTaskTap], the existing lifecycle workflow.
///
/// Loading, error, offline, empty and populated states are visually
/// distinct.
class LiquidTasksSection extends StatelessWidget {
  const LiquidTasksSection({
    super.key,
    required this.tasks,
    required this.todayCount,
    required this.completedCount,
    required this.onViewAll,
    required this.onTaskTap,
    this.hasLoaded = true,
    this.hasError = false,
    this.isOffline = false,
    this.onRetry,
  });

  final List<TaskTileView> tasks;
  final int todayCount;
  final int completedCount;
  final VoidCallback onViewAll;
  final ValueChanged<TaskTileView> onTaskTap;
  final bool hasLoaded;
  final bool hasError;
  final bool isOffline;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final showStats = hasLoaded && !hasError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                l10n.t('ltSectionTitle'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: DashboardType.sectionTitle(tokens.ink),
              ),
            ),
            const SizedBox(width: DashboardMetrics.s2),
            TextButton(
              key: const Key('home_tasks_view_all'),
              onPressed: showStats ? onViewAll : null,
              style: TextButton.styleFrom(
                foregroundColor: tokens.paddy,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                l10n.t('ltViewAll'),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          l10n.t('ltSectionSubtitle'),
          style: DashboardType.body(tokens.inkSecondary),
        ),
        if (showStats) ...[
          const SizedBox(height: DashboardMetrics.s3),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _StatPill(
                    icon: DashboardIconRole.quickTasks,
                    value: todayCount,
                    label: l10n.t('ltStatToday'),
                  ),
                ),
                const SizedBox(width: DashboardMetrics.s2),
                Expanded(
                  child: _StatPill(
                    icon: DashboardIconRole.taskDone,
                    value: completedCount,
                    label: l10n.t('ltStatCompleted'),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (isOffline && hasLoaded && !hasError) ...[
          const SizedBox(height: DashboardMetrics.s2),
          _OfflineHint(text: l10n.t('ltOfflineHint')),
        ],
        const SizedBox(height: DashboardMetrics.s3),
        _buildBody(context),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    if (!hasLoaded) return const _LoadingCard();
    if (hasError) return _ErrorCard(onRetry: onRetry);

    final visible = tasks.take(3).toList(growable: false);
    if (visible.isEmpty) return const _EmptyCard();

    return _TaskList(tasks: visible, onTaskTap: onTaskTap);
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.icon,
    required this.value,
    required this.label,
  });

  final DashboardIconRole icon;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DashboardMetrics.s3,
        vertical: DashboardMetrics.s2,
      ),
      decoration: BoxDecoration(
        color: tokens.glassFill,
        borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
        border: Border.all(color: tokens.glassBorder, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              DashboardGlyph(icon, color: tokens.paddy, size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$value',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardType.numeric(
                    tokens.ink,
                    size: 19,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardType.caption(tokens.inkSecondary),
          ),
        ],
      ),
    );
  }
}

class _OfflineHint extends StatelessWidget {
  const _OfflineHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DashboardMetrics.s3,
        vertical: DashboardMetrics.s2,
      ),
      decoration: BoxDecoration(
        color: tokens.turmeric.withValues(alpha: tokens.isDark ? 0.14 : 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.wifi_off_rounded,
            size: 15,
            color: tokens.isDark ? tokens.turmeric : tokens.inkSecondary,
          ),
          const SizedBox(width: DashboardMetrics.s2),
          Expanded(
            child: Text(
              text,
              style: DashboardType.caption(
                tokens.inkSecondary,
              ).copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return GlassContainer(
      blurSigma: 0,
      shadows: false,
      borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
      padding: const EdgeInsets.all(DashboardMetrics.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tokens.paddy,
                ),
              ),
              const SizedBox(width: DashboardMetrics.s2),
              Expanded(
                child: Text(
                  l10n.t('ltLoading'),
                  style: DashboardType.caption(tokens.inkSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: DashboardMetrics.s4),
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(height: DashboardMetrics.s3),
            Row(
              children: [
                _SkeletonBox(width: 34, height: 34, radius: 17),
                const SizedBox(width: DashboardMetrics.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBox(
                        width: double.infinity,
                        height: 10,
                        radius: 4,
                      ),
                      const SizedBox(height: 6),
                      _SkeletonBox(width: 120, height: 8, radius: 4),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({
    required this.width,
    required this.height,
    required this.radius,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: tokens.inkTertiary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final errorColor = Theme.of(context).colorScheme.error;

    return GlassContainer(
      blurSigma: 0,
      shadows: false,
      borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
      padding: const EdgeInsets.all(DashboardMetrics.s4),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: errorColor.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Icon(Icons.cloud_off_rounded, color: errorColor, size: 22),
            ),
          ),
          const SizedBox(height: DashboardMetrics.s2),
          Text(
            l10n.t('ltErrorTitle'),
            textAlign: TextAlign.center,
            style: DashboardType.cardTitle(tokens.ink),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.t('ltErrorHint'),
            textAlign: TextAlign.center,
            style: DashboardType.caption(tokens.inkSecondary),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: DashboardMetrics.s2),
            TextButton.icon(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: tokens.paddy),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(l10n.t('ltRetry')),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard();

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
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: tokens.paddy.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: DashboardGlyph(
                DashboardIconRole.tasksEmpty,
                color: tokens.paddy,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: DashboardMetrics.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.t('ltEmptyTitle'),
                  style: DashboardType.cardTitle(tokens.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.t('ltEmptyHint'),
                  style: DashboardType.caption(tokens.inkSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskList extends StatelessWidget {
  const _TaskList({required this.tasks, required this.onTaskTap});

  final List<TaskTileView> tasks;
  final ValueChanged<TaskTileView> onTaskTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return GlassContainer(
      blurSigma: 0,
      shadows: false,
      borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < tasks.length; i++) ...[
            if (i > 0)
              Divider(
                height: 0.5,
                thickness: 0.5,
                color: tokens.inkTertiary.withValues(alpha: 0.16),
              ),
            _TaskTile(task: tasks[i], onTap: () => onTaskTap(tasks[i])),
          ],
        ],
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({required this.task, required this.onTap});

  final TaskTileView task;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    final statusColor = task.isCompleted ? tokens.paddy : tokens.inkSecondary;

    final hasMeta =
        (task.timeLabel?.trim().isNotEmpty ?? false) ||
        task.farmName.trim().isNotEmpty ||
        (task.cropName?.trim().isNotEmpty ?? false);

    return PressScale(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: DashboardGlyph(
                      task.isCompleted
                          ? DashboardIconRole.taskDone
                          : DashboardIconRole.taskDefault,
                      color: statusColor,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: DashboardMetrics.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title.trim().isEmpty
                            ? l10n.t('farmActivity')
                            : task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardType.cardTitle(tokens.ink),
                      ),
                      if (hasMeta) ...[
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (task.timeLabel?.trim().isNotEmpty ?? false)
                              _MetaChip(
                                icon: Icons.schedule_rounded,
                                text: task.timeLabel!.trim(),
                              ),
                            if (task.farmName.trim().isNotEmpty)
                              _MetaChip(
                                icon: Icons.agriculture_rounded,
                                text: task.farmName.trim(),
                              ),
                            if (task.cropName?.trim().isNotEmpty ?? false)
                              _MetaChip(
                                icon: Icons.eco_rounded,
                                text: task.cropName!.trim(),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 6),
                      _StatusBadge(
                        label: _statusLabel(context, task.status),
                        color: statusColor,
                      ),
                    ],
                  ),
                ),
                _CompleteButton(task: task, onTap: onTap),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: tokens.inkTertiary),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardType.caption(
              tokens.inkSecondary,
            ).copyWith(fontSize: 12.5),
          ),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1.2,
        ),
      ),
    );
  }
}

class _CompleteButton extends StatelessWidget {
  const _CompleteButton({required this.task, required this.onTap});

  final TaskTileView task;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    final icon = task.isCompleted
        ? Icons.check_circle_rounded
        : task.isSkipped
        ? Icons.remove_circle_outline_rounded
        : Icons.check_circle_outline_rounded;

    final color = task.isCompleted
        ? tokens.paddy
        : task.isSkipped
        ? tokens.inkTertiary
        : tokens.paddy;

    final label = task.isCompleted || task.isSkipped
        ? l10n.t('ltOpenTask')
        : l10n.t('ltCompleteTask');

    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkResponse(
          onTap: onTap,
          radius: 22,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: color, size: 22),
          ),
        ),
      ),
    );
  }
}

String _statusLabel(BuildContext context, String status) {
  final l10n = context.l10n;

  switch (status.toUpperCase().replaceAll('-', '_')) {
    case 'COMPLETED':
    case 'DONE':
      return l10n.t('ltStatusCompleted');
    case 'SKIPPED':
      return l10n.t('ltStatusSkipped');
    case 'IN_PROGRESS':
      return l10n.t('ltStatusInProgress');
    case 'OVERDUE':
      return l10n.t('ltStatusOverdue');
    case 'CANCELLED':
    case 'CANCELED':
      return l10n.t('ltStatusCancelled');
    case 'PENDING':
    case 'SCHEDULED':
    case 'NOT_STARTED':
    case '':
      return l10n.t('ltStatusPending');
    default:
      final words = status
          .toLowerCase()
          .replaceAll(RegExp(r'[_-]+'), ' ')
          .trim();
      if (words.isEmpty) return l10n.t('ltStatusPending');
      return words[0].toUpperCase() + words.substring(1);
  }
}
