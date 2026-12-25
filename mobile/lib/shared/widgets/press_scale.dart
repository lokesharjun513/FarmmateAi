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
  const PressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = 0.96,
  });

  final bool enabled;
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
  int? _pointer;
  // Hit testing dispatches to the deepest surface first (e.g. refresh
  // inside weather). Do not also shrink the parent card.
  static final _claimed = <int>{};
  Offset _origin = Offset.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _controller.value = 1;
  }

  @override
  void dispose() {
    _claimed.remove(_pointer);
    _controller.dispose();
    super.dispose();
  }

  void _pressIn(PointerDownEvent event) {
    if (_reduceMotion || !widget.enabled || _pointer != null) return;
    if (!_claimed.add(event.pointer)) return;
    _pointer = event.pointer;
    _origin = event.position;
    _controller.animateTo(
      widget.pressedScale,
      duration: _pressInDuration,
      curve: Curves.easeOutCubic,
    );
  }

  void _release(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _claimed.remove(event.pointer);
    _pointer = null;
    if (_reduceMotion) {
      _controller.value = 1;
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        _releaseSpring,
        _controller.value,
        1,
        _controller.velocity.clamp(-0.4, 0.4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      // Translucent so the press effect still works over inert gaps while
      // never blocking the child's own gestures.
      behavior: HitTestBehavior.translucent,
      onPointerDown: _pressIn,
      onPointerMove: (event) {
        if ((event.position - _origin).distanceSquared > 18 * 18) {
          _release(event);
        }
      },
      onPointerUp: _release,
      onPointerCancel: _release,
      child: ScaleTransition(scale: _controller, child: widget.child),
    );
  }
}
