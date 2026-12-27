import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoicePhase { preparing, listening, finishing, ready, error, closed }

const offlineSpeechOnly = bool.fromEnvironment('OFFLINE_SPEECH_ONLY');

String? recognitionLocale(
  String language,
  Iterable<String> locales, {
  bool tryOnline = false,
}) {
  final code = switch (language) {
    'Telugu' => 'te',
    'Hindi' => 'hi',
    'English' => 'en',
    _ => null,
  };
  if (code == null) return null;
  String normalize(String id) => id.replaceAll('_', '-').toLowerCase();
  return locales.where((id) => normalize(id) == '$code-in').firstOrNull ??
      locales
          .where((id) => normalize(id).split('-').first == code)
          .firstOrNull ??
      (tryOnline ? '$code-IN' : null);
}

Future<PermissionStatus> _permission() async {
  // On iOS the recognizer owns the speech and microphone prompts.
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return PermissionStatus.granted;
  }
  return Permission.microphone.request();
}

class Dictation extends ChangeNotifier {
  Dictation(
    this.language, {
    SpeechToText? speech,
    this.permission = _permission,
  }) : speech = speech ?? SpeechToText();
  final String language;
  final SpeechToText speech;
  final Future<PermissionStatus> Function() permission;
  final level = ValueNotifier(0.0);
  final seconds = ValueNotifier(0);
  VoicePhase phase = VoicePhase.ready;
  String transcript = '', error = '', _prefix = '';
  bool settings = false;
  Timer? _timer;
  Timer? _timeout;
  int _generation = 0;
  bool get busy =>
      phase == VoicePhase.preparing || phase == VoicePhase.finishing;
  bool get listening => phase == VoicePhase.listening;
  bool get active => busy || listening;
  String merge(String draft) => transcript.isEmpty
      ? draft
      : '$draft${draft.isEmpty || draft.endsWith(' ') ? '' : ' '}$transcript';

  Future<void> start() async {
    if (active || phase == VoicePhase.closed) return;
    final id = ++_generation;
    bool valid() => id == _generation && active;
    settings = false;
    error = '';
    _prefix = transcript;
    seconds.value = 0;
    phase = VoicePhase.preparing;
    notifyListeners();
    try {
      final access = await permission();
      if (!valid()) return;
      if (!access.isGranted) {
        settings = access.isPermanentlyDenied || access.isRestricted;
        _finish(
          settings
              ? 'Allow microphone access in Settings.'
              : 'Microphone access was denied. Tap Start to try again.',
        );
        return;
      }
      _timeout = Timer(const Duration(seconds: 12), () {
        if (valid()) _finish('Speech service timed out. Please retry.');
      });
      final available = await speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!valid()) return;
      if (!available) {
        settings = defaultTargetPlatform == TargetPlatform.iOS;
        _finish(
          'Speech recognition unavailable. Check speech permissions and installed services.',
        );
        return;
      }
      // Android 13+ reports only on-device models through locales(). The
      // default network-capable recognizer can support additional languages.
      final android =
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      final locales = await speech.locales().timeout(
        const Duration(seconds: 4),
        onTimeout: () => const <LocaleName>[],
      );
      if (!valid()) return;
      final locale = recognitionLocale(
        language,
        locales.map((item) => item.localeId),
        tryOnline: android && !offlineSpeechOnly,
      );
      if (locale == null) {
        _finish('Install $language speech recognition on this device.');
        return;
      }
      // initialize is cached by the plugin. Bind listeners to this session.
      speech.errorListener = (e) {
        if (!valid()) return;
        final message = e.errorMsg;
        settings = message.contains('permission');
        _finish(switch (message) {
          'error_language_not_supported' || 'error_language_unavailable' =>
            offlineSpeechOnly
                ? 'Install $language offline speech recognition.'
                : 'Install $language speech recognition or enable online recognition.',
          'error_no_match' ||
          'error_speech_timeout' => 'No speech detected. Please try again.',
          'error_network' ||
          'error_network_timeout' ||
          'error_server' => 'Check your connection and try speaking again.',
          'error_permission' || 'error_insufficient_permissions' =>
            'Allow microphone and speech access in Settings.',
          _ => 'Speech recognition unavailable. Please try again.',
        });
      };
      speech.statusListener = (status) {
        if (!valid()) return;
        if (status == SpeechToText.listeningStatus &&
            phase == VoicePhase.preparing) {
          phase = VoicePhase.listening;
          _timer = Timer.periodic(const Duration(seconds: 1), (t) {
            seconds.value = t.tick;
            if (t.tick >= 60) stop();
          });
          _timeout?.cancel();
          notifyListeners();
        } else if (status == SpeechToText.doneStatus) {
          _finish();
        } else if (status == SpeechToText.notListeningStatus && listening) {
          _finishing();
        }
      };
      _timeout?.cancel();
      _timeout = Timer(const Duration(seconds: 8), () {
        if (valid()) _finish('Recognition timed out. Please retry.');
      });
      await speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: locale,
          partialResults: true,
          onDevice: offlineSpeechOnly,
          listenMode: ListenMode.dictation,
          pauseFor: const Duration(seconds: 6),
        ),
        onSoundLevelChange: (db) {
          if (!valid() || !listening || !db.isFinite) return;
          final input = defaultTargetPlatform == TargetPlatform.iOS
              ? (db + 55) / 45
              : (db + 2) / 12;
          level.value = .68 * level.value + .32 * input.clamp(0, 1);
        },
        onResult: (result) {
          if (!valid()) return;
          final words = result.recognizedWords.trim();
          if (words.isNotEmpty) transcript = '$_prefix $words'.trim();
          if (result.finalResult) {
            _finish();
          } else {
            notifyListeners();
          }
        },
      );
    } catch (_) {
      if (valid()) {
        _finish('Speech service could not start. Check microphone access.');
      }
    }
  }

  void _finishing() {
    phase = VoicePhase.finishing;
    _timer?.cancel();
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 3), () => _finish());
    notifyListeners();
  }

  Future<void> stop() async {
    if (!listening) return;
    _finishing();
    try {
      await speech.stop();
    } catch (_) {
      if (phase == VoicePhase.finishing) {
        _finish('Could not finish recognition.');
      }
    }
  }

  void _finish([String? problem]) {
    if (!active) return;
    _release();
    error =
        problem ??
        (transcript == _prefix ? 'No speech detected. Please try again.' : '');
    phase = error.isEmpty ? VoicePhase.ready : VoicePhase.error;
    notifyListeners();
  }

  void _release() {
    _generation++;
    _timer?.cancel();
    _timeout?.cancel();
    level.value = 0;
    speech.statusListener = null;
    speech.errorListener = null;
    if (speech.isAvailable) {
      unawaited(speech.cancel().catchError((Object _) {}));
    }
  }

  void cancel() {
    if (phase == VoicePhase.closed) return;
    if (active) _release();
    phase = VoicePhase.closed;
    transcript = '';
  }

  @override
  void dispose() {
    cancel();
    level.dispose();
    seconds.dispose();
    super.dispose();
  }
}
