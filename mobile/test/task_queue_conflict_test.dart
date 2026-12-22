import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_repository.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';

import 'fake_task_services.dart';

class _MutationCall {
  const _MutationCall({
    required this.kind,
    required this.activityId,
    required this.operationId,
    required this.expectedRevision,
    this.scheduledDate,
  });

  final String kind;
  final String activityId;
  final String? operationId;
  final int? expectedRevision;
  final DateTime? scheduledDate;
}

class _QueueRepository extends FakeTaskRepository {
  final List<_MutationCall> mutations = [];
  final List<Object?> errors = [];
  Completer<void>? gate;
  Completer<void>? scheduleGate;
  Object? scheduleError;
  CropScheduleModel nextSchedule = cropScheduleFixture();

  Future<T> _run<T>(_MutationCall call, T Function() success) async {
    mutations.add(call);

    final wait = gate;
    if (wait != null) await wait.future;

    if (errors.isNotEmpty) {
      final error = errors.removeAt(0);
      if (error != null) throw error;
    }

    return success();
  }

  @override
  Future<ScheduleMutationResultModel> completeActivity({
    required String activityId,
    DateTime? completedDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) {
    return _run(
      _MutationCall(
        kind: 'complete',
        activityId: activityId,
        operationId: operationId,
        expectedRevision: expectedRevision,
      ),
      () => const ScheduleMutationResultModel(
        cropSeasonId: 'crop-1',
        scheduleRevision: 4,
      ),
    );
  }

  @override
  Future<ScheduleMutationResultModel> skipActivity({
    required String activityId,
    required TaskSkipReason reason,
    String? reasonNote,
    int? expectedRevision,
    String? operationId,
  }) {
    return _run(
      _MutationCall(
        kind: 'skip',
        activityId: activityId,
        operationId: operationId,
        expectedRevision: expectedRevision,
      ),
      () => const ScheduleMutationResultModel(
        cropSeasonId: 'crop-1',
        scheduleRevision: 4,
      ),
    );
  }

  @override
  Future<ScheduleMutationResultModel> rescheduleActivity({
    required String activityId,
    required DateTime scheduledDate,
    int? expectedRevision,
    String? operationId,
    String? note,
  }) {
    return _run(
      _MutationCall(
        kind: 'reschedule',
        activityId: activityId,
        operationId: operationId,
        expectedRevision: expectedRevision,
        scheduledDate: scheduledDate,
      ),
      () => const ScheduleMutationResultModel(
        cropSeasonId: 'crop-1',
        scheduleRevision: 4,
      ),
    );
  }

  @override
  Future<CropScheduleModel> getCropSchedule(String cropId) async {
    final wait = scheduleGate;
    if (wait != null) await wait.future;
    if (scheduleError != null) throw scheduleError!;
    return nextSchedule;
  }
}

Future<void> _neverRetry(Duration _) => Completer<void>().future;

TaskProvider _provider(
  _QueueRepository repository,
  FakeTaskOfflineStore store,
) {
  return TaskProvider(
    repository: repository,
    offlineStore: store,
    retryDelay: _neverRetry,
    random: Random(7),
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

PendingTaskOperation _operation(
  String id, {
  String activityId = 'activity-1',
  String cropId = 'crop-1',
  List<String> dependencies = const [],
  PendingOperationKind kind = PendingOperationKind.reschedule,
  DateTime? scheduledDate,
  int expectedRevision = 3,
  int attempts = 0,
  PendingOperationStatus status = PendingOperationStatus.pending,
}) {
  return PendingTaskOperation(
    id: id,
    kind: kind,
    activityId: activityId,
    cropSeasonId: cropId,
    activityTitle: 'Irrigate field',
    createdAt: DateTime(2026, 12, 20),
    scheduledDate: scheduledDate ?? DateTime(2026, 12, 24),
    previousScheduledDate: DateTime(2026, 12, 20),
    previousStatus: 'PENDING',
    expectedRevision: expectedRevision,
    dependencyIds: dependencies,
    attempts: attempts,
    status: status,
  );
}

void main() {
  test(
    'direct dependency cycle never executes and independent work does',
    () async {
      final repository = _QueueRepository();
      final store = FakeTaskOfflineStore()
        ..queues['acc-1'] = [
          _operation('a', activityId: 'activity-a', dependencies: ['b']),
          _operation('b', activityId: 'activity-b', dependencies: ['a']),
          _operation('c', activityId: 'activity-c'),
        ];
      final provider = _provider(repository, store);

      await provider.bindAccount('acc-1');
      await _settle();

      expect(repository.mutations.map((call) => call.activityId), [
        'activity-c',
      ]);
      expect(provider.pendingCount, 2);
      expect(
        provider.pendingOperations.every(
          (item) => item.status == PendingOperationStatus.waitingDependency,
        ),
        isTrue,
      );

      provider.dispose();
    },
  );

  test('multi-operation cycle is detected without an infinite drain', () async {
    final repository = _QueueRepository();
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [
        _operation('a', dependencies: ['b']),
        _operation('b', dependencies: ['c']),
        _operation('c', dependencies: ['a']),
      ];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1').timeout(const Duration(seconds: 2));
    await _settle();

    expect(repository.mutations, isEmpty);
    expect(provider.pendingCount, 3);

    provider.dispose();
  });

  test('missing dependency is safe and does not block the operation', () async {
    final repository = _QueueRepository();
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [
        _operation('a', dependencies: ['already-confirmed-or-gone']),
      ];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    expect(repository.mutations, hasLength(1));
    expect(provider.pendingCount, 0);

    provider.dispose();
  });

  test('failed predecessor blocks only its dependents', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Invalid date.', statusCode: 422));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [
        _operation('bad', activityId: 'activity-bad', cropId: 'crop-1'),
        _operation(
          'dependent',
          activityId: 'activity-dependent',
          cropId: 'crop-2',
          dependencies: ['bad'],
        ),
        _operation(
          'independent',
          activityId: 'activity-independent',
          cropId: 'crop-3',
        ),
      ];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    expect(repository.mutations.map((call) => call.activityId), [
      'activity-bad',
      'activity-independent',
    ]);
    expect(provider.pendingCount, 2);

    provider.dispose();
  });

  test('confirmed predecessor removal does not strand dependents', () async {
    final repository = _QueueRepository();
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [
        _operation('first', activityId: 'activity-first'),
        _operation(
          'second',
          activityId: 'activity-second',
          dependencies: ['first'],
        ),
      ];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    expect(repository.mutations.map((call) => call.activityId), [
      'activity-first',
      'activity-second',
    ]);
    expect(provider.pendingCount, 0);

    provider.dispose();
  });

  test(
    'attempt, last-attempt and next-retry metadata survive restart',
    () async {
      final error = const TaskApiException(
        'Too many requests.',
        statusCode: 429,
        retryAfter: Duration(minutes: 2),
      );
      final repository = _QueueRepository()..errors.add(error);
      final store = FakeTaskOfflineStore()..queues['acc-1'] = [_operation('a')];
      final provider = _provider(repository, store);

      await provider.bindAccount('acc-1');
      await _settle();

      final pending = provider.pendingOperations.single;
      expect(pending.attempts, 1);
      expect(pending.lastAttemptAt, isNotNull);
      expect(pending.nextRetryAt, isNotNull);
      expect(pending.failureCategory, QueueFailureCategory.rateLimited);
      expect(store.queues['acc-1']!.single.attempts, 1);

      provider.dispose();

      final callsBeforeRestart = repository.mutations.length;
      final restarted = _provider(repository, store);
      await restarted.bindAccount('acc-1');
      await _settle();

      final restored = restarted.pendingOperations.single;
      expect(restored.attempts, 1);
      expect(restored.status, PendingOperationStatus.waitingRetry);
      expect(restored.nextRetryAt, pending.nextRetryAt);
      // Retry-After still blocks dispatch after restart.
      expect(repository.mutations.length, callsBeforeRestart);

      restarted.dispose();
    },
  );

  test('automatic attempts stop at the configured maximum', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('No internet connection.'));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('a', attempts: 7)];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    final pending = provider.pendingOperations.single;
    expect(pending.attempts, 8);
    expect(pending.status, PendingOperationStatus.permanentFailure);

    provider.dispose();
  });

  test('authentication pause does not consume an attempt', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Session expired.', statusCode: 401));
    final store = FakeTaskOfflineStore()..queues['acc-1'] = [_operation('a')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    final pending = provider.pendingOperations.single;
    expect(pending.attempts, 0);
    expect(pending.status, PendingOperationStatus.waitingAuth);
    expect(pending.failureCategory, QueueFailureCategory.authentication);
    expect(pending.lastAttemptAt, isNotNull);

    provider.dispose();
  });

  test('concurrent sync triggers dispatch one operation at a time', () async {
    final repository = _QueueRepository()..gate = Completer<void>();
    final store = FakeTaskOfflineStore()..queues['acc-1'] = [_operation('a')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    final first = provider.sync();
    final second = provider.sync();

    repository.gate!.complete();
    await first;
    await second;
    await _settle();

    expect(repository.mutations, hasLength(1));
    expect(provider.pendingCount, 0);

    provider.dispose();
  });

  test(
    'lost-response retry preserves operation id, payload and revision',
    () async {
      final repository = _QueueRepository()
        ..errors.add(const TaskApiException('No internet connection.'));
      final store = FakeTaskOfflineStore()
        ..queues['acc-1'] = [
          _operation(
            'stable-operation',
            scheduledDate: DateTime(2026, 12, 27),
            expectedRevision: 5,
          ),
        ];
      final provider = _provider(repository, store);

      await provider.bindAccount('acc-1');
      await _settle();

      expect(provider.pendingOperations.single.id, 'stable-operation');

      await provider.retrySync();
      await _settle();

      expect(repository.mutations, hasLength(2));
      for (final call in repository.mutations) {
        expect(call.operationId, 'stable-operation');
        expect(call.expectedRevision, 5);
        expect(call.scheduledDate, DateTime(2026, 12, 27));
      }

      // The idempotent replay is confirmed: the optimistic operation leaves
      // the in-memory and persisted queue exactly once.
      expect(provider.pendingOperations, isEmpty);
      expect(store.queues['acc-1'] ?? const [], isEmpty);

      provider.dispose();
    },
  );

  test('reapply creates a new operation id with the latest revision', () async {
    final repository = _QueueRepository()
      ..errors.add(
        const TaskApiException(
          'Schedule changed on another device.',
          statusCode: 409,
          code: 'schedule_conflict',
        ),
      );
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original', expectedRevision: 3)];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    final conflicted = provider.pendingOperations.single;
    expect(conflicted.status, PendingOperationStatus.conflict);
    expect(conflicted.conflictCategory, ConflictCategory.scheduleRevision);
    expect(conflicted.conflictDetectedAt, isNotNull);

    repository.nextSchedule = cropScheduleFixture(revision: 9);
    repository.gate = Completer<void>();

    final resolution = provider.reapplyConflict(conflicted);
    await _settle();

    final replacement = provider.pendingOperations.single;
    expect(replacement.id, isNot('original'));
    expect(replacement.supersedesOperationId, 'original');
    expect(replacement.expectedRevision, 9);
    expect(replacement.status, isNot(PendingOperationStatus.conflict));

    repository.gate!.complete();
    await resolution;
    await _settle();

    expect(repository.mutations.last.operationId, replacement.id);
    expect(repository.mutations.last.expectedRevision, 9);
    expect(provider.pendingCount, 0);

    provider.dispose();
  });

  test('choosing another date creates a new operation id', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    final conflicted = provider.pendingOperations.single;
    repository.nextSchedule = cropScheduleFixture(revision: 11);
    repository.gate = Completer<void>();

    final resolution = provider.reviseConflict(
      conflicted,
      DateTime(2027, 1, 5),
    );
    await _settle();

    final replacement = provider.pendingOperations.single;
    expect(replacement.id, isNot('original'));
    expect(replacement.supersedesOperationId, 'original');
    expect(replacement.scheduledDate, DateTime(2027, 1, 5));
    expect(replacement.expectedRevision, 11);

    repository.gate!.complete();
    await resolution;
    await _settle();

    expect(repository.mutations.last.scheduledDate, DateTime(2027, 1, 5));

    provider.dispose();
  });

  test('keeping the server version removes the local change', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    final kept = await provider.useServerVersion(
      provider.pendingOperations.single,
    );

    expect(kept, isTrue);
    expect(provider.pendingCount, 0);
    expect(store.queues['acc-1'], isEmpty);

    provider.dispose();
  });

  test('reapply is blocked for a harvested crop', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    repository.nextSchedule = cropScheduleFixture(revision: 4);
    final schedule = repository.nextSchedule;
    repository.nextSchedule = CropScheduleModel(
      cropSeasonId: schedule.cropSeasonId,
      cropName: schedule.cropName,
      status: 'HARVESTED',
      sowingDate: schedule.sowingDate,
      scheduleRevision: 4,
      activities: schedule.activities,
      progress: schedule.progress,
    );

    final ok = await provider.reapplyConflict(
      provider.pendingOperations.single,
    );

    expect(ok, isFalse);
    expect(
      provider.pendingOperations.single.conflictCategory,
      ConflictCategory.cropLifecycle,
    );

    provider.dispose();
  });

  test('reapply is blocked when the activity was deleted', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    repository.nextSchedule = cropScheduleFixture(
      revision: 4,
      activities: const [],
    );

    final ok = await provider.reapplyConflict(
      provider.pendingOperations.single,
    );

    expect(ok, isFalse);
    expect(
      provider.pendingOperations.single.conflictCategory,
      ConflictCategory.activityDeleted,
    );

    provider.dispose();
  });

  test('reapply is blocked when a stage dependency is missing', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    repository.nextSchedule = cropScheduleFixture(
      revision: 4,
      activities: [activityFixture(stageId: 'stage-deleted')],
    );

    final ok = await provider.reapplyConflict(
      provider.pendingOperations.single,
    );

    expect(ok, isFalse);
    expect(
      provider.pendingOperations.single.conflictCategory,
      ConflictCategory.validation,
    );

    provider.dispose();
  });

  test('revoked access and offline reapply keep the conflict queued', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    repository.scheduleError = const TaskApiException(
      'Forbidden.',
      statusCode: 403,
    );
    expect(
      await provider.reapplyConflict(provider.pendingOperations.single),
      isFalse,
    );
    expect(
      provider.pendingOperations.single.conflictCategory,
      ConflictCategory.permissionRevoked,
    );

    repository.scheduleError = const TaskApiException(
      'No internet connection.',
    );
    expect(
      await provider.reapplyConflict(provider.pendingOperations.single),
      isFalse,
    );
    expect(
      provider.pendingOperations.single.conflictCategory,
      ConflictCategory.connectivity,
    );
    expect(provider.pendingCount, 1);

    provider.dispose();
  });

  test('a repeated remote change conflicts the new operation safely', () async {
    final repository = _QueueRepository()
      ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
    final store = FakeTaskOfflineStore()
      ..queues['acc-1'] = [_operation('original')];
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await _settle();

    repository.nextSchedule = cropScheduleFixture(revision: 9);
    repository.errors.add(
      const TaskApiException(
        'Schedule changed again.',
        statusCode: 409,
        code: 'schedule_conflict',
      ),
    );

    await provider.reapplyConflict(provider.pendingOperations.single);
    await _settle();

    final pending = provider.pendingOperations.single;
    expect(pending.id, isNot('original'));
    expect(pending.expectedRevision, 9);
    expect(pending.status, PendingOperationStatus.conflict);
    expect(repository.mutations.last.expectedRevision, 9);

    provider.dispose();
  });

  test(
    'switching account during review discards the late resolution',
    () async {
      final repository = _QueueRepository()
        ..errors.add(const TaskApiException('Conflict.', statusCode: 409));
      final store = FakeTaskOfflineStore()
        ..queues['acc-1'] = [_operation('original')];
      final provider = _provider(repository, store);

      await provider.bindAccount('acc-1');
      await _settle();

      repository.nextSchedule = cropScheduleFixture(revision: 8);
      repository.scheduleGate = Completer<void>();

      final resolution = provider.reapplyConflict(
        provider.pendingOperations.single,
      );
      await _settle();

      await provider.bindAccount('acc-2');
      repository.scheduleGate!.complete();

      expect(await resolution, isFalse);
      expect(provider.accountId, 'acc-2');
      expect(provider.pendingCount, 0);

      await provider.bindAccount('acc-1');
      await _settle();
      expect(
        store.queues['acc-1']!.single.status,
        PendingOperationStatus.conflict,
      );

      provider.dispose();
    },
  );

  test('a pending optimistic change survives a fresh timeline read', () async {
    final repository = _QueueRepository();
    final store = FakeTaskOfflineStore();
    final provider = _provider(repository, store);

    await provider.bindAccount('acc-1');
    await provider.loadFarm('farm-1');

    repository.errors.add(const TaskApiException('No internet connection.'));
    await provider.rescheduleActivity(
      provider.timeline!.activities.first,
      DateTime(2027, 2, 3),
    );
    await _settle();

    await provider.loadFarm('farm-1', afterMutation: true);
    await _settle();

    expect(
      provider.timeline!.activities.first.scheduledDate,
      DateTime(2027, 2, 3),
    );

    provider.dispose();
  });
}
