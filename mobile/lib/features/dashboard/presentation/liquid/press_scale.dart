import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Apple-style press feedback for interactive surfaces.
///
/// Scales the child down quickly on touch and releases it with a spring.
/// Uses a [Listener] (not a gesture recognizer) so it composes with the
/// child's own [InkWell]/[GestureDetector] without stealing taps.
///
/// Motion is skipped when the platform asks for reduced motion
/// ([MediaQuery.disableAnimationsOf]).
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.pressedScale = 0.97});

  final Widget child;
  final double pressedScale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  static const Duration _pressInDuration = Duration(milliseconds: 90);

  static const SpringDescription _releaseSpring = SpringDescription(
    mass: 1,
    stiffness: 350,
    damping: 26,
  );

  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pressIn() {
    if (_reduceMotion) return;
    _controller.animateTo(
      widget.pressedScale,
      duration: _pressInDuration,
      curve: Curves.easeOut,
    );
  }

  void _release() {
    if (_reduceMotion) {
      _controller.value = 1;
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        _releaseSpring,
        _controller.value,
        1,
        _controller.velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      // Translucent so the press effect still works over inert gaps while
      // never blocking the child's own gestures.
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _pressIn(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: ScaleTransition(scale: _controller, child: widget.child),
    );
  }
}
