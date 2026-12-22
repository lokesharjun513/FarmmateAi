import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import 'conflict_review_sheet.dart';

/// Contextual review for saved changes that need a decision.
///
/// Deliberately not a synchronization dashboard: it only lists operations
/// that are blocked on the farmer (conflict, permanent failure, expired
/// session or an unresolvable dependency) so they cannot silently disappear.
Future<void> showUnresolvedChangesSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _UnresolvedChangesSheet(),
  );
}

class _UnresolvedChangesSheet extends StatelessWidget {
  const _UnresolvedChangesSheet();

  static bool _needsDecision(PendingTaskOperation operation) {
    return operation.status == PendingOperationStatus.conflict ||
        operation.status == PendingOperationStatus.permanentFailure ||
        operation.status == PendingOperationStatus.waitingAuth ||
        operation.status == PendingOperationStatus.waitingDependency ||
        operation.conflictMessage != null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final provider = context.watch<TaskProvider>();

    final operations = provider.pendingOperations
        .where(_needsDecision)
        .toList(growable: false);

    final blockedUntil = provider.retryBlockedUntil;
    final serverBlocked =
        blockedUntil != null && DateTime.now().isBefore(blockedUntil);

    return FractionallySizedBox(
      heightFactor: 0.82,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.t('syncNeedsReview'),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                ),
              ],
            ),
            Text(
              l10n.t('pendingChangesSubtitle'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            if (serverBlocked)
              _Hint(
                icon: Icons.hourglass_top_rounded,
                color: colors.orange,
                text: l10n.t('pendingRetryAfter'),
              ),
            if (provider.canRetrySync)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('unresolved_sync_now'),
                    onPressed: provider.isSyncing
                        ? null
                        : () => provider.retrySync(),
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: Text(l10n.t('syncNow')),
                  ),
                ),
              ),
            Expanded(
              child: operations.isEmpty
                  ? _Empty(colors: colors, label: l10n.t('pendingEmpty'))
                  : ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      itemCount: operations.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) => _OperationRow(
                        operation: operations[index],
                        provider: provider,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OperationRow extends StatelessWidget {
  const _OperationRow({required this.operation, required this.provider});

  final PendingTaskOperation operation;
  final TaskProvider provider;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final (icon, color, statusLabel, hint) = _presentation(context, colors);

    final farmName = _farmName(provider, operation.farmId);

    return Container(
      key: Key('unresolved_${operation.id}'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: colors.separator, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _actionLabel(l10n, operation.kind),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      operation.activityTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (farmName.isNotEmpty) farmName,
                        _savedAt(context, operation.createdAt),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: color,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hint,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: _actions(context, colors, l10n),
          ),
        ],
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    FarmMateColors colors,
    AppLocalizations l10n,
  ) {
    final isConflict =
        operation.status == PendingOperationStatus.conflict ||
        operation.conflictMessage != null;

    if (isConflict) {
      return TextButton(
        key: Key('unresolved_review_${operation.id}'),
        onPressed: () {
          Navigator.of(context).pop();
          showConflictReviewSheet(context, operation);
        },
        child: Text(l10n.t('review')),
      );
    }

    if (operation.status == PendingOperationStatus.waitingAuth) {
      return TextButton(
        key: Key('unresolved_signin_${operation.id}'),
        onPressed: () => _confirmSignIn(context, l10n),
        child: Text(l10n.t('signIn')),
      );
    }

    if (operation.status == PendingOperationStatus.permanentFailure) {
      return TextButton(
        key: Key('unresolved_discard_${operation.id}'),
        onPressed: () => _confirmDiscard(context, l10n),
        style: TextButton.styleFrom(foregroundColor: colors.critical),
        child: Text(l10n.t('discard')),
      );
    }

    if (operation.status == PendingOperationStatus.waitingDependency) {
      return TextButton(
        key: Key('unresolved_retry_${operation.id}'),
        onPressed: provider.isSyncing ? null : () => provider.retrySync(),
        child: Text(l10n.t('retry')),
      );
    }

    return const SizedBox.shrink();
  }

  Future<void> _confirmDiscard(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('pendingDiscardTitle')),
        content: Text(l10n.t('pendingDiscardBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.t('pendingKeep')),
          ),
          TextButton(
            key: const Key('pending_discard_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.t('discard')),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await provider.discardPending(operation);
    }
  }

  Future<void> _confirmSignIn(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('pendingAuth')),
        content: Text(l10n.t('pendingSignInStays')),
        actions: [
          TextButton(
            onPressed: Navigator.of(dialogContext).pop,
            child: Text(l10n.t('cancel')),
          ),
          TextButton(
            key: const Key('pending_signin_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.t('signIn')),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    Navigator.of(context).pop();
    await context.read<AuthProvider>().logout();
  }

  (IconData, Color, String, String) _presentation(
    BuildContext context,
    FarmMateColors colors,
  ) {
    final l10n = context.l10n;

    if (operation.status == PendingOperationStatus.conflict ||
        operation.conflictMessage != null) {
      return (
        Icons.compare_arrows_rounded,
        colors.orange,
        l10n.t('pendingConflict'),
        l10n.t('pendingConflictHint'),
      );
    }

    switch (operation.status) {
      case PendingOperationStatus.waitingAuth:
        return (
          Icons.lock_clock_rounded,
          colors.orange,
          l10n.t('pendingAuth'),
          l10n.t('pendingAuthHint'),
        );
      case PendingOperationStatus.permanentFailure:
        return (
          Icons.error_outline_rounded,
          colors.critical,
          l10n.t('pendingPermanent'),
          l10n.t('pendingPermanentHint'),
        );
      case PendingOperationStatus.waitingDependency:
        return (
          Icons.account_tree_outlined,
          colors.blue,
          l10n.t('pendingDependency'),
          l10n.t('pendingDependencyHint'),
        );
      case PendingOperationStatus.waitingRetry:
        return (
          Icons.schedule_rounded,
          colors.orange,
          l10n.t('pendingRetryWaiting'),
          l10n.t('pendingRetryAfter'),
        );
      case PendingOperationStatus.syncing:
        return (
          Icons.sync_rounded,
          colors.blue,
          l10n.t('pendingSyncing'),
          l10n.t('changesWaiting', {'count': 1}),
        );
      case PendingOperationStatus.pending:
        return (
          Icons.cloud_upload_outlined,
          colors.blue,
          l10n.t('pendingWaitingInternet'),
          l10n.t('changesWaiting', {'count': 1}),
        );
      case PendingOperationStatus.conflict:
        return (
          Icons.compare_arrows_rounded,
          colors.orange,
          l10n.t('pendingConflict'),
          l10n.t('pendingConflictHint'),
        );
      case PendingOperationStatus.confirmed:
        return (
          Icons.check_circle_outline_rounded,
          colors.green,
          l10n.t('synced'),
          l10n.t('synced'),
        );
    }
  }

  String _actionLabel(AppLocalizations l10n, PendingOperationKind kind) {
    return switch (kind) {
      PendingOperationKind.complete => l10n.t('pendingActionComplete'),
      PendingOperationKind.skip => l10n.t('pendingActionSkip'),
      PendingOperationKind.reschedule => l10n.t('pendingActionReschedule'),
    };
  }

  String _farmName(TaskProvider provider, String? farmId) {
    if (farmId == null) return '';

    for (final farm in provider.overview?.farms ?? const []) {
      if (farm.farmId == farmId) return farm.farmName;
    }

    return '';
  }

  String _savedAt(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();

    final time = TimeOfDay.fromDateTime(local).format(context);

    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return context.l10n.t('pendingSavedAt', {'time': time});
    }

    return context.l10n.t('pendingSavedAt', {
      'time': '${context.l10n.formatDate(local)} · $time',
    });
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.colors, required this.label});

  final FarmMateColors colors;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        label,
        style: TextStyle(color: colors.textSecondary, fontSize: 13),
      ),
    );
  }
}
