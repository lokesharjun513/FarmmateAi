import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/data/notification_repository.dart';
import 'package:mobile/features/notifications/presentation/screens/notification_centre_screen.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:provider/provider.dart';

class FakeNotificationRepository extends NotificationRepository {
  FakeNotificationRepository();

  List<AppNotification> items = [
    AppNotification(
      id: 'n-1',
      title: 'Irrigation due today',
      message: 'Your rice field irrigation is due.',
      type: AppNotificationType.system,
      priority: 'HIGH',
      isRead: false,
      createdAt: DateTime.now(),
    ),
    AppNotification(
      id: 'n-2',
      title: 'Rain expected',
      message: 'Light rain is expected this evening.',
      type: AppNotificationType.weather,
      priority: 'MEDIUM',
      isRead: true,
      createdAt: DateTime.now().subtract(const Duration(days: 1)),
    ),
  ];

  bool failNext = false;
  int markAllCalls = 0;

  @override
  Future<List<AppNotification>> list({bool unreadOnly = false}) async {
    if (failNext) throw Exception('No internet connection.');
    if (unreadOnly) return items.where((item) => !item.isRead).toList();
    return List.of(items);
  }

  @override
  Future<int> unreadCount() async {
    if (failNext) throw Exception('No internet connection.');
    return items.where((item) => !item.isRead).length;
  }

  @override
  Future<AppNotification> markRead(String id) async {
    if (failNext) throw Exception('No internet connection.');

    final index = items.indexWhere((item) => item.id == id);
    items[index] = items[index].copyWith(isRead: true);
    return items[index];
  }

  @override
  Future<void> markAllRead() async {
    markAllCalls++;
    if (failNext) throw Exception('No internet connection.');
    items = items.map((item) => item.copyWith(isRead: true)).toList();
  }
}

Widget _wrap(NotificationProvider provider) {
  return ChangeNotifierProvider<NotificationProvider>.value(
    value: provider,
    child: MaterialApp(
      theme: FarmMateTheme.light,
      home: const NotificationCentreScreen(),
    ),
  );
}

void main() {
  test('loads notifications and unread count', () async {
    final provider = NotificationProvider(
      repository: FakeNotificationRepository(),
    );

    await provider.load();

    expect(provider.notifications.length, 2);
    expect(provider.unreadCount, 1);
    expect(provider.filtered.length, 2);

    provider.setFilter(NotificationFilter.unread);

    expect(provider.filtered.single.id, 'n-1');

    provider.dispose();
  });

  test('markRead rolls the optimistic flag back on failure', () async {
    final repository = FakeNotificationRepository();
    final provider = NotificationProvider(repository: repository);

    await provider.load();

    repository.failNext = true;

    await provider.markRead(provider.notifications.first);

    expect(provider.notifications.first.isRead, isFalse);
    expect(provider.unreadCount, 1);

    provider.dispose();
  });

  test('markAllRead clears the unread count', () async {
    final repository = FakeNotificationRepository();
    final provider = NotificationProvider(repository: repository);

    await provider.load();
    await provider.markAllRead();

    expect(repository.markAllCalls, 1);
    expect(provider.unreadCount, 0);
    expect(provider.notifications.every((item) => item.isRead), isTrue);

    provider.dispose();
  });

  testWidgets('centre groups notifications and marks all read', (tester) async {
    final provider = NotificationProvider(
      repository: FakeNotificationRepository(),
    );

    await tester.pumpWidget(_wrap(provider));
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Irrigation due today'), findsOneWidget);
    expect(find.text('Rain expected'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notifications_mark_all')));
    await tester.pumpAndSettle();

    expect(provider.unreadCount, 0);

    provider.dispose();
  });

  testWidgets('unread filter and empty state', (tester) async {
    final repository = FakeNotificationRepository()
      ..items = [
        AppNotification(
          id: 'n-1',
          title: 'Only read',
          message: 'Already read.',
          type: AppNotificationType.weather,
          priority: 'LOW',
          isRead: true,
          createdAt: DateTime.now(),
        ),
      ];

    final provider = NotificationProvider(repository: repository);

    await tester.pumpWidget(_wrap(provider));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Unread'));
    await tester.pumpAndSettle();

    expect(find.text('No unread notifications'), findsOneWidget);

    provider.dispose();
  });

  testWidgets('error state offers retry', (tester) async {
    final repository = FakeNotificationRepository()..failNext = true;

    final provider = NotificationProvider(repository: repository);

    await tester.pumpWidget(_wrap(provider));
    await tester.pumpAndSettle();

    expect(find.text('Try again'), findsOneWidget);

    repository.failNext = false;

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Irrigation due today'), findsOneWidget);

    provider.dispose();
  });
}
