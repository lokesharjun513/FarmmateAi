import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/dashboard_tokens.dart';
import '../../app/theme/farmmate_theme.dart';

/// Staggered green leaf loading cue for the cinematic connection experience.
///
/// One shared ticker drives all four leaves with a gentle ease-in-out wave;
/// under reduced motion they render as a calm static row.
class LeafLoadingIcons extends StatefulWidget {
  const LeafLoadingIcons({
    super.key,
    this.active = true,
    this.color,
    this.count = 4,
  });

  final bool active;
  final Color? color;
  final int count;

  @override
  State<LeafLoadingIcons> createState() => _LeafLoadingIconsState();
}

class _LeafLoadingIconsState extends State<LeafLoadingIcons>
    with SingleTickerProviderStateMixin {
  static const _cycle = Duration(milliseconds: 1800);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _cycle,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (widget.active && !reduceMotion && !_controller.isAnimating && mounted) {
      unawaited(_controller.repeat());
    } else if ((!widget.active || reduceMotion) && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(LeafLoadingIcons oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      unawaited(_controller.repeat());
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final green =
        widget.color ??
        (colors.isDark
            ? DashboardTokens.dark.paddy
            : DashboardTokens.light.paddy);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label: 'Loading FarmMate',
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.count; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              _Leaf(
                color: green,
                opacity: _leafOpacity(i, reduceMotion),
                offsetY: _leafOffset(i, reduceMotion),
              ),
            ],
          ],
        ),
      ),
    );
  }

  double _leafOpacity(int index, bool reduceMotion) {
    if (reduceMotion || !widget.active) return 0.85 - index * 0.12;
    final phase = ((_controller.value + index * 0.18) % 1);
    final wave = 0.5 - 0.5 * math.cos(phase * math.pi * 2);
    return 0.28 + 0.72 * wave;
  }

  double _leafOffset(int index, bool reduceMotion) {
    if (reduceMotion || !widget.active) return 0;
    final phase = ((_controller.value + index * 0.18) % 1);
    return -4 * (0.5 - 0.5 * math.cos(phase * math.pi * 2));
  }
}

class _Leaf extends StatelessWidget {
  const _Leaf({
    required this.color,
    required this.opacity,
    required this.offsetY,
  });

  final Color color;
  final double opacity;
  final double offsetY;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, offsetY),
        child: CustomPaint(
          size: const Size.square(28),
          painter: _LeafPainter(color),
        ),
      ),
    );
  }
}

class _LeafPainter extends CustomPainter {
  _LeafPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final vein = Paint()
      ..color = AppColors.primaryDark.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    // Tip at top-right, base at bottom-left with a gentle organic leaf curve.
    final path = Path()
      ..moveTo(w * 0.10, h * 0.88)
      ..cubicTo(w * 0.04, h * 0.44, w * 0.34, h * 0.08, w * 0.90, h * 0.12)
      ..cubicTo(w * 0.92, h * 0.62, w * 0.56, h * 0.94, w * 0.10, h * 0.88)
      ..close();
    canvas.drawPath(path, fill);
    canvas.drawLine(
      Offset(w * 0.14, h * 0.84),
      Offset(w * 0.82, h * 0.20),
      vein,
    );
  }

  @override
  bool shouldRepaint(covariant _LeafPainter oldDelegate) =>
      oldDelegate.color != color;
}
