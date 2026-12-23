import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/offline/offline_cache_store.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/crops/data/crop_repository.dart';
import 'package:mobile/features/crops/data/models/crop_plan_models.dart';
import 'package:mobile/features/crops/data/models/crop_season_model.dart';
import 'package:mobile/features/crops/presentation/screens/crop_detail_screen.dart';
import 'package:mobile/features/crops/presentation/screens/crops_tab.dart';
import 'package:mobile/features/crops/providers/crop_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:provider/provider.dart';

class _MemoryStorage extends FlutterSecureStorage {
  const _MemoryStorage(this.values);

  final Map<String, String> values;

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

class _FakeTokenStorage extends TokenStorage {
  @override
  Future<String?> getToken() async => 'test-token';
}

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.respond);

  final Map<String, dynamic> Function(RequestOptions options) respond;
  bool fail = false;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;

    if (fail) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }

    return ResponseBody.fromString(
      jsonEncode(respond(options)),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

FarmModel _farm({String id = 'farm-1', String name = 'North Field'}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: name,
    state: 'Andhra Pradesh',
    district: 'Nellore',
    mandal: 'Kavali',
    village: 'Ramapuram',
    latitude: 14.9,
    longitude: 79.9,
    timezone: 'Asia/Kolkata',
    landArea: 2.5,
    landUnit: 'Acres',
    soilType: 'Clay',
    waterSource: 'Borewell',
    waterAvailability: 'HIGH',
    irrigationMethod: 'Drip',
    isPrimary: id == 'farm-1',
  );
}

CropSeasonModel _crop({
  String id = 'crop-1',
  String farmId = 'farm-1',
  String name = 'Rice',
  CropSeasonStatus status = CropSeasonStatus.active,
  DateTime? harvestedDate,
  String? cancellationReason,
}) {
  return CropSeasonModel(
    id: id,
    farmId: farmId,
    cropName: name,
    cropVariety: 'BPT 5204',
    season: FarmingSeason.kharif,
    year: 2026,
    sowingDate: DateTime(2026, 6, 12),
    expectedHarvestDate: DateTime(2026, 10, 20),
    harvestedDate: harvestedDate,
    landArea: 2.5,
    landUnit: 'Acres',
    status: status,
    isActive: status == CropSeasonStatus.active,
    notes: null,
    cancellationReason: cancellationReason,
  );
}

CropStageModel _stage({String cropId = 'crop-1'}) {
  return CropStageModel(
    id: 'stage-1',
    cropSeasonId: cropId,
    name: 'Land preparation',
    description: 'Prepare the field before sowing.',
    stageOrder: 1,
    startDay: 1,
    endDay: 10,
    status: CropStageStatus.active,
    startedAt: null,
    completedAt: null,
  );
}

CropActivityModel _activity({String cropId = 'crop-1'}) {
  return CropActivityModel(
    id: 'activity-1',
    cropSeasonId: cropId,
    stageId: 'stage-1',
    activityType: 'LAND_PREPARATION',
    title: 'Plough the field',
    description: null,
    scheduledDate: DateTime(2026, 6, 12),
    originalScheduledDate: null,
    completedDate: null,
    status: CropActivityStatus.pending,
    notes: null,
    priority: CropActivityPriority.medium,
    estimatedDurationMinutes: null,
    source: 'AI',
  );
}

Map<String, dynamic> _stageJson(CropStageModel stage) => {
  'id': stage.id,
  'crop_season_id': stage.cropSeasonId,
  'name': stage.name,
  'description': stage.description,
  'stage_order': stage.stageOrder,
  'start_day': stage.startDay,
  'end_day': stage.endDay,
  'status': stage.status.wireValue,
  'started_at': stage.startedAt?.toIso8601String(),
  'completed_at': stage.completedAt?.toIso8601String(),
};

Map<String, dynamic> _activityJson(CropActivityModel activity) => {
  'id': activity.id,
  'crop_season_id': activity.cropSeasonId,
  'stage_id': activity.stageId,
  'activity_type': activity.activityType,
  'title': activity.title,
  'description': activity.description,
  'scheduled_date': activity.scheduledDate.toIso8601String().split('T').first,
  'original_scheduled_date': activity.originalScheduledDate
      ?.toIso8601String()
      .split('T')
      .first,
  'completed_date': activity.completedDate?.toIso8601String().split('T').first,
  'status': activity.status.wireValue,
  'notes': activity.notes,
  'priority': activity.priority.wireValue,
  'estimated_duration_minutes': activity.estimatedDurationMinutes,
  'source': activity.source,
};

/// Controlled repository backed by the real [OfflineCacheStore] and secure
/// storage fake. Online calls write JSON exactly like the production
/// repository; offline calls read it back, so these are genuine persistence
/// tests rather than provider-only mocks.
class _CachingCropRepository extends CropRepository {
  _CachingCropRepository({required this.cache}) : super(cache: cache);

  final OfflineCacheStore cache;

  bool online = true;
  bool failReads = false;
  Completer<void>? gate;
  Map<String, List<CropSeasonModel>> cropsByFarm = {};
  List<CropStageModel> stages = [];
  List<CropActivityModel> activities = [];

  bool _fromCache = false;
  DateTime? _cachedAt;

  @override
  bool get servedFromCache => _fromCache;

  @override
  DateTime? get cachedAt => _cachedAt;

  Future<void> _wait() async {
    final wait = gate;
    if (wait != null) await wait.future;
  }

  Future<void> _write(
    String type,
    String id,
    dynamic response, {
    String? account,
  }) async {
    final owner = account ?? cache.currentAccountId;
    if (owner == null) return;

    await cache.write(
      accountId: owner,
      resourceType: type,
      resourceId: id,
      data: {'response': response},
    );
  }

  Future<dynamic> _read(String type, String id) async {
    final account = cache.currentAccountId;
    if (account == null) return null;

    final record = await cache.read(
      accountId: account,
      resourceType: type,
      resourceId: id,
    );

    if (record == null) return null;
    _cachedAt = record.syncedAt;
    return record.data['response'];
  }

  @override
  Future<List<CropSeasonModel>> getCropSeasons(
    String farmId, {
    bool forceRefresh = false,
  }) async {
    final account = cache.currentAccountId;
    await _wait();

    if (online) {
      final items = cropsByFarm[farmId] ?? const <CropSeasonModel>[];
      await _write('crop_seasons', farmId, {
        'success': true,
        'data': [for (final crop in items) crop.toJson()],
      }, account: account);
      _fromCache = false;
      _cachedAt = null;
      return List.of(items);
    }

    final raw = await _read('crop_seasons', farmId);
    if (raw == null || failReads) {
      throw Exception('Unable to load crops. Please try again.');
    }

    final data = raw is Map && raw['data'] is List ? raw['data'] : raw;
    _fromCache = true;
    return [
      for (final item in data as List)
        CropSeasonModel.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<List<CropStageModel>> getCropStages(
    String cropSeasonId, {
    bool forceRefresh = false,
  }) async {
    final account = cache.currentAccountId;
    await _wait();

    if (online) {
      final items = [
        for (final stage in stages)
          if (stage.cropSeasonId == cropSeasonId || stages.length == 1) stage,
      ];
      await _write('crop_stages', cropSeasonId, [
        for (final stage in items) _stageJson(stage),
      ], account: account);
      _fromCache = false;
      return items;
    }

    final raw = await _read('crop_stages', cropSeasonId);
    if (raw == null || failReads) {
      throw Exception('Unable to load the crop plan. Please try again.');
    }
    _fromCache = true;
    return [
      for (final item in raw as List)
        CropStageModel.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<List<CropActivityModel>> getCropActivities(String cropSeasonId) async {
    final account = cache.currentAccountId;
    await _wait();

    if (online) {
      final items = [
        for (final activity in activities)
          if (activity.cropSeasonId == cropSeasonId || activities.length == 1)
            activity,
      ];
      await _write('crop_activities', cropSeasonId, [
        for (final activity in items) _activityJson(activity),
      ], account: account);
      _fromCache = false;
      return items;
    }

    final raw = await _read('crop_activities', cropSeasonId);
    if (raw == null || failReads) {
      throw Exception('Unable to load the crop plan. Please try again.');
    }
    _fromCache = true;
    return [
      for (final item in raw as List)
        CropActivityModel.fromJson(Map<String, dynamic>.from(item as Map)),
    ];
  }

  @override
  Future<CropSeasonModel> harvestCropSeason(
    String cropSeasonId, {
    DateTime? harvestedDate,
    String? notes,
  }) async {
    await _wait();
    if (!online) {
      throw Exception('Unable to harvest this crop. Please try again.');
    }

    for (final entry in cropsByFarm.entries) {
      for (var i = 0; i < entry.value.length; i++) {
        final crop = entry.value[i];
        if (crop.id != cropSeasonId) continue;

        final updated = _crop(
          id: crop.id,
          farmId: crop.farmId,
          name: crop.cropName,
          status: CropSeasonStatus.harvested,
          harvestedDate: harvestedDate ?? DateTime(2026, 10, 20),
        );
        entry.value[i] = updated;
        return updated;
      }
    }

    throw Exception('Crop not found.');
  }
}

class _FarmRepository extends FarmRepository {
  _FarmRepository(this.farms);

  List<FarmModel> farms;

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) async {
    return List.of(farms);
  }
}

Widget _cropsApp(CropProvider provider) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: provider,
    child: MaterialApp(
      key: ObjectKey(provider),
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: CropsTab()),
    ),
  );
}

Widget _detailApp(
  CropProvider provider, {
  required FarmModel farm,
  required CropSeasonModel crop,
}) {
  return ChangeNotifierProvider<CropProvider>.value(
    value: provider,
    child: MaterialApp(
      key: ObjectKey(provider),
      theme: AppTheme.lightTheme,
      home: CropDetailScreen(farm: farm, crop: crop),
    ),
  );
}

void _setPhoneSize(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 1200)
    ..devicePixelRatio = 1;
  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

void main() {
  late Map<String, String> storageValues;
  late OfflineCacheStore cache;
  late _CachingCropRepository repository;
  late CropProvider provider;
  late _FarmRepository farmRepository;
  late List<FarmModel> farms;
  String? accountId;

  setUp(() {
    storageValues = {};
    accountId = 'account-a';
    cache = OfflineCacheStore(
      storage: _MemoryStorage(storageValues),
      clock: () => DateTime.utc(2026, 12, 22, 10),
    )..bindAccountProvider(() => accountId);
    repository = _CachingCropRepository(cache: cache);
    farms = [_farm()];
    farmRepository = _FarmRepository(farms);
    provider = CropProvider(
      repository: repository,
      farmRepository: farmRepository,
    );
    addTearDown(provider.dispose);
  });

  testWidgets(
    'online crop details persist and restore stages and activities offline',
    (tester) async {
      _setPhoneSize(tester);

      repository
        ..cropsByFarm = {
          'farm-1': [_crop()],
        }
        ..stages = [_stage()]
        ..activities = [_activity()];

      await provider.loadCrops();
      await tester.pumpWidget(_cropsApp(provider));
      await tester.pumpAndSettle();

      expect(find.text('Rice'), findsOneWidget);

      await tester.tap(find.byKey(const Key('crop_card_crop-1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_detail_plan')), findsOneWidget);
      // The active stage is named in both the summary and the journey.
      expect(find.text('Land preparation'), findsNWidgets(2));
      expect(find.text('Plough the field'), findsOneWidget);

      // Fresh provider and repository, same durable storage, no network.
      repository.online = false;
      final offlineProvider = CropProvider(
        repository: repository,
        farmRepository: farmRepository,
      );
      addTearDown(offlineProvider.dispose);

      await offlineProvider.loadCrops();
      expect(offlineProvider.isUsingCachedData, isTrue);
      expect(repository.servedFromCache, isTrue);
      await tester.pumpWidget(_cropsApp(offlineProvider));
      await tester.pumpAndSettle();

      expect(find.text('Rice'), findsOneWidget);
      expect(find.byKey(const Key('crops_stale_banner')), findsOneWidget);

      await tester.tap(find.byKey(const Key('crop_card_crop-1')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('crop_detail_plan')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_detail_plan')), findsOneWidget);
      expect(find.text('Land preparation'), findsNWidgets(2));
      expect(find.text('Plough the field'), findsOneWidget);
      expect(find.byKey(const Key('crop_detail_saved_notice')), findsOneWidget);
    },
  );

  testWidgets('failed crop detail refresh preserves the visible plan', (
    tester,
  ) async {
    _setPhoneSize(tester);

    repository
      ..cropsByFarm = {
        'farm-1': [_crop()],
      }
      ..stages = [_stage()]
      ..activities = [_activity()];

    await provider.loadCrops();
    await tester.pumpWidget(
      _detailApp(provider, farm: farms.single, crop: _crop()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Plough the field'), findsOneWidget);

    repository
      ..online = false
      ..failReads = true;

    await tester.tap(find.byKey(const Key('crop_detail_refresh_button')));
    await tester.pumpAndSettle();

    // The saved-plan notice adds height above the plan; reveal it before
    // asserting that the previously loaded plan is still present.
    await tester.scrollUntilVisible(
      find.byKey(const Key('crop_detail_plan')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('crop_detail_plan')), findsOneWidget);
    expect(find.text('Plough the field'), findsOneWidget);
    expect(find.byKey(const Key('crop_detail_error')), findsNothing);
  });

  testWidgets(
    'harvested and cancelled history restores offline with lifecycle and farm filters',
    (tester) async {
      _setPhoneSize(tester);

      farms = [_farm(), _farm(id: 'farm-2', name: 'South Field')];
      farmRepository.farms = farms;
      repository.cropsByFarm = {
        'farm-1': [
          _crop(
            id: 'crop-harvested',
            status: CropSeasonStatus.harvested,
            harvestedDate: DateTime(2026, 10, 18),
          ),
        ],
        'farm-2': [
          _crop(
            id: 'crop-cancelled',
            farmId: 'farm-2',
            name: 'Cotton',
            status: CropSeasonStatus.cancelled,
            cancellationReason: 'Heavy rain damaged the nursery.',
          ),
        ],
      };

      await provider.loadCrops();

      repository.online = false;
      final offlineProvider = CropProvider(
        repository: repository,
        farmRepository: farmRepository,
      );
      addTearDown(offlineProvider.dispose);

      await offlineProvider.loadCrops();
      await tester.pumpWidget(_cropsApp(offlineProvider));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crop_filter_history')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_card_crop-harvested')), findsOneWidget);
      expect(find.byKey(const Key('crop_card_crop-cancelled')), findsOneWidget);
      expect(find.text('Harvested'), findsWidgets);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Heavy rain damaged the nursery.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('crops_farm_filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('South Field').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('crop_card_crop-harvested')), findsNothing);
      expect(find.byKey(const Key('crop_card_crop-cancelled')), findsOneWidget);
    },
  );

  testWidgets('no cache is an error while cached empty stays honest', (
    tester,
  ) async {
    _setPhoneSize(tester);

    repository.online = false;
    await provider.loadCrops();
    await tester.pumpWidget(_cropsApp(provider));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('crops_error_view')), findsOneWidget);
    expect(find.byKey(const Key('crops_empty_view')), findsNothing);

    repository
      ..online = true
      ..cropsByFarm = {};
    final emptyProvider = CropProvider(
      repository: repository,
      farmRepository: farmRepository,
    );
    addTearDown(emptyProvider.dispose);

    await emptyProvider.loadCrops();

    repository.online = false;
    await emptyProvider.refreshCrops();

    await tester.pumpWidget(_cropsApp(emptyProvider));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('crops_empty_view')), findsOneWidget);
    expect(find.byKey(const Key('crops_stale_banner')), findsOneWidget);
  });

  testWidgets('another account cannot see the first account crop cache', (
    tester,
  ) async {
    _setPhoneSize(tester);

    repository.cropsByFarm = {
      'farm-1': [_crop()],
    };
    await provider.loadCrops();

    accountId = 'account-b';
    repository.online = false;

    final other = CropProvider(
      repository: repository,
      farmRepository: farmRepository,
    );
    addTearDown(other.dispose);

    await other.loadCrops();
    await tester.pumpWidget(_cropsApp(other));
    await tester.pumpAndSettle();

    expect(find.text('Rice'), findsNothing);
    expect(find.byKey(const Key('crops_error_view')), findsOneWidget);
  });

  testWidgets('a late previous-account response cannot update current state', (
    tester,
  ) async {
    _setPhoneSize(tester);

    repository.cropsByFarm = {
      'farm-1': [_crop()],
    };
    repository.gate = Completer<void>();

    final loading = provider.loadCrops();

    accountId = 'account-b';
    AuthSession.reset();
    repository.gate!.complete();
    await loading;

    expect(provider.crops, isEmpty);
    expect(provider.hasLoaded, isFalse);

    await tester.pumpWidget(_cropsApp(provider));
    await tester.pumpAndSettle();
  });

  testWidgets('confirmed lifecycle mutation updates the cached history', (
    tester,
  ) async {
    _setPhoneSize(tester);

    repository.cropsByFarm = {
      'farm-1': [_crop()],
    };
    await provider.loadCrops();

    final updated = await provider.harvestCropSeason('crop-1');
    expect(updated.status, CropSeasonStatus.harvested);

    repository.online = false;
    final offline = CropProvider(
      repository: repository,
      farmRepository: farmRepository,
    );
    addTearDown(offline.dispose);

    await offline.loadCrops();
    await tester.pumpWidget(_cropsApp(offline));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('crop_filter_history')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('crop_card_crop-1')), findsOneWidget);
    expect(find.text('Harvested'), findsWidgets);
  });

  test(
    'real CropRepository persists and restores crop stages and activities',
    () async {
      final values = <String, String>{};
      String? account = 'account-a';
      final sharedCache = OfflineCacheStore(storage: _MemoryStorage(values))
        ..bindAccountProvider(() => account);

      final adapter = _ScriptedAdapter((options) {
        if (options.path.contains('crop-stages')) {
          return {
            'success': true,
            'data': [_stageJson(_stage())],
          };
        }
        if (options.path.endsWith('/activities')) {
          return {
            'success': true,
            'data': [_activityJson(_activity())],
          };
        }
        return {'success': true, 'data': <dynamic>[]};
      });

      final client = ApiClient(tokenStorage: _FakeTokenStorage())
        ..dio.httpClientAdapter = adapter;
      final online = CropRepository(apiClient: client, cache: sharedCache);

      expect(await online.getCropStages('crop-1'), hasLength(1));
      expect(await online.getCropActivities('crop-1'), hasLength(1));

      adapter.fail = true;
      final offlineClient = ApiClient(tokenStorage: _FakeTokenStorage())
        ..dio.httpClientAdapter = adapter;
      final offline = CropRepository(
        apiClient: offlineClient,
        cache: sharedCache,
      );

      final stages = await offline.getCropStages('crop-1');
      final activities = await offline.getCropActivities('crop-1');

      expect(stages.single.name, 'Land preparation');
      expect(activities.single.title, 'Plough the field');
      expect(offline.servedFromCache, isTrue);
    },
  );
}
