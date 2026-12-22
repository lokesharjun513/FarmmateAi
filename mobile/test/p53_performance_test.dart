import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/presentation/screens/notification_centre_screen.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/presentation/screens/farm_tasks_screen.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/providers/weather_carousel_provider.dart';
import 'package:provider/provider.dart';

import 'crop_provider_test.dart' as crop;
import 'fake_notification_services.dart';
import 'fake_task_services.dart';
import 'home_dashboard_test.dart' as home;
import 'weather_repository_test.dart' as weather;

class _SlowInbox extends FakeNotificationRepository {
  final response = Completer<int>();
  @override
  Future<int> unreadCount() => response.future;
}

class _SlowTasks extends FakeTaskRepository {
  final response = Completer<ScheduleTimelineModel>();
  @override
  Future<ScheduleTimelineModel> getFarmTimeline(String farmId) {
    timelineCalls++;
    return response.future;
  }
}

class _Unreadable extends FakeTaskOfflineStore {
  @override
  Future<List<PendingTaskOperation>> loadQueue(String accountId) async =>
      throw const FormatException();
}

class _PendingGet implements HttpClientAdapter {
  final started = Completer<void>();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    started.complete();
    await cancelFuture!.timeout(const Duration(seconds: 2));
    throw DioException.requestCancelled(
      requestOptions: options,
      reason: 'reset',
    );
  }

  @override
  void close({bool force = false}) {}
}

class _BlockedMutation extends FakeTaskRepository {
  final started = Completer<void>();
  final resume = Completer<void>();
  final ids = <String>[];
  @override
  Future<ScheduleMutationResultModel> completeActivity({
    required String activityId,
    DateTime? completedDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) async {
    ids.add(operationId!);
    if (!started.isCompleted) started.complete();
    await resume.future;
    return super.completeActivity(activityId: activityId);
  }
}

void main() {
  test('reset cancels pending Dio GET at transport', () async {
    final client = ApiClient(tokenStorage: weather.FakeTokenStorage());
    final adapter = _PendingGet();
    client.dio.httpClientAdapter = adapter;
    final check = expectLater(
      client.dio.get('/fixture'),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    await adapter.started.future;
    AuthSession.reset();
    await check;
  });

  test('edits during sync stay durable and drain once in order', () async {
    final repo = _BlockedMutation();
    final store = FakeTaskOfflineStore();
    final tasks = TaskProvider(repository: repo, offlineStore: store);
    addTearDown(tasks.dispose);
    await tasks.bindAccount('A');
    await tasks.completeActivity(activityFixture(id: 'first'));
    await repo.started.future;
    await tasks.completeActivity(activityFixture(id: 'second'));
    final saved = store.queues['A']!.map((e) => e.id).toList();
    expect(saved.toSet(), hasLength(2));
    repo.resume.complete();
    await Future<void>.delayed(Duration.zero);
    expect(repo.ids, saved);
    expect(store.queues['A'], isEmpty);
    expect(tasks.syncState, TaskSyncState.synced);
  });

  test(
    'old sync completion cannot remove either account queue after switch',
    () async {
      final repo = _BlockedMutation();
      final store = FakeTaskOfflineStore();
      final tasks = TaskProvider(repository: repo, offlineStore: store);
      addTearDown(tasks.dispose);
      await tasks.bindAccount('A');
      await tasks.completeActivity(activityFixture());
      await repo.started.future;
      tasks.setForeground(false);
      await tasks.bindAccount('B');
      await tasks.completeActivity(activityFixture());
      repo.resume.complete();
      await Future<void>.delayed(Duration.zero);
      expect(store.queues['A'], hasLength(1));
      expect(store.queues['B'], hasLength(1));
      expect(tasks.pendingOperations.single.id, store.queues['B']!.single.id);
      expect(repo.ids, hasLength(1));
    },
  );
  for (final count in [1, 5, 20]) {
    test('$count farms: 100 crops survive concurrent loads', () async {
      final farms = crop.FakeFarmRepository(
        farms: List.generate(
          count,
          (i) => crop.testFarm(id: '$i', isPrimary: i == 0),
        ),
      );
      final repo = crop.FakeCropRepository(
        cropsByFarm: {
          for (final farm in farms.farms)
            farm.id: List.generate(
              100 ~/ count,
              (i) => crop.testCrop(id: '${farm.id}-$i', farmId: farm.id),
            ),
        },
      );
      final provider = CropProvider(repository: repo, farmRepository: farms);
      addTearDown(provider.dispose);
      await Future.wait([provider.loadCrops(), provider.loadCrops()]);
      expect(provider.crops.map((c) => c.id).toSet(), hasLength(100));
      expect(provider.groups, hasLength(count));
      expect(repo.requestedFarmIds, hasLength(count));
      expect(farms.listCalls, 1);
    });
  }

  test('account reset rejects late inbox and timeline responses', () async {
    final inbox = _SlowInbox();
    final notifications = NotificationProvider(repository: inbox);
    final repo = _SlowTasks();
    final store = FakeTaskOfflineStore();
    final tasks = TaskProvider(repository: repo, offlineStore: store);
    addTearDown(notifications.dispose);
    addTearDown(tasks.dispose);
    await tasks.bindAccount('A');
    final reads = [
      notifications.load(),
      tasks.loadFarm('old'),
      tasks.loadFarm('old'),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(repo.timelineCalls, 1);
    AuthSession.reset();
    await tasks.bindAccount('B');
    inbox.response.complete(9);
    repo.response.complete(timelineFixture());
    await Future.wait(reads);
    expect(notifications.unreadCount, 0);
    expect(tasks.timeline, isNull);
    expect(store.timelines, isEmpty);
  });

  test('unreadable queue cannot be overwritten by an edit', () async {
    final store = _Unreadable();
    final repo = FakeTaskRepository();
    final tasks = TaskProvider(repository: repo, offlineStore: store);
    addTearDown(tasks.dispose);
    await tasks.bindAccount('A');
    expect(await tasks.completeActivity(activityFixture()), isFalse);
    expect(store.queues, isEmpty);
    expect(repo.completeCalls, 0);
    expect(tasks.syncState, TaskSyncState.failed);
  });

  test('weather detail supersedes older card flight', () async {
    final response = Completer<CurrentWeatherModel>();
    final provider = WeatherCarouselProvider(
      repository: home.FakeWeatherRepository(() => response.future),
    );
    addTearDown(provider.dispose);
    provider.setLocations(
      deviceCard: const [],
      farmCards: const [
        WeatherCarouselLocation(
          key: 'farm',
          label: 'Field',
          latitude: 14.6,
          longitude: 79.6,
        ),
      ],
    );
    final loading = provider.loadCard(0);
    final newer = home.testFarmWeather();
    provider.updateCache(latitude: 14.6, longitude: 79.6, weather: newer);
    response.complete(home.testFarmWeather());
    await loading;
    expect(provider.cardData(0).weather, same(newer));
  });

  test('cached and bypass weather have distinct typed flights', () async {
    final modes = <bool>[];
    final repo = weather.buildRepository((options) {
      modes.add(options.queryParameters['bypass_cache'] == true);
      return weather.jsonResponse({
        'success': true,
        'data': {'temperature': 25.8, 'location': 'Field'},
      });
    });
    await Future.wait<Object>([
      repo.getCurrentWeather(latitude: 1, longitude: 2, location: 'Field'),
      repo.getCurrentWeather(latitude: 1, longitude: 2, location: 'Field'),
      repo.refreshCurrentWeather(latitude: 1, longitude: 2, location: 'Field'),
    ]);
    expect(modes, unorderedEquals([true, false]));
  });

  testWidgets('500 activities retain priority order with lazy timeline', (
    tester,
  ) async {
    final repo = FakeTaskRepository()
      ..timeline = timelineFixture(
        activities: List.generate(
          500,
          (i) => activityFixture(
            id: '$i',
            title: 'Inspect $i',
            priority: i == 499 ? TaskPriority.high : TaskPriority.medium,
          ),
        ),
      );
    final tasks = TaskProvider(
      repository: repo,
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(tasks.dispose);
    await tasks.bindAccount('A');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: tasks,
        child: MaterialApp(
          theme: FarmMateTheme.light,
          home: const FarmTasksScreen(farmId: 'farm-1', farmName: 'Field'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tasks.timeline!.activities, hasLength(500));
    expect(find.text('Inspect 499'), findsOneWidget);
    expect(
      find.textContaining('Inspect ', skipOffstage: false).evaluate().length,
      lessThan(30),
    );
  });

  testWidgets('ten minutes refreshes active weather only; paused work stops', (
    tester,
  ) async {
    final repo = home.FakeDashboardRepository(dashboard: home.testDashboard());
    final dashboard = DashboardProvider(repository: repo);
    final weatherRepo = home.FakeWeatherRepository(
      () async => home.testFarmWeather(),
    );
    addTearDown(dashboard.dispose);
    await dashboard.loadDashboard();
    await tester.pumpWidget(
      home.buildHomeApp(provider: dashboard, weatherRepository: weatherRepo),
    );
    await tester.pumpAndSettle();
    expect(weatherRepo.calls, 1);
    await tester.pump(const Duration(minutes: 10));
    expect(weatherRepo.calls, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 20));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(weatherRepo.calls, 2);
    expect(repo.calls, 1);
  });
  testWidgets('Home isolation and resume request budget', (tester) async {
    final repo = home.FakeDashboardRepository(dashboard: home.testDashboard());
    final dashboard = DashboardProvider(repository: repo);
    addTearDown(dashboard.dispose);
    await dashboard.loadDashboard();
    await tester.pumpWidget(home.buildHomeApp(provider: dashboard));
    await tester.pumpAndSettle();
    final scroll = find.byKey(const Key('home_dashboard_scroll'));
    final before = tester.widget(scroll);
    final calls = repo.calls;
    tester
        .element(scroll)
        .read<NotificationProvider>()
        .setFilter(NotificationFilter.unread);
    await tester.pump();
    final replaced = !identical(before, tester.widget(scroll));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    debugPrint(
      'Home scroll replaced=$replaced resume dashboard calls=${repo.calls - calls}',
    );
    expect(replaced, isFalse);
    expect(repo.calls, calls);
  });

  testWidgets('1000 same-day notifications build only nearby rows', (
    tester,
  ) async {
    final now = DateTime.now();
    final repo = FakeNotificationRepository()
      ..items = List.generate(
        1000,
        (i) => AppNotification(
          id: '$i',
          title: 'Row $i',
          message: 'Due',
          type: AppNotificationType.system,
          priority: 'HIGH',
          isRead: false,
          createdAt: now,
        ),
      );
    final provider = NotificationProvider(repository: repo);
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          theme: FarmMateTheme.light,
          home: const NotificationCentreScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mounted = find.text('Due', skipOffstage: false).evaluate().length;
    debugPrint('1000 notifications: mounted=$mounted');
    expect(provider.filtered.length, 1000);
    expect(mounted, inInclusiveRange(1, 30));
  });
}
