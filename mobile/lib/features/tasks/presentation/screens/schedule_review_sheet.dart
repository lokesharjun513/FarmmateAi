import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';

enum ScheduleReviewMode { ai, manual }

enum RemainingChoice { ai, manual, keep }

/// P3.17 section 3.2 / P3.18 section 4.4 - after changing one activity,
/// ask how the remaining activities should be managed.
Future<RemainingChoice?> showRemainingActivitiesPrompt(BuildContext context) {
  return showModalBottomSheet<RemainingChoice>(
    context: context,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      final l10n = sheetContext.l10n;

      Widget option({
        required Key key,
        required IconData icon,
        required String title,
        required String subtitle,
        required RemainingChoice choice,
        bool recommended = false,
      }) {
        return InkWell(
          key: key,
          onTap: () => Navigator.of(sheetContext).pop(choice),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.primaryAction.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 19, color: colors.primaryAction),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (recommended) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primaryAction.withValues(
                                  alpha: 0.12,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                l10n.t('recommended'),
                                style: TextStyle(
                                  color: colors.primaryAction,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textTertiary,
                  size: 20,
                ),
              ],
            ),
          ),
        );
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.t('manageRemaining'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.t('manageRemainingSubtitle'),
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              option(
                key: const Key('remaining_option_ai'),
                icon: Icons.auto_awesome_rounded,
                title: l10n.t('rescheduleAi'),
                subtitle: l10n.t('rescheduleAiSubtitle'),
                choice: RemainingChoice.ai,
                recommended: true,
              ),
              option(
                key: const Key('remaining_option_manual'),
                icon: Icons.edit_calendar_rounded,
                title: l10n.t('rescheduleManual'),
                subtitle: l10n.t('rescheduleManualSubtitle'),
                choice: RemainingChoice.manual,
              ),
              option(
                key: const Key('remaining_option_keep'),
                icon: Icons.check_rounded,
                title: l10n.t('keepSchedule'),
                subtitle: l10n.t('keepScheduleSubtitle'),
                choice: RemainingChoice.keep,
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Opens the AI or manual schedule review for one crop.
Future<void> showScheduleReviewSheet(
  BuildContext context, {
  required String cropId,
  String? triggerActivityId,
  ScheduleReviewMode initialMode = ScheduleReviewMode.ai,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ScheduleReviewSheet(
      cropId: cropId,
      triggerActivityId: triggerActivityId,
      initialMode: initialMode,
    ),
  );
}

class _ScheduleReviewSheet extends StatefulWidget {
  const _ScheduleReviewSheet({
    required this.cropId,
    this.triggerActivityId,
    required this.initialMode,
  });

  final String cropId;
  final String? triggerActivityId;
  final ScheduleReviewMode initialMode;

  @override
  State<_ScheduleReviewSheet> createState() => _ScheduleReviewSheetState();
}

class _ScheduleReviewSheetState extends State<_ScheduleReviewSheet> {
  late ScheduleReviewMode _mode = widget.initialMode;

  CropScheduleModel? _schedule;
  AIProposalModel? _proposal;
  BulkPreviewModel? _preview;

  final Map<String, DateTime> _dates = {};

  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final provider = context.read<TaskProvider>();

    await provider.loadCropSchedule(widget.cropId);

    if (!mounted) return;

    _schedule = provider.cropSchedule(widget.cropId);

    if (_schedule == null) {
      setState(() {
        _loading = false;
        _error = context.l10n.t('unableLoadSchedule');
      });
      return;
    }

    if (_mode == ScheduleReviewMode.ai) {
      final proposal = await provider.proposeAiSchedule(
        widget.cropId,
        triggerActivityId: widget.triggerActivityId,
      );

      if (!mounted) return;

      if (proposal == null) {
        setState(() {
          _loading = false;
          _error =
              provider.scheduleError ?? context.l10n.t('aiUnavailableManual');
          _mode = ScheduleReviewMode.manual;
          _seedManualDates();
        });
        return;
      }

      _proposal = proposal;

      for (final change in proposal.changes) {
        if (change.changed && change.applicable) {
          _dates[change.activityId] = change.proposedDate;
        }
      }
    } else {
      _seedManualDates();
    }

    if (!mounted) return;

    setState(() {
      _loading = false;
    });
  }

  void _seedManualDates() {
    final schedule = _schedule;

    if (schedule == null) return;

    for (final activity in schedule.activities) {
      if (activity.isOpen) {
        _dates.putIfAbsent(activity.id, () => activity.scheduledDate);
      }
    }
  }

  List<ScheduleChangeInput> get _changes {
    final schedule = _schedule;

    if (schedule == null) return const [];

    final result = <ScheduleChangeInput>[];

    for (final activity in schedule.activities) {
      if (!activity.isOpen) continue;

      final date = _dates[activity.id];

      if (date == null) continue;

      if (date == activity.scheduledDate) continue;

      result.add(
        ScheduleChangeInput(activityId: activity.id, scheduledDate: date),
      );
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _mode == ScheduleReviewMode.ai
                        ? l10n.t('aiScheduleReview')
                        : l10n.t('editSchedule'),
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
            if (_schedule != null)
              Text(
                '${_schedule!.cropName} · '
                '${l10n.t('revision', {'value': _schedule!.scheduleRevision})}'
                '${_schedule!.farmToday == null ? "" : " · ${l10n.formatDate(_schedule!.farmToday!)}"}',
                style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
              ),
            const SizedBox(height: 10),
            Expanded(child: _buildBody(colors)),
            if (_error != null && !_loading)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _error!,
                  style: TextStyle(color: colors.critical, fontSize: 11.5),
                ),
              ),
            if (!_loading) _buildFooter(colors),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(FarmMateColors colors) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline_rounded, color: colors.orange, size: 28),
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _load,
              child: Text(context.l10n.t('retry')),
            ),
          ],
        ),
      );
    }

    if (_mode == ScheduleReviewMode.ai) {
      return _buildAiReview(colors);
    }

    return _buildManualEditor(colors);
  }

  Widget _buildAiReview(FarmMateColors colors) {
    final proposal = _proposal;

    if (proposal == null) {
      return const SizedBox.shrink();
    }

    if (proposal.changes.isEmpty) {
      return Center(
        child: Text(
          context.l10n.t('noChangesAi'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      children: [
        if ((proposal.rationale ?? '').isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: colors.primaryAction,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    proposal.rationale!,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (proposal.harvestEstimate.affected)
          _HarvestNote(
            previous: proposal.harvestEstimate.previousEstimate,
            proposed: proposal.harvestEstimate.proposedEstimate,
          ),
        for (final change in proposal.changes)
          _ChangeRow(
            change: change,
            proposed: _dates[change.activityId] ?? change.proposedDate,
            onEdit: change.applicable
                ? () => _editDate(
                    activityId: change.activityId,
                    title: change.title,
                    initial: _dates[change.activityId] ?? change.proposedDate,
                  )
                : null,
          ),
        if (proposal.warnings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final warning in proposal.warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• $warning',
                      style: TextStyle(
                        color: colors.warning,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildManualEditor(FarmMateColors colors) {
    final schedule = _schedule;

    if (schedule == null) return const SizedBox.shrink();

    final open = schedule.activities.where((item) => item.isOpen).toList();

    if (open.isEmpty) {
      return Center(
        child: Text(
          context.l10n.t('noOpenActivities'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }

    return ListView(
      physics: const BouncingScrollPhysics(),
      children: [
        for (final activity in open)
          _ManualRow(
            activity: activity,
            current: _dates[activity.id] ?? activity.scheduledDate,
            onEdit: () => _editDate(
              activityId: activity.id,
              title: activity.title,
              initial: _dates[activity.id] ?? activity.scheduledDate,
            ),
            onReset: () {
              setState(() {
                _dates[activity.id] = activity.scheduledDate;
                _preview = null;
              });
            },
          ),
        if (_preview != null) _PreviewBlock(preview: _preview!),
      ],
    );
  }

  Widget _buildFooter(FarmMateColors colors) {
    final isAi = _mode == ScheduleReviewMode.ai;

    final hasChanges = _changes.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          if (isAi)
            Expanded(
              child: OutlinedButton(
                key: const Key('review_edit_manually'),
                onPressed: () {
                  setState(() {
                    _mode = ScheduleReviewMode.manual;
                    _seedManualDates();
                  });
                },
                child: Text(context.l10n.t('editDates')),
              ),
            )
          else
            Expanded(
              child: OutlinedButton(
                key: const Key('review_preview'),
                onPressed: hasChanges && !_busy ? _previewChanges : null,
                child: Text(context.l10n.t('preview')),
              ),
            ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              key: const Key('review_apply'),
              onPressed: hasChanges && !_busy
                  ? (isAi ? _applyAi : _applyManual)
                  : null,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      isAi
                          ? context.l10n.t('applyAi')
                          : context.l10n.t('saveChanges'),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _editDate({
    required String activityId,
    required String title,
    required DateTime initial,
  }) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(DateTime.now().year - 5),
      lastDate: DateTime(DateTime.now().year + 3),
      helpText: title,
    );

    if (picked == null || !mounted) return;

    setState(() {
      _dates[activityId] = DateTime(picked.year, picked.month, picked.day);
      _preview = null;
    });
  }

  Future<void> _previewChanges() async {
    final provider = context.read<TaskProvider>();

    final preview = await provider.previewBulkChanges(widget.cropId, _changes);

    if (!mounted) return;

    setState(() {
      _preview = preview;
      _error = preview == null ? provider.scheduleError : null;
    });
  }

  Future<void> _applyManual() async {
    final schedule = _schedule;

    if (schedule == null) return;

    setState(() => _busy = true);

    final provider = context.read<TaskProvider>();

    if (_preview == null) {
      await _previewChanges();
    }

    final preview = _preview;

    if (preview == null || !preview.isValid) {
      if (mounted) {
        setState(() => _busy = false);
      }
      return;
    }

    final success = await provider.applyBulkChanges(
      widget.cropId,
      changes: _changes,
      expectedRevision: schedule.scheduleRevision,
    );

    if (!mounted) return;

    setState(() => _busy = false);

    if (success) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _error = provider.scheduleError;
      });
    }
  }

  Future<void> _applyAi() async {
    final proposal = _proposal;

    if (proposal == null) return;

    setState(() => _busy = true);

    final provider = context.read<TaskProvider>();

    final success = await provider.applyAiChanges(
      widget.cropId,
      changes: _changes,
      baseRevision: proposal.baseRevision,
      rationale: proposal.rationale,
    );

    if (!mounted) return;

    setState(() => _busy = false);

    if (success) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _error = provider.scheduleError;
      });
    }
  }
}

// ============================================================
// ROWS
// ============================================================

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.change, required this.proposed, this.onEdit});

  final ScheduleChangePreviewModel change;
  final DateTime proposed;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.separator, width: 0.8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  change.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  change.changed
                      ? '${context.l10n.formatDate(change.previousDate)} → '
                            '${context.l10n.formatDate(proposed)}'
                      : '${context.l10n.formatDate(change.previousDate)} '
                            '${context.l10n.t('unchanged')}',
                  style: TextStyle(
                    color: change.changed
                        ? colors.primaryAction
                        : colors.textTertiary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (change.warnings.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    change.warnings.join(' '),
                    style: TextStyle(
                      color: colors.warning,
                      fontSize: 10.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onEdit != null)
            IconButton(
              onPressed: onEdit,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.edit_calendar_outlined,
                size: 18,
                color: colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _ManualRow extends StatelessWidget {
  const _ManualRow({
    required this.activity,
    required this.current,
    required this.onEdit,
    required this.onReset,
  });

  final FarmActivityItemModel activity;
  final DateTime current;
  final VoidCallback onEdit;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final modified = !_sameDate(current, activity.scheduledDate);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: modified ? colors.primaryAction : colors.separator,
          width: modified ? 1.1 : 0.8,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        activity.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (modified)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryAction.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          context.l10n.t('modified'),
                          style: TextStyle(
                            color: colors.primaryAction,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if ((activity.stageName ?? '').isNotEmpty)
                      activity.stageName!,
                    context.l10n.t('was', {
                      'date': context.l10n.formatDate(activity.scheduledDate),
                    }),
                  ].join(' · '),
                  style: TextStyle(color: colors.textTertiary, fontSize: 10.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onEdit,
            child: Text(
              context.l10n.formatDate(current),
              style: TextStyle(
                color: modified ? colors.primaryAction : colors.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (modified)
            IconButton(
              onPressed: onReset,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.restart_alt_rounded,
                size: 17,
                color: colors.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}

class _PreviewBlock extends StatelessWidget {
  const _PreviewBlock({required this.preview});

  final BulkPreviewModel preview;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceSecondary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (preview.blockingErrors.isNotEmpty)
            for (final error in preview.blockingErrors)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 14,
                      color: colors.critical,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        error,
                        style: TextStyle(
                          color: colors.critical,
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          if (preview.harvestEstimate.affected)
            _HarvestNote(
              previous: preview.harvestEstimate.previousEstimate,
              proposed: preview.harvestEstimate.proposedEstimate,
            ),
          for (final warning in preview.warnings.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '• $warning',
                style: TextStyle(
                  color: colors.warning,
                  fontSize: 10.5,
                  height: 1.3,
                ),
              ),
            ),
          if (preview.isValid && preview.warnings.isEmpty)
            Text(
              context.l10n.t('changesValid'),
              style: TextStyle(
                color: colors.primaryAction,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

class _HarvestNote extends StatelessWidget {
  const _HarvestNote({required this.previous, required this.proposed});

  final DateTime? previous;
  final DateTime? proposed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.orange.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.agriculture_outlined, size: 15, color: colors.orange),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.l10n.t('estimatedHarvest', {
                'previous': previous == null
                    ? ''
                    : context.l10n.formatDate(previous!),
                'proposed': proposed == null
                    ? ''
                    : context.l10n.formatDate(proposed!),
              }),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool _sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
