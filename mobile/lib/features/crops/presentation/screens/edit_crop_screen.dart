import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../data/models/crop_season_create_input.dart';
import '../../data/models/crop_season_model.dart';
import '../../providers/crop_provider.dart';
import '../crop_form_utils.dart';

class EditCropScreen extends StatefulWidget {
  const EditCropScreen({super.key, required this.farm, required this.crop});

  final FarmModel farm;
  final CropSeasonModel crop;

  @override
  State<EditCropScreen> createState() => _EditCropScreenState();
}

class _EditCropScreenState extends State<EditCropScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _cropNameController;
  late final TextEditingController _cropVarietyController;
  late final TextEditingController _landAreaController;
  late final TextEditingController _notesController;

  late FarmingSeason _season;
  late String _landUnit;
  late DateTime _sowingDate;
  DateTime? _expectedHarvestDate;

  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _cropNameController = TextEditingController(text: widget.crop.cropName);
    _cropVarietyController = TextEditingController(
      text: widget.crop.cropVariety ?? '',
    );
    _landAreaController = TextEditingController(
      text: _formatNumber(widget.crop.landArea),
    );
    _notesController = TextEditingController(text: widget.crop.notes ?? '');
    _season = widget.crop.season;
    _landUnit = _normalizeLandUnit(widget.crop.landUnit);
    _sowingDate = widget.crop.sowingDate;
    _expectedHarvestDate = widget.crop.expectedHarvestDate;
  }

  @override
  void dispose() {
    _cropNameController.dispose();
    _cropVarietyController.dispose();
    _landAreaController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final variety = _cropVarietyController.text.trim();
      final updated = await context.read<CropProvider>().updateCropSeason(
        cropSeasonId: widget.crop.id,
        cropName: _cropNameController.text.trim(),
        cropVariety: variety.isEmpty ? null : variety,
        season: _season,
        sowingDate: _sowingDate,
        expectedHarvestDate: _expectedHarvestDate,
        landArea: double.parse(_landAreaController.text.trim()),
        landUnit: _landUnit,
        notes: _notesController.text.trim(),
      );

      if (mounted) {
        Navigator.pop(context, updated);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = _cleanError(context, error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _pickSowingDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _sowingDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: context.l10n.t('selectSowingDate'),
    );

    if (picked != null) {
      setState(() {
        _sowingDate = picked;

        if (_expectedHarvestDate != null &&
            _expectedHarvestDate!.isBefore(picked)) {
          _expectedHarvestDate = null;
        }
      });
    }
  }

  Future<void> _pickHarvestDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expectedHarvestDate ?? _sowingDate,
      firstDate: _sowingDate,
      lastDate: DateTime(2100),
      helpText: context.l10n.t('selectHarvestDate'),
    );

    if (picked != null) {
      setState(() {
        _expectedHarvestDate = picked;
      });
    }
  }

  String? _validateRequired(BuildContext context, String? value, String label) {
    if (value == null || value.trim().isEmpty) {
      return context.l10n.t('cropFieldRequired', {'field': label});
    }

    return null;
  }

  String? _validateLandArea(BuildContext context, String? value) {
    final area = double.tryParse(value?.trim() ?? '');

    if (area == null || !area.isFinite || area <= 0) {
      return context.l10n.t('cropLandAreaPositive');
    }

    if (exceedsFarmArea(farm: widget.farm, area: area, unit: _landUnit)) {
      return context.l10n.t('cropLandAreaExceeds', {
        'area': FarmNumbers.of(context).area(widget.farm.landArea),
        'unit': widget.farm.landUnit,
      });
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return IOSPage(
      key: const Key('edit_crop_screen'),
      title: l10n.t('editCrop'),
      child: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            TextFormField(
              key: const Key('edit_crop_name_field'),
              controller: _cropNameController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l10n.t('cropCreateName'),
                prefixIcon: const Icon(Icons.eco_outlined),
              ),
              validator: (value) =>
                  _validateRequired(context, value, l10n.t('cropCreateName')),
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('edit_crop_variety_field'),
              controller: _cropVarietyController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l10n.t('cropCreateVarietyOptional'),
                prefixIcon: const Icon(Icons.spa_outlined),
              ),
            ),
            const SizedBox(height: 14),
            FarmMateSelectField<FarmingSeason>(
              fieldKey: const Key('edit_crop_season_field'),
              value: _season,
              label: l10n.t('cropCreateSeason'),
              requiredField: true,
              leadingIcon: Icons.wb_sunny_outlined,
              options: [
                for (final season in FarmingSeason.values)
                  FarmMateSelectOption(
                    value: season,
                    label: _seasonLabel(context, season),
                  ),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() {
                          _season = value;
                        });
                      }
                    },
            ),
            const SizedBox(height: 14),
            _DateField(
              key: const Key('edit_crop_sowing_date_field'),
              label: l10n.t('cropCreateSowingDate'),
              value: _sowingDate,
              onTap: _isSaving ? null : _pickSowingDate,
            ),
            const SizedBox(height: 14),
            _DateField(
              key: const Key('edit_crop_harvest_date_field'),
              label: l10n.t('cropCreateExpectedHarvest'),
              value: _expectedHarvestDate,
              onTap: _isSaving ? null : _pickHarvestDate,
              onClear: _expectedHarvestDate == null || _isSaving
                  ? null
                  : () {
                      setState(() {
                        _expectedHarvestDate = null;
                      });
                    },
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    key: const Key('edit_crop_land_area_field'),
                    controller: _landAreaController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.t('cropCreateLandArea'),
                      prefixIcon: const Icon(Icons.straighten_rounded),
                    ),
                    validator: (value) => _validateLandArea(context, value),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FarmMateSelectField<String>(
                    fieldKey: const Key('edit_crop_land_unit_field'),
                    value: _landUnit,
                    label: l10n.t('cropCreateLandUnit'),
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
                    onChanged: _isSaving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() {
                                _landUnit = value;
                              });
                            }
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('edit_crop_notes_field'),
              controller: _notesController,
              maxLength: 1000,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.t('cropCreateNotesOptional'),
                alignLabelWithHint: true,
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.critical.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _errorMessage!,
                  style: TextStyle(
                    color: colors.critical,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            IOSPrimaryButton(
              key: const Key('edit_crop_save_button'),
              label: l10n.t('saveCropChanges'),
              loading: _isSaving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final DateTime? value;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: const Icon(Icons.event_outlined),
            suffixIcon: onClear == null
                ? null
                : IconButton(
                    onPressed: onClear,
                    tooltip: context.l10n.t('cropCreateClearDate'),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
          child: Text(
            value == null
                ? context.l10n.t('cropCreateNotSet')
                : _formatDate(value!),
            style: TextStyle(
              color: value == null ? colors.textTertiary : colors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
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

String _normalizeLandUnit(String? unit) {
  final normalized = unit?.trim().toLowerCase();

  if (normalized == 'hectares' || normalized == 'hectare') {
    return 'Hectares';
  }

  return 'Acres';
}

String _cleanError(BuildContext context, Object error) {
  var message = error.toString().trim();

  while (message.startsWith('Exception: ')) {
    message = message.substring('Exception: '.length).trim();
  }

  return message.isEmpty ? context.l10n.t('unableUpdateCrop') : message;
}

String _formatDate(DateTime date) {
  return formatApiDate(date);
}

String _formatNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }

  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}
