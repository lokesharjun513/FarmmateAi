import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import '../widgets/activity_tile.dart';
import '../widgets/farm_progress_card.dart';
import 'activity_details_screen.dart';
import 'farm_history_screen.dart';
import 'unresolved_changes_sheet.dart';

enum FarmTasksView { timeline, calendar }

class FarmTasksScreen extends StatefulWidget {
  const FarmTasksScreen({
    super.key,
    required this.farmId,
    required this.farmName,
    this.initialCropId,
    this.onBack,
  });

  final String farmId;
  final String farmName;
  final String? initialCropId;
  final VoidCallback? onBack;

  @override
  State<FarmTasksScreen> createState() => _FarmTasksScreenState();
}

class _FarmTasksScreenState extends State<FarmTasksScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _todayKey = GlobalKey();

  FarmTasksView _view = FarmTasksView.timeline;
  String? _cropFilter;
  DateTime? _calendarMonth;
  DateTime? _selectedDate;
  bool _focusedToday = false;

  @override
  void initState() {
    super.initState();
    _cropFilter = widget.initialCropId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<TaskProvider>().loadFarm(widget.farmId);
      if (_cropFilter != null) {
        context.read<TaskProvider>().loadCropSchedule(_cropFilter!);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _focusToday(DateTime? today) {
    if (_focusedToday || today == null) return;

    _focusedToday = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _todayKey.currentContext;

      if (target == null) return;

      Scrollable.ensureVisible(
        target,
        duration: FarmMotion.duration(target),
        curve: FarmMotion.enter,
        alignment: 0.1,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final provider = context.watch<TaskProvider>();

    final summary = provider.selectedFarmId == widget.farmId
        ? provider.selectedFarmSummary
        : null;
    final timeline = provider.selectedFarmId == widget.farmId
        ? provider.timeline
        : null;

    final today = summary?.farmToday ?? timeline?.farmToday;

    final selectedCrop = _cropFilter;
    final schedule = selectedCrop == null
        ? null
        : provider.cropSchedule(selectedCrop);

    final activities = (schedule?.activities ?? timeline?.activities ?? [])
        .where(
          (item) => selectedCrop == null || item.cropSeasonId == selectedCrop,
        )
        .toList();

    _focusToday(today);

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(
              farmName: summary?.farmName ?? widget.farmName,
              cropLabel: summary?.cropLabel,
              timezoneResolved: summary?.timezoneResolved ?? true,
              onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
              onHistory: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FarmHistoryScreen(
                      farmId: widget.farmId,
                      farmName: summary?.farmName ?? widget.farmName,
                    ),
                  ),
                );
              },
              view: _view,
              onToggleView: () {
                setState(() {
                  _view = _view == FarmTasksView.timeline
                      ? FarmTasksView.calendar
                      : FarmTasksView.timeline;

                  if (_view == FarmTasksView.calendar &&
                      _calendarMonth == null) {
                    final base = today ?? DateTime.now();
                    _calendarMonth = DateTime(base.year, base.month);
                    _selectedDate = today;
                  }
                });
              },
            ),
            Expanded(
              child: RefreshIndicator(
                color: colors.primaryAction,
                onRefresh: () async {
                  await provider.loadFarm(widget.farmId);
                  if (_cropFilter != null) {
                    await provider.loadCropSchedule(_cropFilter!);
                  }
                },
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverList.list(
                            children: [
                              if (provider.isLoadingFarm && timeline == null)
                                const _LoadingBlock()
                              else if (provider.farmError != null &&
                                  timeline == null)
                                _ErrorBlock(
                                  message: provider.farmError!,
                                  onRetry: () =>
                                      provider.loadFarm(widget.farmId),
                                )
                              else ...[
                                if (summary != null) ...[
                                  FarmProgressCard(farm: summary),
                                  const SizedBox(height: 14),
                                ],
                                if (!(summary?.timezoneResolved ?? true))
                                  const _TimezoneWarning(),
                                if (provider.hasPendingChanges ||
                                    provider.syncState ==
                                        TaskSyncState.conflict)
                                  _PendingStrip(
                                    provider: provider,
                                    onReview: () =>
                                        showUnresolvedChangesSheet(context),
                                  ),
                                _CropFilter(
                                  crops: [
                                    ...?summary?.crops,
                                    if (schedule != null &&
                                        !(summary?.crops.any(
                                              (crop) =>
                                                  crop.cropSeasonId ==
                                                  selectedCrop,
                                            ) ??
                                            false))
                                      CropTaskSummaryModel(
                                        cropSeasonId: schedule.cropSeasonId,
                                        cropName: schedule.cropName,
                                        status: schedule.status,
                                        isActive: schedule.status == 'ACTIVE',
                                        progress: schedule.progress,
                                      ),
                                  ],
                                  selected: _cropFilter,
                                  onSelected: (value) {
                                    setState(() {
                                      _cropFilter = value;
                                    });
                                    if (value != null) {
                                      provider.loadCropSchedule(value);
                                    }
                                  },
                                ),
                                if (schedule != null)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Text(
                                      '${context.l10n.t('journeyCurrentStage')}: '
                                      '${schedule.status == 'ACTIVE' ? schedule.activeStage?.name ?? context.l10n.t('journeyNoActiveStage') : context.l10n.t('journeyNoActiveStage')}',
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                _SegmentedView(
                                  view: _view,
                                  onChanged: (value) {
                                    setState(() {
                                      _view = value;

                                      if (value == FarmTasksView.calendar &&
                                          _calendarMonth == null) {
                                        final base = today ?? DateTime.now();
                                        _calendarMonth = DateTime(
                                          base.year,
                                          base.month,
                                        );
                                        _selectedDate = today;
                                      }
                                    });
                                  },
                                ),
                                const SizedBox(height: 10),
                                if (_view == FarmTasksView.calendar)
                                  _buildCalendar(activities, today),
                              ],
                            ],
                          ),
                          if (_view == FarmTasksView.timeline &&
                              timeline != null)
                            ..._buildTimeline(activities, today),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // TIMELINE
  // ============================================================

  List<Widget> _buildTimeline(
    List<FarmActivityItemModel> activities,
    DateTime? today,
  ) {
    final l10n = context.l10n;

    if (activities.isEmpty) {
      return const [SliverToBoxAdapter(child: _EmptyBlock())];
    }

    final previous = <FarmActivityItemModel>[];
    final todayItems = <FarmActivityItemModel>[];
    final upcoming = <FarmActivityItemModel>[];

    for (final item in activities) {
      if (item.isResolved || !item.isOpen) {
        previous.add(item);
        continue;
      }

      if (today == null) {
        upcoming.add(item);
        continue;
      }

      if (item.scheduledDate.isBefore(today)) {
        previous.add(item);
      } else if (_sameDay(item.scheduledDate, today)) {
        todayItems.add(item);
      } else {
        upcoming.add(item);
      }
    }

    previous.sort((a, b) {
      final aDate = a.completedDate ?? a.scheduledDate;
      final bDate = b.completedDate ?? b.scheduledDate;
      return bDate.compareTo(aDate);
    });

    todayItems.sort((a, b) => b.priority.weight.compareTo(a.priority.weight));

    upcoming.sort((a, b) => a.scheduledDate.compareTo(b.scheduledDate));

    final widgets = <Widget>[];
    Widget tiles(List<FarmActivityItemModel> items, {bool isToday = false}) =>
        SliverList.builder(
          itemCount: items.length,
          itemBuilder: (_, index) => ListEntrance(
            index: index,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActivityTile(
                activity: items[index],
                isToday: isToday,
                pendingOperation: context
                    .read<TaskProvider>()
                    .pendingOperationForActivity(items[index].id),
                onTap: () => _openActivity(items[index]),
              ),
            ),
          ),
        );

    if (previous.isNotEmpty) {
      widgets.add(
        SliverToBoxAdapter(
          child: TaskSectionHeader(
            title: l10n.t('previous'),
            count: previous.length,
          ),
        ),
      );

      widgets.add(tiles(previous));
    }

    widgets.add(
      SliverToBoxAdapter(
        child: TaskSectionHeader(
          key: _todayKey,
          title: l10n.t('today'),
          count: todayItems.length,
        ),
      ),
    );

    if (todayItems.isEmpty) {
      widgets.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _QuietNote(
              text: today == null
                  ? l10n.t('timezoneUnresolvedToday')
                  : l10n.t('nothingToday'),
            ),
          ),
        ),
      );
    } else {
      widgets.add(tiles(todayItems, isToday: true));
    }

    if (upcoming.isNotEmpty) {
      widgets.add(
        SliverToBoxAdapter(
          child: TaskSectionHeader(
            title: l10n.t('upcoming'),
            count: upcoming.length,
          ),
        ),
      );

      widgets.add(tiles(upcoming));
    }

    return widgets;
  }

  Future<void> _openActivity(FarmActivityItemModel activity) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ActivityDetailsScreen(
          activity: activity,
          readOnly: const ['HARVESTED', 'CANCELLED'].contains(
            context
                .read<TaskProvider>()
                .cropSchedule(activity.cropSeasonId)
                ?.status,
          ),
        ),
      ),
    );

    if (!mounted) return;

    await context.read<TaskProvider>().loadFarm(widget.farmId);
  }

  // ============================================================
  // CALENDAR
  // ============================================================

  Widget _buildCalendar(
    List<FarmActivityItemModel> activities,
    DateTime? today,
  ) {
    final month = _calendarMonth ?? DateTime.now();

    final selected = _selectedDate;

    final dayActivities = selected == null
        ? const <FarmActivityItemModel>[]
        : activities
              .where((item) => _sameDay(item.scheduledDate, selected))
              .toList();

    return Column(
      children: [
        _MonthHeader(
          month: month,
          onPrevious: () {
            setState(() {
              _calendarMonth = DateTime(month.year, month.month - 1);
            });
          },
          onNext: () {
            setState(() {
              _calendarMonth = DateTime(month.year, month.month + 1);
            });
          },
          onToday: () {
            final base = today ?? DateTime.now();
            setState(() {
              _calendarMonth = DateTime(base.year, base.month);
              _selectedDate = today;
            });
          },
        ),
        const SizedBox(height: 8),
        _MonthGrid(
          month: month,
          today: today,
          selected: selected,
          activities: activities,
          onSelect: (value) {
            setState(() {
              _selectedDate = value;
            });
          },
        ),
        const SizedBox(height: 14),
        if (selected == null)
          _QuietNote(text: context.l10n.t('selectDate'))
        else if (dayActivities.isEmpty)
          _QuietNote(
            text: context.l10n.t('noActivitiesOn', {
              'date': context.l10n.formatDate(selected),
            }),
          )
        else ...[
          TaskSectionHeader(
            title: context.l10n.formatDate(selected),
            count: dayActivities.length,
          ),
          for (final item in dayActivities)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActivityTile(
                activity: item,
                pendingOperation: context
                    .read<TaskProvider>()
                    .pendingOperationForActivity(item.id),
                onTap: () => _openActivity(item),
              ),
            ),
        ],
      ],
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

// ============================================================
// HEADER / CONTROLS
// ============================================================

class _Header extends StatelessWidget {
  const _Header({
    required this.farmName,
    required this.cropLabel,
    required this.timezoneResolved,
    required this.onBack,
    required this.onHistory,
    required this.view,
    required this.onToggleView,
  });

  final String farmName;
  final String? cropLabel;
  final bool timezoneResolved;
  final VoidCallback onBack;
  final VoidCallback onHistory;
  final FarmTasksView view;
  final VoidCallback onToggleView;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
      child: Row(
        children: [
          IconButton(
            key: const Key('farm_tasks_back'),
            onPressed: onBack,
            icon: Icon(Icons.chevron_left_rounded, color: colors.textPrimary),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  farmName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                if ((cropLabel ?? '').isNotEmpty)
                  Text(
                    cropLabel!,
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
          ),
          IconButton(
            key: const Key('farm_tasks_history'),
            onPressed: onHistory,
            tooltip: context.l10n.t('history'),
            icon: Icon(Icons.history_rounded, color: colors.textSecondary),
          ),
          IconButton(
            key: const Key('farm_tasks_toggle_view'),
            onPressed: onToggleView,
            tooltip: view == FarmTasksView.timeline
                ? context.l10n.t('calendar')
                : context.l10n.t('timeline'),
            icon: Icon(
              view == FarmTasksView.timeline
                  ? Icons.calendar_month_rounded
                  : Icons.view_timeline_rounded,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CropFilter extends StatelessWidget {
  const _CropFilter({
    required this.crops,
    required this.selected,
    required this.onSelected,
  });

  final List<CropTaskSummaryModel> crops;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (crops.length < 2) return const SizedBox.shrink();

    final colors = context.colors;

    Widget chip(String label, String? value, Key key) {
      final isSelected = selected == value;

      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          key: key,
          label: Text(label),
          selected: isSelected,
          onSelected: (_) => onSelected(value),
          showCheckmark: false,
          labelStyle: TextStyle(
            color: isSelected ? colors.onAccent : colors.textSecondary,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
          selectedColor: colors.primaryAction,
          backgroundColor: colors.surface,
          side: BorderSide(color: colors.separator),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
      );
    }

    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        children: [
          chip(context.l10n.t('allCrops'), null, const Key('crop_filter_all')),
          for (final crop in crops)
            chip(
              crop.cropName,
              crop.cropSeasonId,
              Key('crop_filter_${crop.cropSeasonId}'),
            ),
        ],
      ),
    );
  }
}

class _SegmentedView extends StatelessWidget {
  const _SegmentedView({required this.view, required this.onChanged});

  final FarmTasksView view;
  final ValueChanged<FarmTasksView> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<FarmTasksView>(
      segments: [
        ButtonSegment(
          value: FarmTasksView.timeline,
          label: Text(context.l10n.t('timeline')),
          icon: const Icon(Icons.view_timeline_rounded, size: 16),
        ),
        ButtonSegment(
          value: FarmTasksView.calendar,
          label: Text(context.l10n.t('calendar')),
          icon: const Icon(Icons.calendar_month_rounded, size: 16),
        ),
      ],
      selected: {view},
      onSelectionChanged: (values) => onChanged(values.first),
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
    );
  }
}

// ============================================================
// CALENDAR WIDGETS
// ============================================================

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
  });

  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Expanded(
          child: Text(
            MaterialLocalizations.of(context).formatMonthYear(month),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        TextButton(
          key: const Key('calendar_today'),
          onPressed: onToday,
          child: Text(context.l10n.t('today')),
        ),
        IconButton(
          key: const Key('calendar_previous_month'),
          onPressed: onPrevious,
          icon: Icon(Icons.chevron_left_rounded, color: colors.textSecondary),
        ),
        IconButton(
          key: const Key('calendar_next_month'),
          onPressed: onNext,
          icon: Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
        ),
      ],
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.activities,
    required this.onSelect,
  });

  final DateTime month;
  final DateTime? today;
  final DateTime? selected;
  final List<FarmActivityItemModel> activities;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;

    // Sunday-first grid (iOS Calendar default).
    final leading = first.weekday % 7;

    final cells = <Widget>[];

    final weekdays = MaterialLocalizations.of(context).narrowWeekdays;

    for (final day in weekdays.take(7)) {
      cells.add(
        Center(
          child: Text(
            day,
            style: TextStyle(
              color: colors.textTertiary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox.shrink());
    }

    for (var day = 1; day <= daysInMonth; day++) {
      final date = DateTime(month.year, month.month, day);

      final dayActivities = activities
          .where((item) => _sameDay(item.scheduledDate, date))
          .toList();

      final isSelected = selected != null && _sameDay(selected!, date);
      final isToday = today != null && _sameDay(today!, date);

      final marker = _dayMarker(dayActivities, isToday, colors);

      cells.add(
        Semantics(
          button: true,
          selected: isSelected,
          label: _daySemantics(context, date, dayActivities, isToday),
          child: PressScale(
            child: InkWell(
              key: Key('calendar_day_$day'),
              onTap: () => onSelect(date),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                margin: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  color: isSelected
                      ? colors.primaryAction.withValues(alpha: 0.14)
                      : isToday
                      ? colors.green.withValues(alpha: 0.10)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: isSelected
                      ? Border.all(color: colors.primaryAction, width: 1.2)
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$day',
                      style: TextStyle(
                        color: isToday ? colors.green : colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: isToday || isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (marker != null)
                      Icon(marker.icon, size: 10, color: marker.color)
                    else
                      const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 0.92,
      children: cells,
    );
  }

  _DayMarker? _dayMarker(
    List<FarmActivityItemModel> items,
    bool isToday,
    FarmMateColors colors,
  ) {
    if (items.isEmpty) return null;

    if (items.any((item) => item.isOverdue && item.isOpen)) {
      return _DayMarker(Icons.priority_high_rounded, colors.orange);
    }

    if (items.any((item) => item.isOpen && !item.isResolved)) {
      return _DayMarker(Icons.circle, isToday ? colors.green : colors.blue);
    }

    if (items.every((item) => item.isCompleted)) {
      return _DayMarker(Icons.check_rounded, colors.green);
    }

    return _DayMarker(Icons.remove_rounded, colors.textTertiary);
  }

  String _daySemantics(
    BuildContext context,
    DateTime date,
    List<FarmActivityItemModel> items,
    bool isToday,
  ) {
    final l10n = context.l10n;

    final parts = <String>[context.l10n.formatDate(date)];

    if (isToday) parts.add(l10n.t('today'));

    if (items.isEmpty) {
      parts.add(l10n.t('noActivitiesInDay'));
    } else {
      parts.add(l10n.t('dayActivities', {'count': items.length}));
      final overdue = items
          .where((item) => item.isOverdue && item.isOpen)
          .length;
      if (overdue > 0) {
        parts.add(l10n.t('countOverdue', {'count': overdue}));
      }
      final completed = items.where((item) => item.isCompleted).length;
      if (completed > 0) {
        parts.add(l10n.t('dayCompleted', {'count': completed}));
      }
    }

    return parts.join(', ');
  }
}

class _DayMarker {
  const _DayMarker(this.icon, this.color);

  final IconData icon;
  final Color color;
}

// ============================================================
// SMALL BLOCKS
// ============================================================

class _QuietNote extends StatelessWidget {
  const _QuietNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceSecondary,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 13.5,
          height: 1.4,
        ),
      ),
    );
  }
}

class _EmptyBlock extends StatelessWidget {
  const _EmptyBlock();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        children: [
          Icon(
            Icons.event_available_rounded,
            color: colors.textTertiary,
            size: 34,
          ),
          const SizedBox(height: 10),
          Text(
            context.l10n.t('noActivitiesPlanned'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.t('planCropHint'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, color: colors.critical, size: 32),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            child: Text(context.l10n.t('tryAgain')),
          ),
        ],
      ),
    );
  }
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      children: List.generate(
        4,
        (index) => Container(
          height: 72,
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }
}

class _PendingStrip extends StatelessWidget {
  const _PendingStrip({required this.provider, required this.onReview});

  final TaskProvider provider;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final unresolved =
        provider.pendingConflictCount +
        provider.pendingPermanentFailureCount +
        provider.pendingAuthCount +
        provider.pendingDependencyCount;

    final isConflict =
        unresolved > 0 || provider.syncState == TaskSyncState.conflict;

    final color = isConflict
        ? colors.orange
        : provider.syncState == TaskSyncState.syncing
        ? colors.blue
        : colors.blue;

    final String label;

    if (unresolved > 0) {
      label = l10n.t('syncNeedsReview');
    } else {
      label = switch (provider.syncState) {
        TaskSyncState.syncing => l10n.t('syncCheckingSaved'),
        TaskSyncState.waitingToSync => l10n.t('syncSaving'),
        TaskSyncState.offline => l10n.t('syncReconnecting'),
        TaskSyncState.failed => l10n.t('syncUnableSave'),
        TaskSyncState.conflict => l10n.t('syncNeedsReview'),
        TaskSyncState.idle || TaskSyncState.synced => l10n.t('changesWaiting', {
          'count': provider.pendingCount,
        }),
      };
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            isConflict ? Icons.compare_arrows_rounded : Icons.schedule_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          if (isConflict)
            TextButton(
              key: const Key('farm_unresolved_review'),
              onPressed: onReview,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(l10n.t('review')),
            )
          else if (provider.canRetrySync)
            TextButton(
              key: const Key('farm_sync_retry'),
              onPressed: provider.isSyncing ? null : provider.retrySync,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: Text(l10n.t('retry')),
            ),
        ],
      ),
    );
  }
}

class _TimezoneWarning extends StatelessWidget {
  const _TimezoneWarning();
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.orange.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.location_off_rounded, size: 18, color: colors.orange),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.t('farmLocationUnresolved'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
