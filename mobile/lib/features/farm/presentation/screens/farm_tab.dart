import 'package:mobile/shared/widgets/press_scale.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/shared/farm_numbers.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../../../shared/widgets/ios/ios_controls.dart';
import '../../../../shared/widgets/ios/ios_states.dart';
import '../../../dashboard/providers/dashboard_provider.dart';
import '../../data/models/farm_model.dart';
import '../../providers/farm_provider.dart';
import '../widgets/add_farm_sheet.dart';

class FarmTab extends StatefulWidget {
  const FarmTab({super.key, this.onFarmCreated, this.onPrimaryChanged});

  final ValueChanged<FarmModel>? onFarmCreated;
  final ValueChanged<FarmModel>? onPrimaryChanged;

  @override
  State<FarmTab> createState() => _FarmTabState();
}

class _FarmTabState extends State<FarmTab> {
  static const double _horizontalPadding = FarmMateMetrics.screenMargin;

  final Set<String> _expandedFarmIds = {};

  Future<void> _refresh() async {
    await context.read<FarmProvider>().refreshFarms();
  }

  void _handleFarmCreated(FarmModel farm) {
    if (!mounted) {
      return;
    }

    setState(() {
      _expandedFarmIds.add(farm.id);
    });

    widget.onFarmCreated?.call(farm);
  }

  Future<void> _openAddFarm() async {
    final provider = context.read<FarmProvider>();

    if (!provider.canCreateFarm) {
      return;
    }

    final createdFarm = await showAddFarmSheet(
      context,
      provider: provider,
      onCreated: _handleFarmCreated,
    );

    if (!mounted || createdFarm == null) {
      return;
    }

    setState(() {
      _expandedFarmIds.add(createdFarm.id);
    });
  }

  void _toggleFarm(String farmId) {
    setState(() {
      if (!_expandedFarmIds.add(farmId)) {
        _expandedFarmIds.remove(farmId);
      }
    });
  }

  Future<void> _setPrimary(FarmModel farm) async {
    final provider = context.read<FarmProvider>();

    try {
      final primaryFarm = await provider.setPrimary(farm.id);

      if (!mounted) {
        return;
      }

      widget.onPrimaryChanged?.call(primaryFarm);

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.t('farmPrimaryNow', {'name': primaryFarm.farmName}),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_cleanError(context, error)),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Future<void> _updateFarmLocation(FarmModel farm) async {
    final farmProvider = context.read<FarmProvider>();
    final dashboardProvider = context.read<DashboardProvider>();

    final result = await context.push<bool>('/farm/${farm.id}/edit');

    if (result == true && mounted) {
      // Farm was updated — refresh farm and dashboard providers so the
      // resolved timezone and new coordinates are reflected everywhere.
      await farmProvider.refreshFarms();
      await dashboardProvider.refreshDashboard();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.t('farmUpdated')),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    }
  }

  Future<void> _openFarmDetails(FarmModel farm) async {
    final farmProvider = context.read<FarmProvider>();
    final dashboardProvider = context.read<DashboardProvider>();

    await context.push('/farm/${farm.id}');

    if (!mounted) return;

    // The details screen (and its edit/delete flow) may have changed or
    // removed the farm. Always reconcile when returning.
    await farmProvider.refreshFarms();
    await dashboardProvider.refreshDashboard();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FarmProvider>();

    if (provider.hasError && !provider.hasLoaded) {
      return _FarmErrorView(
        message: provider.errorMessage,
        isRetrying: provider.isLoading,
        onRetry: () {
          provider.refreshFarms();
        },
      );
    }

    if (!provider.hasLoaded) {
      return const _FarmLoadingView();
    }

    if (provider.isEmpty) {
      return _FarmEmptyView(
        provider: provider,
        onRefresh: _refresh,
        onAddFarm: _openAddFarm,
      );
    }

    return _FarmPortfolioView(
      provider: provider,
      expandedFarmIds: _expandedFarmIds,
      onRefresh: _refresh,
      onAddFarm: _openAddFarm,
      onToggleFarm: _toggleFarm,
      onSetPrimary: _setPrimary,
      onUpdateLocation: _updateFarmLocation,
      onViewDetails: _openFarmDetails,
    );
  }
}

class _FarmPortfolioView extends StatelessWidget {
  const _FarmPortfolioView({
    required this.provider,
    required this.expandedFarmIds,
    required this.onRefresh,
    required this.onAddFarm,
    required this.onToggleFarm,
    required this.onSetPrimary,
    required this.onUpdateLocation,
    required this.onViewDetails,
  });

  final FarmProvider provider;
  final Set<String> expandedFarmIds;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddFarm;
  final ValueChanged<String> onToggleFarm;
  final ValueChanged<FarmModel> onSetPrimary;
  final ValueChanged<FarmModel> onUpdateLocation;
  final ValueChanged<FarmModel> onViewDetails;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final farms = provider.farms;

    return RefreshIndicator(
      color: colors.primaryAction,
      onRefresh: onRefresh,
      child: CustomScrollView(
        key: const Key('farm_tab_scroll'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              _FarmTabState._horizontalPadding,
              20,
              _FarmTabState._horizontalPadding,
              DashboardMetrics.dashboardBottomClearance(
                safeAreaBottom: MediaQuery.paddingOf(context).bottom,
                textScale: MediaQuery.textScalerOf(context).scale(1),
              ),
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverList(
                  delegate: SliverChildListDelegate([
                    _FarmHeader(
                      canAddFarm: provider.canCreateFarm,
                      onAddFarm: onAddFarm,
                    ),

                    if (provider.hasError) ...[
                      const SizedBox(height: 14),
                      _FarmStaleBanner(
                        isRefreshing: provider.isRefreshing,
                        onRetry: () {
                          provider.refreshFarms();
                        },
                      ),
                    ],

                    const SizedBox(height: 20),

                    _FarmPortfolioSummary(farms: farms),

                    const SizedBox(height: 20),

                    _FarmListHeading(count: farms.length),

                    const SizedBox(height: 12),
                  ]),
                ),
                SliverList.builder(
                  itemCount: farms.length,
                  itemBuilder: (context, index) {
                    final farm = farms[index];
                    return ListEntrance(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _FarmCard(
                          farm: farm,
                          expanded: expandedFarmIds.contains(farm.id),
                          isSettingPrimary: provider.isSettingPrimaryFor(
                            farm.id,
                          ),
                          onToggle: () {
                            onToggleFarm(farm.id);
                          },
                          onSetPrimary: () {
                            onSetPrimary(farm);
                          },
                          onUpdateLocation: () {
                            onUpdateLocation(farm);
                          },
                          onViewDetails: () {
                            onViewDetails(farm);
                          },
                        ),
                      ),
                    );
                  },
                ),

                SliverList.list(
                  children: [
                    const SizedBox(height: 8),

                    _FarmFooter(provider: provider),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Page header: "My Farms" + Add farm action, single horizontal row.
// ---------------------------------------------------------------------------

class _FarmHeader extends StatelessWidget {
  const _FarmHeader({required this.canAddFarm, required this.onAddFarm});

  final bool canAddFarm;
  final VoidCallback onAddFarm;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            context.l10n.t('myFarms'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 32,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
              height: 1.1,
            ),
          ),
        ),
        const SizedBox(width: 12),
        _AddFarmButton(enabled: canAddFarm, onTap: onAddFarm),
      ],
    );
  }
}

class _AddFarmButton extends StatelessWidget {
  const _AddFarmButton({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PressScale(
      enabled: enabled,
      child: Material(
        color: colors.fillSubtle,
        shape: const CircleBorder(),
        child: InkWell(
          key: const Key('farm_tab_add_button'),
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(
              Icons.add_rounded,
              size: 24,
              color: enabled ? colors.primaryAction : colors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Compact portfolio summary: semantic panel, two columns.
// ---------------------------------------------------------------------------

class _FarmPortfolioSummary extends StatelessWidget {
  const _FarmPortfolioSummary({required this.farms});

  final List<FarmModel> farms;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final summary = summarizeFarmAreas(farms);

    final notes = [
      if (summary.isMixed) l10n.t('farmHectaresConverted'),
      if (summary.unsupportedCount > 0)
        l10n.t('farmUnsupportedUnit', {
          'count': summary.unsupportedCount,
          'unit': summary.unsupportedCount == 1
              ? l10n.t('farmUnitOne')
              : l10n.t('farmUnitMany'),
        }),
    ];

    return Container(
      key: const Key('farm_portfolio_summary'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(
          alpha: colors.isDark ? 0.16 : 0.10,
        ),
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _SummaryColumn(
                  value: '${farms.length}',
                  unit: farms.length == 1
                      ? l10n.t('farmUnitOne')
                      : l10n.t('farmUnitMany'),
                ),
              ),
              Container(width: 1, height: 44, color: colors.separator),
              Expanded(
                child: _SummaryColumn(value: summary.value, unit: summary.unit),
              ),
            ],
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              notes.join(' '),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryColumn extends StatelessWidget {
  const _SummaryColumn({required this.value, required this.unit});

  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          value,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w500,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          unit,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Farm list heading: "Your farms" + count, count right-aligned.
// ---------------------------------------------------------------------------

class _FarmListHeading extends StatelessWidget {
  const _FarmListHeading({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.t('farmYourFarms'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              height: 1.3,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$count ${count == 1 ? l10n.t('farmUnitOne') : l10n.t('farmUnitMany')}',
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13.5,
            fontWeight: FontWeight.w400,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Collapsed farm card.
// ---------------------------------------------------------------------------

class _FarmCard extends StatelessWidget {
  const _FarmCard({
    required this.farm,
    required this.expanded,
    required this.isSettingPrimary,
    required this.onToggle,
    required this.onSetPrimary,
    required this.onUpdateLocation,
    required this.onViewDetails,
  });

  final FarmModel farm;
  final bool expanded;
  final bool isSettingPrimary;
  final VoidCallback onToggle;
  final VoidCallback onSetPrimary;
  final VoidCallback onUpdateLocation;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final location = farm.locationLabel.trim();
    final hasLand = farm.landArea > 0;

    return Container(
      key: Key('farm_card_${farm.id}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            child: PressScale(
              child: InkWell(
                key: Key('farm_card_toggle_${farm.id}'),
                onTap: onToggle,
                borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.primaryAction.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.agriculture_rounded,
                          color: colors.primaryAction,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Flexible(
                                  child: Text(
                                    farm.farmName.trim().isEmpty
                                        ? context.l10n.t('farmUnnamed')
                                        : farm.farmName.trim(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                                if (farm.isPrimary) ...[
                                  const SizedBox(width: 8),
                                  const _PrimaryBadge(),
                                ],
                              ],
                            ),
                            if (location.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 1),
                                    child: Icon(
                                      Icons.location_on_outlined,
                                      color: colors.textSecondary,
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      location,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w400,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            if (hasLand) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${FarmNumbers.of(context).area(farm.landArea)} ${_landUnit(context, farm)}',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w400,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: colors.textTertiary,
                          size: 26,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: FarmMotion.duration(context),
            curve: expanded ? FarmMotion.enter : FarmMotion.exit,
            alignment: Alignment.topCenter,
            child: expanded
                ? Container(
                    key: Key('farm_card_details_${farm.id}'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: _FarmDetailsContent(
                      farm: farm,
                      isSettingPrimary: isSettingPrimary,
                      onSetPrimary: onSetPrimary,
                      onUpdateLocation: onUpdateLocation,
                      onViewDetails: onViewDetails,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  String _landUnit(BuildContext context, FarmModel farm) {
    final unit = farm.landUnit.trim();
    return unit.isNotEmpty ? unit : context.l10n.t('farmAcres');
  }
}

class _PrimaryBadge extends StatelessWidget {
  const _PrimaryBadge();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.primaryAction.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, color: colors.primaryAction, size: 12),
          const SizedBox(width: 4),
          Text(
            context.l10n.t('farmPrimary'),
            style: TextStyle(
              color: colors.primaryAction,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Expanded farm card content: compact two-column information layout.
// ---------------------------------------------------------------------------

class _FarmDetailsContent extends StatelessWidget {
  const _FarmDetailsContent({
    required this.farm,
    required this.isSettingPrimary,
    required this.onSetPrimary,
    required this.onUpdateLocation,
    required this.onViewDetails,
  });

  final FarmModel farm;
  final bool isSettingPrimary;
  final VoidCallback onSetPrimary;
  final VoidCallback onUpdateLocation;
  final VoidCallback onViewDetails;

  bool get _hasCoordinates => farm.latitude != null && farm.longitude != null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(height: 1, thickness: 0.7, color: colors.separator),
        const SizedBox(height: 10),
        ..._pairedInfoRows(context),
        if (_hasCoordinates) ...[
          const SizedBox(height: 10),
          _DetailCell(
            icon: Icons.my_location_rounded,
            label: l10n.t('farmCoordinates'),
            value:
                '${farm.latitude!.toStringAsFixed(5)}, ${farm.longitude!.toStringAsFixed(5)}',
          ),
        ],
        if (farm.needsLocationUpdate) ...[
          const SizedBox(height: 14),
          IOSPrimaryButton(
            key: Key('farm_update_location_${farm.id}'),
            label: l10n.t('farmUpdateLocation'),
            icon: Icons.edit_location_rounded,
            onPressed: onUpdateLocation,
          ),
        ],
        const SizedBox(height: 10),
        IOSSecondaryButton(
          key: Key('farm_view_details_${farm.id}'),
          label: l10n.t('farmViewDetails'),
          icon: Icons.visibility_outlined,
          onPressed: onViewDetails,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            key: Key('farm_edit_${farm.id}'),
            onPressed: onUpdateLocation,
            icon: const Icon(Icons.edit_outlined, size: 19),
            label: Text(l10n.t('farmEdit')),
            style: TextButton.styleFrom(
              foregroundColor: colors.textSecondary,
              minimumSize: const Size(0, 48),
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (!farm.isPrimary) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: Key('farm_set_primary_${farm.id}'),
              onPressed: isSettingPrimary ? null : onSetPrimary,
              icon: isSettingPrimary
                  ? SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.primaryAction,
                      ),
                    )
                  : const Icon(Icons.star_outline_rounded, size: 20),
              label: Text(
                isSettingPrimary
                    ? l10n.t('farmSettingPrimary')
                    : l10n.t('farmSetPrimary'),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.primaryAction,
                minimumSize: const Size(0, 48),
                side: BorderSide(color: colors.separator),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _pairedInfoRows(BuildContext context) {
    final l10n = context.l10n;
    final cells = <Widget>[];
    if (farm.soilType != null) {
      cells.add(
        _DetailCell(
          icon: Icons.layers_outlined,
          label: l10n.t('farmSoilType'),
          value: farm.soilType!,
        ),
      );
    }
    if (farm.waterSource != null) {
      cells.add(
        _DetailCell(
          icon: Icons.water_drop_outlined,
          label: l10n.t('farmWaterSource'),
          value: farm.waterSource!,
        ),
      );
    }
    if (farm.waterAvailability != null) {
      cells.add(
        _DetailCell(
          icon: Icons.water_outlined,
          label: l10n.t('farmWaterAvailability'),
          value: _availabilityLabel(context, farm.waterAvailability!),
        ),
      );
    }
    if (farm.irrigationMethod != null) {
      cells.add(
        _DetailCell(
          icon: Icons.water_rounded,
          label: l10n.t('farmIrrigationMethod'),
          value: farm.irrigationMethod!,
        ),
      );
    }

    if (cells.isEmpty) {
      return const <Widget>[];
    }

    final narrow = MediaQuery.of(context).size.width < 360;
    final rows = <Widget>[];
    var i = 0;
    while (i < cells.length) {
      final children = <Widget>[Expanded(child: cells[i])];
      i++;
      if (!narrow && i < cells.length) {
        children.add(const SizedBox(width: 12));
        children.add(Expanded(child: cells[i]));
        i++;
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: children),
        ),
      );
    }
    return rows;
  }
}

class _DetailCell extends StatelessWidget {
  const _DetailCell({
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: colors.fillSubtle,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: colors.textSecondary, size: 17),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: colors.textTertiary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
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

// ---------------------------------------------------------------------------
// Stale banner, footer, loading, empty and error states.
// ---------------------------------------------------------------------------

class _FarmStaleBanner extends StatelessWidget {
  const _FarmStaleBanner({required this.isRefreshing, required this.onRetry});

  final bool isRefreshing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: colors.warning, size: 20),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              l10n.t('farmStaleBanner'),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (isRefreshing)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.warning,
                ),
              ),
            )
          else
            TextButton(
              key: const Key('farm_tab_stale_retry_button'),
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: colors.warning,
                minimumSize: const Size(48, 40),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                l10n.t('retry'),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FarmFooter extends StatelessWidget {
  const _FarmFooter({required this.provider});

  final FarmProvider provider;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lastUpdated = provider.lastUpdated;

    if (lastUpdated == null) {
      return const SizedBox(height: 4);
    }

    final time = TimeOfDay.fromDateTime(lastUpdated).format(context);

    return Center(
      child: Text(
        context.l10n.t('farmLastUpdated', {'time': time}),
        style: TextStyle(
          color: colors.textTertiary,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _FarmLoadingView extends StatelessWidget {
  const _FarmLoadingView();

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('farm_tab_loading'),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(
        _FarmTabState._horizontalPadding,
        18,
        _FarmTabState._horizontalPadding,
        28,
      ),
      children: const [
        _SkeletonBox(width: 150, height: 30),
        SizedBox(height: 9),
        _SkeletonBox(width: 250, height: 13),
        SizedBox(height: 22),
        IOSLoadingList(count: 3, height: 92),
      ],
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colors.fillSubtle,
        borderRadius: BorderRadius.circular(7),
      ),
    );
  }
}

class _FarmErrorView extends StatelessWidget {
  const _FarmErrorView({
    required this.message,
    required this.isRetrying,
    required this.onRetry,
  });

  final String? message;
  final bool isRetrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ListView(
      key: const Key('farm_tab_error'),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(24, 72, 24, 28),
      children: [
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: colors.critical.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.cloud_off_rounded,
              color: colors.critical,
              size: 30,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          l10n.t('farmLoadErrorTitle'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          message ?? l10n.t('farmLoadErrorBody'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 14,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 22),
        ElevatedButton.icon(
          key: const Key('farm_tab_retry_button'),
          onPressed: isRetrying ? null : onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(isRetrying ? l10n.t('farmRetrying') : l10n.t('tryAgain')),
        ),
      ],
    );
  }
}

class _FarmEmptyView extends StatelessWidget {
  const _FarmEmptyView({
    required this.provider,
    required this.onRefresh,
    required this.onAddFarm,
  });

  final FarmProvider provider;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddFarm;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return RefreshIndicator(
      color: colors.primaryAction,
      onRefresh: onRefresh,
      child: ListView(
        key: const Key('farm_tab_empty'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        children: [
          Text(
            l10n.t('myFarms'),
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 32,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.8,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 44),
          IOSEmptyState(
            icon: Icons.agriculture_rounded,
            title: l10n.t('noFarmsYet'),
            message: l10n.t('farmEmptyHint'),
          ),
          if (provider.hasError) ...[
            const SizedBox(height: 18),
            _FarmStaleBanner(
              isRefreshing: provider.isRefreshing,
              onRetry: () {
                provider.refreshFarms();
              },
            ),
          ],
          const SizedBox(height: 24),
          ElevatedButton.icon(
            key: const Key('farm_tab_empty_add_button'),
            onPressed: provider.canCreateFarm ? onAddFarm : null,
            icon: const Icon(Icons.add_rounded),
            label: Text(l10n.t('farmAddFirst')),
          ),
        ],
      ),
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

String _cleanError(BuildContext context, Object error) {
  var message = error.toString().trim();

  while (message.startsWith('Exception: ')) {
    message = message.substring('Exception: '.length).trim();
  }

  return message.isEmpty ? context.l10n.t('farmSetPrimaryError') : message;
}
