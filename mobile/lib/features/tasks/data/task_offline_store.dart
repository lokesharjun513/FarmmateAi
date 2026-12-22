import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'models/task_models.dart';

/// Durable, account-isolated offline storage for the Tasks workspace.
///
/// Decision (documented in the P4.3 report): the project already depends
/// on `flutter_secure_storage` for the auth token, so the offline cache
/// and mutation queue reuse it instead of adding a new database package.
/// Values are JSON documents scoped by the authenticated account id, so
/// one account can never read or sync another account's data. The cached
/// payloads are bounded: the latest overview, the last viewed farm
/// timeline and at most [_maxCachedCrops] crop schedules.
///
/// This is an internal reliability mechanism in the online-first product:
/// it protects in-flight work and interrupted requests, it is not a
/// user-facing offline browsing mode.
class TaskOfflineStore {
  TaskOfflineStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const int _maxCachedCrops = 5;

  final FlutterSecureStorage _storage;

  String _key(String accountId, String suffix) {
    final safeAccount = accountId.trim().isEmpty
        ? 'anonymous'
        : accountId.trim();
    return 'farmmate_tasks_${safeAccount}_$suffix';
  }

  // ============================================================
  // QUEUE
  // ============================================================

  Future<void> saveQueue(
    String accountId,
    List<PendingTaskOperation> operations,
  ) async {
    await _storage.write(
      key: _key(accountId, 'queue'),
      value: jsonEncode(operations.map((item) => item.toJson()).toList()),
    );
  }

  Future<List<PendingTaskOperation>> loadQueue(String accountId) async {
    final raw = await _storage.read(key: _key(accountId, 'queue'));

    if (raw == null) return const [];
    final decoded = jsonDecode(raw) as List;
    return decoded.map((item) {
      final data = (item as Map).cast<String, dynamic>();
      final operation = PendingTaskOperation.fromJson(data);
      if (operation.id.isEmpty ||
          operation.activityId.isEmpty ||
          operation.kind.name != data['kind'] ||
          (operation.kind == PendingOperationKind.reschedule &&
              operation.scheduledDate == null)) {
        throw const FormatException('Invalid queued task change');
      }
      return operation;
    }).toList();
  }

  // ============================================================
  // OVERVIEW
  // ============================================================

  Future<void> saveOverview(
    String accountId,
    TasksOverviewModel overview,
  ) async {
    await _storage.write(
      key: _key(accountId, 'overview'),
      value: jsonEncode(overview.toJson()),
    );
  }

  Future<TasksOverviewModel?> loadOverview(String accountId) async {
    final decoded = _decodeMap(
      await _storage.read(key: _key(accountId, 'overview')),
    );

    if (decoded == null) return null;

    try {
      return TasksOverviewModel.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  // ============================================================
  // FARM TIMELINE
  // ============================================================

  Future<void> saveTimeline(
    String accountId,
    ScheduleTimelineModel timeline,
  ) async {
    await _storage.write(
      key: _key(accountId, 'timeline_${timeline.farmId}'),
      value: jsonEncode(timeline.toJson()),
    );
  }

  Future<ScheduleTimelineModel?> loadTimeline(
    String accountId,
    String farmId,
  ) async {
    final decoded = _decodeMap(
      await _storage.read(key: _key(accountId, 'timeline_$farmId')),
    );

    if (decoded == null) return null;

    try {
      return ScheduleTimelineModel.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  // ============================================================
  // CROP SCHEDULES (bounded LRU-ish map)
  // ============================================================

  Future<Map<String, dynamic>> _loadScheduleMap(String accountId) async {
    return _decodeMap(await _storage.read(key: _key(accountId, 'crops'))) ??
        <String, dynamic>{};
  }

  Future<void> saveCropSchedule(
    String accountId,
    CropScheduleModel schedule,
  ) async {
    final map = await _loadScheduleMap(accountId);

    map[schedule.cropSeasonId] = {
      'saved_at': DateTime.now().toIso8601String(),
      'data': schedule.toJson(),
    };

    // Keep the most recently saved entries only.
    final entries = map.entries.toList()
      ..sort((a, b) {
        final aAt = (a.value as Map?)?['saved_at']?.toString() ?? '';
        final bAt = (b.value as Map?)?['saved_at']?.toString() ?? '';
        return bAt.compareTo(aAt);
      });

    final trimmed = <String, dynamic>{
      for (final entry in entries.take(_maxCachedCrops)) entry.key: entry.value,
    };

    await _storage.write(
      key: _key(accountId, 'crops'),
      value: jsonEncode(trimmed),
    );
  }

  Future<CropScheduleModel?> loadCropSchedule(
    String accountId,
    String cropId,
  ) async {
    final map = await _loadScheduleMap(accountId);

    final entry = map[cropId];

    if (entry is! Map) return null;

    final data = entry['data'];

    if (data is! Map) return null;

    try {
      return CropScheduleModel.fromJson(data.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  // ============================================================
  // ACCOUNT LIFECYCLE
  // ============================================================

  /// Clears this account's cached data and queue (used only when the
  /// farmer explicitly discards offline data; logout keeps it isolated
  /// by account key).
  ///
  /// Scans by key prefix so dynamically generated entries
  /// (`timeline_<farmId>`, future resource types) cannot be left behind.
  Future<void> clearAccount(String accountId) async {
    final prefix = _key(accountId, '');
    final all = await _storage.readAll();

    for (final key in all.keys) {
      if (key.startsWith(prefix)) {
        await _storage.delete(key: key);
      }
    }
  }

  // ============================================================
  // DECODING
  // ============================================================

  Map<String, dynamic>? _decodeMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;

    try {
      final value = jsonDecode(raw);
      return value is Map ? value.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }
}
