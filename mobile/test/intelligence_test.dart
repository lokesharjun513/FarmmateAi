import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/ask_fm/ask_fm_screen.dart';
import 'package:mobile/features/ask_fm/dictation.dart';
import 'package:mobile/features/ask_fm/read_aloud.dart';
import 'package:mobile/features/ask_fm/voice_screen.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'fake_farm_repository.dart';
import 'ask_fm_test.dart' show FakeAskFmRepository, setPhoneSize;

class _Mic extends Fake implements SpeechToText {
  @override
  SpeechStatusListener? statusListener;
  @override
  SpeechErrorListener? errorListener;
  @override
  bool isAvailable = false;
  int cancellations = 0;
  late SpeechResultListener result;
  late SpeechSoundLevelChange level;
  @override
  Future<List<LocaleName>> locales() async => [LocaleName('te_IN', 'Telugu')];
  @override
  Future<void> cancel() async {
    cancellations++;
  }

  @override
  Future<void> stop() async {
    statusListener!('notListening');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #initialize) {
      return Future.value(isAvailable = true);
    }
    if (invocation.memberName == #listen) {
      result = invocation.namedArguments[#onResult];
      level = invocation.namedArguments[#onSoundLevelChange];
      statusListener!('listening');
      return Future.value();
    }
    return super.noSuchMethod(invocation);
  }

  void words(String text, {bool done = false}) => result(
    SpeechRecognitionResult([
      SpeechRecognitionWords(text, null, 1),
    ], done ? ResultType.finalResult.value : ResultType.partial.value),
  );
}

class _Speaker extends Fake implements FlutterTts {
  bool available = true;
  String? locale;
  int stops = 0;
  final calls = <Completer<int>>[];
  @override
  Future<bool> isLanguageAvailable(String language) async => available;
  @override
  Future<int> setLanguage(String language) async {
    locale = language;
    return 1;
  }

  @override
  Future<int> awaitSpeakCompletion(bool awaitCompletion) async => 1;
  @override
  Future<int> speak(String text, {bool focus = false}) {
    calls.add(Completer<int>());
    return calls.last.future;
  }

  @override
  Future<int> stop() async => ++stops;
  @override
  void setErrorHandler(ErrorHandler handler) {}
  @override
  void setProgressHandler(ProgressHandler callback) {}
}

void main() {
  testWidgets(
    'logout while microphone permission is pending cannot reopen the mic',
    (tester) async {
      final mic = _Mic();
      final access = Completer<PermissionStatus>();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (_) => VoiceScreen(
                    language: 'Telugu',
                    farm: 'Rice',
                    draft: 'Private draft',
                    dictation: Dictation(
                      'Telugu',
                      speech: mic,
                      permission: () => access.future,
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      AuthSession.reset();
      access.complete(PermissionStatus.granted);
      await tester.pumpAndSettle();
      expect(mic.isAvailable, isFalse);
      expect(find.byType(VoiceScreen), findsNothing);
    },
  );
  test(
    'a missing Telugu voice does not play the answer with another language',
    () async {
      final engine = _Speaker()..available = false;
      final notices = <String>[];
      final reader = ReadAloud(notices.add, engine: engine);
      addTearDown(reader.dispose);
      await reader.play(1, 'నీరు');
      expect(reader.active, isNull);
      expect(engine.calls, isEmpty);
      expect(notices.single, contains('te-IN'));
    },
  );
  test('prefers Indian speech locales and explicit requests over defaults', () {
    expect(recognitionLocale('English', ['en_US', 'en-IN']), 'en-IN');
    expect(recognitionLocale('English', ['en_US']), 'en_US');
    expect(recognitionLocale('Hindi', ['te_IN']), isNull);
    expect(
      recognitionLocale('Telugu', ['en_IN', 'hi_IN'], tryOnline: true),
      'te-IN',
    );
    expect(recognitionLocale('English', ['en_US'], tryOnline: true), 'en_US');
    expect(recognitionLocale('Unknown', [], tryOnline: true), isNull);
    expect(preferredLanguage('Explain in Hindi', 'Telugu'), 'Hindi');
    expect(preferredLanguage('Should I irrigate?', 'Telugu'), 'Telugu');
    expect(responseLocale('నీరు ఎప్పుడు పెట్టాలి?'), 'te-IN');
    expect(responseLocale('पौधों को पानी दें'), 'hi-IN');
    expect(
      spokenText('## **Rice**\n\n- [Water](https://example.com) now.'),
      'Rice\nWater now.',
    );
  });
  test(
    'partial words are replaced, final text merged and late results ignored',
    () async {
      final mic = _Mic();
      final dictation = Dictation(
        'Telugu',
        speech: mic,
        permission: () async => PermissionStatus.granted,
      );
      addTearDown(dictation.dispose);
      await dictation.start();
      expect(dictation.listening, isTrue);
      mic.level(10);
      expect(dictation.level.value, inExclusiveRange(0, 1));
      mic.words('నీరు');
      expect(dictation.transcript, 'నీరు');
      await dictation.stop();
      expect(dictation.phase, VoicePhase.finishing);
      mic.words('నీరు ఎప్పుడు', done: true);
      expect(dictation.phase, VoicePhase.ready);
      expect(dictation.merge('Draft'), 'Draft నీరు ఎప్పుడు');
      await dictation.start();
      dictation.cancel();
      mic.words('late');
      expect(dictation.merge('Draft'), 'Draft');
      expect(mic.cancellations, 2);
    },
  );
  for (final permission in [
    PermissionStatus.denied,
    PermissionStatus.permanentlyDenied,
  ]) {
    test('permission $permission does not activate recognition', () async {
      final mic = _Mic();
      final voice = Dictation(
        'English',
        speech: mic,
        permission: () async => permission,
      );
      addTearDown(voice.dispose);
      await voice.start();
      expect(voice.phase, VoicePhase.error);
      expect(voice.settings, permission.isPermanentlyDenied);
      expect(mic.isAvailable, isFalse);
    });
  }
  testWidgets('Done returns a draft and releases the microphone', (
    tester,
  ) async {
    final mic = _Mic();
    String? draft;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              draft = await Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (_) => VoiceScreen(
                    language: 'Telugu',
                    farm: 'Rice',
                    draft: 'Original',
                    dictation: Dictation(
                      'Telugu',
                      speech: mic,
                      permission: () async => PermissionStatus.granted,
                    ),
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    mic.words('నీరు');
    await tester.pump();
    expect(find.text('నీరు'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(draft, 'Original నీరు');
    expect(mic.cancellations, 1);
  });
  testWidgets('pause, resume, replace and completion belong to one response', (
    tester,
  ) async {
    final engine = _Speaker();
    final reader = ReadAloud(fail, engine: engine);
    addTearDown(reader.dispose);
    reader.play(1, '**पानी दें**');
    await tester.pump();
    expect(engine.locale, 'hi-IN');
    await reader.togglePause();
    expect(reader.paused, isTrue);
    reader.togglePause();
    await tester.pump();
    reader.play(2, 'Water the field.');
    await tester.pump();
    expect(engine.locale, 'en-IN');
    expect(engine.stops, 2);
    engine.calls.first.complete(1);
    engine.calls[1].complete(1);
    await tester.pump();
    expect(reader.active, 2);
    engine.calls.last.complete(1);
    await tester.pump();
    expect(reader.active, isNull);
  });
  for (final dark in [true, false]) {
    testWidgets('theme dark=$dark, scaled prompt edits without sending', (
      tester,
    ) async {
      setPhoneSize(tester, size: const Size(340, 720));
      final repo = FakeAskFmRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: const TextScaler.linear(1.6),
              ),
              child: AskFMScreen(
                repository: repo,
                farmRepository: FakeFarmRepository(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = tester.widget<Text>(find.text('How can I help your farm?'));
      expect(
        title.style!.color,
        dark ? const Color(0xffe2f3e9) : const Color(0xff172d24),
      );
      await tester.ensureVisible(find.text('Crop health'));
      await tester.tap(find.text('Crop health'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ask_fm_input')))
            .controller!
            .text,
        contains('yellowing'),
      );
      expect(repo.calls, 0);
    });
  }
}
