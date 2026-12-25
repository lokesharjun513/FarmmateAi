import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/presentation/screens/edit_farm_screen.dart';
import '../../data/crop_repository.dart';
import '../../data/models/crop_recommendation_model.dart';
import '../../data/models/crop_season_create_input.dart';
import '../../data/models/crop_season_model.dart';
import '../../providers/crop_provider.dart';
import '../crop_creation_outcome.dart';
import '../crop_form_utils.dart';
import 'crop_plan_screen.dart';
import 'recommended_crops_screen.dart' show CropThumbnail;

/// Screen 05: Crop Season Details.
///
/// Review and edit the crop plan for a selected recommendation before the
/// crop season is created. The AI-recommended season is preserved and never
/// silently replaced by a date-derived season; a mismatch warning is shown
/// instead.
class CropSeasonDetailsScreen extends StatefulWidget {
  const CropSeasonDetailsScreen({
    super.key,
    required this.farm,
    required this.recommendation,
    required this.sowingDate,
    required this.provider,
  });

  final FarmModel farm;
  final RecommendedCropModel recommendation;
  final DateTime sowingDate;
  final CropProvider provider;

  @override
  State<CropSeasonDetailsScreen> createState() =>
      _CropSeasonDetailsScreenState();
}

class _CropSeasonDetailsScreenState extends State<CropSeasonDetailsScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _varietyController;
  late final TextEditingController _landAreaController;
  late final TextEditingController _notesController;

  late FarmingSeason _season;
  late DateTime _sowingDate;
  DateTime? _expectedHarvestDate;
  late String _landUnit;
  bool _isSubmitting = false;
  String? _createError;
  bool _needsFarmLocation = false;
  String? _clientRequestId;

  RecommendedCropModel get _recommendation => widget.recommendation;

  @override
  void initState() {
    super.initState();

    final farm = widget.farm;
    final sowingDate = dateOnly(widget.sowingDate);

    _season =
        FarmingSeason.tryFromName(_recommendation.season) ??
        seasonForDate(sowingDate);
    _sowingDate = sowingDate;
    _landUnit = normalizeLandUnit(farm.landUnit);

    _varietyController = TextEditingController();
    _landAreaController = TextEditingController(text: farmAreaText(farm));
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _varietyController.dispose();
    _landAreaController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  bool get _seasonMismatchedWithDate => seasonForDate(_sowingDate) != _season;

  Future<void> _pickSowingDate() async {
    if (_isSubmitting) {
      return;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: _sowingDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: context.l10n.t('selectSowingDate'),
    );

    if (picked == null || !mounted) {
      return;
    }

    final normalized = dateOnly(picked);

    setState(() {
      _sowingDate = normalized;

      if (_expectedHarvestDate != null &&
          _expectedHarvestDate!.isBefore(normalized)) {
        _expectedHarvestDate = null;
      }
    });
  }

  Future<void> _pickExpectedHarvestDate() async {
    if (_isSubmitting) {
      return;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: _expectedHarvestDate ?? _sowingDate,
      firstDate: _sowingDate,
      lastDate: DateTime(2100),
      helpText: context.l10n.t('selectHarvestDate'),
    );

    if (picked == null || !mounted) {
      return;
    }

    setState(() {
      _expectedHarvestDate = dateOnly(picked);
    });
  }

  String? _validateLandArea(BuildContext context, String? value) {
    final text = value?.trim() ?? '';

    if (text.isEmpty) {
      return context.l10n.t('cropFieldRequired', {
        'field': context.l10n.t('cropCreateLandArea'),
      });
    }

    final area = double.tryParse(text);

    if (area == null || !area.isFinite || area <= 0) {
      return context.l10n.t('cropLandAreaPositive');
    }

    final farm = widget.farm;

    if (exceedsFarmArea(farm: farm, area: area, unit: _landUnit)) {
      return context.l10n.t('cropLandAreaExceeds', {
        'area': FarmNumbers.of(context).area(farm.landArea),
        'unit': farm.landUnit,
      });
    }

    return null;
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final landArea = double.parse(_landAreaController.text.trim());

    final input = CropSeasonCreateInput(
      cropName: _recommendation.cropName,
      cropVariety: _varietyController.text,
      season: _season,
      year: _sowingDate.year,
      sowingDate: _sowingDate,
      expectedHarvestDate: _expectedHarvestDate,
      landArea: landArea,
      landUnit: _landUnit,
      notes: _notesController.text,
      clientRequestId: _clientRequestId ??= newCropRequestId(),
    );

    setState(() {
      _isSubmitting = true;
      _createError = null;
      _needsFarmLocation = false;
    });

    final provider = context.read<CropProvider>();

    try {
      final crop = await provider.createCropSeason(
        farmId: widget.farm.id,
        input: input,
      );

      if (!mounted) {
        return;
      }

      final outcome = await Navigator.of(context).push<CropCreationOutcome>(
        MaterialPageRoute(
          builder: (_) =>
              CropPlanScreen(farm: widget.farm, crop: crop, provider: provider),
        ),
      );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(outcome?.cropWasSaved ?? true);
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isSubmitting = false;
        _createError = _cleanError(context, error);
        _needsFarmLocation = error is CropFarmLocationRequiredException;
      });
    }
  }

  /// Opens the farm editor so the farmer can set a resolvable location.
  /// Every entered form value is preserved.
  Future<void> _openFarmLocation() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EditFarmScreen(farmId: widget.farm.id),
      ),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _createError = null;
      _needsFarmLocation = false;
    });
  }

  String _cleanError(BuildContext context, Object error) {
    var message = error.toString().trim();

    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }

    return message.isEmpty
        ? context.l10n.t('cropCreateUnexpectedError')
        : message;
  }

  void _close() {
    if (_isSubmitting) {
      return;
    }

    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _close();
        }
      },
      child: IOSPage(
        title: l10n.t('cropSeasonDetails'),
        showBack: false,
        leading: IconButton(
          key: const Key('crop_details_back_button'),
          onPressed: _isSubmitting ? null : _close,
          icon: Icon(Icons.chevron_left_rounded, color: colors.textPrimary),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth < 380 ? 16.0 : 20.0;

            return Form(
              key: _formKey,
              child: SingleChildScrollView(
                key: const Key('crop_details_scroll'),
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  8,
                  horizontalPadding,
                  28,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.t('reviewEditCropPlan'),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _SelectedCropCard(
                          recommendation: _recommendation,
                          season: _season,
                          year: _sowingDate.year,
                        ),
                        const SizedBox(height: 16),
                        if (_createError != null) ...[
                          _ErrorBanner(
                            message: _createError!,
                            actionLabel: _needsFarmLocation
                                ? l10n.t('cropCreateUpdateFarmLocation')
                                : null,
                            onAction: _needsFarmLocation
                                ? _openFarmLocation
                                : null,
                          ),
                          const SizedBox(height: 16),
                        ],
                        _FormCard(
                          child: Column(
                            children: [
                              TextFormField(
                                key: const Key('crop_details_variety_field'),
                                controller: _varietyController,
                                enabled: !_isSubmitting,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                maxLength: 100,
                                decoration: InputDecoration(
                                  labelText: l10n.t(
                                    'cropCreateVarietyOptional',
                                  ),
                                  hintText: l10n.t('cropCreateVarietyHint'),
                                  counterText: '',
                                ),
                                validator: (value) => _optionalText(
                                  context,
                                  value,
                                  label: l10n.t('cropCreateVariety'),
                                  minLength: 2,
                                  maxLength: 100,
                                ),
                              ),
                              const SizedBox(height: 13),
                              _DateEditRow(
                                key: const Key('crop_details_sowing_date_row'),
                                label: l10n.t('sowingDateRequired'),
                                value: _sowingDate,
                                onTap: _isSubmitting ? null : _pickSowingDate,
                              ),
                              const SizedBox(height: 13),
                              _SeasonRow(
                                season: _season,
                                enabled: !_isSubmitting,
                                onChanged: (season) {
                                  if (season == null) {
                                    return;
                                  }

                                  setState(() {
                                    _season = season;
                                  });
                                },
                              ),
                              if (_seasonMismatchedWithDate)
                                Container(
                                  key: const Key(
                                    'crop_details_season_mismatch_warning',
                                  ),
                                  margin: const EdgeInsets.only(top: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.warning.withValues(
                                      alpha: 0.10,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.info_outline_rounded,
                                        color: colors.warning,
                                        size: 17,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          l10n.t('cropSeasonMismatch', {
                                            'typical': _seasonLabel(
                                              context,
                                              seasonForDate(_sowingDate),
                                            ),
                                            'selected': _seasonLabel(
                                              context,
                                              _season,
                                            ),
                                          }),
                                          style: TextStyle(
                                            color: colors.textSecondary,
                                            fontSize: 11.5,
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 13),
                              _DateEditRow(
                                key: const Key(
                                  'crop_details_expected_harvest_row',
                                ),
                                label: l10n.t('expectedHarvest'),
                                value: _expectedHarvestDate,
                                showClear: _expectedHarvestDate != null,
                                onTap: _isSubmitting
                                    ? null
                                    : _pickExpectedHarvestDate,
                                onClear: _isSubmitting
                                    ? null
                                    : () {
                                        setState(() {
                                          _expectedHarvestDate = null;
                                        });
                                      },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _FormCard(
                          child: Column(
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      key: const Key(
                                        'crop_details_land_area_field',
                                      ),
                                      controller: _landAreaController,
                                      enabled: !_isSubmitting,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      textInputAction: TextInputAction.next,
                                      decoration: InputDecoration(
                                        labelText: l10n.t('cropCreateLandArea'),
                                        hintText: l10n.t('cropLandAreaHint'),
                                      ),
                                      validator: (value) =>
                                          _validateLandArea(context, value),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: FarmMateSelectField<String>(
                                      fieldKey: const Key(
                                        'crop_details_land_unit_field',
                                      ),
                                      value: _landUnit,
                                      label: l10n.t('cropCreateLandUnit'),
                                      leadingIcon: Icons.square_foot_rounded,
                                      options: [
                                        FarmMateSelectOption(
                                          value: 'Acres',
                                          label: l10n.t('acres'),
                                        ),
                                        FarmMateSelectOption(
                                          value: 'Hectares',
                                          label: l10n.t('hectares'),
                                        ),
                                      ],
                                      onChanged: _isSubmitting
                                          ? null
                                          : (unit) {
                                              if (unit == null) {
                                                return;
                                              }

                                              setState(() {
                                                _landUnit = unit;
                                              });
                                            },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 13),
                              TextFormField(
                                key: const Key('crop_details_notes_field'),
                                controller: _notesController,
                                enabled: !_isSubmitting,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                minLines: 3,
                                maxLines: 5,
                                maxLength: 1000,
                                decoration: InputDecoration(
                                  labelText: l10n.t('cropCreateNotesOptional'),
                                  hintText: l10n.t('cropCreateNotesHint'),
                                  alignLabelWithHint: true,
                                ),
                                validator: (value) => _optionalText(
                                  context,
                                  value,
                                  label: l10n.t('cropCreateNotes'),
                                  maxLength: 1000,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            key: const Key('crop_details_submit_button'),
                            onPressed: _isSubmitting ? null : _submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colors.primaryAction,
                              foregroundColor: colors.onAccent,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  FarmMateMetrics.buttonRadius,
                                ),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: _isSubmitting
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 19,
                                        height: 19,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                          color: colors.onAccent,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          l10n.t('cropCreateSubmitting'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(l10n.t('cropCreateSubmit')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String? _optionalText(
    BuildContext context,
    String? value, {
    required String label,
    int? minLength,
    required int maxLength,
  }) {
    final text = value?.trim() ?? '';

    if (text.isEmpty) {
      return null;
    }

    final minimum = minLength ?? 0;

    if (minimum > 0 && text.length < minimum) {
      return context.l10n.t('cropFieldMinLength', {
        'field': label,
        'count': minimum,
      });
    }

    if (text.length > maxLength) {
      return context.l10n.t('cropFieldMaxLength', {
        'field': label,
        'count': maxLength,
      });
    }

    return null;
  }
}

class _SelectedCropCard extends StatelessWidget {
  const _SelectedCropCard({
    required this.recommendation,
    required this.season,
    required this.year,
  });

  final RecommendedCropModel recommendation;
  final FarmingSeason season;
  final int year;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crop_details_selected_crop_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.primaryAction.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          CropThumbnail(cropName: recommendation.cropName, size: 72),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recommendation.cropName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_seasonLabel(context, season)} $year',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        color: colors.primaryAction,
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          context.l10n.t('recommendedForFarm'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.primaryAction,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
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

class _FormCard extends StatelessWidget {
  const _FormCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: child,
    );
  }
}

class _DateEditRow extends StatelessWidget {
  const _DateEditRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.showClear = false,
    this.onClear,
  });

  final String label;
  final DateTime? value;
  final VoidCallback? onTap;
  final bool showClear;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final date = value;

    return PressScale(
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
            suffixIcon: showClear && onClear != null
                ? IconButton(
                    key: const Key('crop_details_harvest_clear_button'),
                    onPressed: onClear,
                    tooltip: context.l10n.t('cropCreateClearDate'),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  date == null
                      ? context.l10n.t('cropCreateNotSet')
                      : formatDate(date),
                  style: TextStyle(
                    color: date == null
                        ? colors.textTertiary
                        : colors.textPrimary,
                    fontSize: 15,
                    fontWeight: date == null
                        ? FontWeight.w400
                        : FontWeight.w600,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 10),
                Text(
                  date == null
                      ? context.l10n.t('setDate')
                      : context.l10n.t('changeDate'),
                  style: TextStyle(
                    color: colors.primaryAction,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SeasonRow extends StatelessWidget {
  const _SeasonRow({
    required this.season,
    required this.enabled,
    required this.onChanged,
  });

  final FarmingSeason season;
  final bool enabled;
  final ValueChanged<FarmingSeason?> onChanged;

  @override
  Widget build(BuildContext context) {
    return FarmMateSelectField<FarmingSeason>(
      fieldKey: const Key('crop_details_season_field'),
      value: season,
      label: context.l10n.t('cropCreateSeason'),
      requiredField: true,
      leadingIcon: Icons.wb_sunny_outlined,
      options: [
        for (final value in FarmingSeason.values)
          FarmMateSelectOption(
            value: value,
            label: _seasonLabel(context, value),
          ),
      ],
      onChanged: enabled ? onChanged : null,
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.actionLabel, this.onAction});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.critical.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.critical.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: colors.critical,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: colors.critical,
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 4),
            TextButton(
              key: const Key('crop_details_update_farm_action'),
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: colors.critical,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

String _seasonLabel(BuildContext context, FarmingSeason season) {
  return switch (season) {
    FarmingSeason.kharif => context.l10n.t('seasonKharif'),
    FarmingSeason.rabi => context.l10n.t('seasonRabi'),
    FarmingSeason.zaid => context.l10n.t('seasonZaid'),
  };
}
