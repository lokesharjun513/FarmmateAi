import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../core/utils/timezone_utils.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/ios/ios_layout.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../../../shared/widgets/selection/farmmate_select.dart';
import '../../../../widgets/seedling_illustration.dart';
import '../../../farm/data/models/farm_model.dart';
import '../../data/models/crop_season_model.dart';
import '../../providers/crop_provider.dart';
import '../../providers/crop_recommendation_provider.dart';
import 'add_crop_screen.dart';
import 'crop_detail_screen.dart';

class CropsTab extends StatefulWidget {
  const CropsTab({super.key});

  static const double _horizontalPadding = 20;

  @override
  State<CropsTab> createState() => _CropsTabState();
}

enum _CropFilter { all, active, planning, history }

class _CropsTabState extends State<CropsTab> {
  _CropFilter _filter = _CropFilter.all;
  String? _farmFilter;

  bool _matchesFilter(CropSeasonModel crop, _CropFilter filter) {
    return switch (filter) {
      _CropFilter.all => true,
      _CropFilter.active => crop.status == CropSeasonStatus.active,
      _CropFilter.planning => crop.status == CropSeasonStatus.planned,
      _CropFilter.history =>
        crop.status == CropSeasonStatus.harvested ||
            crop.status == CropSeasonStatus.cancelled,
    };
  }

  bool _matches(CropSeasonModel crop) {
    if (!_matchesFilter(crop, _filter)) {
      return false;
    }

    if (_farmFilter != null && crop.farmId != _farmFilter) {
      return false;
    }

    return true;
  }

  Future<void> _openCreateCrop(BuildContext context) async {
    final provider = context.read<CropProvider>();

    if (provider.farms.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.t('addFarmBeforeCrop'))),
        );
      return;
    }

    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MultiProvider(
          providers: [
            ChangeNotifierProvider<CropProvider>.value(value: provider),
            ChangeNotifierProvider<CropRecommendationProvider>(
              create: (_) => CropRecommendationProvider(),
            ),
          ],
          child: const AddCropScreen(),
        ),
      ),
    );

    if (!context.mounted) {
      return;
    }

    await provider.refreshCrops();
  }

  Future<void> _openCropDetails(
    BuildContext context,
    FarmModel farm,
    CropSeasonModel crop,
  ) async {
    final provider = context.read<CropProvider>();

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<CropProvider>.value(
          value: provider,
          child: CropDetailScreen(farm: farm, crop: crop),
        ),
      ),
    );

    if (!context.mounted) {
      return;
    }

    await provider.refreshCrops();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CropProvider>();
    final colors = context.colors;

    if (provider.isInitialLoading) {
      return const _CropsLoadingView();
    }

    if (provider.hasError && !provider.hasLoaded) {
      return _CropsErrorView(provider: provider);
    }

    final isUnfiltered = _filter == _CropFilter.all && _farmFilter == null;

    final filteredGroups = isUnfiltered
        ? provider.groups
        : [
            for (final group in provider.groups)
              CropFarmGroup(
                farm: group.farm,
                crops: group.crops.where(_matches).toList(growable: false),
              ),
          ].where((group) => group.crops.isNotEmpty).toList(growable: false);
    final rows = [
      for (final group in filteredGroups)
        for (var i = -1; i < group.crops.length; i++) (group, i),
    ];
    final crops = provider.crops;

    return RefreshIndicator(
      color: colors.primaryAction,
      onRefresh: provider.refreshCrops,
      child: CustomScrollView(
        key: const Key('crops_scroll'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              CropsTab._horizontalPadding,
              20,
              CropsTab._horizontalPadding,
              DashboardMetrics.dashboardBottomClearance(
                safeAreaBottom: MediaQuery.paddingOf(context).bottom,
                textScale: MediaQuery.textScalerOf(context).scale(1),
              ),
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverList(
                  delegate: SliverChildListDelegate([
                    _CropsHeader(
                      provider: provider,
                      onCreate: () => _openCreateCrop(context),
                    ),

                    if (provider.isShowingStaleData ||
                        provider.isUsingCachedData) ...[
                      const SizedBox(height: 16),
                      _StaleDataBanner(provider: provider),
                    ],

                    if (provider.isEmpty)
                      _CropsEmptyView(onCreate: () => _openCreateCrop(context))
                    else ...[
                      const SizedBox(height: 16),
                      _CropFilterBar(
                        filter: _filter,
                        onFilterChanged: (value) {
                          setState(() => _filter = value);
                        },
                        counts: {
                          for (final value in _CropFilter.values)
                            value: crops
                                .where((crop) => _matchesFilter(crop, value))
                                .length,
                        },
                        farms: provider.farms,
                        farmFilter: _farmFilter,
                        onFarmChanged: (value) {
                          setState(() => _farmFilter = value);
                        },
                      ),
                      const SizedBox(height: 20),
                      if (filteredGroups.isEmpty)
                        _CropsFilterEmptyView(
                          onClear: () {
                            setState(() {
                              _filter = _CropFilter.all;
                              _farmFilter = null;
                            });
                          },
                        ),
                    ],
                  ]),
                ),
                if (!provider.isEmpty)
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final (group, i) = rows[index];
                      if (i < 0) return _FarmCropHeader(group: group);
                      final crop = group.crops[i];
                      return ListEntrance(
                        index: index,
                        child: Padding(
                          padding: EdgeInsets.only(
                            bottom: i == group.crops.length - 1 ? 24 : 11,
                          ),
                          child: _CropSeasonCard(
                            crop: crop,
                            farm: group.farm,
                            onTap: () =>
                                _openCropDetails(context, group.farm, crop),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// FILTER BAR
// ============================================================

class _CropFilterBar extends StatelessWidget {
  const _CropFilterBar({
    required this.filter,
    required this.onFilterChanged,
    required this.counts,
    required this.farms,
    required this.farmFilter,
    required this.onFarmChanged,
  });

  final _CropFilter filter;
  final ValueChanged<_CropFilter> onFilterChanged;
  final Map<_CropFilter, int> counts;
  final List<FarmModel> farms;
  final String? farmFilter;
  final ValueChanged<String?> onFarmChanged;

  String _label(BuildContext context, _CropFilter value) {
    return switch (value) {
      _CropFilter.all => context.l10n.t('filterAll'),
      _CropFilter.active => context.l10n.t('filterActive'),
      _CropFilter.planning => context.l10n.t('filterPlanning'),
      _CropFilter.history => context.l10n.t('history'),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final value in _CropFilter.values)
              _FilterChip(
                key: Key('crop_filter_${value.name}'),
                label: _label(context, value),
                count: counts[value] ?? 0,
                selected: filter == value,
                onTap: () => onFilterChanged(value),
              ),
          ],
        ),
        if (farms.length > 1) ...[
          const SizedBox(height: 12),
          FarmMateSelectField<String>(
            fieldKey: const Key('crops_farm_filter'),
            value: farmFilter ?? '__all__',
            label: context.l10n.t('farmFilter'),
            leadingIcon: Icons.agriculture_outlined,
            options: [
              FarmMateSelectOption(
                value: '__all__',
                label: context.l10n.t('allFarms'),
              ),
              for (final farm in farms)
                FarmMateSelectOption(value: farm.id, label: farm.farmName),
            ],
            onChanged: (value) {
              onFarmChanged(value == null || value == '__all__' ? null : value);
            },
          ),
        ],
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      child: Material(
        color: selected ? colors.primaryAction : colors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? colors.primaryAction : colors.separator,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: selected ? colors.onAccent : colors.textSecondary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.onAccent.withValues(alpha: 0.18)
                        : colors.fillSubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$count',
                    maxLines: 1,
                    style: TextStyle(
                      color: selected ? colors.onAccent : colors.textTertiary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CropsFilterEmptyView extends StatelessWidget {
  const _CropsFilterEmptyView({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      key: const Key('crops_filter_empty'),
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(
            Icons.filter_alt_off_outlined,
            color: colors.textTertiary,
            size: 34,
          ),
          const SizedBox(height: 10),
          Text(
            context.l10n.t('noCropsMatchFilters'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.t('tryAnotherStatusOrFarm'),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 10),
          TextButton(
            key: const Key('crops_filter_clear'),
            onPressed: onClear,
            child: Text(context.l10n.t('clearFilters')),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// HEADER
// ============================================================

class _CropsHeader extends StatelessWidget {
  const _CropsHeader({required this.provider, required this.onCreate});

  final CropProvider provider;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                context.l10n.t('cropsTitle'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  height: 1.1,
                ),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              key: const Key('crops_create_button'),
              onPressed: onCreate,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(context.l10n.t('newCrop')),
              style: FilledButton.styleFrom(
                backgroundColor: colors.primaryAction,
                foregroundColor: colors.onAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 11,
                ),
                minimumSize: const Size(0, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                textStyle: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          context.l10n.t('cropsSubtitle'),
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 15,
            fontWeight: FontWeight.w500,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

// ============================================================
// EMPTY STATE
// ============================================================

class _CropsEmptyView extends StatelessWidget {
  const _CropsEmptyView({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      key: const Key('crops_empty_view'),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          const SizedBox(height: 48),
          const SeedlingIllustration(),
          const SizedBox(height: 28),
          Text(
            context.l10n.t('noCropSeasonsYet'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              height: 1.2,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              context.l10n.t('startFirstCropSeason'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: 28),
          IOSPrimaryButton(
            key: const Key('crops_empty_plan_button'),
            label: context.l10n.t('planACrop'),
            icon: Icons.auto_awesome_rounded,
            onPressed: onCreate,
          ),
        ],
      ),
    );
  }
}

// ============================================================
// FARM CROP SECTION
// ============================================================

class _FarmCropHeader extends StatelessWidget {
  const _FarmCropHeader({required this.group});

  final CropFarmGroup group;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final farm = group.farm;
    final location = farm.locationLabel;
    final cropCount = group.crops.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.fillSubtle,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                Icons.agriculture_rounded,
                color: colors.primaryAction,
                size: 23,
              ),
            ),
            const SizedBox(width: 11),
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
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (farm.isPrimary) ...[
                        const SizedBox(width: 7),
                        IOSBadge(
                          label: context.l10n.t('primaryBadge'),
                          color: colors.primaryAction,
                        ),
                      ],
                    ],
                  ),
                  if (location.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              cropCount == 1
                  ? context.l10n.t('cropCountOne')
                  : context.l10n.t('cropCountMany', {'count': cropCount}),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!group.hasCrops) ...[
          const _FarmCropsEmptyView(),
          const SizedBox(height: 24),
        ],
      ],
    );
  }
}

// ============================================================
// CROP SEASON CARD
// ============================================================

class _CropSeasonCard extends StatelessWidget {
  const _CropSeasonCard({
    required this.crop,
    required this.farm,
    required this.onTap,
  });

  final CropSeasonModel crop;
  final FarmModel farm;
  final VoidCallback onTap;

  ({int elapsed, int? total})? _seasonDays() {
    final today = farmLocalToday(farm.timezone);

    if (today == null) {
      return null;
    }

    final sowing = DateTime(
      crop.sowingDate.year,
      crop.sowingDate.month,
      crop.sowingDate.day,
    );

    final elapsed = today.toDateTime().difference(sowing).inDays;

    if (elapsed < 0) {
      return null;
    }

    final expected = crop.expectedHarvestDate;
    final total = expected?.difference(sowing).inDays;

    return (elapsed: elapsed, total: total != null && total > 0 ? total : null);
  }

  /// Honest elapsed-duration estimate from persisted dates. This is NOT a
  /// biological stage observation and is always labelled as estimated.
  String? _durationEstimate(BuildContext context) {
    if (crop.status != CropSeasonStatus.active) {
      return null;
    }

    final days = _seasonDays();

    if (days == null) {
      return null;
    }

    final total = days.total;

    if (total != null) {
      return context.l10n.t('dayOfTotal', {
        'day': days.elapsed.clamp(0, total),
        'total': total,
      });
    }

    return context.l10n.t('daySinceSowing', {'day': days.elapsed});
  }

  _GrowthProgress? _growthProgress(BuildContext context) {
    final colors = context.colors;
    final days = _seasonDays();

    switch (crop.status) {
      case CropSeasonStatus.planned:
        return _GrowthProgress(
          fraction: 0,
          color: colors.orange,
          icon: Icons.event_rounded,
          caption: context.l10n.t('notStarted'),
        );
      case CropSeasonStatus.harvested:
        return _GrowthProgress(
          fraction: 1,
          color: colors.green,
          icon: Icons.agriculture_rounded,
          caption: context.l10n.t('seasonClosed'),
        );
      case CropSeasonStatus.cancelled:
        final total = days?.total;
        final fraction = days == null || total == null
            ? 0.0
            : (days.elapsed / total).clamp(0.0, 1.0).toDouble();

        return _GrowthProgress(
          fraction: fraction,
          color: colors.critical,
          icon: Icons.close_rounded,
          caption: context.l10n.t('seasonStopped'),
        );
      case CropSeasonStatus.active:
        final total = days?.total;

        if (days == null || total == null) {
          return null;
        }

        return _GrowthProgress(
          fraction: (days.elapsed / total).clamp(0.0, 1.0).toDouble(),
          color: colors.green,
          icon: Icons.spa_rounded,
          caption: context.l10n.t('dayOfTotal', {
            'day': days.elapsed.clamp(0, total),
            'total': total,
          }),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final statusColor = _statusColor(colors, crop.status);
    final variety = crop.cropVariety;
    final expectedHarvestDate = crop.expectedHarvestDate;
    final harvestedDate = crop.harvestedDate;
    final cancellationReason = crop.cancellationReason;
    final progress = _growthProgress(context);
    final durationEstimate = progress == null
        ? _durationEstimate(context)
        : null;

    return IOSCard(
      key: Key('crop_card_${crop.id}'),
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        height: 1.2,
                      ),
                    ),
                    if (variety != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        variety,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _StatusChip(status: crop.status, color: statusColor),
            ],
          ),

          if (progress != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                _SeasonRing(
                  fraction: progress.fraction,
                  color: progress.color,
                  icon: progress.icon,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.t('seasonProgress').toUpperCase(),
                        style: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        progress.caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 14),

          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              _MetaPill(
                icon: Icons.eco_outlined,
                label: '${_seasonLabel(context, crop.season)} ${crop.year}',
              ),
              if (crop.landArea > 0)
                _MetaPill(
                  icon: Icons.straighten_rounded,
                  label: FarmNumbers.of(
                    context,
                  ).areaWithUnit(crop.landArea, crop.landUnit, l10n),
                ),
            ],
          ),

          const SizedBox(height: 14),
          Divider(height: 0.6, color: colors.separator),
          const SizedBox(height: 12),

          _DateLine(
            icon: Icons.spa_outlined,
            label: l10n.t('sown'),
            value: _formatDate(crop.sowingDate),
          ),

          if (expectedHarvestDate != null) ...[
            const SizedBox(height: 8),
            _DateLine(
              icon: Icons.event_outlined,
              label: l10n.t('expectedHarvest'),
              value: _formatDate(expectedHarvestDate),
              color: statusColor,
            ),
          ],

          if (harvestedDate != null) ...[
            const SizedBox(height: 8),
            _DateLine(
              icon: Icons.task_alt_rounded,
              label: l10n.t('statusHarvested'),
              value: _formatDate(harvestedDate),
              color: statusColor,
            ),
          ],

          if (durationEstimate != null) ...[
            const SizedBox(height: 8),
            _DateLine(
              icon: Icons.timeline_rounded,
              label: l10n.t('seasonProgress'),
              value: durationEstimate,
            ),
          ],

          if (crop.isCancelled && cancellationReason != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: colors.critical.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                cancellationReason,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================
// SEASON PROGRESS RING (Apple Fitness-inspired, biological growth)
// ============================================================

class _GrowthProgress {
  const _GrowthProgress({
    required this.fraction,
    required this.color,
    required this.icon,
    required this.caption,
  });

  final double fraction;
  final Color color;
  final IconData icon;
  final String caption;
}

class _SeasonRing extends StatelessWidget {
  const _SeasonRing({
    required this.fraction,
    required this.color,
    required this.icon,
  });

  final double fraction;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return SizedBox(
      width: 50,
      height: 50,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(
          begin: 0,
          end: fraction.clamp(0.0, 1.0).toDouble(),
        ),
        duration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) {
          return CustomPaint(
            painter: _SeasonRingPainter(
              fraction: value,
              color: color,
              trackColor: colors.separator,
            ),
            child: Center(child: Icon(icon, size: 18, color: color)),
          );
        },
      ),
    );
  }
}

class _SeasonRingPainter extends CustomPainter {
  _SeasonRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 4.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;

    canvas.drawCircle(center, radius, track);

    if (fraction <= 0) {
      return;
    }

    final progress = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * fraction.clamp(0.0, 1.0).toDouble(),
      false,
      progress,
    );
  }

  @override
  bool shouldRepaint(covariant _SeasonRingPainter oldDelegate) {
    return oldDelegate.fraction != fraction ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor;
  }
}

// ============================================================
// STATUS CHIP
// ============================================================

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status, required this.color});

  final CropSeasonStatus status;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            _statusLabel(context, status),
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// META PILL
// ============================================================

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.textSecondary, size: 15),
          const SizedBox(width: 4),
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

// ============================================================
// DATE LINE
// ============================================================

class _DateLine extends StatelessWidget {
  const _DateLine({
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
        Icon(icon, color: color ?? colors.textTertiary, size: 17),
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
            maxLines: 2,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// FARM CROPS EMPTY VIEW
// ============================================================

class _FarmCropsEmptyView extends StatelessWidget {
  const _FarmCropsEmptyView();

  @override
  Widget build(BuildContext context) {
    return IOSNotice(
      text: context.l10n.t('noCropSeasonsForFarm'),
      icon: Icons.grass_outlined,
      color: context.colors.textTertiary,
    );
  }
}

// ============================================================
// STALE DATA BANNER
// ============================================================

class _StaleDataBanner extends StatelessWidget {
  const _StaleDataBanner({required this.provider});

  final CropProvider provider;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final failedFarms = provider.failedFarmNames;
    final shouldNameFarms =
        provider.isShowingStaleData &&
        failedFarms.isNotEmpty &&
        (provider.hasPartialFailure || provider.farmCount > 1);
    final message = shouldNameFarms
        ? context.l10n.t('staleRefreshFailed', {
            'farms': failedFarms.join(', '),
          })
        : provider.errorMessage ?? context.l10n.t('showingSavedCrops');

    return Container(
      key: const Key('crops_stale_banner'),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.warning.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: colors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          ),
          TextButton(
            onPressed: provider.isRefreshing ? null : provider.retry,
            style: TextButton.styleFrom(
              foregroundColor: colors.warning,
              textStyle: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(context.l10n.t('retry')),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// LOADING VIEW
// ============================================================

class _CropsLoadingView extends StatelessWidget {
  const _CropsLoadingView();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('crops_loading'),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _SkeletonBox(width: 100, height: 28, radius: 8)),
              SizedBox(width: 24),
              _SkeletonBox(width: 102, height: 38, radius: 10),
            ],
          ),
          SizedBox(height: 12),
          _SkeletonBox(width: 240, height: 14, radius: 7),
          SizedBox(height: 40),
          Center(
            child: Column(
              children: [
                _SkeletonBox(width: 160, height: 140, radius: 16),
                SizedBox(height: 20),
                _SkeletonBox(width: 180, height: 22, radius: 8),
                SizedBox(height: 10),
                _SkeletonBox(width: 260, height: 14, radius: 7),
                SizedBox(height: 20),
                _SkeletonBox(width: double.infinity, height: 52, radius: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// ERROR VIEW
// ============================================================

class _CropsErrorView extends StatelessWidget {
  const _CropsErrorView({required this.provider});

  final CropProvider provider;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          key: const Key('crops_error_view'),
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: IOSErrorState(
                  title: context.l10n.t('cropsUnavailable'),
                  message:
                      provider.errorMessage ??
                      context.l10n.t('unableLoadCrops'),
                  onRetry: provider.retry,
                  retryLabel: context.l10n.t('retry'),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// SKELETON BOX
// ============================================================

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({
    required this.width,
    required this.height,
    required this.radius,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colors.fillSubtle,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

// ============================================================
// HELPERS
// ============================================================

Color _statusColor(FarmMateColors colors, CropSeasonStatus status) {
  return switch (status) {
    CropSeasonStatus.planned => colors.orange,
    CropSeasonStatus.active => colors.green,
    CropSeasonStatus.harvested => colors.blue,
    CropSeasonStatus.cancelled => colors.critical,
  };
}

String _statusLabel(BuildContext context, CropSeasonStatus status) {
  return switch (status) {
    CropSeasonStatus.planned => context.l10n.t('statusPlanned'),
    CropSeasonStatus.active => context.l10n.t('statusActive'),
    CropSeasonStatus.harvested => context.l10n.t('statusHarvested'),
    CropSeasonStatus.cancelled => context.l10n.t('statusCancelled'),
  };
}

String _seasonLabel(BuildContext context, FarmingSeason season) {
  return switch (season) {
    FarmingSeason.kharif => context.l10n.t('seasonKharif'),
    FarmingSeason.rabi => context.l10n.t('seasonRabi'),
    FarmingSeason.zaid => context.l10n.t('seasonZaid'),
  };
}

String _formatDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  return '${date.day} ${months[date.month - 1]} ${date.year}';
}
