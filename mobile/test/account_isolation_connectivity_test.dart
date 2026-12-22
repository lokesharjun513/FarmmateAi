import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/notifications/data/models/notification_preferences_model.dart';
import 'package:mobile/features/notifications/services/local_notifications_service.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'fake_task_services.dart';

class _MemoryTokenStorage extends TokenStorage {
  String? token;

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async => token = null;
}

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

class _FakeAuthRepository extends AuthRepository {
  int getMeCalls = 0;

  @override
  Future<UserModel> getMe({bool forceRefresh = false}) async {
    getMeCalls++;
    throw Exception('must not be called while offline');
  }
}

class _RecordingLocalService implements LocalNotificationsService {
  final Set<int> scheduled = {};
  int cancelAllCalls = 0;

  @override
  Future<void> initialize({void Function(String? payload)? onTap}) async {}

  @override
  Future<LocalPermissionStatus> requestPermission() async =>
      LocalPermissionStatus.granted;

  @override
  Future<LocalPermissionStatus> permissionStatus() async =>
      LocalPermissionStatus.granted;

  @override
  Future<void> schedule(LocalReminder reminder) async {
    scheduled.add(reminder.id);
  }

  @override
  Future<void> cancel(int id) async {
    scheduled.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }

  @override
  Future<Set<int>> pendingIds() async => Set.of(scheduled);

  @override
  Future<String?> launchPayload() async => null;
}

Future<void> _neverRetry(Duration _) => Completer<void>().future;

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUp(() {
    AuthSession.reset();
  });

  test(
    'logout offline clears account UI state, cancels reminders and keeps saved work',
    () async {
      tzdata.initializeTimeZones();

      final tokens = _MemoryTokenStorage()..token = 'jwt-account-a';
      final auth = AuthProvider(
        authRepository: _FakeAuthRepository(),
        tokenStorage: tokens,
        onboardingProvider: OnboardingProvider(
          repository: _FakeOnboardingRepository(),
        ),
      );
      addTearDown(auth.dispose);

      final service = _RecordingLocalService();
      final reminders = LocalReminderSync(service: service);
      final store = FakeTaskOfflineStore();
      final repository = FakeTaskRepository();
      final tasks = TaskProvider(
        repository: repository,
        offlineStore: store,
        retryDelay: _neverRetry,
        localReminderSync: reminders,
        preferencesReader: () =>
            const NotificationPreferencesModel(quietHoursEnabled: false),
      );
      addTearDown(tasks.dispose);

      await tasks.bindAccount('acc-1');
      await tasks.loadFarm('farm-1');

      repository.nextError = const TaskApiException('No internet connection.');

      // Queue a saved mutation and one local reminder.
      final queued = await tasks.completeActivity(
        tasks.timeline!.activities.first,
      );
      await _settle();
      expect(queued, isTrue);
      expect(store.queues['acc-1'], isNotEmpty);

      await reminders.sync([
        LocalReminder(
          id: 77,
          activityId: 'activity-1',
          title: 'Reminder',
          body: 'Body',
          when: DateTime.now().add(const Duration(hours: 1)),
        ),
      ]);
      expect(service.scheduled, contains(77));

      // Logging out while offline uses the existing safe path and never
      // requires the network.
      await auth.logout();

      expect(auth.isUnauthenticated, isTrue);
      expect(tokens.token, isNull);
      expect(tasks.pendingCount, 0);
      expect(service.cancelAllCalls, greaterThan(0));
      expect(service.scheduled, isEmpty);
      // The mutation is not deleted: it stays isolated under account A.
      expect(store.queues['acc-1'], isNotEmpty);

      // Signing back into the same account restores the eligible work.
      await tasks.bindAccount('acc-1');
      await _settle();

      expect(tasks.pendingCount, 1);
      expect(tasks.pendingOperations.single.accountId, 'acc-1');
      expect(repository.completeCalls, 0);
    },
  );
}
