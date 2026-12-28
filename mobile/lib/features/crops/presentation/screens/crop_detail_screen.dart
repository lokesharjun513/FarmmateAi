import '../crop_form_utils.dart' show dateOnly, formatDate;
import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/presentation/screens/edit_farm_screen.dart';
import '../../../tasks/providers/task_provider.dart';
import '../../../tasks/presentation/screens/activity_details_screen.dart';
import '../../data/crop_repository.dart';
import '../../data/models/crop_plan_models.dart';
import '../../data/models/crop_journey_summary.dart';
import '../../data/models/crop_season_model.dart';
import '../../providers/crop_provider.dart';
import 'edit_crop_screen.dart';

enum _ActivityAction { view }

class CropDetailScreen extends StatefulWidget {
  const CropDetailScreen({super.key, required this.farm, required this.crop});

  final FarmModel farm;
  final CropSeasonModel crop;

  @override
  State<CropDetailScreen> createState() => _CropDetailScreenState();
}

class _CropDetailScreenState extends State<CropDetailScreen> {
  late CropSeasonModel _crop;
  bool _isLoading = false;
  bool _isGeneratingPlan = false;
  bool _generationFailed = false;
  bool _showingSavedPlan = false;
  String? _actionId;
  String? _errorMessage;
  Map<String, String> _skipReasons = const {};

  bool get _isBusy => _isLoading || _isGeneratingPlan || _actionId != null;

  @override
  void initState() {
    super.initState();
    _crop = widget.crop;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPlan());
  }

  Future<void> _loadPlan({bool force = false}) async {
    if (!mounted || (!force && _isBusy)) {
      return;
    }

    setState(() {
      _isLoading = true;
      _generationFailed = false;
      _showingSavedPlan = false;
      _errorMessage = null;
    });

    final provider = context.read<CropProvider>();

    try {
      await provider.loadCropPlan(_crop.id, allowEmpty: true);
    } catch (error) {
      if (mounted) {
        final hasSavedPlan =
            provider.planStages.isNotEmpty ||
            provider.planActivities.isNotEmpty;

        setState(() {
          _showingSavedPlan = hasSavedPlan;
          _errorMessage = hasSavedPlan ? null : _cleanError(context, error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }

    await _loadSkipReasons();
  }

  /// Skip reasons are not part of the crop plan response. Reuse the existing
  /// Tasks crop-schedule contract instead of duplicating activity state.
  Future<void> _loadSkipReasons() async {
    final tasks = context.read<TaskProvider?>();

    if (tasks == null || tasks.accountId == null) {
      return;
    }

    await tasks.loadCropSchedule(_crop.id);

    if (!mounted) {
      return;
    }

    final schedule = tasks.cropSchedule(_crop.id);

    setState(() {
      _skipReasons = {
        for (final activity in schedule?.activities ?? const [])
          if (activity.skipReasonNote != null || activity.skipReason != null)
            activity.id: activity.skipReasonNote ?? activity.skipReason!.label,
      };
    });
  }

  Future<void> _generatePlan() async {
    if (!mounted || _isBusy) {
      return;
    }

    setState(() {
      _isGeneratingPlan = true;
      _generationFailed = false;
      _errorMessage = null;
    });

    final provider = context.read<CropProvider>();

    try {
      await provider.generateCropPlan(crop: _crop, farm: widget.farm);

      if (!mounted) {
        return;
      }

      await provider.loadCropPlan(_crop.id, allowEmpty: true);
    } catch (error) {
      if (!mounted) {
        return;
      }

      try {
        await provider.loadCropPlan(_crop.id, allowEmpty: true);
      } catch (_) {
        // Keep the original generation error below.
      }

      if (!mounted) {
        return;
      }

      final planExists =
          provider.planStages.isNotEmpty ||
          provider.planActivities.isNotEmpty ||
          provider.hasGeneratedPlan;

      setState(() {
        _generationFailed = !planExists;
        _errorMessage = planExists ? null : _cleanError(context, error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGeneratingPlan = false;
        });
      }
    }
  }

  Future<void> _runCropAction({
    required String key,
    required Future<CropSeasonModel> Function() action,
    required String successMessage,
  }) async {
    if (!mounted || _isBusy) {
      return;
    }

    setState(() {
      _actionId = key;
    });

    try {
      final updated = await action();

      if (!mounted) {
        return;
      }

      setState(() {
        _crop = updated;
      });

      await _loadPlan(force: true);

      if (mounted) {
        _showMessage(successMessage);
      }
    } catch (error) {
      if (mounted) {
        _showError(error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _actionId = null;
        });
      }
    }
  }

  Future<void> _runPlanAction({
    required String key,
    required Future<Object?> Function() action,
    required String successMessage,
  }) async {
    if (!mounted || _isBusy) {
      return;
    }

    setState(() {
      _actionId = key;
    });

    try {
      await action();

      if (!mounted) {
        return;
      }

      await _loadPlan(force: true);

      if (mounted) {
        _showMessage(successMessage);
      }
    } catch (error) {
      if (mounted) {
        _showError(error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _actionId = null;
        });
      }
    }
  }

  Future<void> _startCrop() async {
    await _runCropAction(
      key: 'crop-start',
      action: () => context.read<CropProvider>().activateCropSeason(_crop.id),
      successMessage: context.l10n.t('cropStarted'),
    );
  }

  Future<void> _harvestCrop() async {
    final l10n = context.l10n;
    final farmToday = farmLocalToday(widget.farm.timezone)?.toDateTime();

    // Never seed an agricultural date from the device clock: when the
    // farm timezone is unresolved the backend decides (or rejects).
    DateTime? harvestedDate = farmToday == null ? null : dateOnly(farmToday);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(l10n.t('markCropHarvestedTitle')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.t('harvestDialogBody')),
              const SizedBox(height: 12),
              TextButton.icon(
                key: const Key('crop_detail_harvest_date_button'),
                onPressed: () async {
                  final latestDate = farmToday == null
                      ? DateTime.now()
                      : dateOnly(farmToday);

                  final picked = await showDatePicker(
                    context: context,
                    initialDate: harvestedDate ?? latestDate,
                    firstDate: _crop.sowingDate,
                    lastDate: latestDate,
                  );

                  if (picked != null) {
                    setDialogState(() {
                      harvestedDate = picked;
                    });
                  }
                },
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(
                  harvestedDate == null
                      ? l10n.t('harvestDateToday')
                      : l10n.t('harvestDateValue', {
                          'date': formatDate(harvestedDate!),
                        }),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l10n.t('keepGrowing')),
            ),
            ElevatedButton(
              key: const Key('crop_detail_harvest_confirm_button'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.t('markHarvested')),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    await _runCropAction(
      key: 'crop-harvest',
      action: () => context.read<CropProvider>().harvestCropSeason(
        _crop.id,
        harvestedDate: harvestedDate,
      ),
      successMessage: context.l10n.t('cropHarvestedMessage'),
    );
  }

  Future<void> _cancelCrop() async {
    final l10n = context.l10n;
    var reason = '';

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('cancelCropTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.t('cancelCropBody')),
            const SizedBox(height: 12),
            TextField(
              key: const Key('crop_detail_cancel_reason_field'),
              onChanged: (value) => reason = value,
              maxLength: 1000,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l10n.t('reasonOptional'),
                hintText: l10n.t('cancelReasonHint'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.t('keepCrop')),
          ),
          ElevatedButton(
            key: const Key('crop_detail_cancel_confirm_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.colors.critical,
              foregroundColor: context.colors.onAccent,
            ),
            onPressed: () => Navigator.pop(dialogContext, reason.trim()),
            child: Text(l10n.t('cancelCrop')),
          ),
        ],
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    await _runCropAction(
      key: 'crop-cancel',
      action: () => context.read<CropProvider>().cancelCropSeason(
        _crop.id,
        reason: result.isEmpty ? null : result,
      ),
      successMessage: context.l10n.t('cropCancelledMessage'),
    );
  }

  Future<void> _deleteCrop() async {
    final l10n = context.l10n;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('deleteCropTitle')),
        content: Text(l10n.t('deleteCropBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.t('keepCrop')),
          ),
          ElevatedButton(
            key: const Key('crop_detail_delete_confirm_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: context.colors.critical,
              foregroundColor: context.colors.onAccent,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.t('delete')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted || _isBusy) {
      return;
    }

    setState(() {
      _actionId = 'crop-delete';
    });

    try {
      await context.read<CropProvider>().deleteCropSeason(_crop.id);

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (mounted) {
        _showError(error);
      }
    } finally {
      if (mounted) {
        setState(() {
          _actionId = null;
        });
      }
    }
  }

  Future<void> _editCrop() async {
    final updated = await Navigator.of(context).push<CropSeasonModel>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          value: context.read<CropProvider>(),
          child: EditCropScreen(farm: widget.farm, crop: _crop),
        ),
      ),
    );

    if (updated != null && mounted) {
      setState(() {
        _crop = updated;
      });
    }
  }

  Future<void> _handleStageAction(CropStageModel stage, bool complete) async {
    final l10n = context.l10n;

    if (!complete) {
      final confirmed = await _confirm(
        title: l10n.t('skipStageTitle'),
        message: l10n.t('skipStageBody', {'name': stage.name}),
        confirmLabel: l10n.t('skipStage'),
      );

      if (!confirmed || !mounted) {
        return;
      }
    }

    final provider = context.read<CropProvider>();

    await _runPlanAction(
      key: 'stage-${stage.id}',
      action: () => complete
          ? provider.completeCropStage(stage.id)
          : provider.skipCropStage(stage.id),
      successMessage: complete
          ? context.l10n.t('stageCompleted')
          : context.l10n.t('stageSkipped'),
    );
  }

  Future<void> _handleActivityAction(
    CropActivityModel activity,
    _ActivityAction action,
  ) async {
    final tasks = context.read<TaskProvider>();
    final accountId = tasks.accountId;
    final resolved = await tasks.loadActivityById(activity.id);
    if (!mounted || accountId != tasks.accountId) return;
    if (resolved == null || resolved.cropSeasonId != _crop.id) {
      _showMessage(context.l10n.t('activityUnavailable'), isError: true);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<TaskProvider>.value(
          value: tasks,
          child: ActivityDetailsScreen(
            activity: resolved,
            readOnly: _crop.isHarvested || _crop.isCancelled,
          ),
        ),
      ),
    );
    if (mounted && accountId == tasks.accountId) {
      await _loadPlan(force: true);
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final colors = context.colors;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.l10n.t('keep')),
          ),
          ElevatedButton(
            style: destructive
                ? ElevatedButton.styleFrom(
                    backgroundColor: colors.critical,
                    foregroundColor: colors.onAccent,
                  )
                : null,
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );

    return result == true;
  }

  void _showMessage(
    String message, {
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final colors = context.colors;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? colors.critical : null,
          action: actionLabel != null && onAction != null
              ? SnackBarAction(
                  label: actionLabel,
                  textColor: isError ? colors.onAccent : colors.primaryAction,
                  onPressed: onAction,
                )
              : null,
        ),
      );
  }

  /// Shows a friendly error. Farm-timezone failures additionally offer a
  /// farm-location correction action.
  void _showError(Object error) {
    final needsFarmLocation = error is CropFarmLocationRequiredException;

    _showMessage(
      _cleanError(context, error),
      isError: true,
      actionLabel: needsFarmLocation ? context.l10n.t('updateFarm') : null,
      onAction: needsFarmLocation ? _openFarmLocation : null,
    );
  }

  Future<void> _openFarmLocation() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditFarmScreen(farmId: widget.farm.id),
      ),
    );

    if (!mounted) {
      return;
    }

    await context.read<CropProvider>().refreshCrops();

    if (mounted) {
      await _loadPlan(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final provider = context.watch<CropProvider>();
    final canEdit = _crop.isPlanned && provider.planStages.isEmpty;
    final canCancel = _crop.isPlanned || _crop.isActiveSeason;
    final canDelete = _crop.isPlanned || _crop.isCancelled;
    final hasMenu = canEdit || canCancel || canDelete;

    return IOSPage(
      key: const Key('crop_detail_screen'),
      title: l10n.t('cropDetails'),
      actions: [
        if (hasMenu)
          PopupMenuButton<String>(
            popUpAnimationStyle: FarmMotion.menu(context),
            key: const Key('crop_detail_actions_button'),
            enabled: !_isBusy,
            onSelected: (value) {
              switch (value) {
                case 'edit':
                  _editCrop();
                  return;
                case 'cancel':
                  _cancelCrop();
                  return;
                case 'delete':
                  _deleteCrop();
                  return;
              }
            },
            itemBuilder: (_) => [
              if (canEdit)
                PopupMenuItem<String>(
                  key: const Key('crop_detail_edit_action'),
                  value: 'edit',
                  child: Text(l10n.t('editCropDetails')),
                ),
              if (canCancel)
                PopupMenuItem<String>(
                  key: const Key('crop_detail_cancel_action'),
                  value: 'cancel',
                  child: Text(l10n.t('cancelCrop')),
                ),
              if (canDelete)
                PopupMenuItem<String>(
                  key: const Key('crop_detail_delete_action'),
                  value: 'delete',
                  child: Text(l10n.t('deleteCrop')),
                ),
            ],
          ),
        IconButton(
          key: const Key('crop_detail_refresh_button'),
          onPressed: _isBusy ? null : _loadPlan,
          tooltip: l10n.t('refreshCropPlan'),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: RefreshIndicator(
        color: colors.primaryAction,
        onRefresh: _loadPlan,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            _CropHeaderCard(farm: widget.farm, crop: _crop),
            if (_crop.isPlanned && provider.planStages.isNotEmpty) ...[
              const SizedBox(height: 14),
              IOSPrimaryButton(
                key: const Key('crop_detail_start_button'),
                label: l10n.t('startFarming'),
                icon: Icons.play_arrow_rounded,
                loading: _actionId == 'crop-start',
                onPressed: _isBusy ? null : _startCrop,
              ),
            ],
            if (_crop.isActiveSeason) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('crop_detail_harvest_button'),
                  onPressed: _isBusy ? null : _harvestCrop,
                  icon: _actionId == 'crop-harvest'
                      ? SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.primaryAction,
                          ),
                        )
                      : const Icon(Icons.agriculture_rounded, size: 19),
                  label: Text(l10n.t('markHarvested')),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    foregroundColor: colors.primaryAction,
                    side: BorderSide(color: colors.separator),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        FarmMateMetrics.buttonRadius,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _CropTimelineCard(crop: _crop),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('view_crop_tasks'),
              onPressed: () => context.read<TaskProvider>().openCropTasks(
                farmId: widget.farm.id,
                cropId: _crop.id,
              ),
              icon: const Icon(Icons.checklist_rounded),
              label: Text(l10n.t('viewCropTasks')),
            ),
            if (!_isLoading && _errorMessage == null) ...[
              const SizedBox(height: 16),
              _JourneySummaryCard(
                activities: provider.planActivities,
                crop: _crop,
                stages: provider.planStages,
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.t('cropJourney'),
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (!_isBusy && _errorMessage == null)
                  Text(
                    provider.planStages.length == 1
                        ? l10n.t('stageCountOne')
                        : l10n.t('stageCountMany', {
                            'count': provider.planStages.length,
                          }),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if ((_showingSavedPlan || provider.isUsingCachedPlan) &&
                !_isLoading &&
                !_isGeneratingPlan) ...[
              _SavedPlanNotice(onRetry: _loadPlan),
              const SizedBox(height: 10),
            ],
            if (_isGeneratingPlan)
              _PlanLoadingCard(message: l10n.t('generatingCropPlan'))
            else if (_isLoading)
              _PlanLoadingCard(message: l10n.t('loadingCropPlan'))
            else if (_errorMessage != null)
              _PlanErrorCard(
                message: _errorMessage!,
                onRetry: _generationFailed ? _generatePlan : _loadPlan,
              )
            else if (provider.planStages.isEmpty &&
                provider.planActivities.isEmpty)
              _PlanEmptyCard(
                canGenerate: _crop.isPlanned,
                onGenerate: _generatePlan,
                onRefresh: _loadPlan,
              )
            else
              _SkipReasons(
                reasons: _skipReasons,
                child: _PlanTimeline(
                  sowingDate: _crop.sowingDate,
                  stages: provider.planStages,
                  activities: provider.planActivities,
                  actionId: _actionId,
                  canManage: _crop.isActiveSeason,
                  onStageAction: _handleStageAction,
                  onActivityAction: _handleActivityAction,
                ),
              ),
            if (!_isBusy && _errorMessage == null)
              _SkipReasons(
                reasons: _skipReasons,
                child: _ActivitiesOverview(
                  activities: provider.planActivities,
                  onActivityAction: _handleActivityAction,
                ),
              ),
            if (!_isBusy &&
                _errorMessage == null &&
                provider.planStages.isNotEmpty &&
                _crop.notes != null) ...[
              const SizedBox(height: 16),
              _NotesCard(notes: _crop.notes!),
            ],
          ],
        ),
      ),
    );
  }
}

class _JourneySummaryCard extends StatelessWidget {
  const _JourneySummaryCard({
    required this.activities,
    required this.crop,
    required this.stages,
  });

  final List<CropActivityModel> activities;
  final CropSeasonModel crop;
  final List<CropStageModel> stages;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final summary = CropJourneySummary(activities);
    final current = CropJourneySummary.currentStage(crop, stages);
    final stageActivities = activities
        .where((activity) => activity.stageId == current?.id)
        .toList();
    final stageSummary = CropJourneySummary(stageActivities);
    Widget counts(CropJourneySummary value) => Wrap(
      spacing: 18,
      runSpacing: 12,
      children: [
        for (final entry in [
          ('journeyTotal', value.total),
          ('completed', value.completed),
          ('journeyRemaining', value.remaining),
          if (value.skipped > 0) ('skipped', value.skipped),
        ])
          Text('${l10n.t(entry.$1)}: ${entry.$2}'),
      ],
    );
    return Container(
      key: const Key('crop_activity_summary'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.t('journeyActivitySummary'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          counts(summary),
          const SizedBox(height: 12),
          Text(
            l10n.t('journeyCompletion', {
              'percent': FarmNumbers.of(context).tenths(summary.percentage),
            }),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: summary.fraction,
            color: context.colors.blue,
            backgroundColor: context.colors.separator,
            semanticsLabel: l10n.t('journeyActivitySummary'),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.t('journeyCurrentStage'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (current == null)
            Text(l10n.t('journeyNoActiveStage'))
          else ...[
            Text(current.name),
            Text(
              l10n.t('journeyStagePosition', {
                'position': stages.indexOf(current) + 1,
                'total': stages.length,
              }),
            ),
            Text(_stageStatusLabel(context, current.status)),
            const SizedBox(height: 12),
            counts(stageSummary),
            const SizedBox(height: 8),
            _PlanProgress(
              done: stageSummary.completed,
              total: stageSummary.total,
            ),
            if (current.startedAt != null)
              Text(
                l10n.t('journeyActualStart', {
                  'date': l10n.formatDate(current.startedAt!),
                }),
              ),
          ],
        ],
      ),
    );
  }
}

class _ActivitiesOverview extends StatefulWidget {
  const _ActivitiesOverview({
    required this.activities,
    required this.onActivityAction,
  });
  final List<CropActivityModel> activities;
  final Future<void> Function(CropActivityModel, _ActivityAction)
  onActivityAction;

  @override
  State<_ActivitiesOverview> createState() => _ActivitiesOverviewState();
}

class _ActivitiesOverviewState extends State<_ActivitiesOverview> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final filtered = widget.activities.where(
      (activity) => switch (_filter) {
        'completed' => activity.status == CropActivityStatus.completed,
        'skipped' => activity.status == CropActivityStatus.skipped,
        'remaining' =>
          activity.status == CropActivityStatus.pending ||
              activity.status == CropActivityStatus.inProgress,
        _ => true,
      },
    );
    return ExpansionTile(
      key: const Key('crop_activities_overview'),
      title: Text(l10n.t('journeyActivitiesOverview')),
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final entry in [
              ('all', 'filterAll'),
              ('completed', 'completed'),
              ('remaining', 'journeyRemaining'),
              if (widget.activities.any(
                (a) => a.status == CropActivityStatus.skipped,
              ))
                ('skipped', 'skipped'),
            ])
              ChoiceChip(
                key: Key('journey_filter_${entry.$1}'),
                label: Text(l10n.t(entry.$2)),
                selected: _filter == entry.$1,
                onSelected: (_) => setState(() => _filter = entry.$1),
              ),
          ],
        ),
        for (final activity in filtered)
          _ActivityRow(
            activity: activity,
            actionId: null,
            canManage: false,
            onAction: widget.onActivityAction,
          ),
      ],
    );
  }
}

class _CropHeaderCard extends StatelessWidget {
  const _CropHeaderCard({required this.farm, required this.crop});

  final FarmModel farm;
  final CropSeasonModel crop;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final statusColor = _seasonStatusColor(colors, crop.status);
    final location = farm.locationLabel;

    return Container(
      key: const Key('crop_detail_header'),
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      crop.cropName,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (crop.cropVariety != null) ...[
                      const SizedBox(height: 5),
                      Text(
                        crop.cropVariety!,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _StatusPill(status: crop.status, color: statusColor),
            ],
          ),
          const SizedBox(height: 15),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.primaryAction.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.agriculture_rounded,
                  color: colors.primaryAction,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              farm.farmName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (farm.isPrimary) ...[
                            const SizedBox(width: 6),
                            Text(
                              l10n.t('primaryBadge'),
                              style: TextStyle(
                                color: colors.primaryAction,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (location.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InfoPill(
                icon: Icons.eco_outlined,
                label: '${_seasonLabel(context, crop.season)} ${crop.year}',
              ),
              if (crop.landArea > 0)
                _InfoPill(
                  icon: Icons.straighten_rounded,
                  label: FarmNumbers.of(
                    context,
                  ).areaWithUnit(crop.landArea, crop.landUnit, context.l10n),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CropTimelineCard extends StatelessWidget {
  const _CropTimelineCard({required this.crop});

  final CropSeasonModel crop;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final statusColor = _seasonStatusColor(colors, crop.status);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          _DetailRow(
            icon: Icons.spa_outlined,
            label: l10n.t('sown'),
            value: formatDate(crop.sowingDate),
          ),
          if (crop.expectedHarvestDate != null) ...[
            const SizedBox(height: 10),
            _DetailRow(
              icon: Icons.event_outlined,
              label: l10n.t('expectedHarvest'),
              value: formatDate(crop.expectedHarvestDate!),
              color: statusColor,
            ),
          ],
          if (crop.harvestedDate != null) ...[
            const SizedBox(height: 10),
            _DetailRow(
              icon: Icons.task_alt_rounded,
              label: l10n.t('statusHarvested'),
              value: formatDate(crop.harvestedDate!),
              color: statusColor,
            ),
          ],
          if (crop.isCancelled && crop.cancellationReason != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: colors.critical.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                crop.cancellationReason!,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanTimeline extends StatelessWidget {
  const _PlanTimeline({
    required this.sowingDate,
    required this.stages,
    required this.activities,
    required this.actionId,
    required this.canManage,
    required this.onStageAction,
    required this.onActivityAction,
  });

  final DateTime sowingDate;
  final List<CropStageModel> stages;
  final List<CropActivityModel> activities;
  final String? actionId;
  final bool canManage;
  final Future<void> Function(CropStageModel stage, bool complete)
  onStageAction;
  final Future<void> Function(
    CropActivityModel activity,
    _ActivityAction action,
  )
  onActivityAction;

  @override
  Widget build(BuildContext context) {
    final activitiesByStage = <String?, List<CropActivityModel>>{};

    for (final activity in activities) {
      activitiesByStage.putIfAbsent(activity.stageId, () => []).add(activity);
    }

    final knownStageIds = stages.map((stage) => stage.id).toSet();
    final unassignedActivities = activities
        .where(
          (activity) =>
              activity.stageId == null ||
              !knownStageIds.contains(activity.stageId),
        )
        .toList(growable: false);

    final completedStages = activities
        .where((activity) => activity.status == CropActivityStatus.completed)
        .length;

    return Column(
      key: const Key('crop_detail_plan'),
      children: [
        if (stages.isNotEmpty)
          _PlanProgress(done: completedStages, total: activities.length),
        for (var index = 0; index < stages.length; index++) ...[
          _StageCard(
            stage: stages[index],
            sowingDate: sowingDate,
            activities:
                activitiesByStage[stages[index].id] ??
                const <CropActivityModel>[],
            isLast: index == stages.length - 1 && unassignedActivities.isEmpty,
            actionId: actionId,
            canManage: canManage,
            onStageAction: onStageAction,
            onActivityAction: onActivityAction,
          ),
          if (index != stages.length - 1) const SizedBox(height: 12),
        ],
        if (unassignedActivities.isNotEmpty) ...[
          if (stages.isNotEmpty) const SizedBox(height: 12),
          _UnassignedActivities(
            activities: unassignedActivities,
            actionId: actionId,
            canManage: canManage,
            onActivityAction: onActivityAction,
          ),
        ],
      ],
    );
  }
}

/// Thin completion track for the crop plan (activity completion is blue;
/// biological crop growth stays green elsewhere).
class _PlanProgress extends StatelessWidget {
  const _PlanProgress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fraction = total == 0
        ? 0.0
        : (done / total).clamp(0.0, 1.0).toDouble();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 15,
                color: colors.blue,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  context.l10n.t('journeyActivitiesDone', {
                    'done': done,
                    'total': total,
                  }),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: fraction),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 650),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 5,
                backgroundColor: colors.separator,
                valueColor: AlwaysStoppedAnimation<Color>(colors.blue),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.stage,
    required this.sowingDate,
    required this.activities,
    required this.isLast,
    required this.actionId,
    required this.canManage,
    required this.onStageAction,
    required this.onActivityAction,
  });

  final CropStageModel stage;
  final DateTime sowingDate;
  final List<CropActivityModel> activities;
  final bool isLast;
  final String? actionId;
  final bool canManage;
  final Future<void> Function(CropStageModel stage, bool complete)
  onStageAction;
  final Future<void> Function(
    CropActivityModel activity,
    _ActivityAction action,
  )
  onActivityAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final color = _stageStatusColor(colors, stage.status);
    final startDate = _stageDate(sowingDate, stage.startDay);
    final endDate = _stageDate(sowingDate, stage.endDay);

    return Container(
      key: Key('crop_detail_stage_${stage.id}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Material(
        color: Colors.transparent,
        child: ExpansionTile(
          key: PageStorageKey(
            'journey_stage_${stage.id}_${canManage && stage.status == CropStageStatus.active}',
          ),
          initiallyExpanded:
              canManage && stage.status == CropStageStatus.active,
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          title: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final stacked = scale > 1.3 || constraints.maxWidth < 300;
              final pill = _SmallStatusPill(
                status: _stageStatusLabel(context, stage.status),
                color: color,
              );

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Center(
                      child: Text(
                        '${stage.stageOrder}',
                        style: TextStyle(
                          color: color,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stage.name,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${formatDate(startDate)} - ${formatDate(endDate)}',
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 12.5,
                          ),
                        ),
                        if (stacked) ...[
                          const SizedBox(height: 6),
                          Align(alignment: Alignment.centerLeft, child: pill),
                        ],
                      ],
                    ),
                  ),
                  if (!stacked) ...[const SizedBox(width: 8), pill],
                ],
              );
            },
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _PlanProgress(
              done: CropJourneySummary(activities).completed,
              total: activities.length,
            ),
          ),
          children: [
            if (stage.startedAt != null)
              Text(
                l10n.t('journeyActualStart', {
                  'date': l10n.formatDate(stage.startedAt!),
                }),
              ),
            if (stage.completedAt != null)
              Text(
                l10n.t('journeyActualEnd', {
                  'date': l10n.formatDate(stage.completedAt!),
                }),
              ),
            if (stage.description != null) ...[
              const SizedBox(height: 11),
              Text(
                stage.description!,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ],
            if (activities.isNotEmpty) ...[
              const SizedBox(height: 12),
              Divider(height: 0.6, color: colors.separator),
              const SizedBox(height: 10),
              for (var index = 0; index < activities.length; index++) ...[
                _ActivityRow(
                  activity: activities[index],
                  actionId: actionId,
                  canManage: canManage,
                  onAction: onActivityAction,
                ),
                if (index != activities.length - 1) const SizedBox(height: 8),
              ],
            ],
            if (canManage && stage.status == CropStageStatus.active) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: Key('crop_stage_complete_${stage.id}'),
                      onPressed: actionId == null
                          ? () => onStageAction(stage, true)
                          : null,
                      child: Text(l10n.t('completeStage')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      key: Key('crop_stage_skip_${stage.id}'),
                      onPressed: actionId == null
                          ? () => onStageAction(stage, false)
                          : null,
                      child: Text(l10n.t('skipStage')),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Skip reasons come from the existing Tasks schedule contract, so the
/// journey stays read-only while showing the same reason the farmer saw.
class _SkipReasons extends InheritedWidget {
  const _SkipReasons({required this.reasons, required super.child});

  final Map<String, String> reasons;

  static Map<String, String> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkipReasons>()?.reasons ??
      const {};

  @override
  bool updateShouldNotify(_SkipReasons oldWidget) =>
      oldWidget.reasons != reasons;
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.activity,
    required this.actionId,
    required this.canManage,
    required this.onAction,
  });

  final CropActivityModel activity;
  final String? actionId;
  final bool canManage;
  final Future<void> Function(
    CropActivityModel activity,
    _ActivityAction action,
  )
  onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final color = _activityStatusColor(colors, activity.status);
    return PressScale(
      child: InkWell(
        key: Key('crop_activity_${activity.id}'),
        onTap: () => onAction(activity, _ActivityAction.view),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(top: 5),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(
                            activity.title,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            formatDate(activity.scheduledDate),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: colors.textTertiary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, size: 20),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.t('activityMeta', {
                        'status': _activityStatusLabel(
                          context,
                          activity.status,
                        ),
                        'timing': _activityTimingLabel(context, activity),
                        'priority': _priorityLabel(context, activity.priority),
                      }),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    if (activity.status == CropActivityStatus.completed &&
                        activity.completedDate != null)
                      Text(
                        l10n.t('journeyActualEnd', {
                          'date': l10n.formatDate(activity.completedDate!),
                        }),
                      ),
                    if (activity.status == CropActivityStatus.skipped)
                      Text(
                        _SkipReasons.of(context)[activity.id] ??
                            activity.skipReasonNote ??
                            activity.skipReason ??
                            l10n.t('skipped'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnassignedActivities extends StatelessWidget {
  const _UnassignedActivities({
    required this.activities,
    required this.actionId,
    required this.canManage,
    required this.onActivityAction,
  });

  final List<CropActivityModel> activities;
  final String? actionId;
  final bool canManage;
  final Future<void> Function(
    CropActivityModel activity,
    _ActivityAction action,
  )
  onActivityAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.t('otherActivities'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          for (var index = 0; index < activities.length; index++) ...[
            _ActivityRow(
              activity: activities[index],
              actionId: actionId,
              canManage: canManage,
              onAction: onActivityAction,
            ),
            if (index != activities.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _SavedPlanNotice extends StatelessWidget {
  const _SavedPlanNotice({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crop_detail_saved_notice'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.warning.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 19, color: colors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.t('offlineSaved'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(foregroundColor: colors.warning),
            child: Text(context.l10n.t('retry')),
          ),
        ],
      ),
    );
  }
}

class _PlanLoadingCard extends StatelessWidget {
  const _PlanLoadingCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crop_detail_loading'),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              color: colors.primaryAction,
              strokeWidth: 2.4,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _PlanErrorCard extends StatelessWidget {
  const _PlanErrorCard({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crop_detail_error'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.warning.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_off_rounded, color: colors.warning, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.t('planUnavailable'),
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('crop_detail_retry_button'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(context.l10n.t('retry')),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanEmptyCard extends StatelessWidget {
  const _PlanEmptyCard({
    required this.canGenerate,
    required this.onGenerate,
    required this.onRefresh,
  });

  final bool canGenerate;
  final Future<void> Function() onGenerate;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      key: const Key('crop_detail_empty'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(
            Icons.calendar_month_outlined,
            color: colors.textTertiary,
            size: 34,
          ),
          const SizedBox(height: 10),
          Text(
            l10n.t('noPlanAvailableYet'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            canGenerate
                ? l10n.t('generateCropPlanHint')
                : l10n.t('generatePlanPlannedOnly'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          IOSPrimaryButton(
            key: const Key('crop_detail_generate_button'),
            label: l10n.t('generateCropPlan'),
            icon: Icons.auto_awesome_rounded,
            onPressed: canGenerate ? onGenerate : null,
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            key: const Key('crop_detail_empty_refresh_button'),
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: Text(l10n.t('refresh')),
          ),
        ],
      ),
    );
  }
}

class _NotesCard extends StatelessWidget {
  const _NotesCard({required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.t('cropCreateNotes'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            notes,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.color});

  final CropSeasonStatus status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Text(
        _seasonStatusLabel(context, status),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SmallStatusPill extends StatelessWidget {
  const _SmallStatusPill({required this.status, required this.color});

  final String status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.textSecondary, size: 15),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Icon(icon, color: color ?? colors.textTertiary, size: 18),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

String _cleanError(BuildContext context, Object error) {
  var message = error.toString().trim();

  while (message.startsWith('Exception: ')) {
    message = message.substring('Exception: '.length).trim();
  }

  return message.isEmpty ? context.l10n.t('unableLoadCropPlan') : message;
}

String _activityTimingLabel(BuildContext context, CropActivityModel activity) {
  final l10n = context.l10n;

  if (activity.status == CropActivityStatus.completed) {
    return l10n.t('completed');
  }

  if (activity.status == CropActivityStatus.skipped) {
    return l10n.t('skipped');
  }

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final scheduled = DateTime(
    activity.scheduledDate.year,
    activity.scheduledDate.month,
    activity.scheduledDate.day,
  );
  final daysUntil = scheduled.difference(today).inDays;

  if (daysUntil < 0) {
    return l10n.t('overdue');
  }

  if (daysUntil == 0) {
    return l10n.t('dueToday');
  }

  return l10n.t('upcoming');
}

Color _seasonStatusColor(FarmMateColors colors, CropSeasonStatus status) {
  return switch (status) {
    CropSeasonStatus.planned => colors.orange,
    CropSeasonStatus.active => colors.green,
    CropSeasonStatus.harvested => colors.blue,
    CropSeasonStatus.cancelled => colors.critical,
  };
}

Color _stageStatusColor(FarmMateColors colors, CropStageStatus status) {
  return switch (status) {
    CropStageStatus.pending => colors.textTertiary,
    CropStageStatus.active => colors.green,
    CropStageStatus.completed => colors.blue,
    CropStageStatus.skipped => colors.critical,
  };
}

Color _activityStatusColor(FarmMateColors colors, CropActivityStatus status) {
  return switch (status) {
    CropActivityStatus.pending => colors.orange,
    CropActivityStatus.inProgress => colors.orange,
    CropActivityStatus.completed => colors.blue,
    CropActivityStatus.skipped => colors.textTertiary,
  };
}

String _seasonStatusLabel(BuildContext context, CropSeasonStatus status) {
  return switch (status) {
    CropSeasonStatus.planned => context.l10n.t('statusPlanned'),
    CropSeasonStatus.active => context.l10n.t('statusActive'),
    CropSeasonStatus.harvested => context.l10n.t('statusHarvested'),
    CropSeasonStatus.cancelled => context.l10n.t('statusCancelled'),
  };
}

String _stageStatusLabel(BuildContext context, CropStageStatus status) {
  return switch (status) {
    CropStageStatus.pending => context.l10n.t('statusPending'),
    CropStageStatus.active => context.l10n.t('statusActive'),
    CropStageStatus.completed => context.l10n.t('completed'),
    CropStageStatus.skipped => context.l10n.t('skipped'),
  };
}

String _activityStatusLabel(BuildContext context, CropActivityStatus status) {
  return switch (status) {
    CropActivityStatus.pending => context.l10n.t('statusPending'),
    CropActivityStatus.inProgress => context.l10n.t('inProgress'),
    CropActivityStatus.completed => context.l10n.t('completed'),
    CropActivityStatus.skipped => context.l10n.t('skipped'),
  };
}

String _priorityLabel(BuildContext context, CropActivityPriority priority) {
  return switch (priority) {
    CropActivityPriority.low => context.l10n.t('priorityLow'),
    CropActivityPriority.medium => context.l10n.t('priorityMedium'),
    CropActivityPriority.high => context.l10n.t('priorityHigh'),
    CropActivityPriority.critical => context.l10n.t('critical'),
  };
}

String _seasonLabel(BuildContext context, FarmingSeason season) {
  return switch (season) {
    FarmingSeason.kharif => context.l10n.t('seasonKharif'),
    FarmingSeason.rabi => context.l10n.t('seasonRabi'),
    FarmingSeason.zaid => context.l10n.t('seasonZaid'),
  };
}

DateTime _stageDate(DateTime sowingDate, int day) {
  return sowingDate.add(Duration(days: day - 1));
}
