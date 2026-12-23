import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../../farm/presentation/screens/add_farm_screen.dart';
import '../../providers/crop_provider.dart';
import '../../providers/crop_recommendation_provider.dart';
import '../crop_form_utils.dart';
import 'analyzing_farm_screen.dart';

/// Screen 02 - Add Crop (farm selection + planned sowing date).
///
/// Choosing a farm does NOT start an AI request. The user taps
/// "Get AI Recommendations", which opens [AnalyzingFarmScreen] and starts the
/// existing recommendation request exactly once there.
class AddCropScreen extends StatefulWidget {
  const AddCropScreen({super.key});

  @override
  State<AddCropScreen> createState() => _AddCropScreenState();
}

class _AddCropScreenState extends State<AddCropScreen> {
  FarmModel? _selectedFarm;
  DateTime? _selectedSowingDate;
  bool _isNavigating = false;

  /// True once the user has explicitly picked a sowing date; a manually
  /// chosen date is never overwritten by the farm-local default.
  bool _dateManuallyPicked = false;

  @override
  void initState() {
    super.initState();
    _selectedSowingDate = _today();
  }

  bool get _canGetRecommendations {
    return _selectedFarm != null &&
        _isValidSowingDate(_selectedSowingDate) &&
        !_isNavigating;
  }

  void _selectFarm(FarmModel farm) {
    if (_isNavigating || _selectedFarm?.id == farm.id) {
      return;
    }

    // Deliberately no AI request here: recommendations start on
    // "Get AI Recommendations" and only run from the analyzing screen.
    setState(() {
      _selectedFarm = farm;
      // Default the sowing date to farm-local today unless the user has
      // already picked one explicitly.
      if (!_dateManuallyPicked) {
        _selectedSowingDate = farm.timezone?.isNotEmpty ?? false
            ? (farmLocalToday(farm.timezone)?.toDateTime() ??
                  _selectedSowingDate)
            : _today();
      }
    });
  }

  Future<void> _pickSowingDate() async {
    final initialDate = _selectedSowingDate ?? _today();
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: context.l10n.t('selectSowingDate'),
    );

    if (picked == null || !mounted) {
      return;
    }

    setState(() {
      _selectedSowingDate = _dateOnly(picked);
      _dateManuallyPicked = true;
    });
  }

  Future<void> _continueToAnalyzing() async {
    if (!_canGetRecommendations) {
      return;
    }

    final farm = _selectedFarm;
    final sowingDate = _selectedSowingDate;

    if (farm == null || sowingDate == null) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _isNavigating = true;
    });

    // The recommendation provider is owned by the MultiProvider that opens
    // this screen (see CropsTab._openCreateCrop). Both providers are handed
    // to the analyzing screen explicitly because pushed routes are siblings
    // of this screen's provider scope on the navigator.
    final recommendationProvider = context.read<CropRecommendationProvider>();
    final cropProvider = context.read<CropProvider>();

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AnalyzingFarmScreen(
          farm: farm,
          sowingDate: sowingDate,
          provider: recommendationProvider,
          cropProvider: cropProvider,
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _isNavigating = false;
    });

    // The analyzing/results flow pops `true` only when a crop season was
    // actually saved - refresh the crops dashboard then.
    if (result == true) {
      Navigator.of(context).pop(true);
    }
  }

  void _openAddFarm() {
    if (_isNavigating) {
      return;
    }

    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AddFarmScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cropProvider = context.watch<CropProvider>();

    return PopScope(
      canPop: !_isNavigating,
      child: Scaffold(
        backgroundColor: colors.systemBackground,
        appBar: AppBar(
          backgroundColor: colors.systemBackground,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            key: const Key('add_crop_back_button'),
            onPressed: _isNavigating
                ? null
                : () => Navigator.of(context).pop(false),
            icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.t('addCropTitle'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                context.l10n.t('addCropSubtitle'),
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          centerTitle: false,
        ),
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            key: const Key('add_crop_scroll'),
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              FarmMateMetrics.screenMargin,
              8,
              FarmMateMetrics.screenMargin,
              24,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FarmSelectionSection(
                      farms: cropProvider.farms,
                      selectedFarm: _selectedFarm,
                      isLoadingFarms: cropProvider.isInitialLoading,
                      loadError: cropProvider.errorMessage,
                      enabled: !_isNavigating,
                      onSelect: _selectFarm,
                      onAddFarm: _openAddFarm,
                      onRetryFarms: cropProvider.retry,
                    ),
                    const SizedBox(height: 16),
                    _SowingDateSection(
                      sowingDate: _selectedSowingDate,
                      enabled: !_isNavigating,
                      onPickSowingDate: _pickSowingDate,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _GetRecommendationsBar(
          enabled: _canGetRecommendations,
          isLoading: _isNavigating,
          onTap: _continueToAnalyzing,
        ),
      ),
    );
  }
}

/// "Select a farm" - grouped container with full-width farm cards, the
/// complete selected-farm address, and a compact no-farm state.
class _FarmSelectionSection extends StatelessWidget {
  const _FarmSelectionSection({
    required this.farms,
    required this.selectedFarm,
    required this.isLoadingFarms,
    required this.loadError,
    required this.enabled,
    required this.onSelect,
    required this.onAddFarm,
    required this.onRetryFarms,
  });

  final List<FarmModel> farms;
  final FarmModel? selectedFarm;
  final bool isLoadingFarms;
  final String? loadError;
  final bool enabled;
  final ValueChanged<FarmModel> onSelect;
  final VoidCallback onAddFarm;
  final VoidCallback onRetryFarms;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final farm = selectedFarm;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.t('addCropSelectFarm'),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (farms.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.fillSubtle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    farms.length == 1
                        ? l10n.t('addCropOneFarm')
                        : l10n.t('addCropFarmCount', {'count': farms.length}),
                    style: TextStyle(
                      color: colors.primaryAction,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (isLoadingFarms)
            const _FarmsLoading()
          else if (loadError != null &&
              loadError!.trim().isNotEmpty &&
              farms.isEmpty)
            _FarmsError(message: loadError!, onRetry: onRetryFarms)
          else if (farms.isEmpty)
            _NoFarmsState(onAddFarm: onAddFarm)
          else ...[
            for (var index = 0; index < farms.length; index++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: index == farms.length - 1 ? 0 : 10,
                ),
                child: _FarmCard(
                  farm: farms[index],
                  selected: farm?.id == farms[index].id,
                  enabled: enabled,
                  onTap: () => onSelect(farms[index]),
                ),
              ),
          ],
          if (farm != null) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: colors.separator),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.location_on_rounded,
                    color: colors.primaryAction,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _fullAddress(context, farm),
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _fullAddress(BuildContext context, FarmModel farm) {
    final label = farm.locationLabel.trim();
    final pin = farm.pinCode?.trim() ?? '';

    if (label.isEmpty) {
      return pin.isEmpty
          ? context.l10n.t('addCropAddressUnavailable')
          : context.l10n.t('addCropPinCode', {'pin': pin});
    }

    return pin.isEmpty
        ? label
        : '$label, ${context.l10n.t('addCropPinCode', {'pin': pin})}';
  }
}

String _shortLocation(FarmModel farm) {
  final parts = <String>[
    if (farm.village.trim().isNotEmpty) farm.village.trim(),
    if (farm.mandal.trim().isNotEmpty) farm.mandal.trim(),
  ];

  return parts.isEmpty ? farm.district.trim() : parts.join(' · ');
}

class _FarmCard extends StatelessWidget {
  const _FarmCard({
    required this.farm,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final FarmModel farm;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final background = selected
        ? colors.primaryAction.withValues(alpha: 0.10)
        : colors.surfaceSecondary;

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: Key('farm_card_${farm.id}'),
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? colors.primaryAction : colors.separator,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              // Circular farm photo slot. No farm photo asset exists yet, so
              // this renders a branded monogram placeholder until real field
              // photos are bundled.
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primaryAction.withValues(alpha: 0.12),
                ),
                child: Center(
                  child: Text(
                    _initials(farm.farmName),
                    style: TextStyle(
                      color: colors.primaryAction,
                      fontSize: 17,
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
                      farm.farmName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _shortLocation(farm),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _MetaPill(
                          icon: Icons.landscape_outlined,
                          label: _areaLabel(farm),
                        ),
                        if (farm.soilType != null &&
                            farm.soilType!.trim().isNotEmpty)
                          _MetaPill(
                            icon: Icons.layers_outlined,
                            label: farm.soilType!.trim(),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Selection indicator.
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? colors.primaryAction : Colors.transparent,
                  border: Border.all(
                    color: selected
                        ? colors.primaryAction
                        : colors.textTertiary,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        color: colors.onAccent,
                        size: 15,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();

    if (parts.isEmpty) {
      return 'F';
    }

    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }

    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  static String _areaLabel(FarmModel farm) {
    final unit = farm.landUnit.trim();
    final area = farm.landArea;

    String text;
    if (area == area.roundToDouble()) {
      text = area.toInt().toString();
    } else {
      text = area.toString();
    }

    return '$text $unit';
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.separator),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.primaryAction, size: 15),
          const SizedBox(width: 5),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FarmsLoading extends StatelessWidget {
  const _FarmsLoading();

  @override
  Widget build(BuildContext context) {
    return const IOSLoadingList(
      key: Key('add_crop_farms_loading'),
      count: 2,
      height: 96,
    );
  }
}

class _FarmsError extends StatelessWidget {
  const _FarmsError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('add_crop_farms_error'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.warning.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: colors.warning,
                size: 21,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('add_crop_farms_retry_button'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(context.l10n.t('retry')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact no-farm state: prompt to add a farm.
class _NoFarmsState extends StatelessWidget {
  const _NoFarmsState({required this.onAddFarm});

  final VoidCallback onAddFarm;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      key: const Key('add_crop_no_farms'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(
            Icons.add_home_work_outlined,
            color: colors.primaryAction,
            size: 30,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.t('addCropAddFarmFirst'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            l10n.t('addCropAddFarmFirstHint'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              key: const Key('add_crop_add_farm_button'),
              onPressed: onAddFarm,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(l10n.t('addCropAddFarm')),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Planned sowing date" - separate grouped container.
class _SowingDateSection extends StatelessWidget {
  const _SowingDateSection({
    required this.sowingDate,
    required this.enabled,
    required this.onPickSowingDate,
  });

  final DateTime? sowingDate;
  final bool enabled;
  final Future<void> Function() onPickSowingDate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final date = sowingDate;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.t('addCropPlannedSowingTitle'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: colors.fillSubtle,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.event_rounded,
                  color: colors.primaryAction,
                  size: 19,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    date == null
                        ? l10n.t('addCropChoosePlannedSowingDate')
                        : formatDate(date),
                    style: TextStyle(
                      color: date == null
                          ? colors.textTertiary
                          : colors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('add_crop_sowing_date_button'),
                  onPressed: enabled ? onPickSowingDate : null,
                  child: Text(
                    date == null
                        ? l10n.t('addCropChooseDate')
                        : l10n.t('addCropChange'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: colors.textSecondary,
                size: 18,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.t('addCropSowingDateHint'),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Full-width primary "Get AI Recommendations" action bar.
class _GetRecommendationsBar extends StatelessWidget {
  const _GetRecommendationsBar({
    required this.enabled,
    required this.isLoading,
    required this.onTap,
  });

  final bool enabled;
  final bool isLoading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.separator)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              key: const Key('add_crop_get_recommendations_button'),
              onPressed: enabled ? onTap : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primaryAction,
                foregroundColor: colors.onAccent,
                disabledBackgroundColor: colors.primaryAction.withValues(
                  alpha: 0.4,
                ),
                disabledForegroundColor: colors.onAccent.withValues(
                  alpha: 0.85,
                ),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 19),
              label: Text(
                isLoading
                    ? context.l10n.t('addCropStartingAnalysis')
                    : context.l10n.t('addCropGetAiRecommendations'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

DateTime _today() {
  return _dateOnly(DateTime.now());
}

DateTime _dateOnly(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}

bool _isValidSowingDate(DateTime? date) {
  return date != null && date.year >= 2000 && date.year <= 2100;
}
