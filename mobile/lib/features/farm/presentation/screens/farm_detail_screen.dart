import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../crops/data/crop_repository.dart';
import '../../../crops/data/models/crop_plan_models.dart';
import '../../../crops/data/models/crop_season_model.dart';
import '../../../crops/presentation/screens/crop_detail_screen.dart';
import '../../../crops/providers/crop_provider.dart';
import '../../../dashboard/providers/dashboard_provider.dart';
import '../../../weather/data/models/weather_model.dart';
import '../../../weather/data/models/weather_repository.dart';
import '../../../weather/providers/weather_provider.dart';
import '../../data/models/farm_model.dart';
import '../../providers/farm_provider.dart';
import '../widgets/farm_delete_flow.dart';

class FarmDetailScreen extends StatefulWidget {
  const FarmDetailScreen({
    super.key,
    required this.farmId,
    this.cropRepository,
    this.weatherRepository,
  });

  final String farmId;
  final CropRepository? cropRepository;
  final WeatherRepository? weatherRepository;

  @override
  State<FarmDetailScreen> createState() => _FarmDetailScreenState();
}

class _FarmDetailScreenState extends State<FarmDetailScreen> {
  late final CropRepository _cropRepository;
  late final WeatherRepository _weatherRepository;

  List<CropActivityModel>? _activities;
  String? _activitiesError;

  CurrentWeatherModel? _weather;
  bool _weatherLoading = true;
  String? _weatherError;

  bool _deleting = false;
  String? _loadedFarmId;

  @override
  void initState() {
    super.initState();
    _cropRepository = widget.cropRepository ?? CropRepository();
    _weatherRepository = widget.weatherRepository ?? WeatherRepository();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadFarmData();
    });
  }

  Future<void> _loadFarmData() async {
    final farm = _findFarm();
    if (farm == null) return;

    _loadedFarmId = farm.id;

    _loadActivities(farm);
    _loadWeather(farm);
  }

  Future<void> _setPrimary(FarmModel farm) async {
    final provider = context.read<FarmProvider>();

    try {
      await provider.setPrimary(farm.id);

      if (!mounted) return;

      await provider.refreshFarms();

      if (!mounted) return;

      context.read<DashboardProvider>().refreshDashboard();

      try {
        context.read<WeatherProvider>().reloadForFarmSwitch();
      } catch (_) {
        // Weather is optional on this screen.
      }

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.t('farmPrimaryNow', {'name': farm.farmName}),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_cleanError(error)),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  FarmModel? _findFarm() {
    try {
      return context.read<FarmProvider>().farms.firstWhere(
        (f) => f.id == widget.farmId,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadActivities(FarmModel farm) async {
    // Fetch activities for every crop season of this farm in parallel.
    final cropProvider = context.read<CropProvider>();
    final crops = <CropSeasonModel>[];

    for (final group in cropProvider.groups) {
      if (group.farm.id == farm.id) {
        crops.addAll(group.crops);
      }
    }

    if (crops.isEmpty) {
      setState(() => _activities = const []);
      return;
    }

    try {
      final results = await Future.wait(
        crops.map((crop) => _cropRepository.getCropActivities(crop.id)),
      );

      if (!mounted) return;

      final activities = results.expand((list) => list).toList();
      activities.sort((a, b) => a.scheduledDate.compareTo(b.scheduledDate));

      setState(() {
        _activities = activities;
        _activitiesError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _activitiesError = _cleanError(error));
    }
  }

  Future<void> _loadWeather(FarmModel farm) async {
    final lat = farm.latitude;
    final lon = farm.longitude;

    if (lat == null || lon == null) {
      setState(() {
        _weatherLoading = false;
        _weatherError = context.l10n.t('farmNoLocationSaved');
      });
      return;
    }

    try {
      final weather = await _weatherRepository.getCurrentWeather(
        latitude: lat,
        longitude: lon,
        location: farm.locationLabel,
      );

      if (!mounted) return;

      setState(() {
        _weather = weather;
        _weatherLoading = false;
        _weatherError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _weatherLoading = false;
        _weatherError = _cleanError(error);
      });
    }
  }

  Future<void> _openCropDetails(FarmModel farm, CropSeasonModel crop) async {
    final provider = context.read<CropProvider>();

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          value: provider,
          child: CropDetailScreen(farm: farm, crop: crop),
        ),
      ),
    );

    if (!mounted) return;

    await provider.refreshCrops();

    if (mounted) {
      _loadActivities(farm);
    }
  }

  Future<void> _openEdit() async {
    final updated = await context.push<bool>('/farm/${widget.farmId}/edit');
    if (updated == true && mounted) {
      final provider = context.read<FarmProvider>();
      await provider.refreshFarms();
      if (mounted) {
        context.read<DashboardProvider>().refreshDashboard();
      }
    }
  }

  Future<void> _deleteFarm(FarmModel farm) async {
    if (_deleting) return;

    setState(() => _deleting = true);
    try {
      await confirmDeleteFarm(context, farm);
      if (!mounted) return;

      // If the farm is gone, leave the screen.
      if (_findFarm() == null) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _deleting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Consumer<FarmProvider>(
      builder: (context, provider, child) {
        final farm = _lookupFarm(provider);

        if (farm != null && _loadedFarmId != farm.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _loadFarmData();
            }
          });
        }

        if (farm == null && provider.isLoading) {
          return IOSPage(
            title: l10n.t('farmDetailsTitle'),
            child: const Center(child: CircularProgressIndicator()),
          );
        }

        if (farm == null) {
          return IOSPage(
            title: l10n.t('farmDetailsTitle'),
            child: Center(child: Text(l10n.t('farmNotFound'))),
          );
        }

        return IOSPage(
          title: farm.farmName,
          actions: [
            IconButton(
              key: const Key('farm_detail_edit_button'),
              icon: Icon(
                Icons.edit_rounded,
                color: context.colors.primaryAction,
              ),
              onPressed: _openEdit,
            ),
            IconButton(
              key: const Key('farm_detail_delete_button'),
              icon: Icon(
                Icons.delete_outline_rounded,
                color: context.colors.critical,
              ),
              onPressed: _deleting ? null : () => _deleteFarm(farm),
            ),
          ],
          child: Consumer<CropProvider>(
            builder: (context, cropProvider, child) {
              final group = _lookupCropGroup(cropProvider, farm.id);
              final crops = group?.crops ?? const <CropSeasonModel>[];

              return RefreshIndicator(
                onRefresh: () async {
                  _loadFarmData();
                  await Future.wait<void>([
                    provider.refreshFarms(),
                    cropProvider.refreshCrops(),
                  ]);
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  children: [
                    _HeaderCard(farm: farm),
                    const SizedBox(height: 16),
                    _FarmDetailsCard(farm: farm),
                    if (!farm.isPrimary) ...[
                      const SizedBox(height: 12),
                      IOSSecondaryButton(
                        key: const Key('farm_detail_set_primary_button'),
                        label: provider.isSettingPrimary
                            ? l10n.t('farmSettingPrimary')
                            : l10n.t('farmSetPrimaryFarm'),
                        icon: Icons.star_outline_rounded,
                        onPressed: provider.isSettingPrimary
                            ? null
                            : () => _setPrimary(farm),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _WeatherSection(
                      loading: _weatherLoading,
                      weather: _weather,
                      error: _weatherError,
                    ),
                    const SizedBox(height: 16),
                    _CropsSection(
                      crops: crops,
                      onCropTap: (crop) => _openCropDetails(farm, crop),
                    ),
                    const SizedBox(height: 16),
                    _TasksSection(
                      activities: _activities,
                      loading: _activities == null && _activitiesError == null,
                      error: _activitiesError,
                    ),
                    const SizedBox(height: 24),
                    _DangerZone(
                      onEdit: _openEdit,
                      onDelete: () => _deleteFarm(farm),
                      deleting: _deleting,
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  FarmModel? _lookupFarm(FarmProvider provider) {
    try {
      return provider.farms.firstWhere((f) => f.id == widget.farmId);
    } catch (_) {
      return null;
    }
  }

  CropFarmGroup? _lookupCropGroup(CropProvider provider, String farmId) {
    for (final group in provider.groups) {
      if (group.farm.id == farmId) return group;
    }
    return null;
  }

  String _cleanError(Object error) {
    var message = error.toString().trim();
    while (message.startsWith('Exception: ')) {
      message = message.substring('Exception: '.length).trim();
    }
    return message.isEmpty ? context.l10n.t('farmLoadDataError') : message;
  }
}

/// ── Header: identity card with thumbnail, name, badge, address ────────────
class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.farm});

  final FarmModel farm;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.all(20),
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
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.primaryAction.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.agriculture_rounded,
                  size: 30,
                  color: colors.primaryAction,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      farm.farmName,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      farm.locationLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              if (farm.isPrimary)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primaryAction.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    l10n.t('farmPrimary'),
                    style: TextStyle(
                      color: colors.primaryAction,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
            ],
          ),
          if (farm.pinCode != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(
                  Icons.local_post_office_outlined,
                  size: 16,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.t('farmPinCode', {'pin': farm.pinCode}),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.gps_fixed_outlined,
                size: 16,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  farm.latitude != null && farm.longitude != null
                      ? '${farm.latitude!.toStringAsFixed(5)}, ${farm.longitude!.toStringAsFixed(5)}'
                      : l10n.t('farmCoordinatesNotSet'),
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// ── Details card: area/soil/water/irrigation ──────────────────────────────
class _FarmDetailsCard extends StatelessWidget {
  const _FarmDetailsCard({required this.farm});

  final FarmModel farm;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return IOSCard(
      title: l10n.t('farmDetails'),
      child: Column(
        children: [
          _DetailIconRow(
            icon: Icons.straighten_rounded,
            label: l10n.t('farmLandArea'),
            value: '${_formatNumber(farm.landArea)} ${farm.landUnit}',
          ),
          if (farm.soilType != null) ...[
            const SizedBox(height: 12),
            _DetailIconRow(
              icon: Icons.grass_rounded,
              label: l10n.t('farmSoilType'),
              value: farm.soilType!,
            ),
          ],
          if (farm.waterSource != null) ...[
            const SizedBox(height: 12),
            _DetailIconRow(
              icon: Icons.water_drop_outlined,
              label: l10n.t('farmWaterSource'),
              value: farm.waterSource!,
            ),
          ],
          if (farm.waterAvailability != null) ...[
            const SizedBox(height: 12),
            _DetailIconRow(
              icon: Icons.water_rounded,
              label: l10n.t('farmWaterAvailability'),
              value: _availabilityLabel(context, farm.waterAvailability!),
            ),
          ],
          if (farm.irrigationMethod != null) ...[
            const SizedBox(height: 12),
            _DetailIconRow(
              icon: Icons.eco_outlined,
              label: l10n.t('farmIrrigationMethod'),
              value: farm.irrigationMethod!,
            ),
          ],
        ],
      ),
    );
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  }
}

class _DetailIconRow extends StatelessWidget {
  const _DetailIconRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: colors.primaryAction.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: colors.primaryAction),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// ── Weather section ───────────────────────────────────────────────────────
class _WeatherSection extends StatelessWidget {
  const _WeatherSection({
    required this.loading,
    required this.weather,
    required this.error,
  });

  final bool loading;
  final CurrentWeatherModel? weather;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return IOSCard(
      title: context.l10n.t('farmWeather'),
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    if (loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 12),
            Text(
              l10n.t('farmLoadingWeather'),
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ],
        ),
      );
    }

    final weather = this.weather;

    if (weather == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          error ?? l10n.t('farmWeatherUnavailable'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }

    final accent = _conditionColor(colors);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _weatherIcon(weather.weatherCondition),
              size: 28,
              color: accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  weather.weatherCondition,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  weather.location,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          if (weather.hasTemperature)
            Text(
              '${weather.temperature.round()}°',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 30,
                fontWeight: FontWeight.w800,
              ),
            ),
        ],
      ),
    );
  }

  Color _conditionColor(FarmMateColors colors) {
    final condition = weather?.weatherCondition.toLowerCase() ?? '';

    if (condition.contains('thunder') || condition.contains('storm')) {
      return colors.orange;
    }
    if (condition.contains('rain') || condition.contains('drizzle')) {
      return colors.blue;
    }
    if (condition.contains('fog') ||
        condition.contains('mist') ||
        condition.contains('haze') ||
        condition.contains('cloud') ||
        condition.contains('overcast')) {
      return colors.textSecondary;
    }
    if (condition.contains('clear') || condition.contains('sun')) {
      return colors.orange;
    }
    return colors.primaryAction;
  }

  IconData _weatherIcon(String condition) {
    final c = condition.toLowerCase();
    if (c.contains('thunder') || c.contains('storm')) {
      return Icons.thunderstorm_outlined;
    }
    if (c.contains('rain') || c.contains('drizzle')) {
      return Icons.water_drop_outlined;
    }
    if (c.contains('fog') || c.contains('mist') || c.contains('haze')) {
      return Icons.foggy;
    }
    if (c.contains('cloud') || c.contains('overcast')) {
      return Icons.cloud_outlined;
    }
    if (c.contains('clear') || c.contains('sun')) {
      return Icons.wb_sunny_outlined;
    }
    return Icons.cloud_queue_outlined;
  }
}

/// ── Crops section ────────────────────────────────────────────────────────
class _CropsSection extends StatelessWidget {
  const _CropsSection({required this.crops, this.onCropTap});

  final List<CropSeasonModel> crops;
  final ValueChanged<CropSeasonModel>? onCropTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final active = crops
        .where((c) => c.status == CropSeasonStatus.active)
        .toList();
    final completed = crops
        .where((c) => c.status == CropSeasonStatus.harvested)
        .toList();

    return IOSCard(
      title: l10n.t('farmCrops'),
      child: crops.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.t('farmNoCrops'),
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CropGroupLabel(
                  l10n.t('farmActive'),
                  active,
                  Icons.eco_rounded,
                ),
                if (active.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final crop in active)
                    _CropTile(
                      crop: crop,
                      onTap: onCropTap == null ? null : () => onCropTap!(crop),
                    ),
                ],
                const SizedBox(height: 14),
                _CropGroupLabel(
                  l10n.t('completed'),
                  completed,
                  Icons.check_circle_outline_rounded,
                ),
                if (completed.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final crop in completed)
                    _CropTile(
                      crop: crop,
                      onTap: onCropTap == null ? null : () => onCropTap!(crop),
                    ),
                ],
              ],
            ),
    );
  }
}

class _CropGroupLabel extends StatelessWidget {
  const _CropGroupLabel(this.label, this.crops, this.icon);

  final String label;
  final List<CropSeasonModel> crops;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      children: [
        Icon(icon, size: 17, color: colors.primaryAction),
        const SizedBox(width: 7),
        Text(
          '$label (${crops.length})',
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _CropTile extends StatelessWidget {
  const _CropTile({required this.crop, this.onTap});

  final CropSeasonModel crop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        crop.cropName,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${crop.season.label} ${crop.year} · ${crop.landArea} ${crop.landUnit}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusChip(status: crop.status),
                if (onTap != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: colors.textTertiary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final CropSeasonStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    final (color, label) = switch (status) {
      CropSeasonStatus.active => (colors.green, l10n.t('farmActive')),
      CropSeasonStatus.harvested => (colors.primaryAction, l10n.t('completed')),
      CropSeasonStatus.planned => (colors.warning, l10n.t('farmPlanned')),
      CropSeasonStatus.cancelled => (
        colors.textSecondary,
        l10n.t('farmCancelled'),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// ── Tasks section ────────────────────────────────────────────────────────
class _TasksSection extends StatelessWidget {
  const _TasksSection({
    required this.activities,
    required this.loading,
    required this.error,
  });

  final List<CropActivityModel>? activities;
  final bool loading;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return IOSCard(
      title: context.l10n.t('tasks'),
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    if (loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 12),
            Text(
              l10n.t('farmLoadingTasks'),
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
          ],
        ),
      );
    }

    final error = this.error;

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          error,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }

    final activities = this.activities ?? const <CropActivityModel>[];

    if (activities.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          l10n.t('farmNoTasks'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }

    final pending = activities
        .where(
          (a) =>
              a.status == CropActivityStatus.pending ||
              a.status == CropActivityStatus.inProgress,
        )
        .toList();
    final completed = activities
        .where((a) => a.status == CropActivityStatus.completed)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.t('farmPendingCount', {'count': pending.length}),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (pending.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final activity in pending) _ActivityTile(activity: activity),
        ],
        const SizedBox(height: 14),
        Text(
          l10n.t('farmCompletedCount', {'count': completed.length}),
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (completed.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final activity in completed) _ActivityTile(activity: activity),
        ],
      ],
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.activity});

  final CropActivityModel activity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isCompleted = activity.status == CropActivityStatus.completed;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            isCompleted
                ? Icons.check_circle_rounded
                : activity.status == CropActivityStatus.inProgress
                ? Icons.play_circle_outline_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 20,
            color: isCompleted
                ? colors.green
                : activity.status == CropActivityStatus.inProgress
                ? colors.primaryAction
                : colors.textSecondary,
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
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  context.l10n.formatDate(activity.scheduledDate),
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// ── Danger zone: edit + delete actions ────────────────────────────────────
class _DangerZone extends StatelessWidget {
  const _DangerZone({
    required this.onEdit,
    required this.onDelete,
    required this.deleting,
  });

  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool deleting;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      children: [
        IOSSecondaryButton(
          key: const Key('farm_detail_edit_button_outlined'),
          label: l10n.t('farmEdit'),
          icon: Icons.edit_outlined,
          onPressed: onEdit,
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            key: const Key('farm_detail_delete_button_outlined'),
            onPressed: deleting ? null : onDelete,
            style: TextButton.styleFrom(foregroundColor: colors.critical),
            icon: deleting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.delete_outline_rounded),
            label: Text(
              deleting ? l10n.t('farmDeleting') : l10n.t('farmDelete'),
            ),
          ),
        ),
      ],
    );
  }
}

String _availabilityLabel(BuildContext context, String value) {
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
