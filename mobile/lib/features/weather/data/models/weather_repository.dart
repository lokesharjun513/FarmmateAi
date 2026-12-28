import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/request_dedup.dart';
import '../../../../core/offline/offline_cache_store.dart';
import '../../../../core/utils/secure_logging.dart';
import '../../data/models/weather_model.dart';

class WeatherRepository {
  final ApiClient _apiClient;
  final RequestDedup _dedup;

  WeatherRepository({
    ApiClient? apiClient,
    RequestDedup? dedup,
    OfflineCacheStore? cache,
  }) : _apiClient = apiClient ?? ApiClient(),
       _dedup = dedup ?? RequestDedup.shared,
       _cache = cache ?? OfflineCacheStore.shared;

  final OfflineCacheStore _cache;
  bool _servedFromCache = false;
  DateTime? _cachedAt;

  /// True when the latest weather came from persistent storage.
  bool get servedFromCache => _servedFromCache;

  DateTime? get cachedAt => _cachedAt;

  /// Returns a shared [Future] for the current in-flight weather request
  /// for these coordinates. Concurrent callers share one HTTP operation.
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    _validateCoordinates(latitude, longitude);
    final key =
        'weather_repository:get_current_weather:$latitude,$longitude:${location.trim()}';

    return _dedup.execute(
      key,
      () => _getCurrentWeatherImpl(
        latitude: latitude,
        longitude: longitude,
        location: location,
      ),
    );
  }

  String _weatherResourceId(double latitude, double longitude) {
    return '$latitude,$longitude';
  }

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Valid finite latitude and longitude are required.');
    }
  }

  Future<void> _saveWeatherCache(
    Map<String, dynamic> data,
    double latitude,
    double longitude,
    String location,
  ) async {
    final accountId = _cache.currentAccountId;

    if (accountId == null) return;

    try {
      await _cache.write(
        accountId: accountId,
        resourceType: 'weather',
        resourceId: _weatherResourceId(latitude, longitude),
        data: data,
        metadata: {'location': location.trim()},
        syncedAt: DateTime.tryParse(
          data['fetched_at']?.toString() ?? '',
        )?.toUtc(),
      );
    } catch (_) {
      // Best effort.
    }
  }

  Future<Map<String, dynamic>?> _readWeatherCache(
    double latitude,
    double longitude,
    String location,
  ) async {
    final accountId = _cache.currentAccountId;

    if (accountId == null) return null;

    try {
      final record = await _cache.read(
        accountId: accountId,
        resourceType: 'weather',
        resourceId: _weatherResourceId(latitude, longitude),
      );

      if (record == null) return null;

      final cachedLocation = record.metadata['location']?.toString() ?? '';
      if (cachedLocation != location.trim()) return null;

      _cachedAt = record.syncedAt;
      return record.data;
    } catch (_) {
      return null;
    }
  }

  Future<CurrentWeatherModel> _getCurrentWeatherImpl({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    try {
      const endpoint = '/weather/current';

      if (kDebugMode) {
        secureDebugPrint(
          '[weather-repo] GET $endpoint '
          'baseUrl=${_apiClient.dio.options.baseUrl} '
          'lat=[REDACTED] lon=[REDACTED] location=[REDACTED]',
        );
      }

      final response = await _apiClient.dio.get(
        endpoint,
        queryParameters: {
          'latitude': latitude,
          'longitude': longitude,
          'location': location,
        },
      );

      final responseData = response.data;

      if (responseData is! Map<String, dynamic>) {
        if (kDebugMode) {
          debugPrint(
            '[weather-repo] invalid body type: '
            '${responseData.runtimeType}',
          );
        }

        throw Exception('Invalid weather response.');
      }

      if (kDebugMode) {
        debugPrint(
          '[weather-repo] status=${response.statusCode} '
          'success=${responseData['success']}',
        );
      }

      final data = responseData['data'];

      if (data is! Map<String, dynamic>) {
        final message =
            responseData['message']?.toString() ??
            'Weather data is unavailable.';

        if (kDebugMode) {
          secureDebugPrint('[weather-repo] missing data envelope: $message');
        }

        throw Exception(message);
      }

      final CurrentWeatherModel weather;
      try {
        weather = CurrentWeatherModel.fromJson(data);
      } catch (e) {
        if (kDebugMode) {
          secureDebugPrint('[weather-repo] json parse failure: $e');
        }

        rethrow;
      }

      if (!weather.hasTemperature) {
        if (kDebugMode) {
          debugPrint('[weather-repo] temperature missing in payload');
        }

        throw Exception('Current weather is unavailable right now.');
      }

      _servedFromCache = false;
      _cachedAt = null;
      await _saveWeatherCache(data, latitude, longitude, location);

      return weather;
    } on DioException catch (e) {
      final status = e.response?.statusCode;

      if (status == null || status >= 500) {
        final cached = await _readWeatherCache(latitude, longitude, location);

        if (cached != null) {
          try {
            final weather = CurrentWeatherModel.fromJson(cached);

            if (weather.hasTemperature) {
              _servedFromCache = true;
              return weather;
            }
          } catch (_) {
            // Fall through to the normal error.
          }
        }
      }

      _servedFromCache = false;
      final responseData = e.response?.data;

      if (responseData is Map<String, dynamic>) {
        final message = responseData['message']?.toString();

        if (message != null && message.isNotEmpty) {
          if (kDebugMode) {
            secureDebugPrint('[weather-repo] request failed: $message');
          }

          throw Exception(message);
        }
      }

      if (kDebugMode) {
        secureDebugPrint('[weather-repo] request failed: ${e.message}');
      }

      throw Exception(e.message ?? 'Unable to load current weather.');
    } catch (e) {
      if (kDebugMode) {
        secureDebugPrint('[weather-repo] unexpected error: $e');
      }

      if (e is Exception) {
        rethrow;
      }

      throw Exception('Unable to load current weather.');
    }
  }

  /// Force-refresh current weather from the upstream provider,
  /// bypassing the fresh-TTL cache. Subject to backend rate-limit
  /// (30s min between forced fetches for the same coordinates).
  /// Returns the weather data and whether it was stale (cache fallback)
  /// or fresh from the provider.
  ///
  /// When [forceRefresh] is true, any in-flight dedup slot for these
  /// coordinates is bypassed and a fresh request is started.
  Future<(CurrentWeatherModel, bool)> refreshCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
    bool forceRefresh = false,
  }) {
    _validateCoordinates(latitude, longitude);
    final key =
        'weather_repository:refresh_current_weather:$latitude,$longitude:${location.trim()}';

    return _dedup.execute(
      key,
      () => _refreshCurrentWeatherImpl(
        latitude: latitude,
        longitude: longitude,
        location: location,
      ),
      forceRefresh: forceRefresh,
    );
  }

  Future<(CurrentWeatherModel, bool)> _refreshCurrentWeatherImpl({
    required double latitude,
    required double longitude,
    required String location,
  }) async {
    try {
      const endpoint = '/weather/current';

      if (kDebugMode) {
        secureDebugPrint(
          '[weather-repo] GET $endpoint '
          'baseUrl=${_apiClient.dio.options.baseUrl} '
          'lat=[REDACTED] lon=[REDACTED] location=[REDACTED]',
        );
      }

      final response = await _apiClient.dio.get(
        endpoint,
        queryParameters: {
          'latitude': latitude,
          'longitude': longitude,
          'location': location,
          'bypass_cache': true,
        },
      );

      final responseData = response.data;

      if (responseData is! Map<String, dynamic>) {
        throw Exception('Invalid weather response.');
      }

      // Detect stale/fallback data: message contains "showing last available"
      final message = responseData['message']?.toString() ?? '';
      final isStale = message.toLowerCase().contains('showing last available');

      final data = responseData['data'];

      if (data is! Map<String, dynamic>) {
        throw Exception(
          message.isNotEmpty ? message : 'Weather data is unavailable.',
        );
      }

      final weather = CurrentWeatherModel.fromJson(data);

      if (!weather.hasTemperature) {
        throw Exception('Current weather is unavailable right now.');
      }

      return (weather, isStale);
    } on DioException catch (e) {
      final responseData = e.response?.data;
      final message = responseData?['message']?.toString() ?? e.message ?? '';
      throw Exception(
        message.isNotEmpty ? message : 'Unable to load current weather.',
      );
    } catch (e) {
      if (kDebugMode) {
        secureDebugPrint('[weather-repo] refresh failed: $e');
      }
      if (e is Exception) {
        rethrow;
      }
      throw Exception('Unable to load current weather.');
    }
  }
}
