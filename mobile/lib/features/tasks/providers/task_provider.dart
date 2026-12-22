import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/session/session_scoped_notifier.dart';
import '../../notifications/data/models/notification_preferences_model.dart';
import '../../notifications/services/local_notifications_service.dart';
import '../data/models/task_models.dart';
import '../data/queue_dependency_graph.dart';
import '../data/retry_policy.dart';
import '../data/task_offline_store.dart';
import '../data/task_repository.dart';

/// Tasks workspace state, including the durable offline mutation queue.
///
/// Operations are applied optimistically to the cached timeline and are
/// clearly marked as waiting to sync until the backend confirms them.
class TaskProvider extends ChangeNotifier with SessionScopedChangeNotifier {
  TaskProvider({
    TaskRepository? repository,
    TaskOfflineStore? offlineStore,
    Future<void> Function(Duration)? retryDelay,
    this._localReminderSync,
    this._preferencesReader,
    this._preferencesLoader,
    this._translate,
    this.onScheduleChanged,
    this.canStartMutation,
    Random? random,
  }) : _repository = repository ?? TaskRepository(),
       _offlineStore = offlineStore ?? TaskOfflineStore(),
       _random = random ?? Random(),
       _retryDelay = retryDelay ?? Future<void>.delayed {
    initSessionScope();
  }

  final TaskRepository _repository;
  final VoidCallback? onScheduleChanged;
  final Future<bool> Function()? canStartMutation;
  final TaskOfflineStore _offlineStore;
  final Future<void> Function(Duration) _retryDelay;
  final Random _random;
  final LocalReminderSync? _localReminderSync;
  final NotificationPreferencesModel? Function()? _preferencesReader;
  final Future<void> Function()? _preferencesLoader;
  final String Function(String key, [Map<String, Object?>? values])? _translate;

  // ============================================================
  // ACCOUNT / CACHE STATE
  // ============================================================

  String? _accountId;
  int _epoch = 0;
  int _farmRead = 0;
  int _overviewRead = 0;
  int _retryToken = 0;
  bool _foreground = true;
  bool _queueReady = false;
  Future<void> _writes = Future.value();
  Future<void>? _binding;
  final _cropReads = <String, Object>{};

  TasksOverviewModel? _overview;
  String? _overviewError;
  bool _loadingOverview = false;

  final Map<String, ScheduleTimelineModel> _timelines = {};
  final Map<String, FarmTaskSummaryModel> _farmSummaries = {};
  final Map<String, CropScheduleModel> _cropSchedules = {};
  final Set<String> _cachedCropScheduleIds = {};

  String? _selectedFarmId;
  String? _farmError;
  bool _loadingFarm = false;

  // ============================================================
  // SYNC STATE
  // ============================================================

  final List<PendingTaskOperation> _pending = [];
  TaskSyncState _syncState = TaskSyncState.idle;
  String? _syncMessage;
  DateTime? _lastSyncedAt;
  bool _syncing = false;
  bool _authPaused = false;
  DateTime? _rateLimitedUntil;
  Duration? _serverRetryAfter;
  int _retryAttempt = 0;
  bool _disposed = false;

  // ============================================================
  // GETTERS
  // ============================================================

  String? get accountId => _accountId;

  TasksOverviewModel? get overview => _overview;
  String? get overviewError => _overviewError;
  bool get isLoadingOverview => _loadingOverview;

  String? get selectedFarmId => _selectedFarmId;

  /// One navigation intent, consumed by the existing main shell.
  ({String farmId, String cropId})? _cropTaskDestination;
  ({String farmId, String cropId})? get cropTaskDestination =>
      _cropTaskDestination;

  void openCropTasks({required String farmId, required String cropId}) {
    _cropTaskDestination = (farmId: farmId, cropId: cropId);
    _notify();
  }

  void clearCropTaskDestination() {
    _cropTaskDestination = null;
  }

  String? get farmError => _farmError;
  bool get isLoadingFarm => _loadingFarm;

  ScheduleTimelineModel? get timeline =>
      _selectedFarmId == null ? null : _timelines[_selectedFarmId];

  FarmTaskSummaryModel? get selectedFarmSummary =>
      _selectedFarmId == null ? null : _farmSummaries[_selectedFarmId];

  CropScheduleModel? cropSchedule(String cropId) => _cropSchedules[cropId];

  /// True when the visible crop schedule came from disk and the latest
  /// refresh failed, so it must not be treated as the latest server state.
  bool isCropScheduleFromCache(String cropId) =>
      _cachedCropScheduleIds.contains(cropId);

  List<PendingTaskOperation> get pendingOperations =>
      List.unmodifiable(_pending);
  int get pendingCount => _pending.length;

  TaskSyncState get syncState => _syncState;
  String? get syncMessage => _syncMessage;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  bool get hasPendingChanges => _pending.isNotEmpty;

  bool get isOffline =>
      _syncState == TaskSyncState.offline ||
      _syncState == TaskSyncState.waitingToSync;

  bool get isSyncing => _syncing;
  bool get isAuthPaused => _authPaused;

  /// Server-requested delay (Retry-After) that still blocks manual retries.
  DateTime? get retryBlockedUntil => _rateLimitedUntil;

  int pendingCountForStatus(PendingOperationStatus status) =>
      _pending.where((item) => item.status == status).length;

  int get pendingConflictCount =>
      pendingCountForStatus(PendingOperationStatus.conflict);
  int get pendingAuthCount =>
      pendingCountForStatus(PendingOperationStatus.waitingAuth);
  int get pendingDependencyCount =>
      pendingCountForStatus(PendingOperationStatus.waitingDependency);
  int get pendingPermanentFailureCount =>
      pendingCountForStatus(PendingOperationStatus.permanentFailure);
  int get pendingSyncingCount =>
      pendingCountForStatus(PendingOperationStatus.syncing);
  int get pendingRetryCount =>
      pendingCountForStatus(PendingOperationStatus.waitingRetry);

  /// The saved operation (if any) affecting one activity, preferring the
  /// most actionable state for the badge: conflict, auth, permanent failure,
  /// then the newest queued change.
  PendingTaskOperation? pendingOperationForActivity(String activityId) {
    PendingTaskOperation? found;

    for (final item in _pending) {
      if (item.activityId != activityId) continue;
      if (found == null || _pendingPriority(item) >= _pendingPriority(found)) {
        found = item;
      }
    }

    return found;
  }

  int _pendingPriority(PendingTaskOperation operation) {
    if (operation.status == PendingOperationStatus.conflict ||
        operation.conflictMessage != null) {
      return 5;
    }
    switch (operation.status) {
      case PendingOperationStatus.waitingAuth:
        return 4;
      case PendingOperationStatus.permanentFailure:
        return 3;
      case PendingOperationStatus.syncing:
        return 2;
      case PendingOperationStatus.waitingDependency:
      case PendingOperationStatus.waitingRetry:
      case PendingOperationStatus.pending:
        return 1;
      case PendingOperationStatus.conflict:
        return 5;
      case PendingOperationStatus.confirmed:
        return 0;
    }
  }

  /// True when a manual "Sync now" would do useful work right now.
  bool get canRetrySync {
    if (_syncing || _authPaused || _pending.isEmpty) return false;

    final blocked = _rateLimitedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return false;

    return _pending.any(_isRetryEligible);
  }

  bool _isRetryEligible(PendingTaskOperation operation) {
    if (operation.status == PendingOperationStatus.conflict ||
        operation.status == PendingOperationStatus.permanentFailure ||
        operation.status == PendingOperationStatus.waitingAuth ||
        operation.conflictMessage != null) {
      return false;
    }

    final retryAt = operation.nextRetryAt;
    if (retryAt != null && DateTime.now().isBefore(retryAt)) return false;

    return true;
  }

  // ============================================================
  // ACCOUNT LIFECYCLE
  // ============================================================

  @override
  void resetForSessionChange() {
    if (_accountId != null) unawaited(_localReminderSync?.clear());
    _resetAccount(null);
  }

  void _resetAccount(String? accountId) {
    _epoch++;
    _retryToken++;
    _binding = null;
    _queueReady = false;
    _cropReads.clear();
    _selectedFarmId = null;
    _cropTaskDestination = null;
    _farmError = _scheduleError = null;
    _bulkPreview = null;
    _aiProposal = null;
    _lastSyncedAt = null;
    _loadingFarm = _loadingOverview = _syncing = false;
    _authPaused = false;
    _rateLimitedUntil = null;
    _retryAttempt = 0;
    _accountId = accountId;

    _overview = null;
    _overviewError = null;
    _timelines.clear();
    _farmSummaries.clear();
    _cropSchedules.clear();
    _cachedCropScheduleIds.clear();
    _pending.clear();
    _syncState = TaskSyncState.idle;
    _syncMessage = null;
  }

  Future<void> bindAccount(String? accountId) {
    if (_accountId == accountId &&
        (_queueReady || _binding != null || accountId == null)) {
      return _binding ?? Future.value();
    }
    _resetAccount(accountId);
    final epoch = _epoch;
    final future = _restore(accountId, epoch).whenComplete(() {
      if (epoch == _epoch) _binding = null;
    });
    _binding = future;
    _notify();
    return future;
  }

  Future<void> _restore(String? accountId, int epoch) async {
    if (accountId == null) {
      await _localReminderSync?.clear();
      return;
    }

    final overview = _offlineStore
        .loadOverview(accountId)
        .catchError((_) => null);
    try {
      await _writes;
      if (epoch != _epoch) return;
      final storedQueue = await _offlineStore.loadQueue(accountId);
      if (epoch != _epoch) return;
      // Defensive: a record must never be executed for another account even
      // if a corrupted or migrated document contains a foreign account id.
      // Legacy records have no account id and stay recoverable.
      final queue = storedQueue
          .where(
            (operation) =>
                operation.accountId == null || operation.accountId == accountId,
          )
          .toList();
      var recoveredAny = false;
      final recovered = queue.map((operation) {
        if (operation.status != PendingOperationStatus.syncing) {
          return operation;
        }
        recoveredAny = true;
        return operation.copyWith(
          status: PendingOperationStatus.waitingRetry,
          failureCategory: QueueFailureCategory.network,
          lastError:
              operation.lastError ??
              'Interrupted while syncing; will retry safely.',
        );
      }).toList();
      _pending.addAll(recovered);
      for (final operation in recovered) {
        final retryAt = operation.nextRetryAt;
        if (operation.status == PendingOperationStatus.waitingRetry &&
            (operation.failureCategory == QueueFailureCategory.rateLimited ||
                operation.failureCategory == QueueFailureCategory.server) &&
            retryAt != null &&
            (_rateLimitedUntil == null ||
                retryAt.isAfter(_rateLimitedUntil!))) {
          _rateLimitedUntil = retryAt;
        }
      }
      if (recoveredAny) {
        await _offlineStore.saveQueue(accountId, recovered);
      }
      _queueReady = true;
    } catch (_) {
      if (epoch != _epoch) return;
      _syncState = TaskSyncState.failed;
      _syncMessage = 'Cannot read saved changes. Reopen Tasks before editing.';
    }
    final cached = await overview;
    if (epoch != _epoch) return;
    _overview ??= cached;

    if (_pending.isNotEmpty) {
      _syncState = TaskSyncState.waitingToSync;
      _syncMessage = '${_pending.length} change(s) waiting to sync.';
    }

    _notify();

    if (_pending.isNotEmpty) {
      unawaited(sync());
    }
  }

  // ============================================================
  // READS
  // ============================================================

  Future<void> loadOverview({
    bool forceRefresh = false,
    bool afterMutation = false,
  }) async {
    if (_accountId == null) return;
    if (_loadingOverview && !afterMutation) return;

    if (_overview != null && !forceRefresh) {
      return;
    }

    final epoch = _epoch;
    final read = ++_overviewRead;
    bool current() => epoch == _epoch && read == _overviewRead;
    _loadingOverview = true;
    _overviewError = null;
    notifyListeners();

    try {
      final value = await _repository.getOverview();
      if (!current()) return;

      _overview = value;

      await _offlineStore.saveOverview(_accountId!, value);
      if (!current()) return;
      _markOnline();
    } on TaskApiException catch (error) {
      if (!current()) return;
      if (error.isNetworkFailure || error.statusCode == null) {
        _syncState = TaskSyncState.offline;
      }

      _overviewError = _overview == null ? error.message : null;
    } catch (error) {
      if (!current()) return;
      _overviewError = _overview == null
          ? 'Unable to load tasks. Please try again.'
          : null;
    } finally {
      if (current()) {
        _loadingOverview = false;
        _notify();
      }
    }
  }

  Future<void> loadFarm(String farmId, {bool afterMutation = false}) async {
    if (_accountId == null) return;
    if (!afterMutation && _loadingFarm && _selectedFarmId == farmId) return;
    final epoch = _epoch;
    final read = ++_farmRead;
    bool current() => epoch == _epoch && read == _farmRead;

    _selectedFarmId = farmId;
    _farmError = null;
    _loadingFarm = true;

    if (!_timelines.containsKey(farmId)) {
      final cached = await _offlineStore
          .loadTimeline(_accountId!, farmId)
          .catchError((_) => null);
      if (!current()) return;
      if (cached != null) _timelines[farmId] = _applyPendingToTimeline(cached);
    }

    _notify();

    try {
      final results = await Future.wait([
        _repository.getFarmSummary(farmId),
        _repository.getFarmTimeline(farmId),
      ]);
      if (!current()) return;

      _farmSummaries[farmId] = results[0] as FarmTaskSummaryModel;

      final timeline = results[1] as ScheduleTimelineModel;

      _timelines[farmId] = _applyPendingToTimeline(timeline);

      await _offlineStore.saveTimeline(_accountId!, timeline);
      if (!current()) return;

      await _syncLocalReminders(
        _timelines[farmId]!,
        _farmSummaries[farmId]?.timezone,
      );

      if (current()) _markOnline();
    } on TaskApiException catch (error) {
      if (!current()) return;
      _farmError = _timelines[farmId] == null ? error.message : null;

      if (error.isNetworkFailure || error.statusCode == null) {
        _syncState = TaskSyncState.offline;
      }
    } catch (_) {
      if (!current()) return;
      _farmError = _timelines[farmId] == null
          ? 'Unable to load this farm. Please try again.'
          : null;
    } finally {
      if (current()) {
        _loadingFarm = false;
        _notify();
      }
    }
  }

  Future<void> loadCropSchedule(
    String cropId, {
    bool afterMutation = false,
  }) async {
    if (_accountId == null) return;
    if (!afterMutation && _cropReads.containsKey(cropId)) return;
    final read = _cropReads[cropId] = Object();
    bool current() => _cropReads[cropId] == read;

    final cached = _cropSchedules.containsKey(cropId)
        ? null
        : await _offlineStore
              .loadCropSchedule(_accountId!, cropId)
              .catchError((_) => null);
    if (!current()) return;

    if (cached != null) {
      _cropSchedules[cropId] = cached;
      _cachedCropScheduleIds.add(cropId);
      _notify();
    }

    try {
      final schedule = await _repository.getCropSchedule(cropId);
      if (!current()) return;

      _cropSchedules[cropId] = schedule;
      _cachedCropScheduleIds.remove(cropId);

      await _offlineStore.saveCropSchedule(_accountId!, schedule);

      if (current()) _markOnline();
    } catch (_) {
      // The cached copy (when present) remains usable offline.
    } finally {
      if (current()) {
        _cropReads.remove(cropId);
        _notify();
      }
    }
  }

  Future<List<ActivityHistoryEventModel>> loadHistory(String activityId) async {
    final epoch = _epoch;
    final events = await _repository.getActivityHistory(activityId);
    return epoch == _epoch ? events : const [];
  }

  /// Loads one enriched activity for notification deep links.
  ///
  /// Order: already-loaded timelines -> server -> persisted offline timeline
  /// (only for network failures). A 401/404 is authoritative and never falls
  /// back to cached data, so another account's activity cannot be shown.
  Future<FarmActivityItemModel?> loadActivityById(String activityId) async {
    final epoch = _epoch;

    final inMemory = _findActivityInMemory(activityId);
    if (inMemory != null) {
      return inMemory;
    }

    try {
      final activity = await _repository.getActivity(activityId);
      return epoch == _epoch ? activity : null;
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return null;
      _syncMessage = error.message;
      _notify();

      if (error.statusCode == null || error.isNetworkFailure) {
        return _findActivityOffline(activityId, epoch);
      }

      return null;
    }
  }

  /// Returns the freshest loaded copy of an activity, including any
  /// optimistic queued change or refreshed server schedule revision.
  FarmActivityItemModel? activityById(String activityId) {
    return _findActivityInMemory(activityId);
  }

  FarmActivityItemModel? _findActivityInMemory(String activityId) {
    FarmActivityItemModel? freshest;
    for (final timeline in _timelines.values) {
      for (final activity in timeline.activities) {
        if (activity.id == activityId &&
            (freshest == null ||
                activity.cropScheduleRevision >
                    freshest.cropScheduleRevision)) {
          freshest = activity;
        }
      }
    }

    for (final schedule in _cropSchedules.values) {
      for (final activity in schedule.activities) {
        if (activity.id == activityId &&
            (freshest == null ||
                activity.cropScheduleRevision >
                    freshest.cropScheduleRevision)) {
          freshest = activity;
        }
      }
    }

    return freshest;
  }

  Future<FarmActivityItemModel?> _findActivityOffline(
    String activityId,
    int epoch,
  ) async {
    final account = _accountId;
    if (account == null) return null;

    for (final farm in _overview?.farms ?? const <FarmTaskSummaryModel>[]) {
      try {
        final timeline = await _offlineStore.loadTimeline(account, farm.farmId);
        if (epoch != _epoch) return null;
        if (timeline == null) continue;

        for (final activity in timeline.activities) {
          if (activity.id == activityId) return activity;
        }
      } catch (_) {
        // A corrupt cache entry must not block the fallback.
      }
    }

    return null;
  }

  // ============================================================
  // QUEUED MUTATIONS
  // ============================================================

  Future<bool> completeActivity(
    FarmActivityItemModel activity, {
    DateTime? completedDate,
  }) async {
    return _enqueue(
      PendingTaskOperation(
        id: _newOperationId(),
        kind: PendingOperationKind.complete,
        activityId: activity.id,
        cropSeasonId: activity.cropSeasonId,
        activityTitle: activity.title,
        createdAt: DateTime.now(),
        completedDate: completedDate ?? DateTime.now(),
        previousScheduledDate: activity.scheduledDate,
        previousStatus: activity.status.wireValue,
        expectedRevision: activity.cropScheduleRevision,
      ),
    );
  }

  Future<bool> skipActivity(
    FarmActivityItemModel activity, {
    required TaskSkipReason reason,
    String? reasonNote,
  }) async {
    return _enqueue(
      PendingTaskOperation(
        id: _newOperationId(),
        kind: PendingOperationKind.skip,
        activityId: activity.id,
        cropSeasonId: activity.cropSeasonId,
        activityTitle: activity.title,
        createdAt: DateTime.now(),
        skipReason: reason,
        skipReasonNote: reasonNote,
        previousScheduledDate: activity.scheduledDate,
        previousStatus: activity.status.wireValue,
        expectedRevision: activity.cropScheduleRevision,
      ),
    );
  }

  Future<bool> rescheduleActivity(
    FarmActivityItemModel activity,
    DateTime newDate,
  ) async {
    return _enqueue(
      PendingTaskOperation(
        id: _newOperationId(),
        kind: PendingOperationKind.reschedule,
        activityId: activity.id,
        cropSeasonId: activity.cropSeasonId,
        activityTitle: activity.title,
        createdAt: DateTime.now(),
        scheduledDate: newDate,
        previousScheduledDate: activity.scheduledDate,
        previousStatus: activity.status.wireValue,
        expectedRevision: activity.cropScheduleRevision,
      ),
    );
  }

  Future<bool> _enqueue(PendingTaskOperation operation) async {
    if (_accountId == null) return false;
    final epoch = _epoch;
    if (!_queueReady) await _binding;
    if (epoch != _epoch || !_queueReady) return false;

    // Protect requests interrupted after submission, not new offline edits.
    final check = canStartMutation;
    if (check != null && !await check()) return false;
    if (epoch != _epoch || !_queueReady) return false;

    // Every saved mutation is explicitly owned by the account that created
    // it so a queue document can never be executed for another account.
    final scoped = operation.copyWith(
      accountId: _accountId,
      farmId: operation.farmId ?? _farmIdForCrop(operation.cropSeasonId),
    );

    _pending.add(scoped);

    final saved = await _persistQueue();
    if (epoch != _epoch) return false;
    if (!saved) {
      _pending.removeWhere((entry) => entry.id == scoped.id);
      _notify();
      return false;
    }

    _applyOptimistic(scoped);

    _syncState = TaskSyncState.waitingToSync;
    _syncMessage = 'Waiting to sync ${_pending.length} change(s).';
    _notify();

    unawaited(sync());
    unawaited(_resyncRemindersForSelectedFarm());

    return true;
  }

  String? _farmIdForCrop(String cropSeasonId) {
    for (final farm in _overview?.farms ?? const <FarmTaskSummaryModel>[]) {
      for (final crop in farm.crops) {
        if (crop.cropSeasonId == cropSeasonId) return farm.farmId;
      }
    }

    final selected = _selectedFarmId;
    if (selected != null &&
        _timelines[selected]?.activities.any(
              (item) => item.cropSeasonId == cropSeasonId,
            ) ==
            true) {
      return selected;
    }

    return null;
  }

  /// Reconciles local reminders after an optimistic change so a saved
  /// completion/skip does not keep reminding. A later conflict resolution
  /// reloads the farm and schedules the authoritative plan again.
  Future<void> _resyncRemindersForSelectedFarm() async {
    if (_localReminderSync == null) return;

    final farmId = _selectedFarmId;
    if (farmId == null) return;

    final timeline = _timelines[farmId];
    if (timeline == null) return;

    await _syncLocalReminders(timeline, _farmSummaries[farmId]?.timezone);
  }

  // ============================================================
  // SYNC
  // ============================================================

  Future<void> sync() async {
    if (!_foreground ||
        !_queueReady ||
        _syncing ||
        _authPaused ||
        _pending.isEmpty ||
        _accountId == null) {
      return;
    }

    final rateLimit = _rateLimitedUntil;
    if (rateLimit != null && DateTime.now().isBefore(rateLimit)) {
      _syncState = TaskSyncState.waitingToSync;
      _syncMessage = 'Waiting for the server rate limit before retrying.';
      _notify();
      return;
    }
    final epoch = _epoch;
    _retryToken++;

    _syncing = true;
    _syncState = TaskSyncState.syncing;
    _syncMessage = 'Syncing changes...';
    _notify();

    var applied = false;
    var sawConflict = false;
    var retryable = false;
    final blockedCropIds = <String>{};
    final blockedActivityIds = <String>{};
    final blockedOperationIds = <String>{};

    try {
      // A second edit may arrive while the first is awaiting the server.
      // Drain in order, waiting for the latest durable snapshot before send.
      while (_pending.isNotEmpty) {
        if (epoch != _epoch) return;
        await _writes;
        if (epoch != _epoch || _pending.isEmpty) break;

        final pendingById = {for (final item in _pending) item.id: item};
        final cyclic = QueueDependencyGraph.cyclicOperationIds({
          for (final item in _pending) item.id: item.dependencyIds,
        });

        PendingTaskOperation? candidate;
        for (final item in _pending) {
          if (blockedCropIds.contains(item.cropSeasonId) ||
              blockedActivityIds.contains(item.activityId)) {
            continue;
          }
          if (item.status == PendingOperationStatus.permanentFailure ||
              item.status == PendingOperationStatus.waitingAuth) {
            // Requires user correction, authorization restoration or
            // conflict resolution - never blind automatic retry.
            continue;
          }
          if (item.conflictMessage != null) {
            sawConflict = true;
            continue;
          }
          if (cyclic.contains(item.id)) {
            continue;
          }
          if (_hasUnresolvedDependency(
            item,
            pendingById: pendingById,
            blockedOperationIds: blockedOperationIds,
            cyclic: cyclic,
          )) {
            continue;
          }
          candidate = item;
          break;
        }

        if (candidate == null) {
          if (cyclic.isNotEmpty) {
            var changed = false;
            for (var i = 0; i < _pending.length; i++) {
              final item = _pending[i];
              if (!cyclic.contains(item.id) ||
                  item.status == PendingOperationStatus.conflict ||
                  item.status == PendingOperationStatus.permanentFailure) {
                continue;
              }
              _pending[i] = item.copyWith(
                status: PendingOperationStatus.waitingDependency,
                lastError:
                    'Saved changes depend on each other and cannot run. '
                    'Review or discard one of them.',
              );
              changed = true;
            }
            if (changed) {
              if (!await _persistQueue()) return;
              _syncState = TaskSyncState.failed;
              _syncMessage =
                  'Saved changes depend on each other. Review them before syncing.';
            }
          }
          break;
        }
        final operation = candidate;
        if (!_foreground) {
          _syncState = TaskSyncState.waitingToSync;
          return;
        }

        try {
          final syncIndex = _pending.indexWhere(
            (item) => item.id == operation.id,
          );
          if (syncIndex != -1) {
            _pending[syncIndex] = operation.copyWith(
              status: PendingOperationStatus.syncing,
              lastAttemptAt: DateTime.now(),
            );
            if (!await _persistQueue()) return;
          }

          await _execute(operation);
          if (epoch != _epoch) return;

          _pending.removeWhere((item) => item.id == operation.id);
          if (!await _persistQueue()) return;

          applied = true;
        } on TaskApiException catch (error) {
          if (epoch != _epoch) return;
          final index = _pending.indexWhere((item) => item.id == operation.id);

          if (index == -1) continue;

          final current = _pending[index];

          if (error.isConflict) {
            final category = _classifyConflict(error, operation);
            _pending[index] = current.copyWith(
              attempts: operation.attempts + 1,
              conflictMessage: error.message,
              status: PendingOperationStatus.conflict,
              failureCategory: QueueFailureCategory.conflict,
              conflictCategory: category,
              conflictDetectedAt: DateTime.now(),
            );
            if (!await _persistQueue()) return;
            sawConflict = true;
            blockedCropIds.add(operation.cropSeasonId);
            blockedOperationIds.add(operation.id);
            continue;
          }

          final status = error.statusCode;
          if (error.isNetworkFailure ||
              status == null ||
              status == 429 ||
              status >= 500) {
            final attempts = current.attempts + 1;
            final exhausted = attempts >= RetryPolicy.maxAttempts;
            _serverRetryAfter = error.retryAfter;
            _pending[index] = current.copyWith(
              attempts: attempts,
              lastError: error.message,
              status: exhausted
                  ? PendingOperationStatus.permanentFailure
                  : PendingOperationStatus.waitingRetry,
              failureCategory: status == 429
                  ? QueueFailureCategory.rateLimited
                  : status != null && status >= 500
                  ? QueueFailureCategory.server
                  : QueueFailureCategory.network,
              nextRetryAt: DateTime.now().add(
                error.retryAfter ?? const Duration(seconds: 2),
              ),
            );
            if (!await _persistQueue()) return;
            if (exhausted) {
              blockedOperationIds.add(operation.id);
              blockedActivityIds.add(operation.activityId);
              blockedCropIds.add(operation.cropSeasonId);
              continue;
            }
            retryable = true;
            break;
          }

          if (error.isAuthenticationFailure) {
            // Authentication pause does not consume an ordinary attempt.
            _pending[index] = current.copyWith(
              lastError: 'Session expired. Log in again to sync.',
              status: PendingOperationStatus.waitingAuth,
              failureCategory: QueueFailureCategory.authentication,
              conflictCategory: ConflictCategory.authentication,
            );
            if (!await _persistQueue()) return;
            _authPaused = true;
            blockedOperationIds.add(operation.id);
            break;
          }

          final category = _classifyConflict(error, operation);
          final reviewable =
              category == ConflictCategory.activityDeleted ||
              category == ConflictCategory.cropLifecycle;

          _pending[index] = current.copyWith(
            attempts: current.attempts + 1,
            lastError: error.message,
            conflictMessage: reviewable ? error.message : null,
            status: reviewable
                ? PendingOperationStatus.conflict
                : PendingOperationStatus.permanentFailure,
            failureCategory: error.statusCode == 404
                ? QueueFailureCategory.notFound
                : error.statusCode == 403
                ? QueueFailureCategory.authorization
                : QueueFailureCategory.validation,
            conflictCategory: category,
            conflictDetectedAt: reviewable ? DateTime.now() : null,
          );
          if (!await _persistQueue()) return;
          if (reviewable) sawConflict = true;
          // A failure blocks only this activity/crop; independent work
          // continues.
          blockedActivityIds.add(operation.activityId);
          blockedCropIds.add(operation.cropSeasonId);
          blockedOperationIds.add(operation.id);
          continue;
        }
      }

      if (epoch != _epoch) return;
      if (sawConflict) {
        _syncState = TaskSyncState.conflict;
        _syncMessage =
            'A change conflicts with a newer schedule on the server. Review it.';
      } else if (retryable) {
        _syncState = TaskSyncState.waitingToSync;
        _syncMessage = 'No connection. Changes will sync automatically.';
        _scheduleRetry();
      } else if (_pending.any(
        (item) => item.status == PendingOperationStatus.waitingAuth,
      )) {
        _syncState = TaskSyncState.waitingToSync;
        _syncMessage = 'Sign in again to sync saved changes.';
      } else if (_pending.isEmpty) {
        _syncState = TaskSyncState.synced;
        _syncMessage = 'All changes synced.';
        _lastSyncedAt = DateTime.now();
        _retryAttempt = 0;
      } else {
        _syncState = TaskSyncState.failed;
        _syncMessage =
            _pending.first.lastError ?? 'Some changes could not be synced.';
      }
    } finally {
      if (epoch == _epoch) {
        _syncing = false;
        _notify();
      }
    }

    if (applied) {
      await _refreshAfterSync();
    }
  }

  Future<void> _execute(PendingTaskOperation operation) async {
    switch (operation.kind) {
      case PendingOperationKind.complete:
        await _repository.completeActivity(
          activityId: operation.activityId,
          completedDate: operation.completedDate,
          expectedRevision: operation.expectedRevision,
          operationId: operation.id,
        );
      case PendingOperationKind.skip:
        await _repository.skipActivity(
          activityId: operation.activityId,
          reason: operation.skipReason ?? TaskSkipReason.other,
          reasonNote: operation.skipReasonNote,
          expectedRevision: operation.expectedRevision,
          operationId: operation.id,
        );
      case PendingOperationKind.reschedule:
        await _repository.rescheduleActivity(
          activityId: operation.activityId,
          scheduledDate: operation.scheduledDate!,
          expectedRevision: operation.expectedRevision,
          operationId: operation.id,
        );
    }
  }

  void _scheduleRetry() {
    if (!_foreground ||
        _pending.isEmpty ||
        _retryAttempt >= RetryPolicy.maxAttempts) {
      return;
    }
    final token = ++_retryToken;

    _retryAttempt++;

    // Bounded exponential backoff with full jitter. Randomness is
    // injectable for deterministic tests; a valid server Retry-After wins.
    final seconds = RetryPolicy.delaySeconds(
      attempt: _retryAttempt,
      jitterRoll: _random.nextInt(1 << 31),
      serverDelay: _serverRetryAfter,
    );

    final eligibleAt = DateTime.now().add(Duration(seconds: seconds));
    // Only a server-requested delay blocks connectivity/resume retries;
    // ordinary network backoff may be retried on reconnect.
    _rateLimitedUntil = _serverRetryAfter != null ? eligibleAt : null;

    // Persist the authoritative next eligible time for every retry-waiting
    // operation so a restart cannot bypass it.
    var changed = false;
    for (var i = 0; i < _pending.length; i++) {
      final item = _pending[i];
      if (item.status != PendingOperationStatus.waitingRetry) continue;
      _pending[i] = item.copyWith(nextRetryAt: eligibleAt);
      changed = true;
    }
    if (changed) unawaited(_persistQueue());

    _retryDelay(Duration(seconds: seconds)).then((_) {
      if (_disposed || token != _retryToken || !_foreground) return;
      if (_pending.isNotEmpty && _syncState == TaskSyncState.waitingToSync) {
        unawaited(sync());
      }
    });
  }

  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    _retryToken++;
    if (value && _syncState == TaskSyncState.waitingToSync) {
      unawaited(retrySync());
    }
  }

  Future<void> retrySync() async {
    if (_syncing) return;

    // A server Retry-After is authoritative for manual retries too.
    final blocked = _rateLimitedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return;

    _retryAttempt = 0;
    await sync();
  }

  /// Resumes after the backend becomes reachable again.
  ///
  /// Respects authentication pause, Retry-After and the single-worker guard;
  /// it never resets retry metadata and never replays non-queued requests.
  /// Confirmed queue work refreshes its own data; with nothing queued the
  /// visible authoritative resources are refreshed instead.
  Future<void> onConnectivityRestored() async {
    if (_accountId == null || _authPaused) return;

    final blocked = _rateLimitedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return;

    if (_pending.isNotEmpty) {
      await sync();
      return;
    }

    if (_overview != null) {
      await loadOverview(forceRefresh: true, afterMutation: true);
    }

    final farmId = _selectedFarmId;
    if (farmId != null) {
      await loadFarm(farmId, afterMutation: true);
    }
  }

  // ============================================================
  // CONFLICT RESOLUTION
  // ============================================================

  /// Reapplies the farmer's payload as a NEW operation based on the latest
  /// server revision. The original operation id is never reused with a
  /// changed payload or expected revision.
  Future<bool> keepMyChange(PendingTaskOperation operation) {
    return reapplyConflict(operation);
  }

  Future<bool> reapplyConflict(PendingTaskOperation operation) async {
    if (_accountId == null) return false;
    final epoch = _epoch;

    try {
      final schedule = await _repository.getCropSchedule(
        operation.cropSeasonId,
      );

      if (epoch != _epoch) return false;
      _cropSchedules[operation.cropSeasonId] = schedule;

      final index = _pending.indexWhere((item) => item.id == operation.id);
      if (index == -1) return false;

      final current = _pending[index];
      final server = _activityById(schedule, operation.activityId);

      if (server == null) {
        _pending[index] = current.copyWith(
          conflictCategory: ConflictCategory.activityDeleted,
          conflictDetectedAt: DateTime.now(),
          serverRevision: schedule.scheduleRevision,
          serverStatus: null,
          lastError: 'This activity is no longer on the server.',
        );
        if (!await _persistQueue() || epoch != _epoch) return false;
        _notify();
        return false;
      }

      final lifecycleError = _lifecycleBlock(schedule, server);
      if (lifecycleError != null) {
        _pending[index] = current.copyWith(
          conflictCategory: lifecycleError,
          conflictDetectedAt: DateTime.now(),
          serverRevision: schedule.scheduleRevision,
          serverStatus: server.status.wireValue,
          serverScheduledDate: server.scheduledDate,
          serverCompletedDate: server.completedDate,
          lastError: 'This crop or activity can no longer be changed.',
        );
        if (!await _persistQueue() || epoch != _epoch) return false;
        _notify();
        return false;
      }

      final replacement = current.copyWith(
        id: _newOperationId(),
        expectedRevision: schedule.scheduleRevision,
        status: PendingOperationStatus.pending,
        attempts: 0,
        clearConflict: true,
        supersedesOperationId: current.id,
        serverRevision: schedule.scheduleRevision,
        serverStatus: server.status.wireValue,
        serverScheduledDate: server.scheduledDate,
        serverCompletedDate: server.completedDate,
      );

      _replaceOperationAndDependencies(index, replacement);

      if (!await _persistQueue() || epoch != _epoch) return false;

      _syncState = TaskSyncState.waitingToSync;
      _syncMessage = 'Reapplying your saved change...';
      _notify();

      await sync();
      return epoch == _epoch &&
          !_pending.any((item) => item.id == replacement.id);
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return false;
      await _recordResolutionFailure(operation, error);
      return false;
    }
  }

  /// Applies a farmer-chosen replacement date as a NEW operation, revalidated
  /// against the latest crop revision and lifecycle.
  Future<bool> reviseConflict(
    PendingTaskOperation operation,
    DateTime newDate,
  ) async {
    if (_accountId == null) return false;
    final epoch = _epoch;

    try {
      final schedule = await _repository.getCropSchedule(
        operation.cropSeasonId,
      );

      if (epoch != _epoch) return false;
      _cropSchedules[operation.cropSeasonId] = schedule;

      final index = _pending.indexWhere((item) => item.id == operation.id);
      if (index == -1) return false;

      final current = _pending[index];
      final server = _activityById(schedule, operation.activityId);

      if (server == null) {
        _pending[index] = current.copyWith(
          conflictCategory: ConflictCategory.activityDeleted,
          conflictDetectedAt: DateTime.now(),
          serverRevision: schedule.scheduleRevision,
          lastError: 'This activity is no longer on the server.',
        );
        if (!await _persistQueue() || epoch != _epoch) return false;
        _notify();
        return false;
      }

      final lifecycleError = _lifecycleBlock(schedule, server);
      if (lifecycleError != null) {
        _pending[index] = current.copyWith(
          conflictCategory: lifecycleError,
          conflictDetectedAt: DateTime.now(),
          serverRevision: schedule.scheduleRevision,
          serverStatus: server.status.wireValue,
          serverScheduledDate: server.scheduledDate,
          serverCompletedDate: server.completedDate,
          lastError: 'This crop or activity can no longer be changed.',
        );
        if (!await _persistQueue() || epoch != _epoch) return false;
        _notify();
        return false;
      }

      if (newDate.isBefore(schedule.sowingDate)) {
        _pending[index] = current.copyWith(
          conflictCategory: ConflictCategory.validation,
          lastError: 'Choose a date on or after the sowing date.',
        );
        if (!await _persistQueue() || epoch != _epoch) return false;
        _notify();
        return false;
      }

      final replacement = current.copyWith(
        id: _newOperationId(),
        scheduledDate: newDate,
        expectedRevision: schedule.scheduleRevision,
        status: PendingOperationStatus.pending,
        attempts: 0,
        clearConflict: true,
        supersedesOperationId: current.id,
        serverRevision: schedule.scheduleRevision,
        serverStatus: server.status.wireValue,
        serverScheduledDate: server.scheduledDate,
        serverCompletedDate: server.completedDate,
      );

      _replaceOperationAndDependencies(index, replacement);

      if (!await _persistQueue() || epoch != _epoch) return false;

      _syncState = TaskSyncState.waitingToSync;
      _syncMessage = 'Applying the new date...';
      _notify();

      await sync();
      return epoch == _epoch &&
          !_pending.any((item) => item.id == replacement.id);
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return false;
      await _recordResolutionFailure(operation, error);
      return false;
    }
  }

  /// Explicitly accepts the server state and removes the local change.
  Future<bool> useServerVersion(PendingTaskOperation operation) async {
    if (_accountId == null) return false;
    final epoch = _epoch;
    _pending.removeWhere((item) => item.id == operation.id);

    if (!await _persistQueue() || epoch != _epoch) return false;

    _syncState = _pending.isEmpty
        ? TaskSyncState.synced
        : TaskSyncState.waitingToSync;
    _syncMessage = 'Server schedule kept.';

    _notify();

    if (_pending.isNotEmpty) {
      await sync();
    }

    if (epoch != _epoch) return false;

    await _reconcileAfterResolution(operation);

    return epoch == _epoch;
  }

  Future<void> discardPending(PendingTaskOperation operation) async {
    final epoch = _epoch;
    _pending.removeWhere((item) => item.id == operation.id);

    if (!await _persistQueue() || epoch != _epoch) return;

    _syncState = _pending.isEmpty
        ? TaskSyncState.idle
        : TaskSyncState.waitingToSync;

    _notify();
  }

  /// Persists the latest server snapshot observed by the conflict sheet so the
  /// explanation survives an app restart.
  Future<void> updateConflictServerState(
    PendingTaskOperation operation,
    CropScheduleModel schedule,
    FarmActivityItemModel? activity,
  ) async {
    if (_accountId == null) return;
    final epoch = _epoch;
    final index = _pending.indexWhere((item) => item.id == operation.id);
    if (index == -1) return;

    _pending[index] = _pending[index].copyWith(
      serverRevision: schedule.scheduleRevision,
      serverStatus: activity?.status.wireValue,
      serverScheduledDate: activity?.scheduledDate,
      serverCompletedDate: activity?.completedDate,
      conflictDetectedAt: _pending[index].conflictDetectedAt ?? DateTime.now(),
    );

    if (await _persistQueue() && epoch == _epoch) _notify();
  }

  FarmActivityItemModel? _activityById(
    CropScheduleModel schedule,
    String activityId,
  ) {
    for (final activity in schedule.activities) {
      if (activity.id == activityId) return activity;
    }
    return null;
  }

  ConflictCategory? _lifecycleBlock(
    CropScheduleModel schedule,
    FarmActivityItemModel activity,
  ) {
    final status = schedule.status.trim().toUpperCase();
    if (status == 'HARVESTED' || status == 'CANCELLED') {
      return ConflictCategory.cropLifecycle;
    }
    if (activity.isResolved) {
      return ConflictCategory.validation;
    }
    final stageId = activity.stageId;
    if (stageId != null &&
        !schedule.stages.any((stage) => stage.id == stageId)) {
      return ConflictCategory.validation;
    }
    return null;
  }

  void _replaceOperationAndDependencies(
    int index,
    PendingTaskOperation replacement,
  ) {
    final originalId = _pending[index].id;
    _pending[index] = replacement;

    for (var i = 0; i < _pending.length; i++) {
      final item = _pending[i];
      if (!item.dependencyIds.contains(originalId)) continue;

      _pending[i] = item.copyWith(
        dependencyIds: [
          for (final id in item.dependencyIds)
            if (id == originalId) replacement.id else id,
        ],
      );
    }
  }

  Future<void> _recordResolutionFailure(
    PendingTaskOperation operation,
    TaskApiException error,
  ) async {
    final index = _pending.indexWhere((item) => item.id == operation.id);
    if (index == -1) return;

    final category = _classifyConflict(error, operation);

    _pending[index] = _pending[index].copyWith(
      conflictCategory: category,
      conflictDetectedAt: _pending[index].conflictDetectedAt ?? DateTime.now(),
      lastError: error.message,
      failureCategory: category == ConflictCategory.permissionRevoked
          ? QueueFailureCategory.authorization
          : category == ConflictCategory.connectivity
          ? QueueFailureCategory.network
          : QueueFailureCategory.conflict,
    );

    if (await _persistQueue()) _notify();
  }

  Future<void> _reconcileAfterResolution(PendingTaskOperation operation) async {
    onScheduleChanged?.call();

    final farmId = _selectedFarmId;
    if (farmId != null) {
      await loadFarm(farmId, afterMutation: true);
    }

    await loadCropSchedule(operation.cropSeasonId, afterMutation: true);
  }

  // ============================================================
  // OPTIMISTIC LOCAL APPLICATION
  // ============================================================

  ScheduleTimelineModel _applyPendingToTimeline(
    ScheduleTimelineModel timeline,
  ) {
    if (_pending.isEmpty) return timeline;
    final activities = timeline.activities.toList();
    final positions = {
      for (var i = 0; i < activities.length; i++) activities[i].id: i,
    };
    for (final operation in _pending) {
      final index = positions[operation.activityId];
      if (index == null) continue;
      final item = activities[index];

      switch (operation.kind) {
        case PendingOperationKind.complete:
          activities[index] = item.copyWith(
            status: TaskActivityStatus.completed,
            completedDate: operation.completedDate,
          );
        case PendingOperationKind.skip:
          activities[index] = item.copyWith(
            status: TaskActivityStatus.skipped,
            completedDate: DateTime.now(),
            skipReason: operation.skipReason,
            skipReasonNote: operation.skipReasonNote,
          );
        case PendingOperationKind.reschedule:
          activities[index] = item.copyWith(
            scheduledDate: operation.scheduledDate,
          );
      }
    }

    return ScheduleTimelineModel(
      farmId: timeline.farmId,
      farmToday: timeline.farmToday,
      timezoneResolved: timeline.timezoneResolved,
      activities: activities,
    );
  }

  void _applyOptimistic(PendingTaskOperation operation) {
    final farmId = _selectedFarmId;

    if (farmId == null) return;

    final timeline = _timelines[farmId];

    if (timeline == null) return;

    _timelines[farmId] = _applyPendingToTimeline(timeline);
  }

  // ============================================================
  // STAGE / BULK / AI OPERATIONS
  // ============================================================

  BulkPreviewModel? _bulkPreview;
  AIProposalModel? _aiProposal;
  String? _scheduleError;

  BulkPreviewModel? get bulkPreview => _bulkPreview;
  AIProposalModel? get aiProposal => _aiProposal;
  String? get scheduleError => _scheduleError;

  Future<BulkPreviewModel?> previewBulkChanges(
    String cropId,
    List<ScheduleChangeInput> changes,
  ) async {
    final epoch = _epoch;
    _scheduleError = null;

    try {
      final preview = await _repository.previewBulk(cropId, changes);
      if (epoch != _epoch) return null;

      _bulkPreview = preview;
      _notify();

      return preview;
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return null;
      _scheduleError = error.message;
      _notify();
      return null;
    }
  }

  Future<bool> applyBulkChanges(
    String cropId, {
    required List<ScheduleChangeInput> changes,
    required int expectedRevision,
    String? note,
  }) async {
    final epoch = _epoch;
    _scheduleError = null;

    try {
      await _repository.applyBulk(
        cropId,
        changes: changes,
        expectedRevision: expectedRevision,
        operationId: _newOperationId(),
        note: note,
      );

      if (epoch != _epoch) return false;
      onScheduleChanged?.call();
      await loadCropSchedule(cropId, afterMutation: true);
      if (epoch != _epoch) return false;

      final farmId = _selectedFarmId;

      if (farmId != null) {
        await loadFarm(farmId, afterMutation: true);
        if (epoch != _epoch) return false;
      }

      _bulkPreview = null;
      _notify();

      return true;
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return false;
      _scheduleError = error.isConflict
          ? 'The schedule changed on another device. Review the latest dates.'
          : error.message;
      _notify();
      return false;
    }
  }

  Future<AIProposalModel?> proposeAiSchedule(
    String cropId, {
    String? triggerActivityId,
    String? observation,
  }) async {
    final epoch = _epoch;
    _scheduleError = null;
    _aiProposal = null;

    try {
      final proposal = await _repository.proposeAiSchedule(
        cropId,
        triggerActivityId: triggerActivityId,
        observation: observation,
      );

      if (epoch != _epoch) return null;
      _aiProposal = proposal;
      _notify();

      return proposal;
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return null;
      _scheduleError = error.message;
      _notify();
      return null;
    }
  }

  Future<bool> confirmAiSchedule(AIProposalModel proposal) async {
    final changes = proposal.changes
        .where((item) => item.changed && item.applicable)
        .map(
          (item) => ScheduleChangeInput(
            activityId: item.activityId,
            scheduledDate: item.proposedDate,
          ),
        )
        .toList();

    return applyAiChanges(
      proposal.cropSeasonId,
      changes: changes,
      baseRevision: proposal.baseRevision,
      rationale: proposal.rationale,
    );
  }

  /// Applies farmer-reviewed AI dates (which may have been edited).
  Future<bool> applyAiChanges(
    String cropId, {
    required List<ScheduleChangeInput> changes,
    required int baseRevision,
    String? rationale,
  }) async {
    final epoch = _epoch;
    if (changes.isEmpty) {
      _scheduleError = 'The AI proposal has no applicable changes.';
      _notify();
      return false;
    }

    try {
      await _repository.confirmAiSchedule(
        cropId,
        changes: changes,
        baseRevision: baseRevision,
        operationId: _newOperationId(),
        rationale: rationale,
      );

      if (epoch != _epoch) return false;
      onScheduleChanged?.call();
      await loadCropSchedule(cropId, afterMutation: true);
      if (epoch != _epoch) return false;

      final farmId = _selectedFarmId;

      if (farmId != null) {
        await loadFarm(farmId, afterMutation: true);
        if (epoch != _epoch) return false;
      }

      _aiProposal = null;
      _notify();

      return true;
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return false;
      _scheduleError = error.isConflict
          ? 'The schedule changed while you were reviewing. Generate it again.'
          : error.message;
      _notify();
      return false;
    }
  }

  Future<bool> startStage(
    String stageId, {
    DateTime? startedOn,
    int? expectedRevision,
  }) async {
    final epoch = _epoch;
    try {
      await _repository.startStage(
        stageId: stageId,
        startedOn: startedOn,
        expectedRevision: expectedRevision,
      );

      if (epoch != _epoch) return false;
      onScheduleChanged?.call();
      final farmId = _selectedFarmId;

      if (farmId != null) {
        await loadFarm(farmId, afterMutation: true);
      }

      return true;
    } catch (_) {
      return false;
    }
  }

  // Online-only lifecycle corrections (not part of the offline queue).

  Future<bool> restoreActivity(FarmActivityItemModel activity) async {
    return _runLifecycle(
      () => _repository.restoreActivity(
        activityId: activity.id,
        expectedRevision: activity.cropScheduleRevision,
        operationId: _newOperationId(),
      ),
    );
  }

  Future<bool> reopenActivity(
    FarmActivityItemModel activity, {
    String? note,
  }) async {
    return _runLifecycle(
      () => _repository.reopenActivity(
        activityId: activity.id,
        expectedRevision: activity.cropScheduleRevision,
        operationId: _newOperationId(),
        note: note,
      ),
    );
  }

  Future<bool> correctActivity(
    FarmActivityItemModel activity, {
    required DateTime completedDate,
    required String note,
  }) async {
    return _runLifecycle(
      () => _repository.correctActivity(
        activityId: activity.id,
        completedDate: completedDate,
        note: note,
        expectedRevision: activity.cropScheduleRevision,
        operationId: _newOperationId(),
      ),
    );
  }

  Future<bool> setActivityReminderTime(
    FarmActivityItemModel activity, {
    required int hour,
    required int minute,
  }) {
    return _runLifecycle(
      () => _repository.setActivityReminderTime(
        activityId: activity.id,
        hour: hour,
        minute: minute,
        expectedRevision: activity.cropScheduleRevision,
        operationId: _newOperationId(),
      ),
    );
  }

  Future<bool> _runLifecycle(
    Future<ScheduleMutationResultModel> Function() call,
  ) async {
    final epoch = _epoch;
    try {
      await call();
      if (epoch != _epoch) return false;
      onScheduleChanged?.call();

      final farmId = _selectedFarmId;

      if (farmId != null) {
        await loadFarm(farmId, afterMutation: true);
      }

      return true;
    } on TaskApiException catch (error) {
      if (epoch != _epoch) return false;
      _syncMessage = error.message;
      _syncState = error.isConflict
          ? TaskSyncState.conflict
          : TaskSyncState.failed;
      _notify();
      return false;
    }
  }

  // ============================================================
  // INTERNALS
  // ============================================================

  bool _hasUnresolvedDependency(
    PendingTaskOperation operation, {
    required Map<String, PendingTaskOperation> pendingById,
    required Set<String> blockedOperationIds,
    required Set<String> cyclic,
  }) {
    for (final dependencyId in operation.dependencyIds) {
      final predecessor = pendingById[dependencyId];

      // A dependency that is no longer queued was either confirmed and
      // removed, or never existed in this queue. Neither may strand the
      // dependent forever.
      if (predecessor == null) continue;

      if (cyclic.contains(dependencyId) ||
          blockedOperationIds.contains(dependencyId) ||
          predecessor.status == PendingOperationStatus.conflict ||
          predecessor.status == PendingOperationStatus.permanentFailure ||
          predecessor.status == PendingOperationStatus.waitingAuth) {
        return true;
      }

      // Still queued: it must be confirmed and removed before this runs.
      return true;
    }

    return false;
  }

  ConflictCategory _classifyConflict(
    TaskApiException error,
    PendingTaskOperation operation,
  ) {
    final message = error.message.toLowerCase();
    final status = error.statusCode;

    if (status == 401) return ConflictCategory.authentication;
    if (status == 403) return ConflictCategory.permissionRevoked;
    if (status == null || error.isNetworkFailure) {
      return ConflictCategory.connectivity;
    }

    final lifecycle =
        message.contains('harvest') ||
        message.contains('cancel') ||
        message.contains('historical') ||
        message.contains('lifecycle') ||
        message.contains('no longer active');

    if (status == 404) {
      return message.contains('crop') || message.contains('season')
          ? ConflictCategory.cropLifecycle
          : ConflictCategory.activityDeleted;
    }

    if (status == 409) {
      if (message.contains('operation id')) return ConflictCategory.validation;
      return lifecycle
          ? ConflictCategory.cropLifecycle
          : ConflictCategory.scheduleRevision;
    }

    if (status == 400 || status == 422) {
      return lifecycle
          ? ConflictCategory.cropLifecycle
          : ConflictCategory.validation;
    }

    return ConflictCategory.unknown;
  }

  Future<void> _refreshAfterSync() async {
    final epoch = _epoch;
    onScheduleChanged?.call();
    try {
      await loadOverview(forceRefresh: true, afterMutation: true);
      if (epoch != _epoch) return;

      final farmId = _selectedFarmId;

      if (farmId != null) {
        await loadFarm(farmId, afterMutation: true);
      }
    } catch (_) {
      // A refresh failure never rolls back a confirmed mutation.
    }
  }

  Future<void> _syncLocalReminders(
    ScheduleTimelineModel timeline,
    String? farmTimezone,
  ) async {
    final sync = _localReminderSync;

    if (sync == null) return;

    // Preferences are loaded lazily from the server. Wait for them so the
    // first timeline load can already schedule correct on-device reminders.
    try {
      await _preferencesLoader?.call();
    } catch (_) {
      // Best effort: fall through with whatever is cached.
    }

    final preferences = _preferencesReader?.call();

    if (preferences == null) return;

    final translate =
        _translate ??
        (String key, [Map<String, Object?> values = const {}]) => key;

    final reminders = LocalReminderPlanner.plan(
      activities: timeline.activities,
      preferences: preferences,
      farmTimezone: farmTimezone,
      now: DateTime.now(),
      t: translate,
    );

    await sync.sync(reminders);
  }

  void _markOnline() {
    if (_pending.isNotEmpty &&
        _retryAttempt >= 6 &&
        _syncState == TaskSyncState.waitingToSync) {
      unawaited(retrySync());
    }
    if (_syncState == TaskSyncState.offline) {
      _syncState = _pending.isEmpty
          ? TaskSyncState.idle
          : TaskSyncState.waitingToSync;
    }
  }

  Future<bool> _persistQueue() async {
    final account = _accountId;
    if (account == null || !_queueReady) return false;
    final epoch = _epoch;
    final snapshot = List<PendingTaskOperation>.of(_pending);
    final write = _writes.then(
      (_) => _offlineStore.saveQueue(account, snapshot),
    );
    _writes = write.catchError((_) {});
    try {
      await write;
      return epoch == _epoch;
    } catch (_) {
      if (epoch == _epoch) {
        _syncState = TaskSyncState.failed;
        _syncMessage = 'Could not save task changes on this device.';
        _notify();
      }
      return false;
    }
  }

  String _newOperationId() {
    final random = Random.secure().nextInt(1 << 32).toRadixString(16);
    return 'op-${DateTime.now().microsecondsSinceEpoch}-$random';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _epoch++;
    _cropReads.clear();
    _disposed = true;
    super.dispose();
  }
}
