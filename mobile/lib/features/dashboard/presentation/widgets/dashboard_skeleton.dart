import 'package:flutter/material.dart';

import '../../../../app/theme/farmmate_theme.dart';

/// Shared skeleton building blocks for dashboard loading states.
/// Static gray blocks (no animation dependency) shaped like the final
/// content so loading never shows an empty-state message.

/// Lighter "card" that holds skeleton lines for farms / crops / tasks.
class DashboardSkeletonCard extends StatelessWidget {
  const DashboardSkeletonCard({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FarmMateMetrics.cardRadius),
      ),
      child: child ?? const _FarmSkeletonBody(),
    );
  }
}

/// Grey block used as a skeleton placeholder.
class DashboardSkeletonBox extends StatelessWidget {
  const DashboardSkeletonBox({
    super.key,
    this.width = double.infinity,
    required this.height,
    this.radius = 10,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A circle skeleton (avatar / icon tile).
class DashboardSkeletonCircle extends StatelessWidget {
  const DashboardSkeletonCircle({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.fillSubtle,
        shape: BoxShape.circle,
      ),
    );
  }
}

class _FarmSkeletonBody extends StatelessWidget {
  const _FarmSkeletonBody();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            DashboardSkeletonBox(width: 48, height: 48, radius: 15),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DashboardSkeletonBox(width: 140, height: 15),
                  SizedBox(height: 8),
                  DashboardSkeletonBox(width: 200, height: 11),
                ],
              ),
            ),
            DashboardSkeletonBox(width: 20, height: 20, radius: 99),
          ],
        ),
        SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: DashboardSkeletonBox(height: 26, radius: 20)),
            SizedBox(width: 8),
            Expanded(child: DashboardSkeletonBox(height: 26, radius: 20)),
            SizedBox(width: 8),
            Expanded(child: DashboardSkeletonBox(height: 26, radius: 20)),
          ],
        ),
      ],
    );
  }
}
