import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../../../widgets/seedling_illustration.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../data/models/crop_season_model.dart';
import '../../providers/crop_provider.dart';
import '../crop_creation_outcome.dart';

enum _PlanRunState { idle, running, ready, failed }

/// Screen 06: Crop Plan Generation.
///
/// The backend generates a crop plan synchronously in one request (all stages
/// and activities are created in a single transaction; there is no progress
/// endpoint). So this screen shows an indeterminate ring around the seedling
/// illustration and a planned-work checklist - not a fake percentage. The list
/// only gets green checkmarks after the plan has actually been generated and
/// reloaded successfully.
class CropPlanScreen extends StatefulWidget {
  const CropPlanScreen({
    super.key,
    required this.farm,
    required this.crop,
    required this.provider,
    this.startWithGeneration = true,
  });

  final FarmModel farm;
  final CropSeasonModel crop;
  final CropProvider provider;

  /// When true (the normal flow), a generation is started on entry. Set to
  /// false when reopening the screen to review an existing plan.
  final bool startWithGeneration;

  @override
  State<CropPlanScreen> createState() => _CropPlanScreenState();
}

class _CropPlanScreenState extends State<CropPlanScreen> {
  _PlanRunState _state = _PlanRunState.idle;
  bool _isRunning = false;

  @override
  void initState() {
    super.initState();

    if (widget.startWithGeneration) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _state == _PlanRunState.idle) {
          unawaited(_run());
        }
      });
    } else {
      _state =
          widget.provider.hasGeneratedPlan &&
              widget.provider.planStages.isNotEmpty
          ? _PlanRunState.ready
          : _PlanRunState.failed;
    }
  }

  Future<void> _run({bool recoverExisting = false}) async {
    if (_isRunning) {
      return;
    }

    final provider = widget.provider;

    _isRunning = true;
    setState(() {
      _state = _PlanRunState.running;
    });

    try {
      final crop = widget.crop;
      final farm = widget.farm;

      if (recoverExisting) {
        await provider.loadCropPlan(crop.id, allowEmpty: true);
      }
      if (!recoverExisting || provider.planStages.isEmpty) {
        await provider.generateCropPlan(crop: crop, farm: farm);
        await provider.loadCropPlan(crop.id);
      }

      if (!mounted) {
        return;
      }

      // The plan is only "ready" once it has actually been persisted and
      // reloaded with stages. A one-shot generation that returned nothing
      // cannot be claimed as done.
      if (provider.planStages.isEmpty) {
        throw Exception('No crop plan was found for this crop season.');
      }

      setState(() {
        _state = _PlanRunState.ready;
      });

      unawaited(provider.refreshCrops());
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _state = _PlanRunState.failed;
      });
    } finally {
      _isRunning = false;
    }
  }

  /// Retries generation with the same crop season. Never creates another crop
  /// and never duplicates stages: if the backend already created stages (the
  /// generate endpoint refuses duplicates), loading the existing plan recovers
  /// from the partial success.
  Future<void> _regenerate() async {
    await _run(recoverExisting: true);
  }

  CropCreationOutcome get _outcome {
    if (_state == _PlanRunState.ready) {
      return CropCreationOutcome.planReady;
    }

    return CropCreationOutcome.planFailed;
  }

  void _finish() {
    if (_isRunning) {
      return;
    }

    Navigator.of(context).pop(_outcome);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _finish();
        }
      },
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        appBar: AppBar(
          backgroundColor: colors.systemBackground,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            key: const Key('crop_plan_back_button'),
            onPressed: _isRunning ? null : _finish,
            icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
          ),
          title: Text(
            context.l10n.t('cropPlanTitle'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          centerTitle: false,
        ),
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            key: const Key('crop_plan_scroll'),
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              FarmMateMetrics.screenMargin,
              16,
              FarmMateMetrics.screenMargin,
              24,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: 24),
                    _buildIllustration(),
                    const SizedBox(height: 24),
                    _StatusCard(state: _state),
                    const SizedBox(height: 14),
                    const _InfoCard(),
                    const SizedBox(height: 22),
                    _buildActions(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final l10n = context.l10n;
    final cropName = widget.crop.cropName;
    final planError = widget.provider.planErrorMessage;

    final (title, subtitle) = switch (_state) {
      _PlanRunState.running => (
        l10n.t('cropPlanCreatingTitle'),
        l10n.t('cropPlanCreatingBody', {'crop': cropName}),
      ),
      _PlanRunState.ready => (
        l10n.t('cropPlanReadyTitle'),
        l10n.t('cropPlanReadyBody', {'crop': cropName}),
      ),
      _PlanRunState.failed => (
        l10n.t('cropPlanFailedTitle'),
        l10n.t('cropPlanFailedBody'),
      ),
      _PlanRunState.idle => (l10n.t('cropPlanTitle'), ''),
    };

    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 23,
            fontWeight: FontWeight.w700,
            height: 1.2,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        if (_state == _PlanRunState.failed && planError != null) ...[
          const SizedBox(height: 8),
          Text(planError, style: TextStyle(color: colors.textSecondary)),
        ],
      ],
    );
  }

  Widget _buildIllustration() {
    final colors = context.colors;

    return Center(
      child: SizedBox(
        width: 168,
        height: 168,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_state == _PlanRunState.running)
              SizedBox(
                width: 152,
                height: 152,
                child: CircularProgressIndicator(
                  strokeWidth: 4,
                  color: colors.primaryAction,
                ),
              ),
            if (_state == _PlanRunState.ready)
              Container(
                width: 152,
                height: 152,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.primaryAction, width: 3),
                ),
              ),
            const SeedlingIllustration(width: 108, height: 104),
            if (_state == _PlanRunState.ready)
              Positioned(
                right: 12,
                bottom: 10,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.primaryAction,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    color: colors.onAccent,
                    size: 22,
                  ),
                ),
              ),
            if (_state == _PlanRunState.failed)
              Positioned(
                right: 12,
                bottom: 10,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.critical,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.refresh_rounded,
                    color: colors.onAccent,
                    size: 20,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildActions() {
    final running = _state == _PlanRunState.running;
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_state == _PlanRunState.failed) ...[
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              key: const Key('crop_plan_regenerate_button'),
              onPressed: _isRunning ? null : _regenerate,
              icon: const Icon(Icons.refresh_rounded, size: 19),
              label: Text(l10n.t('cropPlanRegenerate')),
            ),
          ),
          const SizedBox(height: 10),
        ],
        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            key: const Key('crop_plan_continue_button'),
            onPressed: running ? null : _finish,
            icon: const Icon(Icons.arrow_forward_rounded, size: 19),
            label: Text(
              running
                  ? l10n.t('cropPlanPreparing')
                  : l10n.t('cropPlanContinue'),
            ),
          ),
        ),
        if (running) ...[
          const SizedBox(height: 10),
          Text(
            l10n.t('cropPlanSavedNote'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textTertiary,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state});

  final _PlanRunState state;

  @override
  Widget build(BuildContext context) {
    final ready = state == _PlanRunState.ready;
    final l10n = context.l10n;

    final steps = <(IconData, String)>[
      (Icons.agriculture_rounded, l10n.t('cropPlanStepAnalyzing')),
      (Icons.account_tree_outlined, l10n.t('cropPlanStepStages')),
      (Icons.checklist_rounded, l10n.t('cropPlanStepActivities')),
      (Icons.notifications_active_outlined, l10n.t('cropPlanStepReminders')),
      (Icons.calendar_month_outlined, l10n.t('cropPlanStepCalendar')),
    ];

    return IOSCard(
      key: const Key('crop_plan_status_card'),
      title: ready
          ? l10n.t('cropPlanGenerationComplete')
          : l10n.t('cropPlanWorkingOn'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var index = 0; index < steps.length; index++) ...[
            _StepRow(
              icon: steps[index].$1,
              label: steps[index].$2,
              ready: ready,
            ),
            if (index != steps.length - 1) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.icon,
    required this.label,
    required this.ready,
  });

  final IconData icon;
  final String label;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: ready
                ? colors.primaryAction.withValues(alpha: 0.12)
                : colors.fillSubtle,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            icon,
            size: 18,
            color: ready ? colors.primaryAction : colors.textSecondary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: ready ? colors.textPrimary : colors.textSecondary,
              fontSize: 13,
              fontWeight: ready ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 10),
        if (ready)
          Icon(
            Icons.check_circle_rounded,
            color: colors.primaryAction,
            size: 20,
          )
        else
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.separator),
            ),
          ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard();

  @override
  Widget build(BuildContext context) {
    return IOSNotice(
      text: context.l10n.t('cropPlanInfo'),
      icon: Icons.info_outline_rounded,
    );
  }
}
