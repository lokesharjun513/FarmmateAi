import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_tokens.dart';

/// Bordered parent container for one major dashboard section.
///
/// Every section (weather, farms, crops, tasks, Ask AI) uses this exact
/// surface so borders, radii, padding and shadows stay identical across the
/// dashboard. The section's heading, actions, cards, and loading/empty/error
/// states all live inside the container - related content is never left
/// visually detached from its parent section.
class DashboardSection extends StatelessWidget {
  const DashboardSection({
    super.key,
    required this.child,
    this.heading,
    this.action,
    this.padding = const EdgeInsets.all(DashboardMetrics.sectionPadding),
  });

  final Widget child;

  /// Optional section heading. Sections that already render their own header
  /// (e.g. the weather card) omit it.
  final String? heading;

  /// Optional trailing action rendered next to [heading].
  final Widget? action;

  final EdgeInsetsGeometry padding;

  /// Light-mode border from the refinement brief.
  static const Color _lightBorder = Color(0xFFDCE5DF);

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    final surface = tokens.isDark
        ? tokens.glassFill
        : Colors.white.withValues(alpha: 0.66);
    final border = tokens.isDark ? tokens.glassBorder : _lightBorder;

    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(DashboardMetrics.sectionRadius),
        border: Border.all(
          color: border,
          width: DashboardMetrics.sectionBorderWidth,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: tokens.isDark ? 0.16 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (heading != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    heading!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(width: DashboardMetrics.s2),
                  action!,
                ],
              ],
            ),
            const SizedBox(height: DashboardMetrics.s3),
          ],
          child,
        ],
      ),
    );
  }
}
