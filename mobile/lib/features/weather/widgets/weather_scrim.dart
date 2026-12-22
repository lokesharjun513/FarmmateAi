import 'package:flutter/material.dart';

import '../presentation/weather_visual_theme.dart';

/// Light scrim overlay for the Weather Details background.
///
/// Replaces the previous heavy black gradient (top 0.22 / bottom 0.38)
/// with a much subtler layer so that the mesh gradients remain vibrant
/// and text contrast is achieved via localized glass cards rather than
/// a global dark veil.
class WeatherScrim extends StatelessWidget {
  const WeatherScrim({super.key, required this.theme});

  final WeatherVisualTheme theme;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: theme.scrimTopAlpha * 0.35),
            Colors.transparent,
            Colors.black.withValues(alpha: theme.scrimBottomAlpha * 0.25),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
    );
  }
}
