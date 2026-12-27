import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/ask_fm/ask_fm_screen.dart';
import 'package:mobile/features/ask_fm/data/ask_fm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:provider/provider.dart';
import 'fake_farm_repository.dart';

class FakeAskFmRepository extends AskFmRepository {
  String answer = 'Water the field early in the morning.';
  Object? error;
  Completer<String>? completer;

  int calls = 0;
  String? lastMessage;
  String? lastLanguage;

  @override
  Future<String> sendMessage(
    String message,
    String farmId, {
    String? language,
  }) async {
    calls++;
    lastMessage = message;
    lastLanguage = language;

    if (completer != null) {
      return completer!.future;
    }

    if (error != null) {
      throw error!;
    }

    return answer;
  }
}

class MutableFarmRepository extends FakeFarmRepository {
  FarmModel? saved;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async => [
    ?saved,
  ];

  @override
  Future<FarmModel> createFarm(FarmCreateInput input) async {
    final template = (await super.getFarms()).single;
    return saved = FarmModel.fromJson({
      ...template.toJson(),
      'farm_name': input.farmName,
    });
  }

  @override
  Future<FarmModel> updateFarm(String id, FarmUpdateInput input) async =>
      saved = FarmModel.fromJson({
        ...saved!.toJson(),
        'farm_name': input.farmName,
      });

  @override
  Future<void> deleteFarm(String id) async => saved = null;
}

void setPhoneSize(WidgetTester tester, {Size size = const Size(390, 844)}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

Widget buildApp(
  FakeAskFmRepository repository, {
  FakeFarmRepository? farmRepository,
}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: AskFMScreen(repository: repository, farmRepository: farmRepository),
  );
}

Future<void> sendQuestion(WidgetTester tester, String question) async {
  await tester.enterText(find.byKey(const Key('ask_fm_input')), question);
  await tester.pump(); // Rebuild the dynamically enabled send button.
  await tester.tap(find.byKey(const Key('ask_fm_send_button')));
  await tester.pump();
}

void main() {
  testWidgets('mounted Ask FM follows first farm, edits and last deletion', (
    tester,
  ) async {
    setPhoneSize(tester);
    final farms = FarmProvider(repository: MutableFarmRepository());
    addTearDown(farms.dispose);
    final chat = FakeAskFmRepository();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: farms, child: buildApp(chat)),
    );
    await tester.pumpAndSettle();
    final selector = find.byKey(const Key('ask_fm_farm_selector'));
    expect(selector, findsNothing);
    await sendQuestion(tester, 'Farm summary');
    expect(chat.calls, 0);

    final created = await farms.createFarm(
      const FarmCreateInput(
        farmName: 'First Farm',
        state: 'Andhra Pradesh',
        district: 'Nellore',
        mandal: 'Test',
        village: 'Test',
        latitude: null,
        longitude: null,
        landArea: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(selector, findsOneWidget);
    expect(find.text('First Farm'), findsOneWidget);
    await sendQuestion(tester, 'Farm summary');
    await tester.pumpAndSettle();
    expect(chat.calls, 1);

    await farms.updateFarm(
      created.id,
      const FarmUpdateInput(farmName: 'Edited Farm'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edited Farm'), findsOneWidget);
    expect(find.text('First Farm'), findsNothing);

    await farms.deleteFarm(created.id);
    await tester.pumpAndSettle();
    expect(selector, findsNothing);
    await sendQuestion(tester, 'Farm summary');
    expect(chat.calls, 1);
  });

  testWidgets(
    'embedded composer keeps draft and focus while keyboard resizes',
    (tester) async {
      setPhoneSize(tester);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AskFMScreen(
              embedded: true,
              repository: FakeAskFmRepository(),
              farmRepository: FakeFarmRepository(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('ask_fm_input'));
      await tester.enterText(field, 'Water\nschedule');
      for (final bottom in [150.0, 320.0, 490.0, 0.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: bottom);
        await tester.pumpAndSettle();
        expect(
          find.text('FarmMate Intelligence'),
          bottom == 0 ? findsOneWidget : findsNothing,
        );
        expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(844 - bottom));
        expect(find.text('Water\nschedule'), findsOneWidget);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .focusNode
              .hasFocus,
          isTrue,
        );
      }
    },
  );

  testWidgets(
    'language changes keep prior answers and regeneration repeats the latest request',
    (tester) async {
      setPhoneSize(tester);
      final repo = FakeAskFmRepository();
      await tester.pumpWidget(
        buildApp(repo, farmRepository: FakeFarmRepository()),
      );
      await tester.pumpAndSettle();
      await sendQuestion(tester, 'First question');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ask_fm_language')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telugu').last);
      await tester.pumpAndSettle();
      expect(find.text('First question'), findsOneWidget);
      repo.answer =
          '## నీరు\n\n- ఉదయం\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n```\nrice\n```';
      await sendQuestion(tester, 'Second question');
      await tester.pumpAndSettle();
      expect(repo.lastLanguage, 'Telugu');
      expect(find.byType(Table), findsOneWidget);
      await tester.tap(find.byTooltip('Regenerate response'));
      await tester.pumpAndSettle();
      expect(repo.calls, 3);
      expect(repo.lastMessage, 'Second question');
      expect(find.text('Second question'), findsOneWidget);
    },
  );
  testWidgets('sends a real question and renders the API answer', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeAskFmRepository();
    final farmRepository = FakeFarmRepository();

    await tester.pumpWidget(
      buildApp(repository, farmRepository: farmRepository),
    );
    await tester.pumpAndSettle(); // Wait for farm loading

    expect(find.text('How can I help your farm?'), findsOneWidget);
    expect(find.textContaining('Hello'), findsNothing);

    await sendQuestion(tester, 'Should I irrigate today?');
    await tester.pumpAndSettle();

    expect(repository.calls, 1);
    expect(repository.lastMessage, 'Should I irrigate today?');
    expect(find.text('Should I irrigate today?'), findsOneWidget);
    expect(find.text('Water the field early in the morning.'), findsOneWidget);
  });

  testWidgets('shows a safe failure state and retries the same question', (
    tester,
  ) async {
    setPhoneSize(tester);

    final repository = FakeAskFmRepository()
      ..error = Exception(
        'FarmMate AI is temporarily unavailable. Please try again.',
      );
    final farmRepository = FakeFarmRepository();

    await tester.pumpWidget(
      buildApp(repository, farmRepository: farmRepository),
    );
    await tester.pumpAndSettle();

    await sendQuestion(tester, 'How do I treat yellow leaves?');
    await tester.pumpAndSettle();

    expect(repository.calls, 1);
    expect(
      find.text('FarmMate AI is temporarily unavailable. Please try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ask_fm_retry_button')), findsOneWidget);

    repository.error = null;

    await tester.tap(find.byKey(const Key('ask_fm_retry_button')));
    await tester.pumpAndSettle();

    expect(repository.calls, 2);
    expect(repository.lastMessage, 'How do I treat yellow leaves?');
    expect(find.text('How do I treat yellow leaves?'), findsOneWidget);
    expect(find.text('Water the field early in the morning.'), findsOneWidget);
    expect(find.byKey(const Key('ask_fm_retry_button')), findsNothing);
  });

  testWidgets('shows thinking state without fabricating an answer', (
    tester,
  ) async {
    setPhoneSize(tester);

    final completer = Completer<String>();
    final repository = FakeAskFmRepository()..completer = completer;
    final farmRepository = FakeFarmRepository();

    await tester.pumpWidget(
      buildApp(repository, farmRepository: farmRepository),
    );
    await tester.pumpAndSettle();

    await sendQuestion(tester, 'What is the best time to sow?');
    await tester.pump();

    expect(find.text('FarmMate AI is thinking…'), findsOneWidget);
    expect(repository.calls, 1);

    completer.complete('Sow when the soil has enough moisture.');
    await tester.pumpAndSettle();

    expect(find.text('Sow when the soil has enough moisture.'), findsOneWidget);
    expect(find.text('FarmMate AI is thinking…'), findsNothing);
  });

  testWidgets('empty questions are not sent', (tester) async {
    setPhoneSize(tester);

    final repository = FakeAskFmRepository();
    final farmRepository = FakeFarmRepository();

    await tester.pumpWidget(
      buildApp(repository, farmRepository: farmRepository),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('ask_fm_send_button')));
    await tester.pumpAndSettle();

    expect(repository.calls, 0);
  });

  testWidgets('farm load failure shows retry and recovers', (tester) async {
    setPhoneSize(tester);

    final repository = FakeAskFmRepository();
    final farmRepository = FakeFarmRepository()
      ..error = Exception('Could not load farms.');

    await tester.pumpWidget(
      buildApp(repository, farmRepository: farmRepository),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ask_fm_farms_retry')), findsOneWidget);
    expect(find.textContaining('Could not load farms.'), findsOneWidget);

    farmRepository.error = null;

    await tester.tap(find.byKey(const Key('ask_fm_farms_retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ask_fm_farms_retry')), findsNothing);
    expect(find.byKey(const Key('ask_fm_farm_selector')), findsOneWidget);
  });

  testWidgets(
    'a connectivity failure keeps the conversation and the unsent question',
    (tester) async {
      setPhoneSize(tester);

      final repository = FakeAskFmRepository()
        ..error = Exception(
          'Unable to reach FarmMate AI. Please check your connection.',
        );
      final farmRepository = FakeFarmRepository();

      await tester.pumpWidget(
        buildApp(repository, farmRepository: farmRepository),
      );
      await tester.pumpAndSettle();

      await sendQuestion(tester, 'Is rain expected tomorrow?');
      await tester.pumpAndSettle();

      expect(repository.calls, 1);
      expect(
        find.text('New AI answers need internet. Your conversation is kept.'),
        findsOneWidget,
      );
      // The question is both in the conversation and restored to the input.
      expect(find.text('Is rain expected tomorrow?'), findsNWidgets(2));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ask_fm_input')))
            .controller
            ?.text,
        'Is rain expected tomorrow?',
      );

      // No automatic replay.
      await tester.pump(const Duration(seconds: 3));
      expect(repository.calls, 1);

      // Manual retry after reconnect succeeds without duplicating the bubble.
      repository.error = null;
      await tester.tap(find.byKey(const Key('ask_fm_retry_button')));
      await tester.pumpAndSettle();

      expect(repository.calls, 2);
      expect(find.text('Is rain expected tomorrow?'), findsNWidgets(2));
      expect(
        find.text('Water the field early in the morning.'),
        findsOneWidget,
      );
    },
  );
}
