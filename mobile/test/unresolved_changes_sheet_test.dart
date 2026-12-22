import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/presentation/screens/unresolved_changes_sheet.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:provider/provider.dart';

import 'fake_task_services.dart';

Future<void> _neverRetry(Duration _) => Completer<void>().future;

PendingTaskOperation _operation({
  required String id,
  required PendingOperationStatus status,
  ConflictCategory conflict = ConflictCategory.none,
  String title = 'Irrigate field',
}) {
  return PendingTaskOperation(
    id: id,
    kind: PendingOperationKind.complete,
    activityId: 'activity-1',
    cropSeasonId: 'crop-1',
    activityTitle: title,
    createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
    completedDate: DateTime.now(),
    accountId: 'acc-1',
    farmId: 'farm-1',
    status: status,
    conflictCategory: conflict,
    conflictMessage: status == PendingOperationStatus.conflict
        ? 'Schedule changed (expected revision 3, current 4).'
        : null,
  );
}

Widget _app(TaskProvider provider) {
  return ChangeNotifierProvider<TaskProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: FarmMateTheme.light,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              key: const Key('open-unresolved'),
              onPressed: () => showUnresolvedChangesSheet(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<TaskProvider> _provider(List<PendingTaskOperation> queue) async {
  final provider = TaskProvider(
    repository: FakeTaskRepository(),
    offlineStore: FakeTaskOfflineStore()..queues['acc-1'] = queue,
    retryDelay: _neverRetry,
  );

  await provider.bindAccount('acc-1');

  return provider;
}

void main() {
  testWidgets('lists only unresolved saved changes with friendly context', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final provider = await _provider([
      _operation(
        id: 'op-conflict',
        status: PendingOperationStatus.conflict,
        conflict: ConflictCategory.scheduleRevision,
      ),
      _operation(
        id: 'op-failed',
        status: PendingOperationStatus.permanentFailure,
        title: 'Apply fertiliser',
      ),
      _operation(
        id: 'op-auth',
        status: PendingOperationStatus.waitingAuth,
        title: 'Weed field',
      ),
      _operation(
        id: 'op-waiting',
        status: PendingOperationStatus.waitingRetry,
        title: 'Normal retry',
      ),
    ]);
    addTearDown(provider.dispose);

    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-unresolved')));
    await tester.pumpAndSettle();

    expect(find.text('Needs your review'), findsWidgets);
    expect(find.text('Irrigate field'), findsOneWidget);
    expect(find.text('Apply fertiliser'), findsOneWidget);
    expect(find.text('Weed field'), findsOneWidget);

    // Ordinary retry-waiting work is not part of the review list.
    expect(find.text('Normal retry'), findsNothing);

    // No raw operation ids or backend error text.
    expect(find.textContaining('op-conflict'), findsNothing);
    expect(find.textContaining('expected revision'), findsNothing);
  });

  testWidgets('conflict review opens the existing conflict sheet', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final provider = await _provider([
      _operation(
        id: 'op-conflict',
        status: PendingOperationStatus.conflict,
        conflict: ConflictCategory.scheduleRevision,
      ),
    ]);
    addTearDown(provider.dispose);

    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-unresolved')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('unresolved_review_op-conflict')));
    await tester.pumpAndSettle();

    expect(find.text('Change conflict'), findsOneWidget);

    // The sheet is scrollable; the resolution actions live below the fold.
    await tester.drag(find.byType(ListView).last, const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('conflict_keep_server')), findsOneWidget);
  });

  testWidgets('permanent failure can be discarded after confirmation', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final provider = await _provider([
      _operation(
        id: 'op-failed',
        status: PendingOperationStatus.permanentFailure,
      ),
    ]);
    addTearDown(provider.dispose);

    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-unresolved')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('unresolved_discard_op-failed')));
    await tester.pumpAndSettle();

    expect(find.text('Discard this saved change?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pending_discard_confirm')));
    await tester.pumpAndSettle();

    expect(provider.pendingCount, 0);
  });

  testWidgets('expired session sign-in explains that saved work stays', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final provider = await _provider([
      _operation(id: 'op-auth', status: PendingOperationStatus.waitingAuth),
    ]);
    addTearDown(provider.dispose);

    await tester.pumpWidget(_app(provider));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-unresolved')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('unresolved_signin_op-auth')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Saved changes remain on this device'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(provider.pendingCount, 1);
  });
}
