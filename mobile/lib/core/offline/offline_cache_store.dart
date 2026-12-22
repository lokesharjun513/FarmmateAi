import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A versioned, account-scoped cache record.
///
/// Records never contain credentials: callers cache business payloads only.
class OfflineCacheRecord {
  const OfflineCacheRecord({
    required this.accountId,
    required this.resourceType,
    required this.resourceId,
    required this.syncedAt,
    required this.data,
    this.schemaVersion = OfflineCacheStore.schemaVersion,
    this.metadata = const {},
  });

  final String accountId;
  final String resourceType;
  final String resourceId;
  final DateTime syncedAt;
  final Map<String, dynamic> data;
  final int schemaVersion;
  final Map<String, dynamic> metadata;

  bool isStale(Duration maxAge, {DateTime? now}) {
    return (now ?? DateTime.now()).difference(syncedAt) > maxAge;
  }

  Map<String, dynamic> toJson() => {
    'schema_version': schemaVersion,
    'account_id': accountId,
    'resource_type': resourceType,
    'resource_id': resourceId,
    'synced_at': syncedAt.toUtc().toIso8601String(),
    'metadata': metadata,
    'data': data,
  };

  static OfflineCacheRecord? fromJson(
    Map<String, dynamic> json, {
    required String expectedAccountId,
    required String expectedResourceType,
    required String expectedResourceId,
  }) {
    if (json['schema_version'] != OfflineCacheStore.schemaVersion) {
      return null;
    }

    final accountId = json['account_id']?.toString() ?? '';
    final resourceType = json['resource_type']?.toString() ?? '';
    final resourceId = json['resource_id']?.toString() ?? '';
    final syncedAt = DateTime.tryParse(json['synced_at']?.toString() ?? '');
    final data = json['data'];

    if (accountId != expectedAccountId ||
        resourceType != expectedResourceType ||
        resourceId != expectedResourceId ||
        syncedAt == null ||
        data is! Map) {
      return null;
    }

    final metadata = json['metadata'];

    return OfflineCacheRecord(
      accountId: accountId,
      resourceType: resourceType,
      resourceId: resourceId,
      syncedAt: syncedAt.toUtc(),
      data: data.cast<String, dynamic>(),
      metadata: metadata is Map
          ? metadata.map((key, value) => MapEntry(key.toString(), value))
          : const {},
    );
  }
}

/// Shared persistent cache for farmer-facing data.
///
/// - Keys are namespaced by account, resource type and resource id.
/// - Every record is a versioned envelope with a synchronization timestamp.
/// - Writes are serialized per store instance so JSON documents cannot
///   interleave.
/// - Pending mutations live in a separate store and are never pruned here.
class OfflineCacheStore {
  OfflineCacheStore({
    FlutterSecureStorage? storage,
    DateTime Function()? clock,
    this.maxEntriesPerResource = 50,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _clock = clock ?? DateTime.now;

  static const int schemaVersion = 1;
  static const String _prefix = 'farmmate_cache_v1';

  /// Process-wide instance used by providers so writes serialize.
  static final OfflineCacheStore shared = OfflineCacheStore();

  String? Function()? _accountIdProvider;

  /// Binds the current authenticated account id (set once at app startup).
  void bindAccountProvider(String? Function()? provider) {
    _accountIdProvider = provider;
  }

  String? get currentAccountId => _accountIdProvider?.call();

  final FlutterSecureStorage _storage;
  final DateTime Function() _clock;
  final int maxEntriesPerResource;

  // Shared by every instance in the same zone so concurrent writes and
  // account cleanup from different providers cannot interleave. Keeping it
  // zone-local also isolates widget tests, which each run in a fresh
  // fake-async zone.
  static final Expando<Future<void>> _sharedTails = Expando<Future<void>>(
    'offline-cache-tails',
  );

  static Future<void> get _sharedTail =>
      _sharedTails[Zone.current] ?? Future.value();

  static set _sharedTail(Future<void> value) {
    _sharedTails[Zone.current] = value;
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final previous = _sharedTail;

    _sharedTail = completer.future.then<void>((_) {}, onError: (_) {});

    () async {
      try {
        await previous;
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    }();

    return completer.future;
  }

  String _encode(String value) => Uri.encodeComponent(value);

  String _key(String accountId, String resourceType, String resourceId) {
    return '$_prefix|${_encode(accountId)}|${_encode(resourceType)}|'
        '${_encode(resourceId)}';
  }

  String _resourcePrefix(String accountId, String resourceType) {
    return '$_prefix|${_encode(accountId)}|${_encode(resourceType)}|';
  }

  String _accountPrefix(String accountId) {
    return '$_prefix|${_encode(accountId)}|';
  }

  Future<void> write({
    required String accountId,
    required String resourceType,
    required String resourceId,
    required Map<String, dynamic> data,
    Map<String, dynamic> metadata = const {},
    DateTime? syncedAt,
  }) {
    return _serialize(() async {
      final record = OfflineCacheRecord(
        accountId: accountId,
        resourceType: resourceType,
        resourceId: resourceId,
        syncedAt: (syncedAt ?? _clock()).toUtc(),
        data: data,
        metadata: metadata,
      );

      final key = _key(accountId, resourceType, resourceId);
      final existingRaw = await _storage.read(key: key);

      if (existingRaw != null) {
        try {
          final existing = jsonDecode(existingRaw);
          if (existing is Map &&
              existing['schema_version'] == schemaVersion &&
              existing['account_id'] == accountId &&
              jsonEncode(existing['data']) == jsonEncode(data) &&
              jsonEncode(existing['metadata'] ?? const {}) ==
                  jsonEncode(metadata)) {
            // Identical payload: avoid the expensive encrypt/write cycle.
            return;
          }
        } catch (_) {
          // Fall through and overwrite the corrupt value.
        }
      }

      await _storage.write(key: key, value: jsonEncode(record.toJson()));

      await _pruneInternal(accountId, resourceType);
    });
  }

  Future<OfflineCacheRecord?> read({
    required String accountId,
    required String resourceType,
    required String resourceId,
  }) async {
    final key = _key(accountId, resourceType, resourceId);
    final raw = await _storage.read(key: key);

    if (raw == null || raw.trim().isEmpty) return null;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await _storage.delete(key: key);
        return null;
      }

      final record = OfflineCacheRecord.fromJson(
        decoded.cast<String, dynamic>(),
        expectedAccountId: accountId,
        expectedResourceType: resourceType,
        expectedResourceId: resourceId,
      );

      if (record == null) {
        // Incompatible schema or a record that does not belong to this
        // account/resource: never expose it.
        await _storage.delete(key: key);
      }

      return record;
    } catch (_) {
      // Corrupt JSON: drop the entry so the next successful fetch repairs it.
      await _storage.delete(key: key);
      return null;
    }
  }

  Future<List<OfflineCacheRecord>> readAll({
    required String accountId,
    required String resourceType,
  }) async {
    final all = await _storage.readAll();
    final prefix = _resourcePrefix(accountId, resourceType);
    final records = <OfflineCacheRecord>[];

    for (final entry in all.entries) {
      if (!entry.key.startsWith(prefix)) continue;

      final resourceId = Uri.decodeComponent(
        entry.key.substring(prefix.length),
      );

      final record = await read(
        accountId: accountId,
        resourceType: resourceType,
        resourceId: resourceId,
      );

      if (record != null) records.add(record);
    }

    records.sort((a, b) => b.syncedAt.compareTo(a.syncedAt));
    return records;
  }

  Future<void> delete({
    required String accountId,
    required String resourceType,
    required String resourceId,
  }) {
    return _serialize(
      () => _storage.delete(key: _key(accountId, resourceType, resourceId)),
    );
  }

  Future<void> clearResource({
    required String accountId,
    required String resourceType,
  }) {
    return _serialize(() async {
      await _deleteByPrefix(_resourcePrefix(accountId, resourceType));
    });
  }

  /// Deletes every cache record owned by the account.
  ///
  /// Scans all keys (not just an index) so interrupted writes and
  /// dynamically generated resource ids cannot be left behind. Pending
  /// mutations are stored elsewhere and are deliberately untouched.
  Future<void> clearAccount(String accountId) {
    return _serialize(() async {
      await _deleteByPrefix(_accountPrefix(accountId));
    });
  }

  Future<void> prune({
    required String accountId,
    required String resourceType,
    int? keep,
  }) {
    return _serialize(
      () => _pruneInternal(accountId, resourceType, keep: keep),
    );
  }

  Future<void> _pruneInternal(
    String accountId,
    String resourceType, {
    int? keep,
  }) async {
    final limit = keep ?? maxEntriesPerResource;
    if (limit <= 0) return;

    final all = await _storage.readAll();
    final prefix = _resourcePrefix(accountId, resourceType);
    final entries = <({String key, DateTime syncedAt})>[];

    for (final entry in all.entries) {
      if (!entry.key.startsWith(prefix)) continue;

      DateTime? syncedAt;
      try {
        final decoded = jsonDecode(entry.value);
        if (decoded is Map) {
          syncedAt = DateTime.tryParse(
            decoded['synced_at']?.toString() ?? '',
          )?.toUtc();
        }
      } catch (_) {
        // Corrupt entries sort last and are removed first.
      }

      entries.add((
        key: entry.key,
        syncedAt: syncedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
      ));
    }

    if (entries.length <= limit) return;

    entries.sort((a, b) => b.syncedAt.compareTo(a.syncedAt));

    for (final entry in entries.skip(limit)) {
      await _storage.delete(key: entry.key);
    }
  }

  Future<void> _deleteByPrefix(String prefix) async {
    final all = await _storage.readAll();

    for (final key in all.keys) {
      if (key.startsWith(prefix)) {
        await _storage.delete(key: key);
      }
    }
  }
}
