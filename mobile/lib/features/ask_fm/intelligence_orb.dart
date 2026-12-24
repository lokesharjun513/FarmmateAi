import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app/theme/intelligence_tokens.dart';
import '../dashboard/presentation/liquid/liquid_header.dart';

enum IntelligenceState {
  idle,
  listening,
  processing,
  thinking,
  speaking,
  completed,
  error,
}

class BrandMark extends StatelessWidget {
  const BrandMark(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const FittedBox(child: FarmMateBrandTile()),
  );
}

class IntelligenceOrb extends StatefulWidget {
  const IntelligenceOrb({
    super.key,
    this.size = 126,
    this.state = IntelligenceState.idle,
    this.level,
  });
  final double size;
  final IntelligenceState state;
  final ValueNotifier<double>? level;
  @override
  State<IntelligenceOrb> createState() => _OrbState();
}

class _OrbState extends State<IntelligenceOrb>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);
  Timer? _rest;
  bool _animate = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _run();
  }

  @override
  void didUpdateWidget(IntelligenceOrb old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _run();
  }

  void _run() {
    _rest?.cancel();
    _phase.stop();
    if (!_animate) {
      _phase.value = 0;
      return;
    }
    if (widget.state == IntelligenceState.idle ||
        widget.state == IntelligenceState.completed ||
        widget.state == IntelligenceState.error) {
      _phase.duration = const Duration(milliseconds: 3400);
      _phase.forward(from: 0).then((_) {
        if (mounted && widget.state != IntelligenceState.error) {
          _rest = Timer(const Duration(milliseconds: 850), _run);
        }
      });
    } else {
      _phase.repeat(
        period: Duration(
          milliseconds: widget.state == IntelligenceState.speaking
              ? 1500
              : 2600,
        ),
      );
    }
  }

  @override
  void dispose() {
    _rest?.cancel();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        painter: _Halo(_phase, widget.state, _animate ? widget.level : null),
        child: Center(
          child: AnimatedBuilder(
            animation: _phase,
            child: BrandMark(widget.size * .49),
            builder: (_, child) => Transform.translate(
              offset: Offset(
                0,
                widget.size * .012 * (math.cos(_phase.value * 2 * math.pi) - 1),
              ),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Halo extends CustomPainter {
  _Halo(this.phase, this.state, this.level)
    : super(repaint: Listenable.merge([phase, level]));
  final Animation<double> phase;
  final IntelligenceState state;
  final ValueNotifier<double>? level;
  @override
  void paint(Canvas canvas, Size size) {
    final t = phase.value * 2 * math.pi;
    final pulse = (1 - math.cos(t)) / 2;
    final volume = state == IntelligenceState.listening
        ? level?.value ?? 0
        : 0.0;
    final color = state == IntelligenceState.error
        ? IntelligenceTokens.gold
        : IntelligenceTokens.mint;
    final center = size.center(Offset.zero);
    final r = size.width * (.42 + .028 * pulse + .05 * volume);
    final rect = Rect.fromCircle(center: center, radius: r);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: .46 + .3 * volume),
            color.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final flowing =
        state == IntelligenceState.processing ||
        state == IntelligenceState.thinking;
    ring.shader = SweepGradient(
      transform: GradientRotation(t),
      colors: [
        color.withValues(alpha: .16),
        color.withValues(alpha: flowing ? .95 : .45 + volume * .5),
        IntelligenceTokens.green.withValues(alpha: .23),
        color.withValues(alpha: .16),
      ],
    ).createShader(rect);
    canvas.drawCircle(center, r * .82, ring);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-t);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: r * 2,
        height: r * (1.87 + .08 * pulse),
      ),
      ring,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Halo old) =>
      old.state != state || old.level != level || old.phase != phase;
}
