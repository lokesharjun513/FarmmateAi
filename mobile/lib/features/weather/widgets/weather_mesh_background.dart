import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../presentation/weather_visual_theme.dart';

/// Continuous viewport-sized mesh background for the Weather Details
/// screen.
///
/// Layer 1 is the approved [WeatherVisualTheme.gradientColors] vertical
/// gradient (kept as the [AnimatedContainer] keyed
/// `weather_gradient_background` so the theme test can read it).
/// Layer 2 paints soft radial color highlights derived from the same
/// palette on top, producing an abstract mesh without hard boundaries.
///
/// The widget fills its parent — the parent (screen Stack) is
/// viewport-sized and sits behind the entire scrollable content, so the
/// mesh is seamless while scrolling with no duplicated layers.
class WeatherMeshBackground extends StatelessWidget {
  const WeatherMeshBackground({super.key, required this.theme});

  final WeatherVisualTheme theme;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedContainer(
          key: const Key('weather_gradient_background'),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: theme.gradientColors,
            ),
          ),
        ),
        Positioned.fill(
          child: CustomPaint(
            painter: _MeshHighlightsPainter(colors: theme.gradientColors),
          ),
        ),
      ],
    );
  }
}

class _MeshHighlightsPainter extends CustomPainter {
  const _MeshHighlightsPainter({required this.colors});

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (colors.isEmpty) return;
    final longest = size.longestSide;

    void blob(Offset center, double radiusScale, Color color, double alpha) {
      final paint = Paint()
        ..shader = ui.Gradient.radial(center, longest * radiusScale, [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ]);
      canvas.drawRect(Offset.zero & size, paint);
    }

    // Three soft highlights sampled from the palette; positions are
    // fractions of the viewport so the mesh scales with any screen.
    blob(
      Offset(size.width * 0.85, size.height * 0.16),
      0.55,
      colors[colors.length > 1 ? 1 : 0],
      0.45,
    );
    blob(
      Offset(size.width * 0.10, size.height * 0.52),
      0.60,
      colors[colors.length > 2 ? 2 : 0],
      0.38,
    );
    blob(
      Offset(size.width * 0.78, size.height * 0.94),
      0.65,
      colors.first,
      0.42,
    );
  }

  @override
  bool shouldRepaint(_MeshHighlightsPainter oldDelegate) =>
      oldDelegate.colors != colors;
}
