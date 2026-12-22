import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/offline/offline_cache_store.dart';
import 'package:mobile/features/farmer/data/farmer_repository.dart';
import 'package:mobile/features/farmer/data/models/farmer_profile_model.dart';
import 'package:mobile/features/farmer/data/providers/farmer_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_offline_store.dart';

class _MemoryStorage extends FlutterSecureStorage {
  const _MemoryStorage();

  static final Map<String, String> values = {};
  static int writes = 0;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
      writes++;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }

  @override
  Future<Map<String, String>> readAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => Map.of(values);
}

void main() {
  setUp(() {
    _MemoryStorage.values.clear();
    _MemoryStorage.writes = 0;
  });

  OfflineCacheStore store({int maxEntries = 50}) => OfflineCacheStore(
    storage: const _MemoryStorage(),
    clock: () => DateTime.utc(2026, 12, 21, 12),
    maxEntriesPerResource: maxEntries,
  );

  test('round-trips a versioned record with metadata', () async {
    final cache = store();

    await cache.write(
      accountId: 'account-a',
      resourceType: 'farmer_profile',
      resourceId: 'latest',
      data: {'name': 'Farmer A'},
      metadata: {'source': 'server'},
    );

    final record = await cache.read(
      accountId: 'account-a',
      resourceType: 'farmer_profile',
      resourceId: 'latest',
    );

    expect(record, isNotNull);
    expect(record!.accountId, 'account-a');
    expect(record.data['name'], 'Farmer A');
    expect(record.metadata['source'], 'server');
    expect(record.syncedAt, DateTime.utc(2026, 12, 21, 12));
  });

  test('never returns another account record', () async {
    final cache = store();

    await cache.write(
      accountId: 'account-a',
      resourceType: 'dashboard',
      resourceId: 'latest',
      data: {'value': 1},
    );

    final other = await cache.read(
      accountId: 'account-b',
      resourceType: 'dashboard',
      resourceId: 'latest',
    );

    expect(other, isNull);
  });

  test('drops corrupt JSON and incompatible schema versions', () async {
    final cache = store();

    await cache.write(
      accountId: 'account-a',
      resourceType: 'farms',
      resourceId: 'latest',
      data: {'value': 1},
    );

    final key = _MemoryStorage.values.keys.single;
    _MemoryStorage.values[key] = '{not-json';
    expect(
      await cache.read(
        accountId: 'account-a',
        resourceType: 'farms',
        resourceId: 'latest',
      ),
      isNull,
    );
    expect(_MemoryStorage.values, isEmpty);

    await cache.write(
      accountId: 'account-a',
      resourceType: 'farms',
      resourceId: 'latest',
      data: {'value': 2},
    );

    final stored = jsonDecode(_MemoryStorage.values.values.single) as Map;
    stored['schema_version'] = 999;
    _MemoryStorage.values[_MemoryStorage.values.keys.single] = jsonEncode(
      stored,
    );

    expect(
      await cache.read(
        accountId: 'account-a',
        resourceType: 'farms',
        resourceId: 'latest',
      ),
      isNull,
    );
  });

  test('clearAccount deletes every resource for that account only', () async {
    final cache = store();

    for (final type in ['dashboard', 'farms', 'weather', 'notifications']) {
      await cache.write(
        accountId: 'account-a',
        resourceType: type,
        resourceId: type == 'weather' ? 'farm-1' : 'latest',
        data: {'type': type},
      );
    }
    await cache.write(
      accountId: 'account-b',
      resourceType: 'dashboard',
      resourceId: 'latest',
      data: {'type': 'b'},
    );

    await cache.clearAccount('account-a');

    expect(
      await cache.readAll(accountId: 'account-a', resourceType: 'dashboard'),
      isEmpty,
    );
    expect(
      await cache.readAll(accountId: 'account-a', resourceType: 'weather'),
      isEmpty,
    );
    expect(
      await cache.read(
        accountId: 'account-b',
        resourceType: 'dashboard',
        resourceId: 'latest',
      ),
      isNotNull,
    );
  });

  test('prunes oldest records per resource', () async {
    final cache = store(maxEntries: 2);

    for (var i = 0; i < 4; i++) {
      await cache.write(
        accountId: 'account-a',
        resourceType: 'timeline',
        resourceId: 'farm-$i',
        data: {'i': i},
        syncedAt: DateTime.utc(2026, 12, 21, 10 + i),
      );
    }

    final records = await cache.readAll(
      accountId: 'account-a',
      resourceType: 'timeline',
    );

    expect(records.length, 2);
    expect(records.map((r) => r.resourceId).toSet(), {'farm-2', 'farm-3'});
  });

  test('serializes concurrent writes without losing records', () async {
    final cache = store();

    await Future.wait([
      for (var i = 0; i < 20; i++)
        cache.write(
          accountId: 'account-a',
          resourceType: 'crop',
          resourceId: 'crop-$i',
          data: {'i': i},
        ),
    ]);

    final records = await cache.readAll(
      accountId: 'account-a',
      resourceType: 'crop',
    );

    expect(records.length, 20);
  });

  test('separate store instances share write serialization', () async {
    final first = store();
    final second = store();

    await Future.wait([
      for (var i = 0; i < 10; i++)
        (i.isEven ? first : second).write(
          accountId: 'account-a',
          resourceType: 'farm',
          resourceId: 'farm-$i',
          data: {'i': i},
        ),
    ]);

    final records = await first.readAll(
      accountId: 'account-a',
      resourceType: 'farm',
    );

    expect(records.length, 10);
  });

  test('unchanged payloads are not rewritten', () async {
    final cache = store();

    Future<void> write() => cache.write(
      accountId: 'account-a',
      resourceType: 'dashboard',
      resourceId: 'latest',
      data: {'value': 1},
    );

    await write();
    final afterFirst = _MemoryStorage.writes;
    await write();

    expect(_MemoryStorage.writes, afterFirst);
  });

  test('TaskOfflineStore.clearAccount removes dynamic timeline keys', () async {
    final tasks = TaskOfflineStore(storage: const _MemoryStorage());
    final timeline = ScheduleTimelineModel(
      farmId: 'farm-1',
      farmToday: DateTime(2026, 12, 21),
      activities: const [],
    );

    await tasks.saveTimeline('account-a', timeline);
    await tasks.saveQueue('account-a', const []);
    await tasks.saveTimeline('account-b', timeline);

    await tasks.clearAccount('account-a');

    expect(await tasks.loadTimeline('account-a', 'farm-1'), isNull);
    expect(await tasks.loadQueue('account-a'), isEmpty);
    expect(await tasks.loadTimeline('account-b', 'farm-1'), isNotNull);
  });

  test('cache cleanup never deletes the pending mutation queue', () async {
    final tasks = TaskOfflineStore(storage: const _MemoryStorage());
    final cache = store();

    await tasks.saveQueue('account-a', const []);
    await cache.write(
      accountId: 'account-a',
      resourceType: 'dashboard',
      resourceId: 'latest',
      data: {'v': 1},
    );

    await cache.clearAccount('account-a');

    expect(
      _MemoryStorage.values.keys.any(
        (key) => key.startsWith('farmmate_tasks_account-a_queue'),
      ),
      isTrue,
    );
  });

  test('benchmark small, medium and large synthetic records', () async {
    final cache = store(maxEntries: 10);

    for (final size in [10, 1000, 20000]) {
      final payload = {
        'items': [
          for (var i = 0; i < size; i++)
            {'id': 'item-$i', 'title': 'Activity $i', 'done': i.isEven},
        ],
      };

      final watch = Stopwatch()..start();
      await cache.write(
        accountId: 'bench',
        resourceType: 'bench',
        resourceId: '$size',
        data: payload,
      );
      final writeMs = watch.elapsedMilliseconds;

      watch
        ..reset()
        ..start();
      final restored = await cache.read(
        accountId: 'bench',
        resourceType: 'bench',
        resourceId: '$size',
      );
      final readMs = watch.elapsedMilliseconds;

      final bytes = jsonEncode(restored!.data).length;
      // ignore: avoid_print
      print(
        'cache benchmark items=$size bytes=$bytes '
        'write=${writeMs}ms read=${readMs}ms',
      );

      expect((restored.data['items'] as List).length, size);
    }
  });

  test('FarmerProvider restores a cached profile when refresh fails', () async {
    final cache = store()..bindAccountProvider(() => 'account-a');

    const profile = FarmerProfileModel(
      id: 'farmer-1',
      userId: 'user-1',
      preferredLanguage: 'English',
      experienceYears: 3,
      profileCompletion: 80,
      onboardingCompleted: true,
    );

    await cache.write(
      accountId: 'account-a',
      resourceType: 'farmer_profile',
      resourceId: 'latest',
      data: profile.toJson(),
    );

    final provider = FarmerProvider(
      farmerRepository: _OfflineFarmerRepository(),
      cache: cache,
    );

    await provider.loadProfile();

    expect(provider.profile?.id, 'farmer-1');
    expect(provider.isUsingCachedData, isTrue);

    provider.dispose();
  });

  test('FarmProvider restores the cached list when refresh fails', () async {
    final cache = store()..bindAccountProvider(() => 'account-a');

    final farm = FarmModel(
      id: 'farm-1',
      farmerId: 'farmer-1',
      farmName: 'Saved Farm',
      state: 'Andhra Pradesh',
      district: 'Nellore',
      mandal: 'Kavali',
      village: 'Village',
      latitude: 14.9,
      longitude: 79.9,
      landArea: 1,
      landUnit: 'Acres',
      soilType: null,
      waterSource: null,
      waterAvailability: null,
      irrigationMethod: null,
      isPrimary: true,
      timezone: 'Asia/Kolkata',
    );

    await cache.write(
      accountId: 'account-a',
      resourceType: 'farm_list',
      resourceId: 'latest',
      data: {
        'items': [farm.toJson()],
      },
    );

    final provider = FarmProvider(
      repository: _OfflineFarmRepository(),
      cache: cache,
    );

    await provider.loadFarms();

    expect(provider.farms.single.farmName, 'Saved Farm');
    expect(provider.isUsingCachedData, isTrue);

    provider.dispose();
  });

  test('a second account cannot read the first account cache', () async {
    final cache = store()..bindAccountProvider(() => 'account-b');

    await cache.write(
      accountId: 'account-a',
      resourceType: 'farmer_profile',
      resourceId: 'latest',
      data: {
        'id': 'farmer-1',
        'user_id': 'user-1',
        'preferred_language': 'English',
        'experience_years': 3,
        'profile_completion': 80,
        'onboarding_completed': true,
      },
    );

    final provider = FarmerProvider(
      farmerRepository: _OfflineFarmerRepository(),
      cache: cache,
    );

    await provider.loadProfile();

    expect(provider.profile, isNull);

    provider.dispose();
  });
}

class _OfflineFarmerRepository extends FarmerRepository {
  @override
  Future<FarmerProfileModel?> getProfile({bool forceRefresh = false}) {
    throw Exception('offline');
  }
}

class _OfflineFarmRepository extends FarmRepository {
  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) {
    throw Exception('offline');
  }
}
