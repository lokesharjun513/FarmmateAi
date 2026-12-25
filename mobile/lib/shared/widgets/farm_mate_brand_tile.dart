import 'package:flutter/material.dart';

import '../../app/theme/dashboard_tokens.dart';
import '../../features/dashboard/presentation/widgets/dashboard_icons.dart';

/// Original 44dp dashboard tile, scaled as a unit. The launcher uses this
/// same glyph and gradient, independent of the surrounding screen theme.
class FarmMateBrandTile extends StatelessWidget {
  const FarmMateBrandTile({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    const tokens = DashboardTokens.light;
    return Semantics(
      label: 'FarmMate AI',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: FittedBox(
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.paddyGradientStart, tokens.paddyGradientEnd],
              ),
              boxShadow: [
                BoxShadow(
                  color: tokens.paddy.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Center(
              child: DashboardGlyph(
                DashboardIconRole.brandLogo,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
