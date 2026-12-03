import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;

/// ============================================================
/// GEOCODED PLACE
/// ============================================================
///
/// A resolved place from the Nominatim (OpenStreetMap) geocoder.
/// Indian administrative fields are mapped conservatively: a field
/// is only set when the provider actually returned a non-empty
/// value — the caller must never invent missing values.
class GeocodedPlace {
  final double latitude;
  final double longitude;
  final String displayName;

  final String? village;
  final String? mandal;
  final String? district;
  final String? state;

  const GeocodedPlace({
    required this.latitude,
    required this.longitude,
    required this.displayName,
    this.village,
    this.mandal,
    this.district,
    this.state,
  });

  bool get hasAddressParts =>
      village != null || mandal != null || district != null || state != null;
}

/// ============================================================
/// NOMINATIM CLIENT
/// ============================================================
///
/// Thin, usage-policy-respecting client for the OSM Nominatim
/// geocoder:
///
/// - identifies itself with a User-Agent header (required by policy),
/// - throttles to max 1 request/second (required by policy),
/// - caches results in memory for 30 minutes,
/// - never returns fabricated address parts.
///
/// Search is restricted to India (`countrycodes=in`) because the
/// app targets Indian villages/towns/mandals/districts.
class NominatimClient {
  NominatimClient({
    Dio? dio,
    this.baseUrl = 'https://nominatim.openstreetmap.org',
    this.throttleInterval = const Duration(seconds: 1),
  }) : _dio = dio ?? Dio(
         BaseOptions(
           connectTimeout: const Duration(seconds: 10),
           receiveTimeout: const Duration(seconds: 10),
           headers: const {
             'User-Agent': 'FarmMateAI/1.0 (farmmate.in mobile app)',
             'Accept': 'application/json',
           },
         ),
       );

  final Dio _dio;
  final String baseUrl;
  final Duration throttleInterval;

  DateTime? _lastRequestAt;

  /// Simple bounded in-memory cache: query/lat,lon -> result(s).
  /// Evicted wholesale when the cap is hit (fine for a mobile
  /// session; a bounded recency-based eviction is the upgrade path
  /// if this ever grows hot).
  final Map<String, _CacheEntry> _cache = {};

  static const int _cacheCap = 120;
  static const Duration _cacheTtl = Duration(minutes: 30);

  // ============================================================
  // SEARCH (forward geocoding)
  // ============================================================

  Future<List<GeocodedPlace>> search(String query) async {
    final q = query.trim();

    if (q.length < 3) {
      return const [];
    }

    final cacheKey = 'search:$q';

    final cached = _readCache<List<GeocodedPlace>>(cacheKey);
    if (cached != null) {
      return cached;
    }

    await _throttle();

    try {
      final response = await _dio.get(
        '$baseUrl/search',
        queryParameters: {
          'format': 'jsonv2',
          'q': q,
          'countrycodes': 'in',
          'limit': 6,
          'accept-language': 'en',
        },
      );

      final data = response.data;

      if (data is! List) {
        return const [];
      }

      final places = <GeocodedPlace>[];

      for (final item in data) {
        if (item is! Map) {
          continue;
        }

        final place = _fromJson(item);
        if (place != null) {
          places.add(place);
        }
      }

      _writeCache(cacheKey, places);
      return places;
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[nominatim] search failed: ${e.message}');
      }
      return const [];
    }
  }

  // ============================================================
  // REVERSE GEOCODING
  // ============================================================

  Future<GeocodedPlace?> reverse({
    required double latitude,
    required double longitude,
  }) async {
    final cacheKey = 'reverse:$latitude,$longitude';

    final cached = _readCache<GeocodedPlace>(cacheKey);
    if (cached != null) {
      return cached;
    }

    await _throttle();

    try {
      final response = await _dio.get(
        '$baseUrl/reverse',
        queryParameters: {
          'format': 'jsonv2',
          'lat': latitude,
          'lon': longitude,
          'zoom': 18,
          'addressdetails': 1,
          'accept-language': 'en',
        },
      );

      final data = response.data;

      if (data is! Map) {
        return null;
      }

      final place = _fromJson(data);

      if (place != null) {
        _writeCache(cacheKey, place);
      }

      return place;
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[nominatim] reverse failed: ${e.message}');
      }
      return null;
    }
  }

  // ============================================================
  // MAPPING: NOMINATIM JSON -> GeocodedPlace
  // ============================================================

  GeocodedPlace? _fromJson(Map<dynamic, dynamic> json) {
    final lat = double.tryParse((json['lat'] ?? '').toString());
    final lon = double.tryParse((json['lon'] ?? '').toString());

    if (lat == null || lon == null) {
      return null;
    }

    final address = json['address'];

    final Map<dynamic, dynamic> addr = address is Map ? address : const {};

    String? take(String key) {
      final value = addr[key];
      if (value == null) {
        return null;
      }
      final text = value.toString().trim();
      return text.isEmpty ? null : text;
    }

    final state = take('state');
    final district = take('state_district') ?? take('county') ?? take('district');

    final village =
        take('village') ??
        take('town') ??
        take('hamlet') ??
        take('suburb') ??
        take('city');

    // Mandal/tehsil/taluk — Nominatim rarely exposes "mandal", so
    // fall back through progressively coarser units. `county` is
    // included because in Andhra Pradesh/Telangana it often holds the
    // mandal while `state_district` holds the district. Never guess,
    // and never fill the slot with a value already reported as the
    // district, state, or village.
    String? mandal =
        take('municipality') ??
        take('township') ??
        take('city_district') ??
        take('suburb') ??
        take('county') ??
        take('town');

    if (mandal != null &&
        (mandal == district || mandal == state || mandal == village)) {
      mandal = null;
    }

    return GeocodedPlace(
      latitude: lat,
      longitude: lon,
      displayName: (json['display_name'] ?? '').toString(),
      village: village,
      mandal: mandal,
      district: district,
      state: state,
    );
  }

  // ============================================================
  // THROTTLE + CACHE
  // ============================================================

  Future<void> _throttle() async {
    final last = _lastRequestAt;

    if (last == null) {
      _lastRequestAt = DateTime.now();
      return;
    }

    final elapsed = DateTime.now().difference(last);

    if (elapsed < throttleInterval) {
      final wait = throttleInterval - elapsed;
      await Future<void>.delayed(wait);
    }

    _lastRequestAt = DateTime.now();
  }

  T? _readCache<T>(String key) {
    final entry = _cache[key];

    if (entry == null) {
      return null;
    }

    if (DateTime.now().isAfter(entry.expiresAt)) {
      _cache.remove(key);
      return null;
    }

    final value = entry.value;

    if (value is T) {
      return value as T;
    }

    return null;
  }

  void _writeCache(String key, Object value) {
    if (_cache.length >= _cacheCap) {
      // ponytail: wholesale eviction; swap for recency-based
      // eviction only if this map grows hot in practice.
      _cache.clear();
    }

    _cache[key] = _CacheEntry(
      value: value,
      expiresAt: DateTime.now().add(_cacheTtl),
    );
  }
}

class _CacheEntry {
  final Object value;
  final DateTime expiresAt;

  const _CacheEntry({required this.value, required this.expiresAt});
}
