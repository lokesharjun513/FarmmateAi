import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';

import '../presentation/weather_condition_resolver.dart';

final bool _runningInFlutterTest = () {
  try {
    return Platform.environment.containsKey('FLUTTER_TEST');
  } catch (_) {
    return const bool.fromEnvironment('FLUTTER_TEST');
  }
}();

/// Reusable Meteocons Fill weather icon.
///
/// Main condition icons use vendored Lottie JSON (animated only while the
/// card is visible/active, the app is foregrounded, TickerMode is enabled
/// and reduced motion is off). Small icons and the failure fallback use the
/// vendored static SVG assets. Nothing is fetched at runtime.
class MeteoconsWeatherIcon extends StatefulWidget {
  const MeteoconsWeatherIcon({
    super.key,
    required this.slug,
    this.size = 108,
    this.animate = true,
    this.active = true,
    this.semanticLabel,
  });

  /// Exact Meteocons Fill slug, e.g. `clear-day` or `sunrise`.
  final String slug;
  final double size;
  final bool animate;

  /// Whether the owning card is on-screen/selected.
  final bool active;

  final String? semanticLabel;

  /// Test hook: allows lifecycle tests to observe Lottie `animate` true
  /// inside `flutter test` while other widget tests settle backgrounds.
  @visibleForTesting
  static bool? debugForceAnimationInTests;

  @override
  State<MeteoconsWeatherIcon> createState() => _MeteoconsWeatherIconState();
}

class _MeteoconsWeatherIconState extends State<MeteoconsWeatherIcon>
    with WidgetsBindingObserver {
  late AppLifecycleState _lifecycleState;

  @override
  void initState() {
    super.initState();
    _lifecycleState = WidgetsBinding.instance.lifecycleState ??
        AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != _lifecycleState) {
      setState(() => _lifecycleState = state);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _animationsAllowed {
    if (!widget.animate || !widget.active) return false;
    if (_lifecycleState != AppLifecycleState.resumed) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (MediaQuery.disableAnimationsOf(context)) return false;
    if (_runningInFlutterTest &&
        MeteoconsWeatherIcon.debugForceAnimationInTests != true) {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final slug = widget.slug;
    final lottiePath = meteoconsAssetPath(slug);
    final isLottie = lottiePath.endsWith('.json');
    final svgFallback = meteoconsFallbackSvgPath(slug);
    // Small icons use the static SVG asset by design.
    final preferSvg = !isLottie || (widget.size < 64 && !widget.animate);

    Widget content;
    if (!preferSvg) {
      final animate = _animationsAllowed;
      content = LottieBuilder.asset(
        lottiePath,
        key: ValueKey('meteocons_lottie_$slug'),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        animate: animate,
        repeat: animate,
        errorBuilder: (context, error, stackTrace) => _svg(svgFallback),
      );
    } else {
      content = _svg(isLottie ? svgFallback : lottiePath);
    }

    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: content,
        ),
      ),
    );
  }

  Widget _svg(String path) {
    return SvgPicture.asset(
      path,
      key: ValueKey('meteocons_svg_$path'),
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      placeholderBuilder: (context) => SizedBox(
        width: widget.size,
        height: widget.size,
      ),
    );
  }
}
