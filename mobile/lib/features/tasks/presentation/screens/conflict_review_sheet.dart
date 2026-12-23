import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import '../widgets/activity_tile.dart';

/// Premium conflict-resolution sheet for a rejected offline operation.
///
/// Shows the originally cached state, the farmer's offline change and the
/// latest server state, then revalidates whichever resolution is chosen
/// against the current schedule revision.
Future<void> showConflictReviewSheet(
  BuildContext context,
  PendingTaskOperation operation,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ConflictReviewSheet(operation: operation),
  );
}

class _ConflictReviewSheet extends StatefulWidget {
  const _ConflictReviewSheet({required this.operation});

  final PendingTaskOperation operation;

  @override
  State<_ConflictReviewSheet> createState() => _ConflictReviewSheetState();
}

class _ConflictReviewSheetState extends State<_ConflictReviewSheet> {
  bool _loading = true;
  bool _busy = false;
  bool _serverValidated = false;
  String? _error;
  String? _actionError;

  FarmActivityItemModel? _serverActivity;
  CropScheduleModel? _schedule;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final provider = context.read<TaskProvider>();

    await provider.loadCropSchedule(widget.operation.cropSeasonId);

    if (!mounted) return;

    final schedule = provider.cropSchedule(widget.operation.cropSeasonId);

    FarmActivityItemModel? match;

    for (final item
        in schedule?.activities ?? const <FarmActivityItemModel>[]) {
      if (item.id == widget.operation.activityId) {
        match = item;
        break;
      }
    }

    setState(() {
      _schedule = schedule;
      _serverActivity = match;
      _loading = false;
      _serverValidated =
          schedule != null &&
          !provider.isCropScheduleFromCache(widget.operation.cropSeasonId);
      _error = schedule == null
          ? context.l10n.t('conflictOfflineUnavailable')
          : match == null
          ? context.l10n.t('activityGoneServer')
          : null;
    });

    if (schedule != null) {
      await provider.updateConflictServerState(
        widget.operation,
        schedule,
        match,
      );
    }
  }

  bool get _serverResolved => _serverActivity?.isResolved ?? false;

  bool get _cropClosed {
    final status = (_schedule?.status ?? '').trim().toUpperCase();
    return status == 'HARVESTED' || status == 'CANCELLED';
  }

  bool get _canApplyServerValidatedChange =>
      !_busy &&
      _serverValidated &&
      _serverActivity != null &&
      !_serverResolved &&
      !_cropClosed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final provider = context.watch<TaskProvider>();

    var operation = widget.operation;
    for (final item in provider.pendingOperations) {
      if (item.id == widget.operation.id) {
        operation = item;
        break;
      }
    }
    final server = _serverActivity;
    final serverResolved = _serverResolved;

    return FractionallySizedBox(
      heightFactor: 0.86,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.t('conflictTitle'),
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
              l10n.t('conflictSubtitle'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      physics: const BouncingScrollPhysics(),
                      children: [
                        _ActivityHeader(
                          title: operation.activityTitle,
                          farmName: _farmName(provider, operation),
                          cropName:
                              provider
                                  .cropSchedule(operation.cropSeasonId)
                                  ?.cropName ??
                              '',
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          _Notice(
                            icon: Icons.info_outline_rounded,
                            color: colors.orange,
                            text: _error!,
                          ),
                        ],
                        const SizedBox(height: 14),
                        _StateCard(
                          title: l10n.t('cachedState'),
                          color: colors.textSecondary,
                          rows: [
                            (
                              l10n.t('currentDate'),
                              _dateLabel(
                                context,
                                operation.previousScheduledDate,
                              ),
                            ),
                            (
                              l10n.t('stage'),
                              _wireStatus(context, operation.previousStatus),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _StateCard(
                          title: l10n.t('yourOfflineChange'),
                          color: colors.blue,
                          rows: _offlineRows(operation, l10n),
                        ),
                        const SizedBox(height: 8),
                        _StateCard(
                          title: l10n.t('serverState'),
                          color: serverResolved ? colors.orange : colors.green,
                          rows: server == null
                              ? [(l10n.t('stage'), l10n.t('notFound'))]
                              : [
                                  (
                                    l10n.t('currentDate'),
                                    _dateLabel(context, server.scheduledDate),
                                  ),
                                  (
                                    l10n.t('stage'),
                                    taskStatusLabel(context, server.status),
                                  ),
                                  if (server.completedDate != null)
                                    (
                                      server.isSkipped
                                          ? l10n.t('skippedOn')
                                          : l10n.t('completedOn'),
                                      _dateLabel(context, server.completedDate),
                                    ),
                                  if (server.skipReason != null)
                                    (
                                      l10n.t('skipReason'),
                                      taskSkipReasonLabel(
                                            context,
                                            server.skipReason,
                                          ) ??
                                          '',
                                    ),
                                ],
                        ),
                        const SizedBox(height: 10),
                        _Notice(
                          icon: Icons.compare_arrows_rounded,
                          color: colors.orange,
                          text: _explanation(operation, l10n),
                        ),
                        if (serverResolved || _cropClosed) ...[
                          const SizedBox(height: 8),
                          _Notice(
                            icon: Icons.warning_amber_rounded,
                            color: colors.critical,
                            text: l10n.t('reviewLifecycleFirst'),
                          ),
                        ] else if (!_serverValidated) ...[
                          const SizedBox(height: 8),
                          _Notice(
                            icon: Icons.cloud_off_rounded,
                            color: colors.textSecondary,
                            text: l10n.t('conflictOfflineReapply'),
                          ),
                        ] else ...[
                          const SizedBox(height: 8),
                          _Notice(
                            icon: Icons.refresh_rounded,
                            color: colors.textSecondary,
                            text: l10n.t('conflictRecheckNote'),
                          ),
                        ],
                        if (_actionError != null) ...[
                          const SizedBox(height: 8),
                          _Notice(
                            icon: Icons.error_outline_rounded,
                            color: colors.critical,
                            text: _actionError!,
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          key: const Key('conflict_keep_mine'),
                          onPressed: !_canApplyServerValidatedChange
                              ? null
                              : () => _resolve(
                                  (latest) => provider.reapplyConflict(latest),
                                  operation,
                                ),
                          icon: const Icon(Icons.upload_rounded, size: 18),
                          label: Text(l10n.t('keepMine')),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          key: const Key('conflict_keep_server'),
                          onPressed: _busy
                              ? null
                              : () => _resolve(
                                  (latest) => provider.useServerVersion(latest),
                                  operation,
                                ),
                          icon: const Icon(Icons.cloud_done_outlined, size: 18),
                          label: Text(l10n.t('keepServer')),
                        ),
                        const SizedBox(height: 8),
                        if (operation.kind == PendingOperationKind.reschedule)
                          OutlinedButton.icon(
                            key: const Key('conflict_choose_date'),
                            onPressed: !_canApplyServerValidatedChange
                                ? null
                                : () => _chooseDate(provider, operation),
                            icon: const Icon(
                              Icons.edit_calendar_outlined,
                              size: 18,
                            ),
                            label: Text(l10n.t('reviewAnotherDate')),
                          ),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('conflict_later'),
                          onPressed: _busy
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: Text(l10n.t('resolveLater')),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _resolve(
    Future<bool> Function(PendingTaskOperation operation) action,
    PendingTaskOperation operation,
  ) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });

    final resolved = await action(operation);

    if (!mounted) return;

    if (resolved) {
      Navigator.of(context).pop();
      return;
    }

    setState(() {
      _busy = false;
      _actionError = context.l10n.t('conflictResolutionFailed');
    });
  }

  Future<void> _chooseDate(
    TaskProvider provider,
    PendingTaskOperation operation,
  ) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: operation.scheduledDate ?? DateTime.now(),
      firstDate: _schedule?.sowingDate ?? DateTime(DateTime.now().year - 5),
      lastDate: DateTime(DateTime.now().year + 3),
      helpText: context.l10n.t('newScheduledDate'),
    );

    if (picked == null || !mounted) return;

    await _resolve(
      (latest) => provider.reviseConflict(latest, picked),
      operation,
    );
  }

  String _farmName(TaskProvider provider, PendingTaskOperation operation) {
    final farmId = operation.farmId;

    if (farmId != null) {
      for (final farm in provider.overview?.farms ?? const []) {
        if (farm.farmId == farmId) return farm.farmName;
      }
    }

    final selected = provider.selectedFarmSummary;
    if (selected != null && (farmId == null || selected.farmId == farmId)) {
      return selected.farmName;
    }

    return '';
  }

  String _explanation(PendingTaskOperation operation, AppLocalizations l10n) {
    var category = operation.conflictCategory;

    if (_cropClosed) {
      category = ConflictCategory.cropLifecycle;
    } else if (_serverActivity == null && _serverValidated) {
      category = ConflictCategory.activityDeleted;
    } else if (category == ConflictCategory.none) {
      category = ConflictCategory.scheduleRevision;
    }

    return switch (category) {
      ConflictCategory.scheduleRevision => l10n.t('conflictExplainRevision'),
      ConflictCategory.activityDeleted => l10n.t('conflictExplainDeleted'),
      ConflictCategory.cropLifecycle => l10n.t('conflictExplainCropClosed'),
      ConflictCategory.permissionRevoked => l10n.t('conflictExplainPermission'),
      ConflictCategory.validation => l10n.t('conflictExplainValidation'),
      ConflictCategory.authentication => l10n.t(
        'conflictExplainAuthentication',
      ),
      ConflictCategory.connectivity => l10n.t('conflictExplainConnectivity'),
      ConflictCategory.none ||
      ConflictCategory.unknown => l10n.t('conflictExplainUnknown'),
    };
  }

  List<(String, String)> _offlineRows(
    PendingTaskOperation operation,
    AppLocalizations l10n,
  ) {
    switch (operation.kind) {
      case PendingOperationKind.complete:
        return [
          (
            l10n.t('markCompleted'),
            _dateLabel(context, operation.completedDate),
          ),
        ];
      case PendingOperationKind.skip:
        return [
          (
            l10n.t('skip'),
            taskSkipReasonLabel(context, operation.skipReason) ?? '',
          ),
          if ((operation.skipReasonNote ?? '').isNotEmpty)
            (l10n.t('whySkip'), operation.skipReasonNote!),
        ];
      case PendingOperationKind.reschedule:
        return [
          (
            l10n.t('newScheduledDate'),
            _dateLabel(context, operation.scheduledDate),
          ),
        ];
    }
  }

  String _dateLabel(BuildContext context, DateTime? value) {
    if (value == null) return '--';
    return context.l10n.formatDate(value);
  }

  String _wireStatus(BuildContext context, String? value) {
    switch ((value ?? '').trim().toUpperCase()) {
      case 'PENDING':
        return context.l10n.t('upcoming');
      case 'IN_PROGRESS':
        return context.l10n.t('inProgress');
      case 'COMPLETED':
        return context.l10n.t('completed');
      case 'SKIPPED':
        return context.l10n.t('skipped');
      default:
        return humanizeWireValue(value);
    }
  }
}

class _ActivityHeader extends StatelessWidget {
  const _ActivityHeader({
    required this.title,
    required this.farmName,
    required this.cropName,
  });

  final String title;
  final String farmName;
  final String cropName;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          [farmName, cropName].where((item) => item.isNotEmpty).join(' · '),
          style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
        ),
      ],
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.title,
    required this.color,
    required this.rows,
  });

  final String title;
  final Color color;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.separator, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      label,
                      style: TextStyle(
                        color: colors.textTertiary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value.isEmpty ? '--' : value,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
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

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
