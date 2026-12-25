import 'package:flutter/material.dart';

abstract final class FarmMotion {
  static const standard = Duration(milliseconds: 240);
  static const enter = Curves.easeOutCubic;
  static const exit = Curves.easeIn;
  static const stepMs = 32;
  static const maxDelayMs = 160;

  static Duration duration(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : standard;

  static AnimationStyle menu(BuildContext context) => AnimationStyle(
    duration: duration(context),
    reverseDuration: duration(context),
    curve: enter,
    reverseCurve: exit.flipped,
  );
}

class FarmPageTransition extends PageTransitionsBuilder {
  const FarmPageTransition();

  @override
  Duration get transitionDuration => FarmMotion.standard;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return FarmEntrance(animation: animation, child: child);
  }
}

class FarmEntrance extends StatefulWidget {
  const FarmEntrance({
    super.key,
    required this.animation,
    required this.child,
    this.begin = const Offset(0, .018),
  });
  final Offset begin;
  final Animation<double> animation;
  final Widget child;

  @override
  State<FarmEntrance> createState() => _FarmEntranceState();
}

class _FarmEntranceState extends State<FarmEntrance> {
  CurvedAnimation _progress() => CurvedAnimation(
    parent: widget.animation,
    curve: FarmMotion.enter,
    reverseCurve: FarmMotion.exit.flipped,
  );
  late CurvedAnimation progress = _progress();

  @override
  void didUpdateWidget(FarmEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      progress.dispose();
      progress = _progress();
    }
  }

  @override
  void dispose() {
    progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double> motion = MediaQuery.disableAnimationsOf(context)
        ? kAlwaysCompleteAnimation
        : progress;
    return FadeTransition(
      opacity: motion,
      child: SlideTransition(
        position: Tween(begin: widget.begin, end: Offset.zero).animate(motion),
        child: widget.child,
      ),
    );
  }
}

/// Only the first six positions animate, once per scrollable lifetime.
class ListEntrance extends StatefulWidget {
  const ListEntrance({super.key, required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<ListEntrance> createState() => _ListEntranceState();
}

class _ListEntranceState extends State<ListEntrance> {
  static final _seen = Expando<Set<int>>();
  bool? _play;

  @override
  Widget build(BuildContext context) {
    final delay = widget.index * FarmMotion.stepMs;
    if (MediaQuery.disableAnimationsOf(context) ||
        delay > FarmMotion.maxDelayMs) {
      _play = false;
    }
    final scroll = Scrollable.maybeOf(context);
    _play ??=
        scroll == null ||
        (!scroll.position.isScrollingNotifier.value &&
            (_seen[scroll] ??= <int>{}).add(widget.index));
    if (!_play!) return widget.child;
    final total = delay + FarmMotion.standard.inMilliseconds;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: FarmMotion.enter),
      tween: Tween(begin: 0, end: 1),
      child: widget.child,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}
