import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/data/notification_repository.dart';

/// Shared in-memory notification repository for widget tests.
class FakeNotificationRepository extends NotificationRepository {
  List<AppNotification> items = [];

  bool fail = false;

  int markAllCalls = 0;

  @override
  Future<List<AppNotification>> list({bool unreadOnly = false}) async {
    if (fail) throw Exception('No internet connection.');

    if (unreadOnly) {
      return items.where((item) => !item.isRead).toList();
    }

    return List.of(items);
  }

  @override
  Future<int> unreadCount() async {
    if (fail) throw Exception('No internet connection.');

    return items.where((item) => !item.isRead).length;
  }

  @override
  Future<AppNotification> markRead(String id) async {
    if (fail) throw Exception('No internet connection.');

    final index = items.indexWhere((item) => item.id == id);

    if (index == -1) throw Exception('Notification not found.');

    items[index] = items[index].copyWith(isRead: true);

    return items[index];
  }

  @override
  Future<void> markAllRead() async {
    markAllCalls++;

    if (fail) throw Exception('No internet connection.');

    items = items.map((item) => item.copyWith(isRead: true)).toList();
  }
}
