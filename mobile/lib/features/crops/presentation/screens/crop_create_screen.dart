import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/presentation/screens/edit_farm_screen.dart';
import '../../data/crop_repository.dart';
import '../../data/models/crop_season_create_input.dart';
import '../../data/models/crop_season_model.dart';
import '../../providers/crop_provider.dart';
import '../crop_creation_outcome.dart';
import '../crop_form_utils.dart';
import 'crop_plan_screen.dart';

/// Screen 05A: Manual Crop Entry.
///
/// Dedicated mode for adding a crop without AI recommendations. It reuses the
/// crop creation form with no AI badge/percentage/reasons - the plan is
/// prepared by FarmMate AI after creation via [CropPlanScreen].
class CropCreateScreen extends StatefulWidget {
  const CropCreateScreen({
    super.key,
    required this.farm,
    required this.initialCropName,
    this.initialSowingDate,

    /// Season recommended by the AI (e.g. Rabi for a December sowing date).
    /// Used as the default; never silently overwritten by date-derivation.
    /// Null for manual crop entry.
    this.initialSeason,
  });

  final FarmModel farm;
  final String initialCropName;
  final DateTime? initialSowingDate;

  /// Season recommended by the AI. Null for manual crop entry.
  /// When non-null this is used as the default season instead of deriving it
  /// from the date, which fixes the Rabi->Zaid silent-overwrite bug.
  final FarmingSeason? initialSeason;

  @override
  State<CropCreateScreen> createState() => _CropCreateScreenState();
}

class _CropCreateScreenState extends State<CropCreateScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _cropNameController;
  late final TextEditingController _varietyController;
  late final TextEditingController _yearController;
  late final TextEditingController _landAreaController;
  late final TextEditingController _notesController;

  FarmModel? _selectedFarm;
  late FarmingSeason _season;
  late DateTime _sowingDate;
  DateTime? _expectedHarvestDate;
  String _landUnit = 'Acres';

  bool _isSubmitting = false;
  String? _createError;
  bool _needsFarmLocation = false;
  String? _clientRequestId;

  @override
  void initState() {
    super.initState();

    final farm = widget.farm;
    final initialSowingDate = widget.initialSowingDate;
    final sowingDate = initialSowingDate == null
        ? (farm.timezone?.isNotEmpty ?? false
              ? (farmLocalToday(farm.timezone)?.toDateTime() ??
                    dateOnly(DateTime.now()))
              : dateOnly(DateTime.now()))
        : dateOnly(initialSowingDate);

    _selectedFarm = farm;
    // Prefer the AI-recommended season; only derive from the date when the
    // recommendation did not carry one (or named an unknown season).
    _season = widget.initialSeason ?? seasonForDate(sowingDate);
    _sowingDate = sowingDate;
    _landUnit = normalizeLandUnit(farm.landUnit);

    _cropNameController = TextEditingController(
      text: widget.initialCropName.trim(),
    );
    _varietyController = TextEditingController();
    _yearController = TextEditingController(text: '${sowingDate.year}');
    _landAreaController = TextEditingController(text: farmAreaText(farm));
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _cropNameController.dispose();
    _varietyController.dispose();
    _yearController.dispose();
    _landAreaController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  bool get _isBusy => _isSubmitting;

  /// True when the user-selected season differs from what the date normally
  /// implies. Shows a non-blocking amber warning; the user can keep their choice.
  bool get _seasonMismatchedWithDate => seasonForDate(_sowingDate) != _season;

  Future<void> _submit() async {
    if (_isBusy) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    final farm = _selectedFarm;

    if (farm == null) {
      setState(() {
        _createError = context.l10n.t('cropCreateSelectFarmError');
      });
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final landArea = double.parse(_landAreaController.text.trim());

    final input = CropSeasonCreateInput(
      cropName: _cropNameController.text,
      cropVariety: _varietyController.text,
      season: _season,
      year: int.parse(_yearController.text.trim()),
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
        farmId: farm.id,
        input: input,
      );

      if (!mounted) {
        return;
      }

      final outcome = await Navigator.of(context).push<CropCreationOutcome>(
        MaterialPageRoute(
          builder: (_) =>
              CropPlanScreen(farm: farm, crop: crop, provider: provider),
        ),
      );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(outcome ?? CropCreationOutcome.planFailed);
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isSubmitting = false;
        _createError = _cleanError(error);
        _needsFarmLocation = error is CropFarmLocationRequiredException;
      });
    }
  }

  /// Opens the farm editor so the farmer can set a resolvable location.
  /// The form keeps every entered value; only the error is cleared.
  Future<void> _openFarmLocation() async {
    final farm = _selectedFarm;

    if (farm == null) {
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => EditFarmScreen(farmId: farm.id)),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _createError = null;
      _needsFarmLocation = false;
    });
  }

  CropCreationOutcome get _outcome {
    final cropCreated = context.read<CropProvider>().createdCrop != null;

    return cropCreated
        ? CropCreationOutcome.planFailed
        : CropCreationOutcome.none;
  }

  void _close() {
    if (_isBusy) {
      return;
    }

    Navigator.of(context).pop(_outcome);
  }

  Future<void> _pickSowingDate() async {
    if (_isBusy) {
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
      _yearController.text = '${normalized.year}';

      if (_expectedHarvestDate != null &&
          _expectedHarvestDate!.isBefore(normalized)) {
        _expectedHarvestDate = null;
      }
    });
  }

  Future<void> _pickExpectedHarvestDate() async {
    if (_isBusy) {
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _close();
        }
      },
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        appBar: AppBar(
          backgroundColor: colors.systemBackground,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            key: const Key('crop_create_back_button'),
            onPressed: _isBusy ? null : _close,
            icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
          ),
          title: Text(
            context.l10n.t('cropCreateTitle'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              FarmMateMetrics.screenMargin,
              8,
              FarmMateMetrics.screenMargin,
              0,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: _buildForm(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm() {
    final colors = context.colors;
    final l10n = context.l10n;
    final farm = _selectedFarm;
    final soilType = farm?.soilType?.trim();
    final location = farmLocation(farm);

    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        key: const Key('crop_create_scroll'),
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.t('cropCreateHeading'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                height: 1.14,
                letterSpacing: -0.7,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.t('cropCreateBody'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 22),
            if (_createError != null) ...[
              _ErrorBanner(
                message: _createError!,
                actionLabel: _needsFarmLocation
                    ? l10n.t('cropCreateUpdateFarmLocation')
                    : null,
                onAction: _needsFarmLocation ? _openFarmLocation : null,
              ),
              const SizedBox(height: 16),
            ],
            _FormSection(
              title: l10n.t('cropCreateFarmSection'),
              child: Column(
                children: [
                  if (farm != null)
                    Container(
                      key: const Key('crop_selected_farm'),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: colors.primaryAction.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.agriculture_rounded,
                              color: colors.primaryAction,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t('cropCreateFarmLabel'),
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  farm.farmName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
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
                  const SizedBox(height: 13),
                  TextFormField(
                    key: const Key('crop_name_field'),
                    controller: _cropNameController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('cropCreateName')} *',
                      hintText: l10n.t('cropCreateNameHint'),
                      counterText: '',
                    ),
                    validator: (value) => _requiredText(
                      value,
                      label: l10n.t('cropCreateName'),
                      minLength: 2,
                      maxLength: 100,
                    ),
                  ),
                  const SizedBox(height: 13),
                  TextFormField(
                    key: const Key('crop_variety_field'),
                    controller: _varietyController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: l10n.t('cropCreateVarietyOptional'),
                      hintText: l10n.t('cropCreateVarietyHint'),
                      counterText: '',
                    ),
                    validator: (value) => _optionalText(
                      value,
                      label: l10n.t('cropCreateVariety'),
                      minLength: 2,
                      maxLength: 100,
                    ),
                  ),
                  const SizedBox(height: 13),
                  FarmMateSelectField<FarmingSeason>(
                    fieldKey: const Key('crop_season_field'),
                    value: _season,
                    label: l10n.t('cropCreateSeason'),
                    requiredField: true,
                    leadingIcon: Icons.wb_sunny_outlined,
                    options: [
                      for (final season in FarmingSeason.values)
                        FarmMateSelectOption(
                          value: season,
                          label: season.label,
                        ),
                    ],
                    onChanged: _isSubmitting
                        ? null
                        : (season) {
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
                      key: const Key('crop_season_mismatch_warning'),
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.warning.withValues(alpha: 0.10),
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
                                'typical': seasonForDate(_sowingDate).label,
                                'selected': _season.label,
                              }),
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 13),
                  TextFormField(
                    key: const Key('crop_year_field'),
                    controller: _yearController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    maxLength: 4,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('cropCreateYear')} *',
                      hintText: l10n.t('cropCreateYearHint'),
                      counterText: '',
                    ),
                    validator: _validateYear,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _FormSection(
              title: l10n.t('cropCreateTimelineSection'),
              child: Column(
                children: [
                  _DateField(
                    key: const Key('crop_sowing_date_field'),
                    label: '${l10n.t('cropCreateSowingDate')} *',
                    value: _sowingDate,
                    icon: Icons.spa_outlined,
                    onTap: _isSubmitting ? null : _pickSowingDate,
                  ),
                  const SizedBox(height: 13),
                  _DateField(
                    key: const Key('crop_expected_harvest_field'),
                    label: l10n.t('cropCreateExpectedHarvest'),
                    value: _expectedHarvestDate,
                    icon: Icons.event_outlined,
                    onTap: _isSubmitting ? null : _pickExpectedHarvestDate,
                    onClear: _expectedHarvestDate == null || _isSubmitting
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
            _FormSection(
              title: l10n.t('cropCreateLandSection'),
              child: Column(
                children: [
                  TextFormField(
                    key: const Key('crop_land_area_field'),
                    controller: _landAreaController,
                    enabled: !_isSubmitting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('cropCreateLandArea')} *',
                      hintText: l10n.t('cropLandAreaHint'),
                    ),
                    validator: _validateLandArea,
                  ),
                  const SizedBox(height: 13),
                  FarmMateSelectField<String>(
                    fieldKey: const Key('crop_land_unit_field'),
                    value: _landUnit,
                    label: l10n.t('cropCreateLandUnit'),
                    leadingIcon: Icons.square_foot_rounded,
                    options: const [
                      FarmMateSelectOption(value: 'Acres', label: 'Acres'),
                      FarmMateSelectOption(
                        value: 'Hectares',
                        label: 'Hectares',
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
                  const SizedBox(height: 13),
                  TextFormField(
                    key: const Key('crop_notes_field'),
                    controller: _notesController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 3,
                    maxLines: 5,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      labelText: l10n.t('cropCreateNotesOptional'),
                      hintText: l10n.t('cropCreateNotesHint'),
                      alignLabelWithHint: true,
                    ),
                    validator: (value) => _optionalText(
                      value,
                      label: l10n.t('cropCreateNotes'),
                      maxLength: 1000,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: colors.primaryAction,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _planContextText(
                        context,
                        farmName: farm?.farmName,
                        location: location,
                        soilType: soilType,
                      ),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                key: const Key('crop_create_submit_button'),
                onPressed: _isSubmitting ? null : _submit,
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
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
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
    );
  }

  String? _requiredText(
    String? value, {
    required String label,
    required int minLength,
    required int maxLength,
  }) {
    final text = value?.trim() ?? '';
    final l10n = context.l10n;

    if (text.isEmpty) {
      return l10n.t('cropFieldRequired', {'field': label});
    }

    if (text.length < minLength) {
      return l10n.t('cropFieldMinLength', {'field': label, 'count': minLength});
    }

    if (text.length > maxLength) {
      return l10n.t('cropFieldMaxLength', {'field': label, 'count': maxLength});
    }

    return null;
  }

  String? _optionalText(
    String? value, {
    required String label,
    int? minLength,
    required int maxLength,
  }) {
    final text = value?.trim() ?? '';
    final l10n = context.l10n;

    if (text.isEmpty) {
      return null;
    }

    final minimum = minLength ?? 0;

    if (minimum > 0 && text.length < minimum) {
      return l10n.t('cropFieldMinLength', {'field': label, 'count': minimum});
    }

    if (text.length > maxLength) {
      return l10n.t('cropFieldMaxLength', {'field': label, 'count': maxLength});
    }

    return null;
  }

  String? _validateYear(String? value) {
    final text = value?.trim() ?? '';
    final l10n = context.l10n;

    if (text.isEmpty) {
      return l10n.t('cropYearRequired');
    }

    final year = int.tryParse(text);

    if (year == null || year < 2000 || year > 2100) {
      return l10n.t('cropYearRange');
    }

    return null;
  }

  String? _validateLandArea(String? value) {
    final text = value?.trim() ?? '';
    final l10n = context.l10n;

    if (text.isEmpty) {
      return l10n.t('cropLandAreaRequired');
    }

    final area = double.tryParse(text);

    if (area == null || area <= 0) {
      return l10n.t('cropLandAreaPositive');
    }

    final farm = _selectedFarm;

    if (farm != null &&
        exceedsFarmArea(farm: farm, area: area, unit: _landUnit)) {
      return l10n.t('cropLandAreaExceeds', {
        'area': FarmNumbers.of(context).area(farm.landArea),
        'unit': farm.landUnit,
      });
    }

    return null;
  }

  String _cleanError(Object error) {
    var message = error.toString().trim();

    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }

    return message.isEmpty
        ? context.l10n.t('cropCreateUnexpectedError')
        : message;
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 15),
          child,
        ],
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? value;
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final date = value;

    return PressScale(
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
            suffixIcon: onClear == null
                ? const Icon(Icons.calendar_today_outlined, size: 18)
                : IconButton(
                    onPressed: onClear,
                    tooltip: l10n.t('cropCreateClearDate'),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
          child: Text(
            date == null ? l10n.t('cropCreateNotSet') : formatDate(date),
            style: TextStyle(
              color: date == null ? colors.textTertiary : colors.textPrimary,
              fontSize: 15,
              fontWeight: date == null ? FontWeight.w400 : FontWeight.w600,
            ),
          ),
        ),
      ),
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
        color: colors.critical.withValues(alpha: 0.08),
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
                    fontSize: 14,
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
              key: const Key('crop_create_update_farm_action'),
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

String _planContextText(
  BuildContext context, {
  required String? farmName,
  required String location,
  required String? soilType,
}) {
  final l10n = context.l10n;
  final farm = farmName?.trim();

  if (farm == null || farm.isEmpty) {
    return l10n.t('planContextNoFarm');
  }

  final hasLocation = location.isNotEmpty;
  final hasSoil = soilType != null && soilType.isNotEmpty;

  if (hasLocation && hasSoil) {
    return l10n.t('planContextFarmLocationSoil', {
      'farm': farm,
      'location': location,
      'soil': soilType,
    });
  }

  if (hasLocation) {
    return l10n.t('planContextFarmLocation', {
      'farm': farm,
      'location': location,
    });
  }

  if (hasSoil) {
    return l10n.t('planContextFarmSoil', {'farm': farm, 'soil': soilType});
  }

  return l10n.t('planContextFarm', {'farm': farm});
}
