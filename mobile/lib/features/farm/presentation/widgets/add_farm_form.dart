import 'dart:math';

import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/location/location_service.dart' as core_location;
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';
import '../../data/farm_repository.dart';
import '../../data/models/farm_model.dart';
import 'farm_location_picker.dart';

class AddFarmForm extends StatefulWidget {
  const AddFarmForm({
    super.key,
    required this.onContinue,
    this.initialLocation,
    this.repository,
    this.successActionLabel = 'Go to dashboard',
    this.isPrimary = true,
    this.createFarm,
    this.onCreated,
    this.onSubmittingChanged,
    this.onExit,
  });

  final ValueChanged<FarmModel> onContinue;
  final core_location.FarmLocationData? initialLocation;
  final FarmRepository? repository;
  final String successActionLabel;
  final bool isPrimary;
  final Future<FarmModel> Function(FarmCreateInput input)? createFarm;
  final ValueChanged<FarmModel>? onCreated;
  final ValueChanged<bool>? onSubmittingChanged;

  /// Called when the farmer backs out of the form. Defaults to popping the
  /// enclosing route; embedded forms (such as the onboarding farm step) pass
  /// their own handler so backing out never pops the host screen itself.
  final VoidCallback? onExit;

  @override
  State<AddFarmForm> createState() => _AddFarmFormState();
}

class _AddFarmFormState extends State<AddFarmForm> {
  final _formKey = GlobalKey<FormState>();

  late final FarmRepository _repository;
  late final Future<FarmModel> Function(FarmCreateInput input) _createFarm;

  late final TextEditingController _farmNameController;
  late final TextEditingController _stateController;
  late final TextEditingController _districtController;
  late final TextEditingController _mandalController;
  late final TextEditingController _villageController;
  late final TextEditingController _pinCodeController;
  late final TextEditingController _landAreaController;
  late final TextEditingController _soilTypeController;

  String _landUnit = 'Acres';
  String? _waterSource;
  String? _waterAvailability;
  String? _irrigationMethod;

  double? _latitude;
  double? _longitude;

  bool _isSubmitting = false;
  String? _errorMessage;
  FarmModel? _createdFarm;

  /// One idempotency key per logical submission, reused across retries so
  /// a lost response resolves to the already-created farm.
  String? _clientRequestId;

  @override
  void initState() {
    super.initState();

    _repository = widget.repository ?? FarmRepository();
    _createFarm = widget.createFarm ?? _repository.createFarm;

    final location = widget.initialLocation;

    _farmNameController = TextEditingController();
    _stateController = TextEditingController(text: location?.state ?? '');
    _districtController = TextEditingController(text: location?.district ?? '');
    _mandalController = TextEditingController(text: location?.mandal ?? '');
    _villageController = TextEditingController(text: location?.village ?? '');
    _pinCodeController = TextEditingController(text: location?.pinCode ?? '');
    _landAreaController = TextEditingController();
    _soilTypeController = TextEditingController();

    _latitude = location?.latitude;
    _longitude = location?.longitude;
  }

  @override
  void dispose() {
    _farmNameController.dispose();
    _stateController.dispose();
    _districtController.dispose();
    _mandalController.dispose();
    _villageController.dispose();
    _pinCodeController.dispose();
    _landAreaController.dispose();
    _soilTypeController.dispose();
    super.dispose();
  }

  String _newRequestId() {
    final random = Random.secure();
    final buffer = StringBuffer();

    for (var i = 0; i < 16; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }

    return buffer.toString();
  }

  /// Location field summary: the human-readable address when picked,
  /// falling back to raw coordinates once a point is chosen.
  String get _locationSummary {
    final l10n = context.l10n;

    if (_latitude == null || _longitude == null) {
      return l10n.t('farmTapToPickLocation');
    }

    final parts = [
      _villageController.text.trim(),
      _mandalController.text.trim(),
      _districtController.text.trim(),
      _stateController.text.trim(),
    ].where((part) => part.isNotEmpty);

    if (parts.isEmpty) {
      return l10n.t('farmLatLon', {
        'lat': _latitude!.toStringAsFixed(4),
        'lon': _longitude!.toStringAsFixed(4),
      });
    }

    return parts.join(', ');
  }

  Future<void> _openLocationPicker() async {
    final location = await FarmLocationPicker.open(
      context,
      initialLocation: _latitude != null && _longitude != null
          ? core_location.FarmLocationData(
              latitude: _latitude!,
              longitude: _longitude!,
              state: _stateController.text,
              district: _districtController.text,
              mandal: _mandalController.text,
              village: _villageController.text,
              pinCode: _pinCodeController.text,
            )
          : null,
    );

    if (location != null) {
      setState(() {
        _latitude = location.latitude;
        _longitude = location.longitude;
        _stateController.text = location.state ?? '';
        _districtController.text = location.district ?? '';
        _mandalController.text = location.mandal ?? '';
        _villageController.text = location.village ?? '';
        _pinCodeController.text = location.pinCode ?? '';
      });
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting || _createdFarm != null) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    widget.onSubmittingChanged?.call(true);

    _clientRequestId ??= _newRequestId();

    final landArea = double.parse(_landAreaController.text.trim());
    final pinCode = _pinCodeController.text.trim();

    final input = FarmCreateInput(
      farmName: _farmNameController.text,
      state: _stateController.text,
      district: _districtController.text,
      mandal: _mandalController.text,
      village: _villageController.text,
      pinCode: pinCode.isEmpty ? null : pinCode,
      latitude: _latitude,
      longitude: _longitude,
      landArea: landArea,
      landUnit: _landUnit,
      soilType: _soilTypeController.text,
      waterSource: _waterSource,
      waterAvailability: _waterAvailability,
      irrigationMethod: _irrigationMethod,
      isPrimary: widget.isPrimary,
      clientRequestId: _clientRequestId,
    );

    try {
      final farm = await _createFarm(input);

      if (!mounted) {
        return;
      }

      setState(() {
        _createdFarm = farm;
        _isSubmitting = false;
      });

      widget.onSubmittingChanged?.call(false);
      widget.onCreated?.call(farm);
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isSubmitting = false;
        _errorMessage = _cleanError(error);
      });

      widget.onSubmittingChanged?.call(false);
    }
  }

  bool get _hasUnsavedChanges {
    if (_createdFarm != null) {
      return false;
    }

    final initial = widget.initialLocation;

    return _farmNameController.text.trim().isNotEmpty ||
        _landAreaController.text.trim().isNotEmpty ||
        _soilTypeController.text.trim().isNotEmpty ||
        _pinCodeController.text.trim() != (initial?.pinCode ?? '') ||
        _stateController.text.trim() != (initial?.state ?? '') ||
        _districtController.text.trim() != (initial?.district ?? '') ||
        _mandalController.text.trim() != (initial?.mandal ?? '') ||
        _villageController.text.trim() != (initial?.village ?? '') ||
        _latitude != initial?.latitude ||
        _longitude != initial?.longitude ||
        _waterSource != null ||
        _waterAvailability != null ||
        _irrigationMethod != null;
  }

  Future<bool> _confirmDiscard() async {
    final l10n = context.l10n;
    final colors = context.colors;

    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.t('farmDiscardTitle')),
        content: Text(l10n.t('farmDiscardBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.t('farmKeepEditing')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: colors.critical),
            child: Text(l10n.t('farmDiscard')),
          ),
        ],
      ),
    );

    return discard == true;
  }

  void _exitForm() {
    final onExit = widget.onExit;

    if (onExit != null) {
      onExit();
      return;
    }

    Navigator.of(context).pop();
  }

  Future<void> _handleBlockedPop() async {
    if (_isSubmitting) {
      return;
    }

    final createdFarm = _createdFarm;

    if (createdFarm != null) {
      widget.onContinue(createdFarm);
      return;
    }

    if (!_hasUnsavedChanges) {
      if (mounted) {
        _exitForm();
      }
      return;
    }

    final discard = await _confirmDiscard();

    if (discard && mounted) {
      _exitForm();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }

        _handleBlockedPop();
      },
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final createdFarm = _createdFarm;

    if (createdFarm != null) {
      return _buildSuccess(createdFarm);
    }

    final colors = context.colors;
    final l10n = context.l10n;

    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.t('farmFormTitle'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                height: 1.14,
                letterSpacing: -0.7,
              ),
            ),

            const SizedBox(height: 8),

            Text(
              l10n.t('farmFormBody'),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),

            const SizedBox(height: 22),

            if (_errorMessage != null) ...[
              _buildErrorBanner(_errorMessage!),
              const SizedBox(height: 16),
            ],

            _buildSection(
              title: l10n.t('farmDetails'),
              child: Column(
                children: [
                  InkWell(
                    onTap: _openLocationPicker,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: l10n.t('farmLocationLabel'),
                        hintText: l10n.t('farmTapToPickMap'),
                        helperText: l10n.t('farmAddressHelper'),
                        suffixIcon: const Icon(Icons.map_outlined),
                      ),
                      child: Text(
                        _locationSummary,
                        style: TextStyle(
                          color: (_latitude != null && _longitude != null)
                              ? colors.textPrimary
                              : colors.textTertiary,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_name_field'),
                    controller: _farmNameController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('farmNameLabel')} *',
                      hintText: l10n.t('farmNameHint'),
                      counterText: '',
                    ),
                    validator: (value) =>
                        _requiredField(value, label: l10n.t('farmNameLabel')),
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_state_field'),
                    controller: _stateController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('farmStateLabel')} *',
                      hintText: l10n.t('farmStateHint'),
                      counterText: '',
                    ),
                    validator: (value) =>
                        _requiredField(value, label: l10n.t('farmStateLabel')),
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_district_field'),
                    controller: _districtController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('farmDistrictLabel')} *',
                      hintText: l10n.t('farmDistrictHint'),
                      counterText: '',
                    ),
                    validator: (value) => _requiredField(
                      value,
                      label: l10n.t('farmDistrictLabel'),
                    ),
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_mandal_field'),
                    controller: _mandalController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('farmMandalLabel')} *',
                      hintText: l10n.t('farmMandalHint'),
                      counterText: '',
                    ),
                    validator: (value) =>
                        _requiredField(value, label: l10n.t('farmMandalLabel')),
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_village_field'),
                    controller: _villageController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 100,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('farmVillageLabel')} *',
                      hintText: l10n.t('farmVillageHint'),
                      counterText: '',
                    ),
                    validator: (value) => _requiredField(
                      value,
                      label: l10n.t('farmVillageLabel'),
                    ),
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_pin_code_field'),
                    controller: _pinCodeController,
                    enabled: !_isSubmitting,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    maxLength: 6,
                    decoration: InputDecoration(
                      labelText: l10n.t('farmPinCodeLabel'),
                      hintText: l10n.t('farmPinCodeHint'),
                      counterText: '',
                    ),
                    validator: _validatePinCode,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            _buildSection(
              title: l10n.t('farmLandDetails'),
              child: Column(
                children: [
                  TextFormField(
                    key: const Key('farm_land_area_field'),
                    controller: _landAreaController,
                    enabled: !_isSubmitting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: '${l10n.t('farmLandAreaLabel')} *',
                      hintText: l10n.t('farmLandAreaHint'),
                    ),
                    validator: _validateLandArea,
                  ),

                  const SizedBox(height: 13),

                  FarmMateSelectField<String>(
                    fieldKey: const Key('farm_land_unit_field'),
                    value: _landUnit,
                    label: l10n.t('farmLandUnit'),
                    options: [
                      FarmMateSelectOption(
                        value: 'Acres',
                        label: l10n.t('farmAcres'),
                      ),
                      FarmMateSelectOption(
                        value: 'Hectares',
                        label: l10n.t('farmHectares'),
                      ),
                    ],
                    onChanged: _isSubmitting
                        ? null
                        : (value) {
                            if (value == null) {
                              return;
                            }

                            setState(() {
                              _landUnit = value;
                            });
                          },
                  ),

                  const SizedBox(height: 13),

                  TextFormField(
                    key: const Key('farm_soil_type_field'),
                    controller: _soilTypeController,
                    enabled: !_isSubmitting,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: 50,
                    decoration: InputDecoration(
                      labelText: l10n.t('farmSoilTypeLabel'),
                      hintText: l10n.t('farmSoilTypeHint'),
                      counterText: '',
                    ),
                    validator: (value) => _optionalField(
                      value,
                      label: l10n.t('farmSoilType'),
                      maxLength: 50,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            _buildSection(
              title: l10n.t('farmWaterDetails'),
              subtitle: l10n.t('farmWaterSectionSubtitle'),
              child: Column(
                children: [
                  FarmMateSelectField<String>(
                    fieldKey: const Key('farm_water_source_field'),
                    value: _waterSource,
                    label: l10n.t('farmWaterSource'),
                    optionalField: true,
                    hint: l10n.t('farmSelectWaterSource'),
                    leadingIcon: Icons.water_drop_outlined,
                    options: [
                      FarmMateSelectOption(
                        value: 'Borewell',
                        label: l10n.t('farmWaterBorewell'),
                      ),
                      FarmMateSelectOption(
                        value: 'Canal',
                        label: l10n.t('farmWaterCanal'),
                      ),
                      FarmMateSelectOption(
                        value: 'River',
                        label: l10n.t('farmWaterRiver'),
                      ),
                      FarmMateSelectOption(
                        value: 'Tank',
                        label: l10n.t('farmWaterTank'),
                      ),
                      FarmMateSelectOption(
                        value: 'Rain-fed',
                        label: l10n.t('farmWaterRainFed'),
                      ),
                    ],
                    onChanged: _isSubmitting
                        ? null
                        : (value) {
                            setState(() {
                              _waterSource = value;
                            });
                          },
                  ),

                  const SizedBox(height: 13),

                  FarmMateSelectField<String>(
                    fieldKey: const Key('farm_water_availability_field'),
                    value: _waterAvailability,
                    label: l10n.t('farmWaterAvailability'),
                    optionalField: true,
                    hint: l10n.t('farmSelectAvailability'),
                    leadingIcon: Icons.water_outlined,
                    options: [
                      FarmMateSelectOption(
                        value: 'LOW',
                        label: l10n.t('farmLow'),
                      ),
                      FarmMateSelectOption(
                        value: 'MEDIUM',
                        label: l10n.t('farmMedium'),
                      ),
                      FarmMateSelectOption(
                        value: 'HIGH',
                        label: l10n.t('farmHigh'),
                      ),
                      FarmMateSelectOption(
                        value: 'RAIN_FED',
                        label: l10n.t('farmWaterRainFed'),
                      ),
                    ],
                    onChanged: _isSubmitting
                        ? null
                        : (value) {
                            setState(() {
                              _waterAvailability = value;
                            });
                          },
                  ),

                  const SizedBox(height: 13),

                  FarmMateSelectField<String>(
                    fieldKey: const Key('farm_irrigation_method_field'),
                    value: _irrigationMethod,
                    label: l10n.t('farmIrrigationMethod'),
                    optionalField: true,
                    hint: l10n.t('farmSelectMethod'),
                    leadingIcon: Icons.water_rounded,
                    options: [
                      FarmMateSelectOption(
                        value: 'Drip',
                        label: l10n.t('farmIrrigationDrip'),
                      ),
                      FarmMateSelectOption(
                        value: 'Sprinkler',
                        label: l10n.t('farmIrrigationSprinkler'),
                      ),
                      FarmMateSelectOption(
                        value: 'Flood',
                        label: l10n.t('farmIrrigationFlood'),
                      ),
                      FarmMateSelectOption(
                        value: 'Manual',
                        label: l10n.t('farmIrrigationManual'),
                      ),
                      FarmMateSelectOption(
                        value: 'Rain-fed',
                        label: l10n.t('farmWaterRainFed'),
                      ),
                    ],
                    onChanged: _isSubmitting
                        ? null
                        : (value) {
                            setState(() {
                              _irrigationMethod = value;
                            });
                          },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            Container(
              key: const Key('add_farm_primary_note'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.home_work_outlined,
                    color: colors.primaryAction,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.isPrimary
                          ? l10n.t('farmPrimaryNote')
                          : l10n.t('farmSecondaryNote'),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            IOSPrimaryButton(
              key: const Key('add_farm_submit_button'),
              label: l10n.t('farmAddSubmit'),
              loading: _isSubmitting,
              onPressed: _isSubmitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection({
    required String title,
    required Widget child,
    String? subtitle,
  }) {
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
              fontWeight: FontWeight.w800,
            ),
          ),

          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],

          const SizedBox(height: 15),

          child,
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.critical.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.critical.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, color: colors.critical, size: 20),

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
    );
  }

  Widget _buildSuccess(FarmModel farm) {
    final colors = context.colors;
    final l10n = context.l10n;
    final location = farm.locationLabel;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: colors.primaryAction.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_rounded,
                color: colors.primaryAction,
                size: 42,
              ),
            ),
          ),

          const SizedBox(height: 22),

          Text(
            l10n.t('farmAddedTitle'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 27,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),

          const SizedBox(height: 9),

          Text(
            l10n.t('farmAddedBody'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),

          const SizedBox(height: 24),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: colors.primaryAction.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Icon(
                        Icons.agriculture_rounded,
                        color: colors.primaryAction,
                        size: 25,
                      ),
                    ),

                    const SizedBox(width: 13),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            farm.farmName,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),

                          if (location.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              location,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 15),

                Text(
                  '${_formatNumber(farm.landArea)} ${farm.landUnit}',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          IOSPrimaryButton(
            key: const Key('add_farm_continue_button'),
            label: widget.successActionLabel,
            onPressed: () => widget.onContinue(farm),
          ),
        ],
      ),
    );
  }

  String? _requiredField(String? value, {required String label}) {
    final l10n = context.l10n;
    final text = value?.trim() ?? '';

    if (text.isEmpty) {
      return l10n.t('farmFieldRequired', {'label': label});
    }

    if (text.length < 2) {
      return l10n.t('farmFieldMinLength', {'label': label});
    }

    if (text.length > 100) {
      return l10n.t('farmFieldMaxLength', {'label': label});
    }

    return null;
  }

  String? _optionalField(
    String? value, {
    required String label,
    required int maxLength,
  }) {
    final text = value?.trim() ?? '';

    if (text.length > maxLength) {
      return context.l10n.t('farmOptionalMaxLength', {
        'label': label,
        'max': maxLength,
      });
    }

    return null;
  }

  String? _validateLandArea(String? value) {
    final l10n = context.l10n;
    final text = value?.trim() ?? '';

    if (text.isEmpty) {
      return l10n.t('farmLandAreaRequired');
    }

    final area = double.tryParse(text);

    if (area == null || !area.isFinite || area <= 0) {
      return l10n.t('farmLandAreaPositive');
    }

    return null;
  }

  String? _validatePinCode(String? value) {
    final text = value?.trim() ?? '';

    if (text.isEmpty) {
      return null;
    }

    if (text.length != 6 ||
        int.tryParse(text) == null ||
        text.startsWith('0')) {
      return context.l10n.t('farmPinInvalid');
    }

    return null;
  }

  String _cleanError(Object error) {
    var message = error.toString().trim();

    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }

    return message.isEmpty ? context.l10n.t('farmAddError') : message;
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }
}
