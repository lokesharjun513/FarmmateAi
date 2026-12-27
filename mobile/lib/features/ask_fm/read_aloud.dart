import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:markdown/markdown.dart' as md;

import 'dictation.dart' show offlineSpeechOnly;

String spokenText(String markdown) {
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(markdown.split('\n'));
  String clean(md.Node node) {
    if (node is! md.Element) return node.textContent;
    if (node.tag == 'pre' || node.tag == 'img') return '';
    final content = node.children?.map(clean).join() ?? '';
    return switch (node.tag) {
      'td' || 'th' => '$content, ',
      'li' ||
      'p' ||
      'tr' ||
      'br' ||
      'h1' ||
      'h2' ||
      'h3' ||
      'h4' ||
      'h5' ||
      'h6' => '$content\n',
      _ => content,
    };
  }

  return nodes
      .map(clean)
      .join('\n')
      .replaceAll(RegExp(r'(?:https?://|www\.)\S+'), '')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\s*\n\s*'), '\n')
      .trim();
}

String responseLocale(String text) {
  final te = RegExp(r'[\u0c00-\u0c7f]').allMatches(text).length;
  final hi = RegExp(r'[\u0900-\u097f]').allMatches(text).length;
  final en = RegExp('[a-zA-Z]').allMatches(text).length;
  if (en >= te && en >= hi) return 'en-IN';
  return te > hi ? 'te-IN' : 'hi-IN';
}

class ReadAloud extends ChangeNotifier {
  ReadAloud(this.report, {this._engine});
  final ValueChanged<String> report;
  FlutterTts? _engine;
  Object? active;
  bool paused = false;
  bool preparing = false;
  int _token = 0;
  String _remaining = '';
  int _offset = 0;

  Future<void> stop() async {
    _token++;
    if (active == null) return;
    active = null;
    paused = false;
    preparing = false;
    notifyListeners();
    try {
      await _engine?.stop();
    } catch (_) {
      /* The platform may already be detached. */
    }
  }

  Future<void> play(Object message, String markdown) async {
    final previous = stop();
    final id = _token;
    await previous;
    if (id != _token) return;
    _remaining = spokenText(markdown);
    if (_remaining.isEmpty) {
      report('No readable text in this answer.');
      return;
    }
    active = message;
    preparing = true;
    notifyListeners();
    try {
      final tts = _engine ??= FlutterTts();
      final locale = responseLocale(_remaining);
      String? voice;
      for (final tag in [
        locale,
        if (locale == 'en-IN') ...['en-US', 'en-GB'],
      ]) {
        final available = await tts.isLanguageAvailable(tag);
        if (id != _token) return;
        if (available == true) {
          voice = tag;
          break;
        }
      }
      if (voice == null || await tts.setLanguage(voice) != 1) {
        if (id == _token) {
          _fail('Install a $locale voice in text-to-speech settings.');
        }
        return;
      }
      if (offlineSpeechOnly) {
        final voices = await tts.getVoices as List;
        if (id != _token) return;
        final language = voice.split('-').first;
        final local = voices.whereType<Map>().where((item) {
          final tag = (item['locale'] as String?)?.replaceAll('_', '-');
          return item['name'] is String &&
              item['network_required'] == '0' &&
              tag?.split('-').first == language &&
              !(item['features']?.toString().contains('notInstalled') ?? false);
        }).firstOrNull;
        if (local == null ||
            await tts.setVoice({
                  'name': local['name'] as String,
                  'locale': local['locale'] as String,
                }) !=
                1) {
          if (id == _token) {
            _fail('Install a $locale offline text-to-speech voice.');
          }
          return;
        }
      }
      if (id != _token) return;
      await tts.awaitSpeakCompletion(true);
      if (id != _token) return;
      preparing = false;
      notifyListeners();
      await _speak(id);
    } catch (_) {
      if (id == _token) _fail('Read aloud is unavailable on this device.');
    }
  }

  void _fail(String reason) {
    stop();
    report(reason);
  }

  // Stay below Android's utterance limit. Resume at the last reported word;
  // engines without range callbacks restart only the current short segment.
  Future<void> _speak(int id) async {
    final engine = _engine!;
    engine.setErrorHandler((_) {
      if (id == _token) _fail('Voice playback failed. Check installed voices.');
    });
    engine.setProgressHandler((_, start, _, _) {
      if (id == _token) _offset = start;
    });
    try {
      while (_remaining.isNotEmpty && id == _token) {
        _offset = 0;
        var end = _remaining.length;
        if (end > 450) {
          end = _remaining.lastIndexOf(RegExp(r'\s'), 450);
          if (end <= 0) end = _remaining.characters.take(200).toString().length;
        }
        final result = await engine.speak(_remaining.substring(0, end));
        if (id != _token) return;
        if (result != 1) {
          _fail('Voice playback stopped unexpectedly.');
          return;
        }
        _remaining = _remaining.substring(end).trimLeft();
      }
      if (id == _token) {
        active = null;
        _token++;
        notifyListeners();
      }
    } catch (_) {
      if (id == _token) _fail('Voice playback failed.');
    }
  }

  Future<void> togglePause() async {
    if (active == null || preparing) return;
    if (paused) {
      paused = false;
      notifyListeners();
      await _speak(++_token);
    } else {
      final id = ++_token;
      _remaining = _remaining.substring(_offset.clamp(0, _remaining.length));
      paused = true;
      notifyListeners();
      try {
        await _engine?.stop();
      } catch (_) {
        if (id == _token) _fail('Could not pause playback.');
      }
    }
  }

  @override
  void dispose() {
    stop();
    _engine?.setErrorHandler((_) {});
    _engine?.setProgressHandler((_, _, _, _) {});
    super.dispose();
  }
}
