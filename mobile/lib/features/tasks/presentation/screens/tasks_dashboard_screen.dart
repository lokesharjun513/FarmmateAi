import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import '../widgets/farm_progress_card.dart';
import 'farm_tasks_screen.dart';
import 'unresolved_changes_sheet.dart';

/// Farm-first Tasks dashboard.
///
/// Deliberately minimal: title, date, notification entry, three headline
/// counts and one premium card per farm. Individual activities live in the
/// selected farm's workspace, never in a long list here.
class TasksDashboardScreen extends StatefulWidget {
  const TasksDashboardScreen({super.key, this.onOpenNotifications});

  final VoidCallback? onOpenNotifications;

  @override
  State<TasksDashboardScreen> createState() => _TasksDashboardScreenState();
}

class _TasksDashboardScreenState extends State<TasksDashboardScreen> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      final provider = context.read<TaskProvider>();
      final auth = context.read<AuthProvider>();

      await provider.bindAccount(auth.user?.id);

      if (!mounted) return;

      await provider.loadOverview();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final provider = context.watch<TaskProvider>();

    final overview = provider.overview;
    final totals = overview?.totals;

    final today = overview?.farms
        .map((farm) => farm.farmToday)
        .whereType<DateTime>()
        .firstOrNull;

    return RefreshIndicator(
      key: const Key('tasks_tab'),
      color: colors.primaryAction,
      onRefresh: () => provider.loadOverview(forceRefresh: true),
      child: ListView(
        key: const Key('tasks_dashboard'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: FarmMateMetrics.screenPadding.copyWith(
          bottom: DashboardMetrics.dashboardBottomClearance(
            safeAreaBottom: MediaQuery.paddingOf(context).bottom,
            textScale: MediaQuery.textScalerOf(context).scale(1),
          ),
        ),
        children: [
          _Header(
            date: today,
            onOpenNotifications: widget.onOpenNotifications,
            unread: 0,
          ),
          const SizedBox(height: 18),
          _CountsRow(totals: totals),
          const SizedBox(height: 8),
          _SyncBanner(provider: provider),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
            child: Text(
              context.l10n.t('myFarms'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (provider.isLoadingOverview && overview == null)
            const _LoadingFarms()
          else if (provider.overviewError != null && overview == null)
            _ErrorCard(
              message: provider.overviewError!,
              onRetry: () => provider.loadOverview(forceRefresh: true),
            )
          else if (overview == null || overview.farms.isEmpty)
            const _EmptyFarms()
          else
            for (final (index, farm) in overview.farms.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ListEntrance(
                  index: index,
                  child: KeyedSubtree(
                    // Preserves the pre-P4 Tasks destination key used by
                    // navigation regression tests.
                    key: Key('tasks_farm_${farm.farmId}'),
                    child: FarmProgressCard(
                      key: Key('farm_progress_${farm.farmId}'),
                      farm: farm,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FarmTasksScreen(
                              farmId: farm.farmId,
                              farmName: farm.farmName,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.date,
    this.onOpenNotifications,
    this.unread = 0,
  });

  final DateTime? date;
  final VoidCallback? onOpenNotifications;
  final int unread;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.t('tasks'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  height: 1.1,
                ),
              ),
              if (date != null) ...[
                const SizedBox(height: 4),
                Text(
                  context.l10n.formatDate(date!),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: colors.fillSubtle,
              shape: const CircleBorder(),
              child: PressScale(
                child: InkWell(
                  key: const Key('tasks_notification_button'),
                  customBorder: const CircleBorder(),
                  onTap: onOpenNotifications,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      Icons.notifications_none_rounded,
                      color: colors.textPrimary,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
            if (unread > 0)
              Positioned(
                right: 9,
                top: 8,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.critical,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CountsRow extends StatelessWidget {
  const _CountsRow({required this.totals});

  final ActivityProgressModel? totals;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Expanded(
          child: _CountTile(
            label: context.l10n.t('today'),
            value: totals?.today ?? 0,
            color: colors.green,
            icon: Icons.today_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _CountTile(
            label: context.l10n.t('overdue'),
            value: totals?.overdue ?? 0,
            color: colors.orange,
            icon: Icons.warning_amber_rounded,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _CountTile(
            label: context.l10n.t('completed'),
            value: totals?.completed ?? 0,
            color: colors.blue,
            icon: Icons.check_circle_outline_rounded,
          ),
        ),
      ],
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              height: 1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.provider});

  final TaskProvider provider;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final l10n = context.l10n;

    final state = provider.syncState;
    final unresolved =
        provider.pendingConflictCount +
        provider.pendingPermanentFailureCount +
        provider.pendingAuthCount +
        provider.pendingDependencyCount;

    final visible =
        provider.pendingCount > 0 ||
        state == TaskSyncState.offline ||
        state == TaskSyncState.failed ||
        state == TaskSyncState.conflict;

    if (!visible) {
      return const SizedBox.shrink();
    }

    final (String label, Color color, IconData icon) presentation;

    if (unresolved > 0) {
      presentation = (
        l10n.t('syncNeedsReview'),
        colors.orange,
        Icons.compare_arrows_rounded,
      );
    } else {
      presentation = switch (state) {
        TaskSyncState.offline => (
          l10n.t('syncReconnecting'),
          colors.textSecondary,
          Icons.cloud_off_rounded,
        ),
        TaskSyncState.waitingToSync => (
          l10n.t('syncSaving'),
          colors.orange,
          Icons.schedule_rounded,
        ),
        TaskSyncState.syncing => (
          l10n.t('syncCheckingSaved'),
          colors.blue,
          Icons.sync_rounded,
        ),
        TaskSyncState.failed => (
          l10n.t('syncUnableSave'),
          colors.critical,
          Icons.error_outline_rounded,
        ),
        TaskSyncState.conflict => (
          l10n.t('syncNeedsReview'),
          colors.orange,
          Icons.compare_arrows_rounded,
        ),
        TaskSyncState.idle || TaskSyncState.synced => (
          l10n.t('syncChangeSaved'),
          colors.green,
          Icons.check_circle_outline_rounded,
        ),
      };
    }

    final label = presentation.$1;
    final color = presentation.$2;
    final icon = presentation.$3;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (unresolved > 0)
              GestureDetector(
                key: const Key('tasks_review_unresolved'),
                onTap: () => showUnresolvedChangesSheet(context),
                child: Text(
                  l10n.t('review'),
                  style: TextStyle(
                    color: colors.primaryAction,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else if (provider.canRetrySync)
              GestureDetector(
                key: const Key('tasks_sync_retry'),
                onTap: provider.isSyncing ? null : provider.retrySync,
                child: Text(
                  l10n.t('retry'),
                  style: TextStyle(
                    color: colors.primaryAction,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LoadingFarms extends StatelessWidget {
  const _LoadingFarms();

  @override
  Widget build(BuildContext context) {
    return const IOSLoadingList(count: 3, height: 132);
  }
}

class _EmptyFarms extends StatelessWidget {
  const _EmptyFarms();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        children: [
          Icon(
            Icons.agriculture_outlined,
            size: 36,
            color: colors.textTertiary,
          ),
          const SizedBox(height: 10),
          Text(
            context.l10n.t('noFarmsYet'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.t('noFarmsHint'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return IOSErrorState(
      message: message,
      onRetry: onRetry,
      retryLabel: context.l10n.t('tryAgain'),
    );
  }
}
