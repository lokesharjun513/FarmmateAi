import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';
import 'package:mobile/features/tasks/presentation/screens/conflict_review_sheet.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:provider/provider.dart';

import 'fake_task_services.dart';

PendingTaskOperation _conflictOperation() {
  return PendingTaskOperation(
    id: 'op-conflict',
    kind: PendingOperationKind.reschedule,
    activityId: 'activity-1',
    cropSeasonId: 'crop-1',
    activityTitle: 'Irrigate field',
    createdAt: DateTime(2026, 12, 20),
    scheduledDate: DateTime(2026, 12, 25),
    previousScheduledDate: DateTime(2026, 12, 19),
    previousStatus: 'PENDING',
    expectedRevision: 3,
    attempts: 1,
    conflictMessage: 'Schedule changed (expected revision 3, current 4).',
    conflictCategory: ConflictCategory.scheduleRevision,
    conflictDetectedAt: DateTime(2026, 12, 22),
    farmId: 'farm-1',
    status: PendingOperationStatus.conflict,
  );
}

Widget _app(TaskProvider provider, {double textScale = 1}) {
  return ChangeNotifierProvider<TaskProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              key: const Key('open-conflict'),
              onPressed: () => showConflictReviewSheet(
                context,
                provider.pendingOperations.single,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows a farmer-friendly explanation and enables safe actions', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 1000)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_conflictOperation()];
    final provider = TaskProvider(
      repository: repository,
      offlineStore: store,
      retryDelay: (duration) async {},
    );
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await tester.pumpWidget(_app(provider));
    await tester.tap(find.byKey(const Key('open-conflict')));
    await tester.pumpAndSettle();

    expect(find.text('Change conflict'), findsOneWidget);
    expect(find.textContaining('changed on another device'), findsOneWidget);
    expect(find.textContaining('expected revision'), findsNothing);

    final reapply = tester.widget<FilledButton>(
      find.byKey(const Key('conflict_keep_mine')),
    );
    expect(reapply.onPressed, isNotNull);

    await tester.scrollUntilVisible(
      find.byKey(const Key('conflict_choose_date')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final chooseDate = tester.widget<OutlinedButton>(
      find.byKey(const Key('conflict_choose_date')),
    );
    expect(chooseDate.onPressed, isNotNull);
  });

  testWidgets('offline review disables server-validating actions', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 1000)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final repository = FakeTaskRepository();
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_conflictOperation()];
    final provider = TaskProvider(
      repository: repository,
      offlineStore: store,
      retryDelay: (duration) async {},
    );
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    repository.nextError = const TaskApiException('No internet connection.');

    await tester.pumpWidget(_app(provider));
    await tester.tap(find.byKey(const Key('open-conflict')));
    await tester.pumpAndSettle();

    // The offline notice pushes the action stack below the first viewport;
    // reveal it before asserting on the buttons.
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();

    final reapply = tester.widget<FilledButton>(
      find.byKey(const Key('conflict_keep_mine')),
    );
    expect(reapply.onPressed, isNull);

    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();

    final chooseDate = tester.widget<OutlinedButton>(
      find.byKey(const Key('conflict_choose_date')),
    );
    expect(chooseDate.onPressed, isNull);

    final keepServer = tester.widget<OutlinedButton>(
      find.byKey(const Key('conflict_keep_server')),
    );
    expect(keepServer.onPressed, isNotNull);
    expect(find.byKey(const Key('conflict_later')), findsOneWidget);
    expect(find.textContaining('Connect to the internet'), findsOneWidget);
  });

  testWidgets('renders at 2x text scale without overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 1000)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final provider = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore()
        ..queues['acc-1'] = [_conflictOperation()],
      retryDelay: (duration) async {},
    );
    addTearDown(provider.dispose);

    await provider.bindAccount('acc-1');
    await tester.pumpWidget(_app(provider, textScale: 2));
    await tester.tap(find.byKey(const Key('open-conflict')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Change conflict'), findsOneWidget);
  });
}
