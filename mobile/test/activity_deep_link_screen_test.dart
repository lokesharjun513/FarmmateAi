import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';
import 'package:mobile/features/tasks/presentation/screens/activity_deep_link_screen.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';

import 'fake_task_services.dart';

Future<TaskProvider> _provider({
  required FakeTaskRepository repository,
  required FakeTaskOfflineStore store,
}) async {
  final provider = TaskProvider(repository: repository, offlineStore: store);
  await provider.bindAccount('acc-1');
  return provider;
}

Widget _wrap(TaskProvider provider, String activityId) {
  return ChangeNotifierProvider<TaskProvider>.value(
    value: provider,
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: ActivityDeepLinkScreen(activityId: activityId),
    ),
  );
}

void main() {
  testWidgets('opens the activity details for a valid id', (tester) async {
    final repository = FakeTaskRepository()
      ..activityById = activityFixture(
        id: 'activity-1',
        title: 'Irrigate field',
      );
    final provider = await _provider(
      repository: repository,
      store: FakeTaskOfflineStore(),
    );

    await tester.pumpWidget(_wrap(provider, 'activity-1'));
    await tester.pumpAndSettle();

    expect(find.text('Irrigate field'), findsWidgets);

    provider.dispose();
  });

  testWidgets('missing activity shows a friendly fallback', (tester) async {
    final repository = FakeTaskRepository()
      ..activityError = const TaskApiException(
        'Activity not found',
        statusCode: 404,
      );
    final provider = await _provider(
      repository: repository,
      store: FakeTaskOfflineStore(),
    );

    await tester.pumpWidget(_wrap(provider, 'activity-1'));
    await tester.pumpAndSettle();

    expect(find.text('This activity is no longer available.'), findsOne);
    expect(find.text('Go home'), findsOne);

    provider.dispose();
  });

  testWidgets('network failure falls back to a cached timeline', (
    tester,
  ) async {
    final repository = FakeTaskRepository()
      ..activityError = const TaskApiException('No internet connection.');
    final store = FakeTaskOfflineStore()
      ..overview = TasksOverviewModel(
        farms: [farmFixture()],
        totals: progressFixture(),
      )
      ..timelines['farm-1'] = timelineFixture(
        activities: [
          activityFixture(id: 'activity-1', title: 'Cached irrigation'),
        ],
      );
    final provider = await _provider(repository: repository, store: store);

    await tester.pumpWidget(_wrap(provider, 'activity-1'));
    await tester.pumpAndSettle();

    expect(find.text('Cached irrigation'), findsWidgets);

    provider.dispose();
  });

  testWidgets('a 404 never falls back to cached data', (tester) async {
    final repository = FakeTaskRepository()
      ..activityError = const TaskApiException(
        'Activity not found',
        statusCode: 404,
      );
    final store = FakeTaskOfflineStore()
      ..overview = TasksOverviewModel(
        farms: [farmFixture()],
        totals: progressFixture(),
      )
      ..timelines['farm-1'] = timelineFixture(
        activities: [
          activityFixture(id: 'activity-1', title: 'Other account activity'),
        ],
      );
    final provider = await _provider(repository: repository, store: store);

    await tester.pumpWidget(_wrap(provider, 'activity-1'));
    await tester.pumpAndSettle();

    expect(find.text('Other account activity'), findsNothing);
    expect(find.text('This activity is no longer available.'), findsOne);

    provider.dispose();
  });
}
