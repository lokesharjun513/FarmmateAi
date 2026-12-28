import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_tokens.dart';

/// Static atmospheric background for the Liquid Glass dashboard.
///
/// Three soft radial orbs (blue top-right, green middle-left, turmeric
/// lower-right) painted once - no animation and no blur layers.
class DashboardAtmosphere extends StatelessWidget {
  const DashboardAtmosphere({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    final opacity = tokens.isDark ? 0.18 : 1.0;

    return IgnorePointer(
      child: ClipRect(
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: tokens.isDark
                        ? [tokens.background, tokens.background]
                        : const [
                            Color(0xFFB8CCD9),
                            Color(0xFFD8E5E9),
                            Color(0xFFBBD6CA),
                            Color(0xFFDFE6DB),
                          ],
                    stops: tokens.isDark ? null : const [0, 0.30, 0.70, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -140,
              right: -120,
              child: _Orb(
                color: tokens.atmosphereBlue.withValues(alpha: 0.20 * opacity),
                size: 460,
              ),
            ),
            Positioned(
              top: 320,
              left: -180,
              child: _Orb(
                color: tokens.atmosphereGreen.withValues(alpha: 0.22 * opacity),
                size: 520,
              ),
            ),
            Positioned(
              bottom: -160,
              right: -100,
              child: _Orb(
                color: tokens.paddyLight.withValues(alpha: 0.20 * opacity),
                size: 420,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
          stops: const [0.0, 1.0],
        ),
      ),
    );
  }
}

/// Navy weather gradient with a warm turmeric radial light at bottom-left.
class WeatherAtmosphere extends StatelessWidget {
  const WeatherAtmosphere({super.key, this.child, this.isRaining = false});

  final Widget? child;
  final bool isRaining;

  @override
  Widget build(BuildContext context) {
    final tokens = context.dash;

    return ClipRRect(
      borderRadius: BorderRadius.circular(DashboardMetrics.weatherRadius),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: tokens.weatherGradient,
                ),
              ),
            ),
          ),
          Positioned(
            left: -80,
            bottom: -120,
            child: _Orb(
              color: tokens.turmeric.withValues(alpha: 0.28),
              size: 320,
            ),
          ),
          if (child != null) Positioned.fill(child: child!),
        ],
      ),
    );
  }
}
