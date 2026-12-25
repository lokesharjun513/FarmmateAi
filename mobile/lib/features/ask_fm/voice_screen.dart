import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../app/theme/intelligence_tokens.dart';
import '../../core/session/auth_session.dart';
import 'dictation.dart';
import 'intelligence_orb.dart';

class VoiceScreen extends StatefulWidget {
  const VoiceScreen({
    super.key,
    required this.language,
    required this.farm,
    required this.draft,
    this.dictation,
  });
  final String language, farm, draft;
  final Dictation? dictation;
  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen>
    with SingleTickerProviderStateMixin {
  late final voice = widget.dictation ?? Dictation(widget.language);
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onPause: _dismiss);
    AuthSession.instance.addListener(_dismiss);
    voice.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) voice.start();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
    if (ModalRoute.isCurrentOf(context) == false) voice.cancel();
  }

  void _sync() {
    if (voice.listening &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled) {
      if (!motion.isAnimating) motion.repeat();
    } else {
      motion.stop();
    }
  }

  void _dismiss([String? result]) {
    if (!mounted || voice.phase == VoicePhase.closed) return;
    voice.cancel();
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, result);
    }
  }

  @override
  void dispose() {
    lifecycle.dispose();
    AuthSession.instance.removeListener(_dismiss);
    voice.dispose();
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
    child: _voicePage(),
  );

  Widget _voicePage() => PopScope<String>(
    onPopInvokedWithResult: (popped, _) {
      if (popped) voice.cancel();
    },
    child: Scaffold(
      backgroundColor: IntelligenceTokens.forest,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListenableBuilder(
              listenable: voice,
              builder: (context, _) {
                final state = switch (voice.phase) {
                  VoicePhase.listening => IntelligenceState.listening,
                  VoicePhase.error => IntelligenceState.error,
                  VoicePhase.ready => IntelligenceState.completed,
                  _ => IntelligenceState.processing,
                };
                final status = switch (voice.phase) {
                  VoicePhase.listening => 'Listening…',
                  VoicePhase.finishing => 'Finishing…',
                  VoicePhase.ready => 'Ready to review',
                  VoicePhase.error => voice.error,
                  _ => 'Preparing microphone…',
                };
                return Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            children: [
                              Text(
                                '${widget.farm}  ·  ${widget.language}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: IntelligenceTokens.glow,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 26),
                              IntelligenceOrb(
                                size: math.min(
                                  MediaQuery.sizeOf(context).width * .57,
                                  226,
                                ),
                                state: state,
                                level: voice.level,
                              ),
                              const SizedBox(height: 16),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  status,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 21,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              if (voice.settings)
                                TextButton(
                                  onPressed: openAppSettings,
                                  child: const Text(
                                    'Open settings',
                                    style: TextStyle(
                                      color: IntelligenceTokens.mint,
                                    ),
                                  ),
                                ),
                              ValueListenableBuilder(
                                valueListenable: voice.seconds,
                                builder: (_, n, _) => Text(
                                  '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}',
                                  style: const TextStyle(
                                    color: IntelligenceTokens.mint,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: const Size(258, 74),
                                  painter: _Wave(
                                    motion,
                                    voice.level,
                                    MediaQuery.disableAnimationsOf(context),
                                  ),
                                ),
                              ),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .06),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxHeight: 170,
                                  ),
                                  child: SingleChildScrollView(
                                    reverse: true,
                                    child: Text(
                                      voice.transcript.isEmpty
                                          ? 'Your words will appear here.'
                                          : voice.transcript,
                                      style: TextStyle(
                                        color: voice.transcript.isEmpty
                                            ? Colors.white70
                                            : Colors.white,
                                        fontSize: 18,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 18),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: _dismiss,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              child: const Text('Cancel'),
                            ),
                          ),
                          IconButton.filled(
                            tooltip: voice.listening
                                ? 'Stop listening'
                                : 'Start listening',
                            onPressed: voice.busy
                                ? null
                                : voice.listening
                                ? voice.stop
                                : voice.start,
                            style: IconButton.styleFrom(
                              backgroundColor: IntelligenceTokens.mint,
                              foregroundColor: IntelligenceTokens.forest,
                              disabledBackgroundColor: Colors.white24,
                              fixedSize: const Size.square(68),
                            ),
                            icon: Icon(
                              voice.listening
                                  ? Icons.stop_rounded
                                  : Icons.mic_rounded,
                              size: 32,
                            ),
                          ),
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: IntelligenceTokens.mint,
                                disabledForegroundColor: Colors.white38,
                              ),
                              onPressed: voice.transcript.isEmpty || voice.busy
                                  ? null
                                  : () => _dismiss(voice.merge(widget.draft)),
                              child: const Text('Done'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

class _Wave extends CustomPainter {
  _Wave(this.phase, this.level, this.reduce)
    : super(repaint: Listenable.merge([phase, level]));
  final Animation<double> phase;
  final ValueNotifier<double> level;
  final bool reduce;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = IntelligenceTokens.mint
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 33; i++) {
      final x = (i + .5) / 33;
      final wave = reduce
          ? .6
          : (1 + math.cos(phase.value * math.pi * 2 + i * .79)) / 2;
      final height =
          1.0 +
          math.sin(x * math.pi) * (wave * 2 + level.value * (10 + 20 * wave));
      final center = Offset(x * size.width, size.height / 2);
      canvas.drawLine(
        center.translate(0, -height),
        center.translate(0, height),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(_Wave old) =>
      old.reduce != reduce || old.level != level || old.phase != phase;
}
