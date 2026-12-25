import 'package:mobile/app/theme/farmmate_theme.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../presentation/weather_visual_theme.dart';

/// Premium frosted-glass surface for the Weather Details screen.
///
/// Real glassmorphism per the Phase 2.1 design spec:
///   - ClipRRect + BackdropFilter with `ImageFilter.blur` (shared sigma)
///   - diagonal translucent white gradient fill (8–16% opacity)
///   - thin 1 logical-pixel light border (20–30% opacity)
///   - 22–24dp corner radius
///   - soft outer shadow: shared tinted elevation
///   - internal padding 16dp
///
/// The blur is clipped to the card bounds; sibling cards never overlap
/// so their backdrop layers remain non-overlapping (BackdropGroup is
/// not usable here because the detail content lives inside a clipped
/// scroll view, which is incompatible with group merging).
class WeatherGlassCard extends StatelessWidget {
  const WeatherGlassCard({
    super.key,
    required this.theme,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = const BorderRadius.all(Radius.circular(22)),
    this.blurSigma = FarmMateMetrics.glassSigma,
    this.fillOpacity = 0.12,
    this.borderOpacity = 0.26,
  });

  final WeatherVisualTheme theme;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;

  /// Backdrop blur sigma. 0 disables blur (plain translucent surface).
  final double blurSigma;

  /// Peak opacity of the diagonal white gradient fill (0.08–0.16).
  final double fillOpacity;

  /// Border white opacity (0.20–0.30).
  final double borderOpacity;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius;

    final fill = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: fillOpacity),
            Colors.white.withValues(alpha: fillOpacity * 0.45),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: borderOpacity),
          width: 1,
        ),
      ),
      child: Padding(padding: padding, child: child),
    );

    final surface = blurSigma <= 0
        ? fill
        : ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: fill,
            ),
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          FarmMateMetrics.shadow(
            Theme.of(context).brightness == Brightness.dark,
          ),
        ],
      ),
      child: surface,
    );
  }
}

/// A compact glass "chip" used for source badges and metadata pills.
class WeatherGlassChip extends StatelessWidget {
  const WeatherGlassChip({
    super.key,
    required this.theme,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
  });

  final WeatherVisualTheme theme;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: theme.glassSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.glassBorder, width: 1),
      ),
      child: child,
    );
  }
}
