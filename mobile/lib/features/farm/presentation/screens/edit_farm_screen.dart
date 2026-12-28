import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/location/location_service.dart' as core_location;
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';
import '../../../dashboard/providers/dashboard_provider.dart';
import '../../../weather/providers/weather_provider.dart';
import '../../data/models/farm_model.dart';
import '../../providers/farm_provider.dart';
import '../widgets/farm_location_picker.dart';

class EditFarmScreen extends StatefulWidget {
  const EditFarmScreen({super.key, required this.farmId});

  final String farmId;

  @override
  State<EditFarmScreen> createState() => _EditFarmScreenState();
}

class _EditFarmScreenState extends State<EditFarmScreen> {
  final _formKey = GlobalKey<FormState>();

  FarmModel? _farm;
  bool _loading = true;

  late final TextEditingController _farmNameController;
  late final TextEditingController _stateController;
  late final TextEditingController _districtController;
  late final TextEditingController _mandalController;
  late final TextEditingController _villageController;
  late final TextEditingController _pinCodeController;
  late final TextEditingController _landAreaController;
  late final TextEditingController _soilTypeController;

  late String _landUnit;
  String? _waterSource;
  String? _waterAvailability;
  String? _irrigationMethod;

  double? _latitude;
  double? _longitude;

  bool _isSubmitting = false;
  String? _errorMessage;

  // Track which fields have been edited so FarmUpdateInput sends only changes.
  bool _farmNameEdited = false;
  bool _stateEdited = false;
  bool _districtEdited = false;
  bool _mandalEdited = false;
  bool _villageEdited = false;
  bool _pinCodeEdited = false;
  bool _landAreaEdited = false;
  bool _landUnitEdited = false;
  bool _soilTypeEdited = false;
  bool _waterSourceEdited = false;
  bool _waterAvailabilityEdited = false;
  bool _irrigationMethodEdited = false;
  bool _locationEdited = false;

  @override
  void initState() {
    super.initState();

    _farmNameController = TextEditingController();
    _stateController = TextEditingController();
    _districtController = TextEditingController();
    _mandalController = TextEditingController();
    _villageController = TextEditingController();
    _pinCodeController = TextEditingController();
    _landAreaController = TextEditingController();
    _soilTypeController = TextEditingController();
    _landUnit = 'Acres';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadFarm();
    });
  }

  void _loadFarm() {
    final provider = context.read<FarmProvider>();
    try {
      final farm = provider.farms.firstWhere((f) => f.id == widget.farmId);
      setState(() {
        _farm = farm;
        _loading = false;

        _farmNameController.text = farm.farmName;
        _stateController.text = farm.state;
        _districtController.text = farm.district;
        _mandalController.text = farm.mandal;
        _villageController.text = farm.village;
        _pinCodeController.text = farm.pinCode ?? '';
        _landAreaController.text = farm.landArea.toString();
        _landUnit = farm.landUnit.isNotEmpty ? farm.landUnit : 'Acres';
        _soilTypeController.text = farm.soilType ?? '';
        _waterSource = farm.waterSource;
        _waterAvailability = farm.waterAvailability;
        _irrigationMethod = farm.irrigationMethod;
        _latitude = farm.latitude;
        _longitude = farm.longitude;
      });
    } catch (_) {
      setState(() {
        _farm = null;
        _loading = false;
      });
    }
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

  String get _locationSummary {
    final l10n = context.l10n;

    if (_latitude == null || _longitude == null) {
      return l10n.t('farmTapToPickMap');
    }

    final parts = [
      _villageController.text.trim(),
      _mandalController.text.trim(),
      _districtController.text.trim(),
      _stateController.text.trim(),
    ].where((p) => p.isNotEmpty);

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
        _locationEdited = true;
        _stateController.text = location.state ?? '';
        _districtController.text = location.district ?? '';
        _mandalController.text = location.mandal ?? '';
        _villageController.text = location.village ?? '';
        _pinCodeController.text = location.pinCode ?? '';
        _stateEdited = true;
        _districtEdited = true;
        _mandalEdited = true;
        _villageEdited = true;
        _pinCodeEdited = true;
      });
    }
  }

  FarmUpdateInput _buildUpdateInput() {
    final clearFields = <String>{};

    if (_pinCodeEdited && _pinCodeController.text.trim().isEmpty) {
      clearFields.add('pin_code');
    }
    if (_soilTypeEdited && _soilTypeController.text.trim().isEmpty) {
      clearFields.add('soil_type');
    }
    if (_waterSourceEdited && _waterSource == null) {
      clearFields.add('water_source');
    }
    if (_waterAvailabilityEdited && _waterAvailability == null) {
      clearFields.add('water_availability');
    }
    if (_irrigationMethodEdited && _irrigationMethod == null) {
      clearFields.add('irrigation_method');
    }

    return FarmUpdateInput(
      farmName: _farmNameEdited ? _farmNameController.text : null,
      state: _stateEdited ? _stateController.text.trim() : null,
      district: _districtEdited ? _districtController.text.trim() : null,
      mandal: _mandalEdited ? _mandalController.text.trim() : null,
      village: _villageEdited ? _villageController.text.trim() : null,
      pinCode: _pinCodeEdited && _pinCodeController.text.trim().isNotEmpty
          ? _pinCodeController.text.trim()
          : null,
      latitude: _locationEdited ? _latitude : null,
      longitude: _locationEdited ? _longitude : null,
      landArea: _landAreaEdited
          ? double.tryParse(_landAreaController.text.trim())
          : null,
      landUnit: _landUnitEdited ? _landUnit : null,
      soilType: _soilTypeEdited && _soilTypeController.text.trim().isNotEmpty
          ? _soilTypeController.text.trim()
          : null,
      waterSource: _waterSourceEdited ? _waterSource : null,
      waterAvailability: _waterAvailabilityEdited ? _waterAvailability : null,
      irrigationMethod: _irrigationMethodEdited ? _irrigationMethod : null,
      clearFields: clearFields,
    );
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;

    FocusManager.instance.primaryFocus?.unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final updatedFarm = await context.read<FarmProvider>().updateFarm(
        widget.farmId,
        _buildUpdateInput(),
      );

      if (!mounted) return;

      if (_locationEdited && updatedFarm.isPrimary) {
        context.read<WeatherProvider>().reloadForFarmSwitch();
      }

      setState(() => _isSubmitting = false);

      // Refresh dashboard so weather/location reflected on home.
      context.read<DashboardProvider>().refreshDashboard();

      _showSnackBar(context.l10n.t('farmUpdated'));
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _isSubmitting = false;
        _errorMessage = _cleanError(error);
      });
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  String? _requiredField(String? value, {required String label}) {
    final l10n = context.l10n;
    final text = value?.trim() ?? '';
    if (text.isEmpty) return l10n.t('farmFieldRequired', {'label': label});
    if (text.length < 2) {
      return l10n.t('farmFieldMinLength', {'label': label});
    }
    if (text.length > 100) {
      return l10n.t('farmFieldMaxLength', {'label': label});
    }
    return null;
  }

  String? _validateLandArea(String? value) {
    final l10n = context.l10n;
    final text = value?.trim() ?? '';
    if (text.isEmpty) return l10n.t('farmLandAreaRequired');
    final area = double.tryParse(text);
    if (area == null || !area.isFinite || area <= 0) {
      return l10n.t('farmLandAreaPositive');
    }
    return null;
  }

  String? _validatePinCode(String? value) {
    final text = value?.trim() ?? '';

    if (text.isEmpty) return null;

    if (text.length != 6 ||
        int.tryParse(text) == null ||
        text.startsWith('0')) {
      return context.l10n.t('farmPinInvalid');
    }

    return null;
  }

  String _landUnitLabel(String value) {
    final l10n = context.l10n;

    switch (value) {
      case 'Acres':
        return l10n.t('farmAcres');
      case 'Hectares':
        return l10n.t('farmHectares');
    }

    return value;
  }

  String _waterSourceLabel(String value) {
    final l10n = context.l10n;

    switch (value) {
      case 'Borewell':
        return l10n.t('farmWaterBorewell');
      case 'Canal':
        return l10n.t('farmWaterCanal');
      case 'River':
        return l10n.t('farmWaterRiver');
      case 'Tank':
        return l10n.t('farmWaterTank');
      case 'Rain-fed':
        return l10n.t('farmWaterRainFed');
    }

    return value;
  }

  String _waterAvailabilityLabel(String value) {
    final l10n = context.l10n;

    switch (value.toUpperCase()) {
      case 'LOW':
        return l10n.t('farmLow');
      case 'MEDIUM':
        return l10n.t('farmMedium');
      case 'HIGH':
        return l10n.t('farmHigh');
      case 'RAIN_FED':
        return l10n.t('farmWaterRainFed');
    }

    return humanizeFarmValue(value);
  }

  String _irrigationMethodLabel(String value) {
    final l10n = context.l10n;

    switch (value) {
      case 'Drip':
        return l10n.t('farmIrrigationDrip');
      case 'Sprinkler':
        return l10n.t('farmIrrigationSprinkler');
      case 'Flood':
        return l10n.t('farmIrrigationFlood');
      case 'Manual':
        return l10n.t('farmIrrigationManual');
      case 'Rain-fed':
        return l10n.t('farmWaterRainFed');
    }

    return value;
  }

  /// Keeps a saved value selectable even when it is not one of the current
  /// options (legacy/custom data). Prevents DropdownButton assertions and
  /// never silently replaces the stored value.
  List<FarmMateSelectOption<String>> _optionsWithCurrent(
    List<String> values,
    String? current, {
    String Function(String)? label,
  }) {
    final options = [
      for (final value in values)
        FarmMateSelectOption(value: value, label: label?.call(value) ?? value),
    ];

    if (current != null &&
        current.trim().isNotEmpty &&
        !values.contains(current)) {
      options.add(
        FarmMateSelectOption(
          value: current,
          label:
              '${label?.call(current) ?? current} '
              '${context.l10n.t('farmSavedSuffix')}',
        ),
      );
    }

    return options;
  }

  String _cleanError(Object error) {
    var message = error.toString().trim();
    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }
    return message.isEmpty ? context.l10n.t('farmUpdateError') : message;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return IOSPage(
      title: _farm?.farmName ?? l10n.t('farmEdit'),
      showBack: false,
      leading: IconButton(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
      ),
      actions: [
        if (_farm != null)
          TextButton(
            onPressed: _isSubmitting ? null : _submit,
            child: _isSubmitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    l10n.t('save'),
                    style: TextStyle(
                      color: colors.primaryAction,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
          ),
        const SizedBox(width: 8),
      ],
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _farm == null
          ? Center(
              child: Text(
                l10n.t('farmNotFoundShort'),
                style: TextStyle(color: colors.textSecondary),
              ),
            )
          : Form(
              key: _formKey,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.only(top: 8, bottom: 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: _buildErrorBanner(_errorMessage!),
                      ),

                    // ── Location section ─────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildSection(
                        title: l10n.t('farmLocation'),
                        child: Column(
                          children: [
                            InkWell(
                              onTap: _openLocationPicker,
                              child: InputDecorator(
                                decoration: InputDecoration(
                                  labelText: l10n.t('farmMapLocation'),
                                  hintText: l10n.t('farmTapToPickMap'),
                                  suffixIcon: const Icon(Icons.map_outlined),
                                ),
                                child: Text(
                                  _locationSummary,
                                  style: TextStyle(
                                    color:
                                        (_latitude != null &&
                                            _longitude != null)
                                        ? colors.textPrimary
                                        : colors.textTertiary,
                                  ),
                                ),
                              ),
                            ),

                            if (_latitude != null && _longitude != null) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.fillSubtle,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.gps_fixed_outlined,
                                      size: 14,
                                      color: colors.textSecondary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${_latitude!.toStringAsFixed(6)}, '
                                      '${_longitude!.toStringAsFixed(6)}',
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 13),

                            TextFormField(
                              controller: _stateController,
                              enabled: !_isSubmitting,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              maxLength: 100,
                              onChanged: (_) =>
                                  setState(() => _stateEdited = true),
                              decoration: InputDecoration(
                                labelText: '${l10n.t('farmStateLabel')} *',
                                hintText: l10n.t('farmStateHint'),
                                counterText: '',
                              ),
                              validator: (value) => _requiredField(
                                value,
                                label: l10n.t('farmStateLabel'),
                              ),
                            ),

                            const SizedBox(height: 13),

                            TextFormField(
                              controller: _districtController,
                              enabled: !_isSubmitting,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              maxLength: 100,
                              onChanged: (_) =>
                                  setState(() => _districtEdited = true),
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
                              controller: _mandalController,
                              enabled: !_isSubmitting,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              maxLength: 100,
                              onChanged: (_) =>
                                  setState(() => _mandalEdited = true),
                              decoration: InputDecoration(
                                labelText: '${l10n.t('farmMandalLabel')} *',
                                hintText: l10n.t('farmMandalHint'),
                                counterText: '',
                              ),
                              validator: (value) => _requiredField(
                                value,
                                label: l10n.t('farmMandalLabel'),
                              ),
                            ),

                            const SizedBox(height: 13),

                            TextFormField(
                              controller: _villageController,
                              enabled: !_isSubmitting,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              maxLength: 100,
                              onChanged: (_) =>
                                  setState(() => _villageEdited = true),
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
                              controller: _pinCodeController,
                              enabled: !_isSubmitting,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.next,
                              maxLength: 6,
                              onChanged: (_) =>
                                  setState(() => _pinCodeEdited = true),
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
                    ),

                    const SizedBox(height: 16),

                    // ── Farm details section ─────────────────────────────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildSection(
                        title: l10n.t('farmDetails'),
                        child: TextFormField(
                          key: const Key('edit_farm_name_field'),
                          controller: _farmNameController,
                          enabled: !_isSubmitting,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          maxLength: 100,
                          onChanged: (_) =>
                              setState(() => _farmNameEdited = true),
                          decoration: InputDecoration(
                            labelText: '${l10n.t('farmNameLabel')} *',
                            hintText: l10n.t('farmNameHint'),
                            counterText: '',
                          ),
                          validator: (value) => _requiredField(
                            value,
                            label: l10n.t('farmNameLabel'),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ── Land details section ─────────────────────────────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildSection(
                        title: l10n.t('farmLandDetails'),
                        child: Column(
                          children: [
                            TextFormField(
                              key: const Key('edit_farm_land_area_field'),
                              controller: _landAreaController,
                              enabled: !_isSubmitting,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              textInputAction: TextInputAction.next,
                              onChanged: (_) =>
                                  setState(() => _landAreaEdited = true),
                              decoration: InputDecoration(
                                labelText: '${l10n.t('farmLandAreaLabel')} *',
                                hintText: l10n.t('farmLandAreaHint'),
                              ),
                              validator: _validateLandArea,
                            ),

                            const SizedBox(height: 13),

                            FarmMateSelectField<String>(
                              fieldKey: const Key('edit_farm_land_unit_field'),
                              value: _landUnit,
                              label: l10n.t('farmLandUnit'),
                              leadingIcon: Icons.square_foot_rounded,
                              options: _optionsWithCurrent(
                                const ['Acres', 'Hectares'],
                                _landUnit,
                                label: _landUnitLabel,
                              ),
                              onChanged: _isSubmitting
                                  ? null
                                  : (value) {
                                      if (value == null) return;
                                      setState(() {
                                        _landUnit = value;
                                        _landUnitEdited = true;
                                      });
                                    },
                            ),

                            const SizedBox(height: 13),

                            TextFormField(
                              key: const Key('edit_farm_soil_type_field'),
                              controller: _soilTypeController,
                              enabled: !_isSubmitting,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              maxLength: 50,
                              onChanged: (_) =>
                                  setState(() => _soilTypeEdited = true),
                              decoration: InputDecoration(
                                labelText: l10n.t('farmSoilTypeLabel'),
                                hintText: l10n.t('farmSoilTypeHint'),
                                counterText: '',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // ── Water details section ────────────────────────────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildSection(
                        title: l10n.t('farmWaterDetails'),
                        subtitle: l10n.t('farmOptional'),
                        child: Column(
                          children: [
                            FarmMateSelectField<String>(
                              fieldKey: const Key(
                                'edit_farm_water_source_field',
                              ),
                              value: _waterSource,
                              label: l10n.t('farmWaterSource'),
                              optionalField: true,
                              hint: l10n.t('farmSelectWaterSource'),
                              leadingIcon: Icons.water_drop_outlined,
                              options: _optionsWithCurrent(
                                const [
                                  'Borewell',
                                  'Canal',
                                  'River',
                                  'Tank',
                                  'Rain-fed',
                                ],
                                _waterSource,
                                label: _waterSourceLabel,
                              ),
                              onChanged: _isSubmitting
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _waterSource = value;
                                        _waterSourceEdited = true;
                                      });
                                    },
                            ),

                            const SizedBox(height: 13),

                            FarmMateSelectField<String>(
                              fieldKey: const Key(
                                'edit_farm_water_availability_field',
                              ),
                              value: _waterAvailability,
                              label: l10n.t('farmWaterAvailability'),
                              optionalField: true,
                              hint: l10n.t('farmSelectAvailability'),
                              leadingIcon: Icons.water_outlined,
                              options: _optionsWithCurrent(
                                const ['LOW', 'MEDIUM', 'HIGH', 'RAIN_FED'],
                                _waterAvailability,
                                label: _waterAvailabilityLabel,
                              ),
                              onChanged: _isSubmitting
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _waterAvailability = value;
                                        _waterAvailabilityEdited = true;
                                      });
                                    },
                            ),

                            const SizedBox(height: 13),

                            FarmMateSelectField<String>(
                              fieldKey: const Key(
                                'edit_farm_irrigation_method_field',
                              ),
                              value: _irrigationMethod,
                              label: l10n.t('farmIrrigationMethod'),
                              optionalField: true,
                              hint: l10n.t('farmSelectMethod'),
                              leadingIcon: Icons.water_rounded,
                              options: _optionsWithCurrent(
                                const [
                                  'Drip',
                                  'Sprinkler',
                                  'Flood',
                                  'Manual',
                                  'Rain-fed',
                                ],
                                _irrigationMethod,
                                label: _irrigationMethodLabel,
                              ),
                              onChanged: _isSubmitting
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _irrigationMethod = value;
                                        _irrigationMethodEdited = true;
                                      });
                                    },
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // ── Save button ──────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          key: const Key('edit_farm_save_button'),
                          onPressed: _isSubmitting ? null : _submit,
                          child: _isSubmitting
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(l10n.t('farmSaving')),
                                  ],
                                )
                              : Text(l10n.t('farmSaveChanges')),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),
                  ],
                ),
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
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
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
}
