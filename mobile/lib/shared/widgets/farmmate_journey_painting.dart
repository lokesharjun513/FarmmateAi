import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/farmmate_theme.dart';

/// The cinematic FarmMate cartoon story and its text-free sunrise waiting frame.
///
/// The story (frames 0–5) plays once at the original pacing, then the static
/// golden sunrise frame remains visible while the backend is being waited on.
/// All localized text and animated leaf loading icons are rendered by Flutter
/// outside the artwork, so the final frame never embeds a single language.
class FarmMateJourneyPainting extends StatefulWidget {
  const FarmMateJourneyPainting({
    super.key,
    this.bundle,
    this.errorBuilder,
    this.onStoryComplete,
    this.paused = false,
    this.enabled = true,
    this.forceSunrise = false,
    this.maxWidth = 420,
    this.maxHeight = 320,
  });

  static const String storyAsset =
      'assets/animations/farmmate_journey_story.webp';
  static const String sunriseAsset =
      'assets/animations/farmmate_sunrise_waiting.webp';

  /// 15 story frames at the cartoon GIF's original 650ms per frame;
  /// frame 16 (the text-free golden sunrise) is the static waiting scene.
  static const int storyFrameCount = 15;
  static const Duration storyFrameDuration = Duration(milliseconds: 650);
  static const Duration storyDuration = Duration(milliseconds: 9750);
  static const double aspectRatio = 1;

  final AssetBundle? bundle;
  final ImageErrorWidgetBuilder? errorBuilder;
  final VoidCallback? onStoryComplete;
  final bool paused;

  /// When false (permission dialogs active), the story timeline never starts
  /// and no frames advance.
  final bool enabled;

  /// Backend readiness confirmed: immediately switch to the static sunrise
  /// artwork without showing another story frame.
  final bool forceSunrise;
  final double maxWidth;
  final double maxHeight;

  @override
  State<FarmMateJourneyPainting> createState() =>
      FarmMateJourneyPaintingState();
}

class FarmMateJourneyPaintingState extends State<FarmMateJourneyPainting>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  bool _storyDone = false;
  bool _inForeground = true;
  bool _reduceMotion = false;
  bool _tickersEnabled = true;
  bool _completionReported = false;

  @visibleForTesting
  bool get isAnimating => _controller.isAnimating;

  @visibleForTesting
  bool get isStoryComplete => _storyDone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: FarmMateJourneyPainting.storyDuration,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _completeStory();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (widget.forceSunrise) _completeStory();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(FarmMateJourneyPainting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.forceSunrise && !oldWidget.forceSunrise) _completeStory();
    if (oldWidget.paused != widget.paused ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.forceSunrise != widget.forceSunrise) {
      _syncPlayback();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inForeground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    _syncPlayback();
  }

  void _completeStory() {
    if (_storyDone) return;
    _storyDone = true;
    if (!_completionReported) {
      _completionReported = true;
      final callback = widget.onStoryComplete;
      if (callback != null) {
        // Defer so reduced-motion completion during didChangeDependencies
        // never calls setState on the parent mid-build.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) callback();
        });
      }
    }
  }

  void _syncPlayback() {
    if (!mounted) return;
    final shouldPlay =
        widget.enabled &&
        !_storyDone &&
        !_reduceMotion &&
        !widget.paused &&
        _inForeground &&
        _tickersEnabled &&
        !WidgetsBinding.instance.lifecycleState.isBackground;

    if (!shouldPlay) {
      if (_controller.isAnimating) _controller.stop();
      if (_reduceMotion) _completeStory();
      return;
    }
    if (!_controller.isAnimating) {
      unawaited(_controller.forward(from: _controller.value));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.colors;
    final error =
        widget.errorBuilder ??
        (context, _, _) => Image.asset(
          FarmMateJourneyPainting.sunriseAsset,
          key: const Key('farmmate_sunrise_fallback'),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        );

    return RepaintBoundary(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.maxWidth,
            maxHeight: widget.maxHeight,
          ),
          child: AspectRatio(
            aspectRatio: FarmMateJourneyPainting.aspectRatio,
            child: _painting(dark, colors, error),
          ),
        ),
      ),
    );
  }

  Widget _painting(
    bool dark,
    FarmMateColors colors,
    ImageErrorWidgetBuilder error,
  ) {
    final image = (_storyDone || _reduceMotion || widget.forceSunrise)
        ? Image.asset(
            FarmMateJourneyPainting.sunriseAsset,
            bundle: widget.bundle,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: error,
          )
        : TickerMode(
            enabled:
                widget.enabled &&
                !widget.paused &&
                _inForeground &&
                !_reduceMotion,
            child: Image.asset(
              FarmMateJourneyPainting.storyAsset,
              bundle: widget.bundle,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              filterQuality: FilterQuality.high,
              errorBuilder: error,
            ),
          );

    if (!dark) return image;

    // Dark mode: fade the white painted paper boundary smoothly into the dark
    // canvas with a radial alpha mask, keeping the illustration vivid.
    return ShaderMask(
      shaderCallback: (bounds) => RadialGradient(
        center: Alignment.center,
        radius: 0.72,
        colors: [Colors.white, Colors.white.withValues(alpha: 0)],
        stops: const [0.62, 1],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(
          colors.systemBackground.withValues(alpha: 0.10),
          BlendMode.multiply,
        ),
        child: image,
      ),
    );
  }
}

extension on AppLifecycleState? {
  bool get isBackground =>
      this == AppLifecycleState.paused ||
      this == AppLifecycleState.hidden ||
      this == AppLifecycleState.detached;
}
