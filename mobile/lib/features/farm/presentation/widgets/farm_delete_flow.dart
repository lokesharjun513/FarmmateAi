import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/farm_model.dart';
import '../../providers/farm_provider.dart';
import '../../../dashboard/providers/dashboard_provider.dart';

/// ============================================================
/// TWO-STAGE FARM DELETION
/// ============================================================
///
/// Stage 1: confirms intent. Stage 2: shows record counts from the API,
/// then calls [FarmProvider.deleteFarm]. Shared by the dashboard and the
/// farm detail screen so the confirmation flow stays identical.
Future<void> confirmDeleteFarm(BuildContext context, FarmModel farm) async {
  final l10n = context.l10n;
  final colors = context.colors;

  // ── Stage 1: intent confirmation ──────────────────────────────────────
  final stage1 = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.t('farmDeleteTitle')),
      content: Text(l10n.t('farmDeleteBody', {'name': farm.farmName})),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.t('farmCancel')),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: TextButton.styleFrom(foregroundColor: colors.critical),
          child: Text(l10n.t('farmDeleteAction')),
        ),
      ],
    ),
  );

  if (stage1 != true || !context.mounted) return;

  // ── Stage 2: load preview, then ask for final confirmation ────────────
  final farmProvider = context.read<FarmProvider>();

  await farmProvider.loadDeletionPreview(farm.id);
  if (!context.mounted) return;

  if (farmProvider.deletionPreviewError != null) {
    _showSnackBar(
      context,
      l10n.t('farmDeletePreviewError', {
        'error': farmProvider.deletionPreviewError,
      }),
      isError: true,
    );
    farmProvider.clearDeletionPreview();
    return;
  }

  final preview = farmProvider.deletionPreview!;
  final hasRecords = preview.hasRelatedRecords;

  final stage2 = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final dialogColors = ctx.colors;

      return AlertDialog(
        title: Text(l10n.t('farmConfirmDeletion')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.t('farmDeleteRecordsBody'),
              style: TextStyle(color: dialogColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            _DeletionPreviewRow(
              icon: Icons.grass_outlined,
              label: l10n.t('farmCropSeasons'),
              count: preview.cropSeasons,
            ),
            const SizedBox(height: 8),
            _DeletionPreviewRow(
              icon: Icons.task_alt_outlined,
              label: l10n.t('farmActivities'),
              count: preview.activities,
            ),
            if (preview.cropStages > 0) ...[
              const SizedBox(height: 8),
              _DeletionPreviewRow(
                icon: Icons.stacked_line_chart_rounded,
                label: l10n.t('farmCropStages'),
                count: preview.cropStages,
              ),
            ],
            if (preview.scheduledJobs > 0) ...[
              const SizedBox(height: 8),
              _DeletionPreviewRow(
                icon: Icons.schedule_rounded,
                label: l10n.t('farmScheduledJobs'),
                count: preview.scheduledJobs,
              ),
            ],
            if (preview.scheduledJobExecutions > 0) ...[
              const SizedBox(height: 8),
              _DeletionPreviewRow(
                icon: Icons.history_rounded,
                label: l10n.t('farmJobExecutions'),
                count: preview.scheduledJobExecutions,
              ),
            ],
            if (preview.notificationOutbox > 0) ...[
              const SizedBox(height: 8),
              _DeletionPreviewRow(
                icon: Icons.mark_email_unread_outlined,
                label: l10n.t('farmQueuedNotifications'),
                count: preview.notificationOutbox,
              ),
            ],
            if (!hasRecords) ...[
              const SizedBox(height: 10),
              Text(
                l10n.t('farmNoRelatedRecords'),
                style: TextStyle(
                  color: dialogColors.textSecondary,
                  fontStyle: FontStyle.italic,
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              hasRecords
                  ? l10n.t('farmDeleteTotal', {'count': preview.totalRecords})
                  : l10n.t('farmCannotBeUndone'),
              style: TextStyle(
                color: dialogColors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              farmProvider.clearDeletionPreview();
              Navigator.of(ctx).pop(false);
            },
            child: Text(l10n.t('farmCancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: dialogColors.critical),
            child: Text(l10n.t('farmDeletePermanently')),
          ),
        ],
      );
    },
  );

  if (stage2 != true || !context.mounted) {
    farmProvider.clearDeletionPreview();
    return;
  }

  // ── Execute deletion ─────────────────────────────────────────────────
  final farmId = farm.id;
  final wasLast = farmProvider.farms.length == 1;

  try {
    await farmProvider.deleteFarm(farmId);
  } catch (error) {
    if (context.mounted) {
      var message = error.toString().trim();
      while (message.startsWith('Exception: ')) {
        message = message.substring('Exception: '.length).trim();
      }

      _showSnackBar(
        context,
        l10n.t('farmDeleteFailed', {'message': message}),
        isError: true,
      );
    }
    return;
  }

  if (!context.mounted) return;

  // Refresh dashboard so the overview card updates.
  context.read<DashboardProvider>().refreshDashboard();

  _showSnackBar(
    context,
    wasLast ? l10n.t('farmDeletedLast') : l10n.t('farmDeleted'),
  );
}

void _showSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final colors = context.colors;

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? colors.critical : null,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class _DeletionPreviewRow extends StatelessWidget {
  const _DeletionPreviewRow({
    required this.icon,
    required this.label,
    required this.count,
  });

  final IconData icon;
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Icon(icon, color: colors.textSecondary, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: colors.textPrimary, fontSize: 13),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: count > 0
                ? colors.critical.withValues(alpha: 0.08)
                : colors.fillSubtle,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              color: count > 0 ? colors.critical : colors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
