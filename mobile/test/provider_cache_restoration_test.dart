import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/network/request_dedup.dart';
import 'package:mobile/core/offline/offline_cache_store.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/dashboard/data/repositories/dashboard_repository.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/farmer/data/farmer_repository.dart';
import 'package:mobile/features/farmer/data/providers/farmer_provider.dart';
import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/data/notification_repository.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/data/task_offline_store.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:mobile/features/weather/providers/weather_carousel_provider.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';

// ============================================================
// SHARED FAKES
// ============================================================

class _MemoryStorage extends FlutterSecureStorage {
  _MemoryStorage(this.values);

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

typedef _AdapterHandler =
    FutureOr<ResponseBody> Function(RequestOptions options);

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.handler);

  _AdapterHandler handler;
  final List<RequestOptions> requests = [];

  int get calls => requests.length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

DioException _networkFailure(RequestOptions options) {
  return DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
  );
}

/// Yields event-loop turns until [condition] holds (bounded).
Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ApiClient _client(_ScriptedAdapter adapter) {
  return ApiClient(tokenStorage: _FakeTokenStorage())
    ..dio.httpClientAdapter = adapter;
}

OfflineCacheStore _cache(
  Map<String, String> storage,
  String? Function() account, {
  DateTime? now,
}) {
  return OfflineCacheStore(
    storage: _MemoryStorage(storage),
    clock: () => now ?? DateTime.utc(2026, 12, 22, 10),
  )..bindAccountProvider(account);
}

// ============================================================
// DASHBOARD FIXTURES
// ============================================================

Map<String, dynamic> _dashboardEnvelope({
  String? farmName,
  List<Map<String, dynamic>> activities = const [],
  int pendingTasks = 0,
  String timezone = 'Asia/Kolkata',
}) {
  return {
    'success': true,
    'data': {
      'greeting': 'Hello',
      'timezone': timezone,
      'farmer': {
        'id': 'farmer-1',
        'full_name': 'Test Farmer',
        'preferred_language': 'English',
      },
      'farm': farmName == null
          ? null
          : {
              'id': 'farm-1',
              'farm_name': farmName,
              'village': 'Ramapuram',
              'mandal': 'Kavali',
              'district': 'Nellore',
              'state': 'Andhra Pradesh',
              'land_area': 2.5,
              'land_unit': 'Acres',
              'timezone': timezone,
            },
      'farm_count': farmName == null ? 0 : 1,
      'active_crop_count': 0,
      'active_crop': null,
      'weather': {'is_available': false},
      'advisor': {'available': false},
      'stats': {'pending_tasks': pendingTasks},
      'activities': activities,
      'ask_fm': {'active_session': false},
    },
  };
}

DashboardRepository _dashboardRepository({
  required OfflineCacheStore cache,
  required _ScriptedAdapter adapter,
}) {
  return DashboardRepository(
    apiClient: _client(adapter),
    dedup: RequestDedup(),
    cache: cache,
  );
}

// ============================================================
// NOTIFICATION FIXTURES
// ============================================================

AppNotification _notification({
  required String id,
  bool isRead = false,
  String title = 'Irrigation due',
}) {
  return AppNotification(
    id: id,
    title: title,
    message: 'Message for $id',
    type: AppNotificationType.system,
    priority: 'HIGH',
    isRead: isRead,
    createdAt: DateTime.utc(2026, 12, 22, 8),
  );
}

ResponseBody _notificationResponse(
  RequestOptions options,
  List<AppNotification> items,
) {
  if (options.path.endsWith('/unread-count')) {
    return _json({
      'success': true,
      'data': {'unread_count': items.where((item) => !item.isRead).length},
    });
  }

  if (options.method == 'PATCH' && options.path.endsWith('/read')) {
    final id = options.path.split('/')[2];
    final item = items.firstWhere((item) => item.id == id);

    return _json({
      'success': true,
      'data': item.copyWith(isRead: true).toJson(),
    });
  }

  if (options.method == 'PATCH') {
    return _json({'success': true, 'data': {}});
  }

  return _json({
    'success': true,
    'data': [for (final item in items) item.toJson()],
  });
}

NotificationRepository _notificationRepository(_ScriptedAdapter adapter) {
  return NotificationRepository(apiClient: _client(adapter));
}

// ============================================================
// WEATHER FIXTURES
// ============================================================

Map<String, dynamic> _weatherPayload({
  required double latitude,
  required double longitude,
  required String location,
  required double temperature,
}) {
  return {
    'success': true,
    'data': {
      'location': location,
      'latitude': latitude,
      'longitude': longitude,
      'temperature': temperature,
      'humidity': 60,
      'wind_speed': 8,
      'weather_code': 1000,
      'weather_condition': 'Sunny',
      'fetched_at': '2026-12-22T09:00:00Z',
    },
  };
}

WeatherRepository _weatherRepository({
  required OfflineCacheStore cache,
  required _ScriptedAdapter adapter,
}) {
  return WeatherRepository(
    apiClient: _client(adapter),
    dedup: RequestDedup(),
    cache: cache,
  );
}

class _NoLocationService extends LocationService {
  const _NoLocationService();

  @override
  Future<LocationData?> getCurrentLocation() async => null;
}

// ============================================================
// FARMER / FARM FIXTURES
// ============================================================

Map<String, dynamic> _farmerEnvelope(String id) {
  return {
    'success': true,
    'data': {
      'id': id,
      'user_id': 'user-1',
      'preferred_language': 'English',
      'experience_years': 3,
      'profile_completion': 80,
      'onboarding_completed': true,
    },
  };
}

Map<String, dynamic> _farmJson(String id, String name) {
  return {
    'id': id,
    'farmer_id': 'farmer-1',
    'farm_name': name,
    'state': 'Andhra Pradesh',
    'district': 'Nellore',
    'mandal': 'Kavali',
    'village': 'Ramapuram',
    'latitude': 14.9,
    'longitude': 79.9,
    'land_area': 2.5,
    'land_unit': 'Acres',
    'soil_type': 'Clay',
    'water_source': 'Borewell',
    'water_availability': 'HIGH',
    'irrigation_method': 'Drip',
    'is_primary': true,
    'timezone': 'Asia/Kolkata',
  };
}

void main() {
  late Map<String, String> storage;
  late String? accountId;

  setUp(() {
    storage = {};
    accountId = 'account-a';
  });

  tearDown(() {
    // Keep the singleton generation from leaking between test files.
    AuthSession.reset();
  });

  // ==========================================================
  // DASHBOARD
  // ==========================================================

  group('Dashboard provider restoration', () {
    test(
      'a new provider restores the cached dashboard after failure',
      () async {
        final cache = _cache(storage, () => accountId);
        final adapter = _ScriptedAdapter(
          (options) => _json(_dashboardEnvelope(farmName: 'North Field')),
        );
        final provider = DashboardProvider(
          repository: _dashboardRepository(cache: cache, adapter: adapter),
        );
        addTearDown(provider.dispose);

        await provider.loadDashboard();
        expect(provider.dashboard?.farm?.farmName, 'North Field');
        expect(provider.isUsingCachedData, isFalse);

        adapter.handler = (options) => throw _networkFailure(options);

        final restored = DashboardProvider(
          repository: _dashboardRepository(cache: cache, adapter: adapter),
        );
        addTearDown(restored.dispose);

        await restored.loadDashboard();

        expect(restored.dashboard?.farm?.farmName, 'North Field');
        expect(restored.isUsingCachedData, isTrue);
        expect(restored.lastUpdated, DateTime.utc(2026, 12, 22, 10));
        expect(restored.hasError, isFalse);
      },
    );

    test(
      'a failed refresh keeps the dashboard and never rewrites cache',
      () async {
        final cache = _cache(storage, () => accountId);
        final adapter = _ScriptedAdapter(
          (options) => _json(_dashboardEnvelope(farmName: 'North Field')),
        );
        final provider = DashboardProvider(
          repository: _dashboardRepository(cache: cache, adapter: adapter),
        );
        addTearDown(provider.dispose);

        await provider.loadDashboard();
        final cachedBefore = Map<String, String>.of(storage);

        adapter.handler = (options) => throw _networkFailure(options);
        await provider.refreshDashboard();

        expect(provider.dashboard?.farm?.farmName, 'North Field');
        expect(storage, cachedBefore);

        final restored = DashboardProvider(
          repository: _dashboardRepository(cache: cache, adapter: adapter),
        );
        addTearDown(restored.dispose);

        await restored.loadDashboard();
        expect(restored.dashboard?.farm?.farmName, 'North Field');
      },
    );

    test('a successful empty response replaces the cached dashboard', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(
          _dashboardEnvelope(
            farmName: 'North Field',
            activities: [
              {
                'id': 'activity-1',
                'title': 'Check field moisture',
                'status': 'PENDING',
                'scheduled_date': '2026-12-22',
              },
            ],
            pendingTasks: 4,
          ),
        ),
      );
      final provider = DashboardProvider(
        repository: _dashboardRepository(cache: cache, adapter: adapter),
      );
      addTearDown(provider.dispose);

      await provider.loadDashboard();
      expect(provider.dashboard?.farm, isNotNull);

      adapter.handler = (options) =>
          _json(_dashboardEnvelope(farmName: null, activities: []));
      await provider.refreshDashboard();

      expect(provider.dashboard?.farm, isNull);
      expect(provider.dashboard?.activities, isEmpty);

      adapter.handler = (options) => throw _networkFailure(options);
      final restored = DashboardProvider(
        repository: _dashboardRepository(cache: cache, adapter: adapter),
      );
      addTearDown(restored.dispose);

      await restored.loadDashboard();

      expect(restored.dashboard?.farm, isNull);
      expect(restored.dashboard?.activities, isEmpty);
    });

    test(
      'another account cannot restore the first account dashboard',
      () async {
        final cache = _cache(storage, () => accountId);
        final adapter = _ScriptedAdapter(
          (options) => _json(_dashboardEnvelope(farmName: 'North Field')),
        );
        final provider = DashboardProvider(
          repository: _dashboardRepository(cache: cache, adapter: adapter),
        );
        addTearDown(provider.dispose);

        await provider.loadDashboard();

        accountId = 'account-b';
        adapter.handler = (options) => throw _networkFailure(options);

        final other = DashboardProvider(
          repository: _dashboardRepository(cache: cache, adapter: adapter),
        );
        addTearDown(other.dispose);

        await other.loadDashboard();

        expect(other.dashboard, isNull);
        expect(other.hasError, isTrue);
      },
    );

    test('a late dashboard response after logout is discarded', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = DashboardProvider(
        repository: _dashboardRepository(cache: cache, adapter: adapter),
      );
      addTearDown(provider.dispose);

      final loading = provider.loadDashboard();
      await _until(() => adapter.calls >= 1);
      expect(adapter.calls, 1);

      AuthSession.reset();
      gate.complete(_json(_dashboardEnvelope(farmName: 'Late Farm')));
      await loading;

      expect(provider.dashboard, isNull);
      expect(provider.hasLoaded, isFalse);
    });

    test('concurrent dashboard loads issue one request', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = DashboardProvider(
        repository: _dashboardRepository(cache: cache, adapter: adapter),
      );
      addTearDown(provider.dispose);

      final first = provider.loadDashboard();
      final second = provider.loadDashboard();

      await _until(() => adapter.calls >= 1);
      expect(adapter.calls, 1);

      gate.complete(_json(_dashboardEnvelope(farmName: 'North Field')));
      await Future.wait([first, second]);

      expect(provider.dashboard?.farm?.farmName, 'North Field');
      expect(adapter.calls, 1);
    });

    test('a confirmed 401 is not masked by cached dashboard data', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(_dashboardEnvelope(farmName: 'North Field')),
      );
      final provider = DashboardProvider(
        repository: _dashboardRepository(cache: cache, adapter: adapter),
      );
      addTearDown(provider.dispose);

      await provider.loadDashboard();

      adapter.handler = (options) =>
          _json({'success': false, 'message': 'Unauthorized'}, statusCode: 401);

      final rejected = DashboardProvider(
        repository: _dashboardRepository(cache: cache, adapter: adapter),
      );
      addTearDown(rejected.dispose);

      await rejected.loadDashboard();

      expect(rejected.dashboard, isNull);
      expect(rejected.hasError, isTrue);
      expect(rejected.isUsingCachedData, isFalse);
    });
  });

  // ==========================================================
  // NOTIFICATIONS
  // ==========================================================

  group('Notification provider restoration', () {
    test(
      'a new provider restores cached notifications and unread count',
      () async {
        final cache = _cache(storage, () => accountId);
        final items = [
          _notification(id: 'n-1'),
          _notification(id: 'n-2', isRead: true),
        ];
        final adapter = _ScriptedAdapter(
          (options) => _notificationResponse(options, items),
        );
        final provider = NotificationProvider(
          repository: _notificationRepository(adapter),
          cache: cache,
        );
        addTearDown(provider.dispose);

        await provider.load();

        expect(provider.notifications, hasLength(2));
        expect(provider.unreadCount, 1);

        adapter.handler = (options) => throw _networkFailure(options);

        final restored = NotificationProvider(
          repository: _notificationRepository(adapter),
          cache: cache,
        );
        addTearDown(restored.dispose);

        await restored.load();

        expect(restored.notifications.map((item) => item.id), ['n-1', 'n-2']);
        expect(restored.unreadCount, 1);
        expect(restored.isUsingCachedData, isTrue);
        expect(restored.error, isNotNull);
      },
    );

    test('a failed refresh keeps the notification list', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _notificationResponse(options, [_notification(id: 'n-1')]),
      );
      final provider = NotificationProvider(
        repository: _notificationRepository(adapter),
        cache: cache,
      );
      addTearDown(provider.dispose);

      await provider.load();

      adapter.handler = (options) => throw _networkFailure(options);
      await provider.load(forceRefresh: true);

      expect(provider.notifications.single.id, 'n-1');
      expect(provider.unreadCount, 1);
    });

    test('a successful empty response replaces cached notifications', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _notificationResponse(options, [_notification(id: 'n-1')]),
      );
      final provider = NotificationProvider(
        repository: _notificationRepository(adapter),
        cache: cache,
      );
      addTearDown(provider.dispose);

      await provider.load();
      expect(provider.notifications, hasLength(1));

      adapter.handler = (options) => _notificationResponse(options, []);
      await provider.load(forceRefresh: true);

      expect(provider.notifications, isEmpty);
      expect(provider.unreadCount, 0);

      adapter.handler = (options) => throw _networkFailure(options);
      final restored = NotificationProvider(
        repository: _notificationRepository(adapter),
        cache: cache,
      );
      addTearDown(restored.dispose);

      await restored.load();

      expect(restored.notifications, isEmpty);
    });

    test('confirmed mark-read updates the cache', () async {
      final cache = _cache(storage, () => accountId);
      final items = [_notification(id: 'n-1')];
      final adapter = _ScriptedAdapter(
        (options) => _notificationResponse(options, items),
      );
      final provider = NotificationProvider(
        repository: _notificationRepository(adapter),
        cache: cache,
      );
      addTearDown(provider.dispose);

      await provider.load();
      await provider.markRead(provider.notifications.single);

      expect(provider.notifications.single.isRead, isTrue);
      expect(provider.unreadCount, 0);

      adapter.handler = (options) => throw _networkFailure(options);
      final restored = NotificationProvider(
        repository: _notificationRepository(adapter),
        cache: cache,
      );
      addTearDown(restored.dispose);

      await restored.load();
      expect(restored.notifications.single.isRead, isTrue);
    });

    test(
      'a failed mark-read rolls back without corrupting the cache',
      () async {
        final cache = _cache(storage, () => accountId);
        final items = [_notification(id: 'n-1')];
        final adapter = _ScriptedAdapter(
          (options) => _notificationResponse(options, items),
        );
        final provider = NotificationProvider(
          repository: _notificationRepository(adapter),
          cache: cache,
        );
        addTearDown(provider.dispose);

        await provider.load();

        adapter.handler = (options) {
          if (options.method == 'PATCH') throw _networkFailure(options);
          return _notificationResponse(options, items);
        };

        await provider.markRead(provider.notifications.single);

        expect(provider.notifications.single.isRead, isFalse);
        expect(provider.unreadCount, 1);

        adapter.handler = (options) => throw _networkFailure(options);
        final restored = NotificationProvider(
          repository: _notificationRepository(adapter),
          cache: cache,
        );
        addTearDown(restored.dispose);

        await restored.load();

        expect(restored.notifications.single.isRead, isFalse);
        expect(restored.unreadCount, 1);
      },
    );

    test(
      'another account cannot restore the first account notifications',
      () async {
        final cache = _cache(storage, () => accountId);
        final adapter = _ScriptedAdapter(
          (options) =>
              _notificationResponse(options, [_notification(id: 'n-1')]),
        );
        final provider = NotificationProvider(
          repository: _notificationRepository(adapter),
          cache: cache,
        );
        addTearDown(provider.dispose);

        await provider.load();

        accountId = 'account-b';
        adapter.handler = (options) => throw _networkFailure(options);

        final other = NotificationProvider(
          repository: _notificationRepository(adapter),
          cache: cache,
        );
        addTearDown(other.dispose);

        await other.load();

        expect(other.notifications, isEmpty);
        expect(other.isUsingCachedData, isFalse);
      },
    );

    test('a late notification response after logout is discarded', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) {
        if (options.path.endsWith('/unread-count')) {
          return _json({
            'success': true,
            'data': {'unread_count': 1},
          });
        }
        return gate.future;
      });
      final provider = NotificationProvider(
        repository: _notificationRepository(adapter),
        cache: cache,
      );
      addTearDown(provider.dispose);

      final loading = provider.load();
      await _until(
        () => adapter.requests.any(
          (request) => !request.path.endsWith('/unread-count'),
        ),
      );

      AuthSession.reset();
      gate.complete(
        _json({
          'success': true,
          'data': [_notification(id: 'late').toJson()],
        }),
      );
      await loading;

      expect(provider.notifications, isEmpty);
      expect(provider.unreadCount, 0);
    });
  });

  // ==========================================================
  // WEATHER
  // ==========================================================

  group('Weather farm/current-location cache isolation', () {
    test(
      'same coordinates with a different location never share cache',
      () async {
        final cache = _cache(storage, () => accountId);
        final adapter = _ScriptedAdapter(
          (options) => _json(
            _weatherPayload(
              latitude: 15,
              longitude: 79,
              location: 'Farm A',
              temperature: 25,
            ),
          ),
        );
        final repository = _weatherRepository(cache: cache, adapter: adapter);

        await repository.getCurrentWeather(
          latitude: 15,
          longitude: 79,
          location: 'Farm A',
        );

        adapter.handler = (options) => throw _networkFailure(options);

        // Same rounded coordinates, different identity: no cross-location hit.
        await expectLater(
          repository.getCurrentWeather(
            latitude: 15,
            longitude: 79,
            location: 'Current Location',
          ),
          throwsException,
        );
        expect(repository.servedFromCache, isFalse);

        final farmAgain = await repository.getCurrentWeather(
          latitude: 15,
          longitude: 79,
          location: 'Farm A',
        );

        expect(repository.servedFromCache, isTrue);
        expect(farmAgain.location, 'Farm A');
      },
    );

    test('farm and current-location weather restore independently', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter((options) {
        final isFarm = options.queryParameters['location'] == 'Farm A';
        return _json(
          _weatherPayload(
            latitude: isFarm ? 15 : 16,
            longitude: isFarm ? 79 : 80,
            location: isFarm ? 'Farm A' : 'Current Location',
            temperature: isFarm ? 25 : 31,
          ),
        );
      });
      final repository = _weatherRepository(cache: cache, adapter: adapter);

      await repository.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );
      await repository.getCurrentWeather(
        latitude: 16,
        longitude: 80,
        location: 'Current Location',
      );

      adapter.handler = (options) => throw _networkFailure(options);

      final fresh = _weatherRepository(cache: cache, adapter: adapter);

      final farm = await fresh.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );
      final device = await fresh.getCurrentWeather(
        latitude: 16,
        longitude: 80,
        location: 'Current Location',
      );

      expect(farm.temperature, 25);
      expect(device.temperature, 31);
      expect(fresh.servedFromCache, isTrue);
    });

    test('failed refresh keeps cache and success replaces it', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(
          _weatherPayload(
            latitude: 15,
            longitude: 79,
            location: 'Farm A',
            temperature: 25,
          ),
        ),
      );
      final repository = _weatherRepository(cache: cache, adapter: adapter);

      await repository.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );

      adapter.handler = (options) => throw _networkFailure(options);
      final cached = await repository.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );
      expect(cached.temperature, 25);
      expect(repository.servedFromCache, isTrue);

      adapter.handler = (options) => _json(
        _weatherPayload(
          latitude: 15,
          longitude: 79,
          location: 'Farm A',
          temperature: 30,
        ),
      );
      final refreshed = await repository.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );
      expect(refreshed.temperature, 30);
      expect(repository.servedFromCache, isFalse);

      adapter.handler = (options) => throw _networkFailure(options);
      final restored = await repository.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );
      expect(restored.temperature, 30);
    });

    test('another account cannot restore the first account weather', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(
          _weatherPayload(
            latitude: 15,
            longitude: 79,
            location: 'Farm A',
            temperature: 25,
          ),
        ),
      );
      final repository = _weatherRepository(cache: cache, adapter: adapter);

      await repository.getCurrentWeather(
        latitude: 15,
        longitude: 79,
        location: 'Farm A',
      );

      accountId = 'account-b';
      adapter.handler = (options) => throw _networkFailure(options);
      final other = _weatherRepository(cache: cache, adapter: adapter);

      await expectLater(
        other.getCurrentWeather(
          latitude: 15,
          longitude: 79,
          location: 'Farm A',
        ),
        throwsException,
      );
    });

    test('provider restores farm weather but not device weather', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(
          _weatherPayload(
            latitude: 15,
            longitude: 79,
            location: 'Farm A',
            temperature: 25,
          ),
        ),
      );

      final online = WeatherProvider(
        weatherRepository: _weatherRepository(cache: cache, adapter: adapter),
        locationService: const _NoLocationService(),
      );
      addTearDown(online.dispose);
      online.setManualLocation(latitude: 15, longitude: 79, label: 'Farm A');
      await online.loadCurrentWeather();
      expect(online.weather?.temperature, 25);

      adapter.handler = (options) => throw _networkFailure(options);

      final farmRestored = WeatherProvider(
        weatherRepository: _weatherRepository(cache: cache, adapter: adapter),
        locationService: const _NoLocationService(),
      );
      addTearDown(farmRestored.dispose);
      farmRestored.setManualLocation(
        latitude: 15,
        longitude: 79,
        label: 'Farm A',
      );
      await farmRestored.loadCurrentWeather();
      expect(farmRestored.weather?.temperature, 25);

      // The current-location card has the same coordinates but a different
      // identity, so it must not present farm weather as device weather.
      final device = WeatherProvider(
        weatherRepository: _weatherRepository(cache: cache, adapter: adapter),
        locationService: _DeviceLocationService(
          const LocationData(
            latitude: 15,
            longitude: 79,
            locationName: 'Current Location',
          ),
        ),
      );
      addTearDown(device.dispose);
      await device.loadDeviceWeather();
      expect(device.weather, isNull);
    });

    test('a late weather response after logout is discarded', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = WeatherProvider(
        weatherRepository: _weatherRepository(cache: cache, adapter: adapter),
        locationService: const _NoLocationService(),
      );
      addTearDown(provider.dispose);
      provider.setManualLocation(latitude: 15, longitude: 79, label: 'Farm A');

      final loading = provider.loadCurrentWeather();
      await _until(() => adapter.calls >= 1);

      AuthSession.reset();
      gate.complete(
        _json(
          _weatherPayload(
            latitude: 15,
            longitude: 79,
            location: 'Farm A',
            temperature: 25,
          ),
        ),
      );
      await loading;

      expect(provider.weather, isNull);
    });

    test(
      'a superseded carousel response cannot overwrite newer weather',
      () async {
        final gate = Completer<CurrentWeatherModel>();
        final repository = _SequencedWeatherRepository([
          gate.future,
          Future.value(
            const CurrentWeatherModel(
              location: 'A',
              latitude: 5,
              longitude: 5,
              temperature: 55,
              hasTemperature: true,
              windSpeed: 1,
              weatherCode: 0,
              weatherCondition: 'Clear',
            ),
          ),
        ]);
        final provider = WeatherCarouselProvider(repository: repository);
        addTearDown(provider.dispose);

        provider.setLocations(
          deviceCard: const [],
          farmCards: const [
            WeatherCarouselLocation(
              key: 'a',
              latitude: 1,
              longitude: 1,
              label: 'A',
            ),
          ],
        );

        final first = provider.loadCard(0);
        await _until(() => repository.calls >= 1);

        // Coordinate edit supersedes the in-flight request.
        provider.setLocations(
          deviceCard: const [],
          farmCards: const [
            WeatherCarouselLocation(
              key: 'a',
              latitude: 5,
              longitude: 5,
              label: 'A',
            ),
          ],
        );

        final second = provider.loadCard(0);
        await second;

        gate.complete(
          const CurrentWeatherModel(
            location: 'A',
            latitude: 1,
            longitude: 1,
            temperature: 11,
            hasTemperature: true,
            windSpeed: 1,
            weatherCode: 0,
            weatherCondition: 'Clear',
          ),
        );
        await first;

        expect(provider.cardData(0).weather?.temperature, 55);
      },
    );
  });

  // ==========================================================
  // FARMER / FARM
  // ==========================================================

  group('Farmer and Farm provider restoration', () {
    test('failed profile refresh preserves cache for a new provider', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(_farmerEnvelope('farmer-1')),
      );
      final repository = FarmerRepository(
        apiClient: _client(adapter),
        dedup: RequestDedup(),
      );
      final provider = FarmerProvider(
        farmerRepository: repository,
        cache: cache,
      );
      addTearDown(provider.dispose);

      await provider.loadProfile();
      expect(provider.profile?.id, 'farmer-1');

      adapter.handler = (options) => throw _networkFailure(options);
      await provider.loadProfile();

      expect(provider.profile?.id, 'farmer-1');

      final restored = FarmerProvider(
        farmerRepository: repository,
        cache: cache,
      );
      addTearDown(restored.dispose);

      await restored.loadProfile();

      expect(restored.profile?.id, 'farmer-1');
      expect(restored.isUsingCachedData, isTrue);
    });

    test('a successful profile response replaces the cache', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(_farmerEnvelope('farmer-1')),
      );
      final repository = FarmerRepository(
        apiClient: _client(adapter),
        dedup: RequestDedup(),
      );
      final provider = FarmerProvider(
        farmerRepository: repository,
        cache: cache,
      );
      addTearDown(provider.dispose);

      await provider.loadProfile();

      adapter.handler = (options) => _json(_farmerEnvelope('farmer-2'));
      await provider.loadProfile();

      adapter.handler = (options) => throw _networkFailure(options);
      final restored = FarmerProvider(
        farmerRepository: repository,
        cache: cache,
      );
      addTearDown(restored.dispose);

      await restored.loadProfile();

      expect(restored.profile?.id, 'farmer-2');
    });

    test('another account cannot restore the first account profile', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json(_farmerEnvelope('farmer-1')),
      );
      final provider = FarmerProvider(
        farmerRepository: FarmerRepository(
          apiClient: _client(adapter),
          dedup: RequestDedup(),
        ),
        cache: cache,
      );
      addTearDown(provider.dispose);

      await provider.loadProfile();

      accountId = 'account-b';
      adapter.handler = (options) => throw _networkFailure(options);

      final other = FarmerProvider(
        farmerRepository: FarmerRepository(
          apiClient: _client(adapter),
          dedup: RequestDedup(),
        ),
        cache: cache,
      );
      addTearDown(other.dispose);

      await other.loadProfile();

      expect(other.profile, isNull);
    });

    test('a late profile response after logout is discarded', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = FarmerProvider(
        farmerRepository: FarmerRepository(
          apiClient: _client(adapter),
          dedup: RequestDedup(),
        ),
        cache: cache,
      );
      addTearDown(provider.dispose);

      final loading = provider.loadProfile();
      await _until(() => adapter.calls >= 1);

      AuthSession.reset();
      gate.complete(_json(_farmerEnvelope('late')));
      await loading;

      expect(provider.profile, isNull);
    });

    test('concurrent profile loads share one request', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = FarmerProvider(
        farmerRepository: FarmerRepository(
          apiClient: _client(adapter),
          dedup: RequestDedup(),
        ),
        cache: cache,
      );
      addTearDown(provider.dispose);

      final first = provider.loadProfile();
      final second = provider.loadProfile();

      await _until(() => adapter.calls >= 1);
      expect(adapter.calls, 1);

      gate.complete(_json(_farmerEnvelope('farmer-1')));
      await Future.wait([first, second]);

      expect(provider.profile?.id, 'farmer-1');
    });

    test('failed farm refresh preserves the cached farm list', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json({
          'success': true,
          'data': [_farmJson('farm-1', 'North Field')],
        }),
      );
      final repository = FarmRepository(
        apiClient: _client(adapter),
        dedup: RequestDedup(),
      );
      final provider = FarmProvider(repository: repository, cache: cache);
      addTearDown(provider.dispose);

      await provider.loadFarms();

      adapter.handler = (options) => throw _networkFailure(options);
      await provider.refreshFarms();

      expect(provider.farms.single.farmName, 'North Field');

      final restored = FarmProvider(repository: repository, cache: cache);
      addTearDown(restored.dispose);

      await restored.loadFarms();

      expect(restored.farms.single.farmName, 'North Field');
      expect(restored.isUsingCachedData, isTrue);
    });

    test('a successful empty farm list replaces the cached farms', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json({
          'success': true,
          'data': [_farmJson('farm-1', 'North Field')],
        }),
      );
      final repository = FarmRepository(
        apiClient: _client(adapter),
        dedup: RequestDedup(),
      );
      final provider = FarmProvider(repository: repository, cache: cache);
      addTearDown(provider.dispose);

      await provider.loadFarms();

      adapter.handler = (options) =>
          _json({'success': true, 'data': <dynamic>[]});
      await provider.refreshFarms();

      expect(provider.farms, isEmpty);

      adapter.handler = (options) => throw _networkFailure(options);
      final restored = FarmProvider(repository: repository, cache: cache);
      addTearDown(restored.dispose);

      await restored.loadFarms();

      expect(restored.farms, isEmpty);
    });

    test('corrupt cached farm data is dropped and repaired', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json({
          'success': true,
          'data': [_farmJson('farm-1', 'North Field')],
        }),
      );
      final repository = FarmRepository(
        apiClient: _client(adapter),
        dedup: RequestDedup(),
      );
      final provider = FarmProvider(repository: repository, cache: cache);
      addTearDown(provider.dispose);

      await provider.loadFarms();
      final key = storage.keys.single;
      storage[key] = '{not-json';

      final repaired = FarmProvider(repository: repository, cache: cache);
      addTearDown(repaired.dispose);

      await repaired.loadFarms();

      expect(repaired.farms.single.farmName, 'North Field');
      expect(repaired.isUsingCachedData, isFalse);

      final offline = FarmProvider(repository: repository, cache: cache);
      addTearDown(offline.dispose);

      adapter.handler = (options) => throw _networkFailure(options);
      await offline.loadFarms();
      expect(offline.farms.single.farmName, 'North Field');
    });

    test('another account cannot restore the first account farms', () async {
      final cache = _cache(storage, () => accountId);
      final adapter = _ScriptedAdapter(
        (options) => _json({
          'success': true,
          'data': [_farmJson('farm-1', 'North Field')],
        }),
      );
      final repository = FarmRepository(
        apiClient: _client(adapter),
        dedup: RequestDedup(),
      );
      final provider = FarmProvider(repository: repository, cache: cache);
      addTearDown(provider.dispose);

      await provider.loadFarms();

      accountId = 'account-b';
      adapter.handler = (options) => throw _networkFailure(options);

      final other = FarmProvider(repository: repository, cache: cache);
      addTearDown(other.dispose);

      await other.loadFarms();

      expect(other.farms, isEmpty);
    });

    test('a late farm list response after logout is discarded', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = FarmProvider(
        repository: FarmRepository(
          apiClient: _client(adapter),
          dedup: RequestDedup(),
        ),
        cache: cache,
      );
      addTearDown(provider.dispose);

      final loading = provider.loadFarms();
      await _until(() => adapter.calls >= 1);

      AuthSession.reset();
      gate.complete(
        _json({
          'success': true,
          'data': [_farmJson('late-farm', 'Late Farm')],
        }),
      );
      await loading;

      expect(provider.farms, isEmpty);
      expect(provider.hasLoaded, isFalse);
    });

    test('concurrent farm loads issue one request', () async {
      final cache = _cache(storage, () => accountId);
      final gate = Completer<ResponseBody>();
      final adapter = _ScriptedAdapter((options) => gate.future);
      final provider = FarmProvider(
        repository: FarmRepository(
          apiClient: _client(adapter),
          dedup: RequestDedup(),
        ),
        cache: cache,
      );
      addTearDown(provider.dispose);

      final first = provider.loadFarms();
      final second = provider.loadFarms();

      await _until(() => adapter.calls >= 1);
      expect(adapter.calls, 1);

      gate.complete(
        _json({
          'success': true,
          'data': [_farmJson('farm-1', 'North Field')],
        }),
      );
      await Future.wait([first, second]);

      expect(provider.farms.single.farmName, 'North Field');
      expect(adapter.calls, 1);
    });
  });

  // ==========================================================
  // QUEUE / CLEANUP
  // ==========================================================

  group('Queue and cache cleanup', () {
    test('a pending mutation survives account cache cleanup', () async {
      final cache = _cache(storage, () => accountId);
      final tasks = TaskOfflineStore(storage: _MemoryStorage(storage));

      final operation = PendingTaskOperation(
        id: 'op-1',
        kind: PendingOperationKind.complete,
        activityId: 'activity-1',
        cropSeasonId: 'crop-1',
        activityTitle: 'Irrigate the field',
        createdAt: DateTime.utc(2026, 12, 22, 9),
        expectedRevision: 3,
        attempts: 2,
        accountId: 'account-a',
        farmId: 'farm-1',
        status: PendingOperationStatus.waitingRetry,
        failureCategory: QueueFailureCategory.network,
        nextRetryAt: DateTime.utc(2026, 12, 22, 9, 5),
      );

      await tasks.saveQueue('account-a', [operation]);
      await cache.write(
        accountId: 'account-a',
        resourceType: 'dashboard',
        resourceId: 'latest',
        data: {'v': 1},
      );
      await cache.write(
        accountId: 'account-a',
        resourceType: 'notification_centre',
        resourceId: 'latest',
        data: {'items': []},
      );

      await cache.clearAccount('account-a');

      expect(
        storage.keys.where((key) => key.startsWith('farmmate_cache_v1')),
        isEmpty,
      );

      final queue = await tasks.loadQueue('account-a');

      expect(queue.single.id, 'op-1');
      expect(queue.single.expectedRevision, 3);
      expect(queue.single.attempts, 2);
      expect(queue.single.nextRetryAt, DateTime.utc(2026, 12, 22, 9, 5));
    });
  });
}

// ============================================================
// WEATHER CAROUSEL FAKE
// ============================================================

class _SequencedWeatherRepository extends WeatherRepository {
  _SequencedWeatherRepository(this.responses);

  final List<Future<CurrentWeatherModel>> responses;
  int calls = 0;

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    final index = calls++;
    return index < responses.length ? responses[index] : responses.last;
  }
}

class _DeviceLocationService extends LocationService {
  const _DeviceLocationService(this.location);

  final LocationData? location;

  @override
  Future<LocationData?> getCurrentLocation() async => location;
}
