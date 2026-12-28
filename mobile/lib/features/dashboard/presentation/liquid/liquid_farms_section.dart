import 'package:mobile/app/theme/farm_motion.dart';
import 'package:flutter/material.dart';

import '../../../../app/localization/app_localizations.dart';
import '../../../../app/theme/dashboard_tokens.dart';
import 'glass_container.dart';
import 'liquid_view_models.dart';
import 'press_scale.dart';

/// Section header used across the Liquid Glass dashboard sections.
///
/// The trailing action moves below the title on narrow screens or large text
/// scales so the header never overflows at 320dp / 1.6x.
class LiquidSectionHeader extends StatelessWidget {
  const LiquidSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.actionLabel,
    this.onAction,
    this.actionKey,
    this.subtitle,
  });

  final String title;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    final action = actionLabel != null && onAction != null
        ? TextButton(
            key: actionKey,
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: tokens.paddy,
              minimumSize: const Size(48, 40),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(
              actionLabel!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          )
        : null;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: DashboardMetrics.s2,
          runSpacing: DashboardMetrics.s1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DashboardType.sectionTitle(tokens.ink),
            ),
            if (count != null) _CountBadge(count: count!),
          ],
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: DashboardMetrics.s1),
          Text(
            subtitle!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: DashboardType.caption(tokens.inkSecondary),
          ),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final stacked = constraints.maxWidth < 260 || scale > 1.3;

        if (action == null) return titleBlock;

        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleBlock,
              Align(alignment: Alignment.centerRight, child: action),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: DashboardMetrics.s2),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * 0.45,
              ),
              child: action,
            ),
          ],
        );
      },
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.paddy.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
      ),
      child: Text(
        '$count',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DashboardType.numeric(
          tokens.paddy,
          size: 13,
          weight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// "My Farms" section: header, empty state and one glass card per farm.
///
/// Every value comes from the supplied view models - no farm or count is
/// invented here. Callbacks fire exactly once per user action.
class LiquidFarmsSection extends StatelessWidget {
  const LiquidFarmsSection({
    super.key,
    required this.farms,
    required this.landSummary,
    required this.onViewAll,
    required this.onAddFarm,
    required this.onFarmTap,
    required this.onEditFarm,
    required this.onDeleteFarm,
    required this.onSetPrimary,
    this.isLoading = false,
    this.asSliver = false,
  });

  final List<FarmCardView> farms;

  /// Backend-provided, mixed-unit-safe land summary (already formatted).
  final String landSummary;

  final VoidCallback onViewAll;
  final VoidCallback onAddFarm;
  final ValueChanged<String> onFarmTap;
  final ValueChanged<String> onEditFarm;
  final ValueChanged<String> onDeleteFarm;
  final ValueChanged<String> onSetPrimary;
  final bool isLoading;
  final bool asSliver;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final summary = landSummary.trim();

    final header = <Widget>[
      LiquidSectionHeader(
        title: l10n.t('lfMyFarms'),
        count: farms.length,
        actionLabel: l10n.t('lfViewAll'),
        actionKey: const Key('home_my_farms_view_all'),
        onAction: onViewAll,
        subtitle: summary.isEmpty
            ? null
            : l10n.t('lfTotalLand', {'summary': summary}),
      ),
      const SizedBox(height: DashboardMetrics.s3),
      if (isLoading && farms.isEmpty)
        const _FarmCardSkeleton()
      else if (farms.isEmpty)
        _EmptyFarmsCard(onAddFarm: onAddFarm)
      else ...[
        if (isLoading) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: tokens.paddy.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(tokens.paddy),
            ),
          ),
          const SizedBox(height: DashboardMetrics.s3),
        ],
      ],
    ];
    Widget card(int i) => Padding(
      padding: EdgeInsets.only(
        bottom: i == farms.length - 1 ? 0 : DashboardMetrics.s2 + 2,
      ),
      key: Key('farm_card_${farms[i].id}'),
      child: _FarmCard(
        farm: farms[i],
        onTap: () => onFarmTap(farms[i].id),
        onEdit: () => onEditFarm(farms[i].id),
        onDelete: () => onDeleteFarm(farms[i].id),
        onSetPrimary: () => onSetPrimary(farms[i].id),
      ),
    );
    if (asSliver) {
      return SliverList.builder(
        itemCount: header.length + farms.length,
        itemBuilder: (_, i) =>
            i < header.length ? header[i] : card(i - header.length),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [...header, for (var i = 0; i < farms.length; i++) card(i)],
    );
  }
}

class _FarmCard extends StatelessWidget {
  const _FarmCard({
    required this.farm,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onSetPrimary,
  });

  final FarmCardView farm;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onSetPrimary;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;
    final location = farm.location.trim();
    final land = farm.landLabel.trim();

    return PressScale(
      child: GlassContainer(
        onTap: onTap,
        shadows: false,
        blurSigma: 0,
        borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
        padding: const EdgeInsets.all(DashboardMetrics.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _IconTile(icon: Icons.agriculture_outlined),
                const SizedBox(width: DashboardMetrics.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: DashboardMetrics.s1 + 2,
                        runSpacing: DashboardMetrics.s1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            farm.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardType.cardTitle(tokens.ink),
                          ),
                          if (farm.isPrimary)
                            _PrimaryTag(label: l10n.t('lfPrimary')),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 15,
                            color: tokens.inkTertiary,
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              location.isEmpty
                                  ? l10n.t('lfNoLocation')
                                  : location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DashboardType.caption(tokens.inkSecondary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: DashboardMetrics.s1),
                PopupMenuButton<String>(
                  popUpAnimationStyle: FarmMotion.menu(context),
                  tooltip: l10n.t('lfFarmMenu'),
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: tokens.inkTertiary,
                    size: 22,
                  ),
                  onSelected: (value) {
                    switch (value) {
                      case 'view':
                        onTap();
                        break;
                      case 'edit':
                        onEdit();
                        break;
                      case 'primary':
                        onSetPrimary();
                        break;
                      case 'delete':
                        onDelete();
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    _menuItem(
                      context,
                      value: 'view',
                      icon: Icons.visibility_outlined,
                      label: l10n.t('lfViewDetails'),
                    ),
                    _menuItem(
                      context,
                      value: 'edit',
                      icon: Icons.edit_outlined,
                      label: l10n.t('lfEditFarm'),
                    ),
                    if (!farm.isPrimary)
                      _menuItem(
                        context,
                        value: 'primary',
                        icon: Icons.star_outline_rounded,
                        label: l10n.t('lfSetPrimary'),
                      ),
                    const PopupMenuDivider(),
                    _menuItem(
                      context,
                      value: 'delete',
                      icon: Icons.delete_outline_rounded,
                      label: l10n.t('lfDeleteFarm'),
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: DashboardMetrics.s3),
            Divider(
              height: 1,
              thickness: 0.6,
              color: tokens.inkTertiary.withValues(alpha: 0.18),
            ),
            const SizedBox(height: DashboardMetrics.s3),
            Row(
              children: [
                Expanded(
                  child: _FarmStat(
                    value: land.isEmpty ? '—' : land,
                    label: l10n.t('lfLand'),
                  ),
                ),
                const SizedBox(width: DashboardMetrics.s2),
                Expanded(
                  child: _FarmStat(
                    value: '${farm.cropCount}',
                    label: l10n.t('lfCrops'),
                  ),
                ),
                const SizedBox(width: DashboardMetrics.s2),
                Expanded(
                  child: _FarmStat(
                    value: '${farm.taskCount}',
                    label: l10n.t('lfTasks'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context, {
    required String value,
    required IconData icon,
    required String label,
    Color? color,
  }) {
    final tokens = context.dash;
    final resolved = color ?? tokens.ink;

    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: resolved),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: resolved),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: tokens.paddy.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ExcludeSemantics(child: Icon(icon, color: tokens.paddy, size: 24)),
    );
  }
}

class _PrimaryTag extends StatelessWidget {
  const _PrimaryTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.paddy.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(DashboardMetrics.pillRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 13, color: tokens.paddy),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DashboardType.caption(
                tokens.paddy,
              ).copyWith(fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _FarmStat extends StatelessWidget {
  const _FarmStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: DashboardType.numeric(tokens.ink, size: 17),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardType.caption(tokens.inkTertiary),
        ),
      ],
    );
  }
}

class _EmptyFarmsCard extends StatelessWidget {
  const _EmptyFarmsCard({required this.onAddFarm});

  final VoidCallback onAddFarm;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final l10n = context.l10n;

    return GlassContainer(
      blurSigma: 0,
      shadows: false,
      borderRadius: BorderRadius.circular(DashboardMetrics.innerCardRadius),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 96,
            child: CustomPaint(painter: _FarmFieldPainter(tokens: tokens)),
          ),
          const SizedBox(height: DashboardMetrics.s3),
          Text(
            l10n.t('lfEmptyFarmTitle'),
            style: DashboardType.cardTitle(
              tokens.ink,
            ).copyWith(fontSize: 19, letterSpacing: -0.3),
          ),
          const SizedBox(height: DashboardMetrics.s1),
          Text(
            l10n.t('lfEmptyFarmHint'),
            style: DashboardType.body(tokens.inkSecondary),
          ),
          const SizedBox(height: DashboardMetrics.s4),
          KeyedSubtree(
            key: const Key('home_add_farm_button'),
            child: _PillButton(
              icon: Icons.add_rounded,
              label: l10n.t('lfAddFarm'),
              onTap: onAddFarm,
            ),
          ),
        ],
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final foreground = tokens.isDark ? tokens.background : Colors.white;

    return Material(
      color: tokens.paddy,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: foreground),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FarmCardSkeleton extends StatelessWidget {
  const _FarmCardSkeleton();

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;
    final blockColor = tokens.inkTertiary.withValues(alpha: 0.14);

    Widget bar({double? width, required double height, double radius = 6}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: blockColor,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(DashboardMetrics.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              bar(width: 44, height: 44, radius: 14),
              const SizedBox(width: DashboardMetrics.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(height: 14),
                    const SizedBox(height: DashboardMetrics.s2),
                    FractionallySizedBox(
                      widthFactor: 0.55,
                      child: bar(height: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: DashboardMetrics.s4),
          Row(
            children: [
              Expanded(child: bar(height: 26)),
              const SizedBox(width: DashboardMetrics.s3),
              Expanded(child: bar(height: 26)),
              const SizedBox(width: DashboardMetrics.s3),
              Expanded(child: bar(height: 26)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rolling paddy fields, a small farmhouse and sprouts.
class _FarmFieldPainter extends CustomPainter {
  const _FarmFieldPainter({required this.tokens});

  final DashboardTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizon = h * 0.55;

    canvas.drawCircle(
      Offset(w * 0.78, h * 0.24),
      h * 0.13,
      Paint()..color = tokens.turmeric.withValues(alpha: 0.85),
    );

    final backHill = Path()
      ..moveTo(0, horizon)
      ..quadraticBezierTo(w * 0.22, horizon - h * 0.22, w * 0.46, horizon)
      ..quadraticBezierTo(w * 0.72, horizon - h * 0.24, w, horizon + h * 0.02)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(backHill, Paint()..color = tokens.paddyLight);

    final frontField = Path()
      ..moveTo(0, horizon + h * 0.12)
      ..quadraticBezierTo(
        w * 0.3,
        horizon - h * 0.02,
        w * 0.58,
        horizon + h * 0.10,
      )
      ..quadraticBezierTo(w * 0.82, horizon + h * 0.18, w, horizon + h * 0.06)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      frontField,
      Paint()
        ..color = tokens.paddy.withValues(alpha: tokens.isDark ? 0.45 : 0.28),
    );

    final rowPaint = Paint()
      ..color = tokens.paddyDark.withValues(alpha: tokens.isDark ? 0.5 : 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 5; i++) {
      final y = horizon + h * 0.18 + i * h * 0.09;
      final row = Path()..moveTo(w * 0.08, y);
      row.quadraticBezierTo(w * 0.5, y - h * 0.05, w * 0.92, y + h * 0.01);
      canvas.drawPath(row, rowPaint);
    }

    // Small farmhouse on the ridge.
    final houseX = w * 0.30;
    final houseY = horizon + h * 0.03;
    final houseW = w * 0.07;
    final houseH = h * 0.14;

    canvas.drawRect(
      Rect.fromLTWH(houseX, houseY, houseW, houseH),
      Paint()..color = tokens.ink.withValues(alpha: tokens.isDark ? 0.6 : 0.16),
    );

    final roof = Path()
      ..moveTo(houseX - houseW * 0.15, houseY)
      ..lineTo(houseX + houseW / 2, houseY - houseH * 0.55)
      ..lineTo(houseX + houseW * 1.15, houseY)
      ..close();
    canvas.drawPath(
      roof,
      Paint()..color = tokens.paddyDark.withValues(alpha: 0.75),
    );

    canvas.drawRect(
      Rect.fromLTWH(
        houseX + houseW * 0.35,
        houseY + houseH * 0.45,
        houseW * 0.3,
        houseH * 0.55,
      ),
      Paint()..color = tokens.paddyLight,
    );

    final sprout = Paint()
      ..color = tokens.paddyDark.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 6; i++) {
      final x = w * (0.12 + i * 0.15);
      final y = h * 0.86;
      canvas.drawLine(Offset(x, y), Offset(x, y - h * 0.10), sprout);
      canvas.drawLine(
        Offset(x, y - h * 0.05),
        Offset(x - w * 0.025, y - h * 0.10),
        sprout,
      );
      canvas.drawLine(
        Offset(x, y - h * 0.06),
        Offset(x + w * 0.025, y - h * 0.11),
        sprout,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FarmFieldPainter oldDelegate) =>
      oldDelegate.tokens != tokens;
}
