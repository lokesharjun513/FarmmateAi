import 'package:dio/dio.dart';

import '../config/api_config.dart';
import '../network/api_client.dart';

/// ============================================================
/// PIN CODE VILLAGE
/// ============================================================
///
/// One administrative record returned by the backend for a PIN
/// code lookup (LGD government index, Nominatim fallback).
class PincodeVillage {
  final String pinCode;
  final String? state;
  final String? district;
  final String? mandal;
  final String? village;
  final String source;

  const PincodeVillage({
    required this.pinCode,
    this.state,
    this.district,
    this.mandal,
    this.village,
    required this.source,
  });

  factory PincodeVillage.fromJson(Map<String, dynamic> json) {
    return PincodeVillage(
      pinCode: json['pin_code']?.toString().trim() ?? '',
      state: _nullableString(json['state']),
      district: _nullableString(json['district']),
      mandal: _nullableString(json['mandal']),
      village: _nullableString(json['village']),
      source: json['source']?.toString().trim() ?? '',
    );
  }

  String get label {
    final parts = [
      village,
      mandal,
      district,
      state,
    ].map((value) => value?.trim()).where((value) => value != null && value.isNotEmpty).toList();

    return parts.join(', ');
  }
}

/// ============================================================
/// LOCATIONS CLIENT
/// ============================================================
///
/// Talks to the backend /api/v1/locations endpoints. The backend
/// owns all geocoding sources (LGD + Nominatim) and credentials, so
/// the app never calls external geocoders directly for PIN lookups.
String? _nullableString(dynamic value) {
  if (value == null) {
    return null;
  }

  final text = value.toString().trim();

  return text.isEmpty ? null : text;
}

class LocationsClient {
  LocationsClient({ApiClient? apiClient}) : _apiClient = apiClient ?? ApiClient();

  final ApiClient _apiClient;

  /// Every village sharing a six-digit PIN code. Returns an empty
  /// list when the PIN is unknown or the service is unreachable.
  Future<List<PincodeVillage>> pincodeVillages(String pinCode) async {
    final normalized = pinCode.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(normalized) || normalized.startsWith('0')) {
      return const [];
    }

    try {
      final response = await _apiClient.dio.get(ApiConfig.pincodeVillages(normalized));

      final data = response.data;

      if (data is! Map) {
        return const [];
      }

      final envelope = Map<String, dynamic>.from(data);
      final payload = envelope['data'];

      if (payload is! Map) {
        return const [];
      }

      final villages = Map<String, dynamic>.from(payload)['villages'];

      if (villages is! List) {
        return const [];
      }

      return villages
          .whereType<Map>()
          .map((item) => PincodeVillage.fromJson(Map<String, dynamic>.from(item)))
          .toList(growable: false);
    } on DioException {
      // Network / server failure — treat as "no records" so the UI
      // can show a graceful inline message.
      return const [];
    }
  }

  /// Every LGD row whose administrative names match the supplied
  /// components (case-insensitive). A village can map to several PIN
  /// codes — all rows are returned. Empty when nothing matches or the
  /// service is unreachable.
  Future<List<PincodeVillage>> adminMatch({
    String? state,
    String? district,
    String? mandal,
    String? village,
  }) async {
    try {
      final response = await _apiClient.dio.get(
        ApiConfig.adminMatch(),
        queryParameters: {
          if (state != null && state.trim().isNotEmpty) 'state': state.trim(),
          if (district != null && district.trim().isNotEmpty)
            'district': district.trim(),
          if (mandal != null && mandal.trim().isNotEmpty)
            'mandal': mandal.trim(),
          if (village != null && village.trim().isNotEmpty)
            'village': village.trim(),
        },
      );

      final data = response.data;

      if (data is! Map) {
        return const [];
      }

      final envelope = Map<String, dynamic>.from(data);
      final payload = envelope['data'];

      if (payload is! Map) {
        return const [];
      }

      final matches = Map<String, dynamic>.from(payload)['matches'];

      if (matches is! List) {
        return const [];
      }

      return matches
          .whereType<Map>()
          .map((item) => PincodeVillage.fromJson(Map<String, dynamic>.from(item)))
          .toList(growable: false);
    } on DioException {
      // Network / server failure — treat as "no matches" so the UI
      // can fall back to the geocoder's own postcode.
      return const [];
    }
  }

}
