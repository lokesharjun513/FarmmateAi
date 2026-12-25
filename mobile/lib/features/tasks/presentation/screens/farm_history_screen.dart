import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/farmmate_theme.dart';
import '../../data/models/task_models.dart';
import '../../providers/task_provider.dart';
import '../widgets/activity_tile.dart';
import 'activity_details_screen.dart';

/// Historical crop activities (harvested / cancelled seasons).
///
/// Read-only history: it never contributes to current farm progress and
/// never creates new cultivation reminders. Tapping an activity opens its
/// details, where the full audit history is available.
class FarmHistoryScreen extends StatefulWidget {
  const FarmHistoryScreen({
    super.key,
    required this.farmId,
    required this.farmName,
  });

  final String farmId;
  final String farmName;

  @override
  State<FarmHistoryScreen> createState() => _FarmHistoryScreenState();
}

class _FarmHistoryScreenState extends State<FarmHistoryScreen> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final provider = context.read<TaskProvider>();

      if (provider.timeline == null) {
        provider.loadFarm(widget.farmId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final provider = context.watch<TaskProvider>();

    final activities = provider.timeline?.activities ?? const [];

    final historical = activities
        .where(
          (item) =>
              item.cropStatus == 'HARVESTED' || item.cropStatus == 'CANCELLED',
        )
        .toList();

    final grouped = <String, List<FarmActivityItemModel>>{};

    for (final item in historical) {
      grouped.putIfAbsent(item.cropSeasonId, () => []).add(item);
    }

    final groups = grouped.entries.toList()
      ..sort((a, b) {
        final aStatus = a.value.first.cropStatus;
        final bStatus = b.value.first.cropStatus;
        return aStatus.compareTo(bStatus);
      });

    return Scaffold(
      backgroundColor: colors.systemBackground,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.t('history'),
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          widget.farmName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverList.list(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.surfaceSecondary,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 15,
                                    color: colors.textTertiary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      context.l10n.t('historyInfo'),
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 11,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (groups.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(24),
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(
                                    FarmMateMetrics.cardRadius,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.history_rounded,
                                      size: 30,
                                      color: colors.textTertiary,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      context.l10n.t('noCropHistory'),
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      context.l10n.t('noCropHistoryHint'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 12,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        for (final group in groups) ...[
                          SliverToBoxAdapter(
                            child: _HistoryGroup(
                              cropName: group.value.first.cropName,
                              cropStatus: group.value.first.cropStatus,
                              activities: group.value,
                            ),
                          ),
                          SliverList.builder(
                            itemCount: group.value.length,
                            itemBuilder: (context, index) {
                              final activity = group.value[index];
                              return ListEntrance(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: ActivityTile(
                                    activity: activity,
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => ActivityDetailsScreen(
                                          activity: activity,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 16)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryGroup extends StatelessWidget {
  const _HistoryGroup({
    required this.cropName,
    required this.cropStatus,
    required this.activities,
  });

  final String cropName;
  final String cropStatus;
  final List<FarmActivityItemModel> activities;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final completed = activities.where((item) => item.isCompleted).length;
    final skipped = activities.where((item) => item.isSkipped).length;

    final isCancelled = cropStatus == 'CANCELLED';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                cropName,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (isCancelled ? colors.textTertiary : colors.green)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                isCancelled
                    ? context.l10n.t('cancelled')
                    : context.l10n.t('harvested'),
                style: TextStyle(
                  color: isCancelled ? colors.textSecondary : colors.green,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          context.l10n.t('historySummary', {
            'completed': completed,
            'skipped': skipped,
            'total': activities.length,
          }),
          style: TextStyle(color: colors.textSecondary, fontSize: 11),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
