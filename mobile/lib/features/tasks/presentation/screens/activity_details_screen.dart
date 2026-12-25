import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import '../widgets/activity_tile.dart';
import 'schedule_review_sheet.dart';

class ActivityDetailsScreen extends StatefulWidget {
  const ActivityDetailsScreen({
    super.key,
    required this.activity,
    this.readOnly = false,
  });

  final FarmActivityItemModel activity;
  final bool readOnly;

  @override
  State<ActivityDetailsScreen> createState() => _ActivityDetailsScreenState();
}

class _ActivityDetailsScreenState extends State<ActivityDetailsScreen> {
  late FarmActivityItemModel _activity;

  bool _busy = false;
  bool _choosingCompletion = false;

  @override
  void initState() {
    super.initState();
    _activity = widget.activity;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    // Prefer the provider's freshest copy. A mutation (for example setting a
    // reminder) bumps the crop schedule revision on the server, and the next
    // action from this screen must use that new revision instead of the one
    // captured when the screen opened.
    final live = context.watch<TaskProvider>().activityById(_activity.id);
    final activity =
        live != null &&
            live.cropScheduleRevision >= _activity.cropScheduleRevision
        ? live
        : _activity;

    final overdue = activity.isOverdue && activity.isOpen;

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 12, 0),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('activity_details_back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      context.l10n.t('activity'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('activity_details_history'),
                    tooltip: context.l10n.t('history'),
                    onPressed: _showHistory,
                    icon: Icon(
                      Icons.history_rounded,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                physics: const BouncingScrollPhysics(),
                children: [
                  _Hero(activity: activity, overdue: overdue),
                  const SizedBox(height: 16),
                  _ScheduleSection(activity: activity),
                  if ((activity.description ?? '').isNotEmpty ||
                      (activity.notes ?? '').isNotEmpty)
                    _DetailsSection(activity: activity),
                  if (activity.isSkipped) _SkipSection(activity: activity),
                  _DependencySection(activity: activity),
                  const SizedBox(height: 10),
                  if (!widget.readOnly)
                    _ActionsSection(
                      activity: activity,
                      busy: _busy,
                      onComplete: _complete,
                      onReschedule: _reschedule,
                      onSkip: _skip,
                      onRestore: _restore,
                      onReopen: _reopen,
                      onCorrect: _correct,
                      onAskAi: _askAi,
                      onReminder: _setReminder,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // ACTIONS
  // ============================================================

  /// Refreshes the screen's working copy from the provider before an action
  /// so revision-guarded mutations use the latest server schedule revision.
  void _adoptLatest() {
    final latest = context.read<TaskProvider>().activityById(_activity.id);
    if (latest != null &&
        latest.cropScheduleRevision >= _activity.cropScheduleRevision) {
      _activity = latest;
    }
  }

  /// Runs a provider action and reports honestly:
  /// - success + still queued => "saved on this device" (never "synced");
  /// - success + confirmed => no banner (the screen reflects the server);
  /// - failure => the provider's error message.
  Future<bool> _runGuarded(Future<bool> Function() action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    bool success;
    try {
      success = await action();
    } on Exception {
      success = false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }

    if (!mounted) return success;

    final provider = context.read<TaskProvider>();

    if (!success) {
      final message = provider.syncMessage;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message ?? context.l10n.t('unableUpdateActivity')),
          ),
        );

      return false;
    }

    if (provider.pendingOperationForActivity(_activity.id) != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.l10n.t('savedLocally'))));
    }

    return true;
  }

  Future<void> _complete() async {
    if (_busy || _choosingCompletion) return;
    _adoptLatest();
    if (!_activity.isOpen) return;
    _choosingCompletion = true;
    final DateTime? date;
    try {
      date = await _pickDate(
        context,
        title: context.l10n.t('whenCompleted'),
        initial: _activity.completedDate ?? DateTime.now(),
        allowFuture: false,
      );
    } finally {
      _choosingCompletion = false;
    }
    if (date == null || !mounted || _busy) return;
    _adoptLatest();
    if (!_activity.isOpen) return;

    final saved = await _runGuarded(() async {
      final provider = context.read<TaskProvider>();
      return provider.completeActivity(_activity, completedDate: date);
    });

    if (!mounted) return;
    if (!saved) {
      HapticFeedback.heavyImpact();
      return;
    }

    // Local enqueue is enough for feedback; server sync may still be pending.
    HapticFeedback.mediumImpact();
    setState(() {
      _activity = _activity.copyWith(
        status: TaskActivityStatus.completed,
        completedDate: date,
      );
    });

    await _offerRemainingReview();
  }

  Future<void> _reschedule() async {
    _adoptLatest();
    final date = await _pickDate(
      context,
      title: context.l10n.t('newScheduledDate'),
      initial: _activity.scheduledDate,
    );

    if (date == null || !mounted) return;

    final saved = await _runGuarded(() async {
      final provider = context.read<TaskProvider>();
      return provider.rescheduleActivity(_activity, date);
    });

    if (!mounted || !saved) return;

    setState(() {
      _activity = _activity.copyWith(scheduledDate: date);
    });

    await _offerRemainingReview();
  }

  Future<void> _skip() async {
    _adoptLatest();
    final selection = await _pickSkipReason(context, activity: _activity);

    if (selection == null || !mounted) return;

    final saved = await _runGuarded(() async {
      final provider = context.read<TaskProvider>();
      return provider.skipActivity(
        _activity,
        reason: selection.reason,
        reasonNote: selection.note,
      );
    });

    if (!mounted || !saved) return;

    setState(() {
      _activity = _activity.copyWith(
        status: TaskActivityStatus.skipped,
        completedDate: DateTime.now(),
        skipReason: selection.reason,
        skipReasonNote: selection.note,
      );
    });

    await _offerRemainingReview();
  }

  Future<void> _restore() async {
    _adoptLatest();
    final saved = await _runGuarded(
      () => context.read<TaskProvider>().restoreActivity(_activity),
    );
    if (!mounted || !saved) return;

    setState(() {
      _activity = _activity.copyWith(
        status: TaskActivityStatus.pending,
        clearCompletedDate: true,
        clearSkipReason: true,
      );
    });
  }

  Future<void> _reopen() async {
    _adoptLatest();
    final note = await _promptNote(
      context,
      title: context.l10n.t('reopenActivity'),
      hint: context.l10n.t('whyReopen'),
    );

    if (note == null || !mounted) return;

    final saved = await _runGuarded(
      () => context.read<TaskProvider>().reopenActivity(_activity, note: note),
    );

    if (!mounted || !saved) return;

    setState(() {
      _activity = _activity.copyWith(
        status: TaskActivityStatus.pending,
        clearCompletedDate: true,
      );
    });
  }

  Future<void> _correct() async {
    _adoptLatest();
    final date = await _pickDate(
      context,
      title: context.l10n.t('correctRecordedDate'),
      initial: _activity.completedDate ?? DateTime.now(),
      allowFuture: false,
    );

    if (date == null || !mounted) return;

    final note = await _promptNote(
      context,
      title: context.l10n.t('whyCorrect'),
      hint: context.l10n.t('correctionHint'),
    );

    if (note == null || !mounted) return;

    final saved = await _runGuarded(
      () => context.read<TaskProvider>().correctActivity(
        _activity,
        completedDate: date,
        note: note,
      ),
    );

    if (!mounted || !saved) return;

    setState(() {
      _activity = _activity.copyWith(completedDate: date);
    });
  }

  Future<void> _setReminder() async {
    _adoptLatest();
    final picked = await showIOSTimePicker(
      context,
      hour: _activity.reminderHour ?? 6,
      minute: _activity.reminderMinute ?? 0,
    );

    if (picked == null || !mounted) return;

    final saved = await _runGuarded(
      () => context.read<TaskProvider>().setActivityReminderTime(
        _activity,
        hour: picked.$1,
        minute: picked.$2,
      ),
    );

    if (!mounted || !saved) return;

    setState(() {
      _adoptLatest();
      _activity = _activity.copyWith(
        reminderHour: picked.$1,
        reminderMinute: picked.$2,
      );
    });
  }

  Future<void> _askAi() async {
    _adoptLatest();
    await showScheduleReviewSheet(
      context,
      cropId: _activity.cropSeasonId,
      triggerActivityId: _activity.id,
      initialMode: ScheduleReviewMode.ai,
    );
  }

  Future<void> _offerRemainingReview() async {
    if (!mounted) return;
    _adoptLatest();

    final choice = await showRemainingActivitiesPrompt(context);

    if (choice == null || choice == RemainingChoice.keep || !mounted) {
      return;
    }

    await showScheduleReviewSheet(
      context,
      cropId: _activity.cropSeasonId,
      triggerActivityId: _activity.id,
      initialMode: choice == RemainingChoice.ai
          ? ScheduleReviewMode.ai
          : ScheduleReviewMode.manual,
    );
  }

  Future<void> _showHistory() async {
    _adoptLatest();
    final provider = context.read<TaskProvider>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _HistorySheet(
        activity: _activity,
        loadHistory: () => provider.loadHistory(_activity.id),
      ),
    );
  }
}

// ============================================================
// SECTIONS
// ============================================================

class _Hero extends StatelessWidget {
  const _Hero({required this.activity, required this.overdue});

  final FarmActivityItemModel activity;
  final bool overdue;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final accent = activity.isSkipped
        ? colors.textTertiary
        : activity.isCompleted
        ? colors.green
        : overdue
        ? colors.orange
        : colors.primaryAction;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(activity.isCompleted),
                  tween: Tween(begin: activity.isCompleted ? 0.82 : 1, end: 1),
                  duration: FarmMotion.duration(context),
                  curve: FarmMotion.enter,
                  builder: (_, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Icon(
                    activity.isCompleted
                        ? Icons.check_rounded
                        : activityTypeIcon(activity.activityType),
                    color: accent,
                    size: 23,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      activity.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        activity.cropName,
                        if ((activity.stageName ?? '').isNotEmpty)
                          activity.stageName!,
                      ].join(' · '),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActivityStatusBadge(status: activity.status, isOverdue: overdue),
              _Pill(
                icon: Icons.flag_outlined,
                label: taskPriorityLabel(context, activity.priority),
                color: activity.priority.isCritical
                    ? colors.critical
                    : colors.textSecondary,
              ),
              if (activity.isOverdue)
                _Pill(
                  icon: Icons.warning_amber_rounded,
                  label: activity.overdueDays == 1
                      ? l10n.t('oneDayOverdue')
                      : l10n.t('daysOverdue', {'count': activity.overdueDays}),
                  color: colors.orange,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(9),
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
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupedSection extends StatelessWidget {
  const _GroupedSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                for (var index = 0; index < children.length; index++) ...[
                  children[index],
                  if (index != children.length - 1)
                    Divider(
                      height: 0.6,
                      indent: 16,
                      endIndent: 16,
                      color: colors.separator,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: color ?? colors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScheduleSection extends StatelessWidget {
  const _ScheduleSection({required this.activity});

  final FarmActivityItemModel activity;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return _GroupedSection(
      title: l10n.t('schedule'),
      children: [
        _Row(
          label: l10n.t('originalDate'),
          value: _localizedDate(
            context,
            activity.originalScheduledDate ?? activity.scheduledDate,
          ),
        ),
        _Row(
          label: l10n.t('currentDate'),
          value: _localizedDate(context, activity.scheduledDate),
        ),
        if (activity.actualStartDate != null)
          _Row(
            label: l10n.t('actualStart'),
            value: _localizedDate(context, activity.actualStartDate),
          ),
        if (activity.completedDate != null)
          _Row(
            label: activity.isSkipped
                ? l10n.t('skippedOn')
                : l10n.t('completedOn'),
            value: _localizedDate(context, activity.completedDate),
            color: activity.isSkipped
                ? context.colors.textSecondary
                : context.colors.green,
          ),
      ],
    );
  }
}

class _DetailsSection extends StatelessWidget {
  const _DetailsSection({required this.activity});

  final FarmActivityItemModel activity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget block(String title, String text) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              text,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.45,
              ),
            ),
          ],
        ),
      );
    }

    return _GroupedSection(
      title: context.l10n.t('guidance'),
      children: [
        if ((activity.description ?? '').isNotEmpty)
          block(context.l10n.t('purpose'), activity.description!),
        if ((activity.notes ?? '').isNotEmpty)
          block(context.l10n.t('instructions'), activity.notes!),
      ],
    );
  }
}

class _SkipSection extends StatelessWidget {
  const _SkipSection({required this.activity});

  final FarmActivityItemModel activity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return _GroupedSection(
      title: context.l10n.t('skipRecord'),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.remove_circle_outline_rounded,
                size: 18,
                color: colors.textTertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      taskSkipReasonLabel(context, activity.skipReason) ??
                          context.l10n.t('noReasonRecorded'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if ((activity.skipReasonNote ?? '').isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        activity.skipReasonNote!,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DependencySection extends StatelessWidget {
  const _DependencySection({required this.activity});

  final FarmActivityItemModel activity;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return _GroupedSection(
      title: l10n.t('context'),
      children: [
        _Row(label: l10n.t('crop'), value: activity.cropName),
        if ((activity.stageName ?? '').isNotEmpty)
          _Row(label: l10n.t('stage'), value: activity.stageName!),
        _Row(
          label: l10n.t('cropStatus'),
          value: humanizeWireValue(activity.cropStatus),
        ),
        if (activity.estimatedDurationMinutes != null)
          _Row(
            label: l10n.t('estimatedTime'),
            value:
                '${activity.estimatedDurationMinutes} '
                '${l10n.t('minutesShort')}',
          ),
      ],
    );
  }
}

class _ActionsSection extends StatelessWidget {
  const _ActionsSection({
    required this.activity,
    required this.busy,
    required this.onComplete,
    required this.onReschedule,
    required this.onSkip,
    required this.onRestore,
    required this.onReopen,
    required this.onCorrect,
    required this.onAskAi,
    required this.onReminder,
  });

  final FarmActivityItemModel activity;
  final bool busy;
  final VoidCallback onComplete;
  final VoidCallback onReschedule;
  final VoidCallback onSkip;
  final VoidCallback onRestore;
  final VoidCallback onReopen;
  final VoidCallback onCorrect;
  final VoidCallback onAskAi;
  final VoidCallback onReminder;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    Widget button({
      required String label,
      required IconData icon,
      required VoidCallback onPressed,
      bool filled = false,
      Color? color,
    }) {
      if (filled) {
        return FilledButton.icon(
          onPressed: busy ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: color ?? colors.primaryAction,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(FarmMateMetrics.buttonRadius),
            ),
          ),
          icon: Icon(icon, size: 18),
          label: Text(label),
        );
      }

      return OutlinedButton.icon(
        onPressed: busy ? null : onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: color ?? colors.textPrimary,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FarmMateMetrics.buttonRadius),
          ),
        ),
        icon: Icon(icon, size: 18),
        label: Text(label),
      );
    }

    if (activity.isOpen) {
      return Column(
        children: [
          button(
            label: l10n.t('markCompleted'),
            icon: Icons.check_rounded,
            onPressed: onComplete,
            filled: true,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: button(
                  label: l10n.t('reschedule'),
                  icon: Icons.event_repeat_rounded,
                  onPressed: onReschedule,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: button(
                  label: l10n.t('skip'),
                  icon: Icons.remove_circle_outline_rounded,
                  onPressed: onSkip,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          button(
            label: l10n.t('askAi'),
            icon: Icons.auto_awesome_rounded,
            onPressed: onAskAi,
          ),
          const SizedBox(height: 8),
          button(
            label: l10n.t('reminderTime'),
            icon: Icons.alarm_rounded,
            onPressed: onReminder,
          ),
        ],
      );
    }

    if (activity.isSkipped) {
      return Column(
        children: [
          button(
            label: l10n.t('restoreActivity'),
            icon: Icons.restore_rounded,
            onPressed: onRestore,
            filled: true,
          ),
          const SizedBox(height: 8),
          button(
            label: l10n.t('correctRecord'),
            icon: Icons.edit_outlined,
            onPressed: onCorrect,
          ),
        ],
      );
    }

    return Column(
      children: [
        button(
          label: l10n.t('reopenActivity'),
          icon: Icons.undo_rounded,
          onPressed: onReopen,
        ),
        const SizedBox(height: 8),
        button(
          label: l10n.t('correctRecord'),
          icon: Icons.edit_outlined,
          onPressed: onCorrect,
        ),
      ],
    );
  }
}

// ============================================================
// HISTORY SHEET
// ============================================================

class _HistorySheet extends StatefulWidget {
  const _HistorySheet({required this.activity, required this.loadHistory});

  final FarmActivityItemModel activity;
  final Future<List<ActivityHistoryEventModel>> Function() loadHistory;

  @override
  State<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<_HistorySheet> {
  late Future<List<ActivityHistoryEventModel>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return FractionallySizedBox(
      heightFactor: 0.75,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.t('activityHistory'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: FutureBuilder<List<ActivityHistoryEventModel>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        context.l10n.t('unableHistory'),
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    );
                  }

                  final events = snapshot.data ?? const [];

                  if (events.isEmpty) {
                    return Center(
                      child: Text(
                        context.l10n.t('noRecordedChanges'),
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    );
                  }

                  return ListView.separated(
                    itemCount: events.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: colors.separator),
                    itemBuilder: (context, index) {
                      final event = events[index];

                      return ListEntrance(
                        index: index,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _eventIcon(event.eventType),
                                size: 18,
                                color: colors.primaryAction,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _eventTypeLabel(context, event.eventType),
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _eventDescription(context, event),
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 13,
                                        height: 1.4,
                                      ),
                                    ),
                                    if ((event.note ?? '').isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        event.note!,
                                        style: TextStyle(
                                          color: colors.textTertiary,
                                          fontSize: 12.5,
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Text(
                                _localizedDate(context, event.createdAt),
                                style: TextStyle(
                                  color: colors.textTertiary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _eventIcon(String type) {
    switch (type) {
      case 'COMPLETED':
        return Icons.check_circle_outline_rounded;
      case 'SKIPPED':
        return Icons.remove_circle_outline_rounded;
      case 'RESCHEDULED':
        return Icons.event_repeat_rounded;
      case 'RESTORED':
        return Icons.restore_rounded;
      case 'REOPENED':
        return Icons.undo_rounded;
      case 'CORRECTED':
        return Icons.edit_outlined;
      default:
        return Icons.history_rounded;
    }
  }

  String _eventTypeLabel(BuildContext context, String type) {
    final l10n = context.l10n;

    switch (type.toUpperCase()) {
      case 'COMPLETED':
        return l10n.t('completed');
      case 'SKIPPED':
        return l10n.t('skipped');
      case 'RESCHEDULED':
        return l10n.t('eventRescheduled');
      case 'RESTORED':
        return l10n.t('eventRestored');
      case 'REOPENED':
        return l10n.t('eventReopened');
      case 'CORRECTED':
        return l10n.t('eventCorrected');
      case 'UPDATED':
        return l10n.t('eventUpdated');
      default:
        return humanizeWireValue(type);
    }
  }

  String _statusWireLabel(BuildContext context, String? value) {
    switch ((value ?? '').toUpperCase()) {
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

  String _eventDescription(
    BuildContext context,
    ActivityHistoryEventModel event,
  ) {
    final l10n = context.l10n;
    final parts = <String>[];

    if (event.previousScheduledDate != null || event.newScheduledDate != null) {
      parts.add(
        '${_localizedDate(context, event.previousScheduledDate)} → '
        '${_localizedDate(context, event.newScheduledDate)}',
      );
    }

    if (event.previousCompletedDate != null || event.newCompletedDate != null) {
      parts.add(
        l10n.t('recordedDateChange', {
          'previous': _localizedDate(context, event.previousCompletedDate),
          'new': _localizedDate(context, event.newCompletedDate),
        }),
      );
    }

    final skipReason = taskSkipReasonLabel(context, event.skipReason);

    if (skipReason != null) {
      parts.add(l10n.t('reasonLabel', {'value': skipReason}));
    }

    if (event.previousStatus != null || event.newStatus != null) {
      parts.add(
        '${_statusWireLabel(context, event.previousStatus)} → '
        '${_statusWireLabel(context, event.newStatus)}',
      );
    }

    if ((event.changeMethod).isNotEmpty) {
      parts.add(l10n.t('byValue', {'value': event.changeMethod.toLowerCase()}));
    }

    return parts.join(' · ');
  }
}

// ============================================================
// DIALOG / SHEET HELPERS
// ============================================================

String _localizedDate(BuildContext context, DateTime? value) {
  if (value == null) return '';

  return context.l10n.formatDate(value);
}

Future<DateTime?> _pickDate(
  BuildContext context, {
  required String title,
  required DateTime initial,
  bool allowFuture = true,
}) {
  DateTime selected = initial;

  final today = DateTime.now();

  final last = allowFuture ? DateTime(today.year + 3) : today;

  final first = DateTime(today.year - 5);

  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;

      return StatefulBuilder(
        builder: (context, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      _QuickDate(
                        label: context.l10n.t('todayQuick'),
                        onTap: () {
                          setSheetState(() {
                            selected = DateTime(
                              today.year,
                              today.month,
                              today.day,
                            );
                          });
                        },
                      ),
                      _QuickDate(
                        label: context.l10n.t('yesterday'),
                        onTap: () {
                          final value = today.subtract(const Duration(days: 1));
                          setSheetState(() {
                            selected = DateTime(
                              value.year,
                              value.month,
                              value.day,
                            );
                          });
                        },
                      ),
                    ],
                  ),
                  CalendarDatePicker(
                    initialDate: initial.isBefore(first)
                        ? first
                        : (initial.isAfter(last) ? last : initial),
                    firstDate: first,
                    lastDate: last,
                    onDateChanged: (value) {
                      setSheetState(() {
                        selected = value;
                      });
                    },
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('date_picker_confirm'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop(selected);
                      },
                      child: Text(
                        context.l10n.t('useDate', {
                          'date': context.l10n.formatDate(selected),
                        }),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _QuickDate extends StatelessWidget {
  const _QuickDate({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 19,
                color: selected ? colors.primaryAction : colors.textTertiary,
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<({TaskSkipReason reason, String? note})?> _pickSkipReason(
  BuildContext context, {
  required FarmActivityItemModel activity,
}) {
  TaskSkipReason selected = TaskSkipReason.notRequired;
  final noteController = TextEditingController();

  return showModalBottomSheet<({TaskSkipReason reason, String? note})>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;

      return StatefulBuilder(
        builder: (context, setSheetState) {
          final needsNote = selected == TaskSkipReason.other;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.viewInsetsOf(context).bottom + 20,
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.t('whySkip'),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (activity.priority.isCritical) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.critical.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: colors.critical,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              context.l10n.t('criticalSkipWarning'),
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  for (final reason in TaskSkipReason.values)
                    _ReasonRow(
                      key: Key('skip_reason_${reason.wireValue}'),
                      label: taskSkipReasonLabel(context, reason) ?? '',
                      selected: selected == reason,
                      onTap: () {
                        setSheetState(() {
                          selected = reason;
                        });
                      },
                    ),
                  if (needsNote) ...[
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('skip_reason_note'),
                      controller: noteController,
                      maxLength: 500,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: context.l10n.t('tellUs'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('skip_reason_confirm'),
                      onPressed: () {
                        if (needsNote &&
                            noteController.text.trim().length < 3) {
                          return;
                        }

                        Navigator.of(sheetContext).pop((
                          reason: selected,
                          note: noteController.text.trim().isEmpty
                              ? null
                              : noteController.text.trim(),
                        ));
                      },
                      child: Text(context.l10n.t('skipActivity')),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<String?> _promptNote(
  BuildContext context, {
  required String title,
  required String hint,
}) {
  final controller = TextEditingController();

  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;

      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: 10),
              TextField(
                key: const Key('note_field'),
                controller: controller,
                autofocus: true,
                maxLength: 500,
                maxLines: 3,
                decoration: InputDecoration(hintText: hint),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('note_confirm'),
                  onPressed: () {
                    final value = controller.text.trim();

                    if (value.length < 3) return;

                    Navigator.of(sheetContext).pop(value);
                  },
                  child: Text(context.l10n.t('save')),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
