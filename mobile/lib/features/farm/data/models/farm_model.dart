class FarmModel {
  final String id;
  final String farmerId;
  final String farmName;
  final String state;
  final String district;
  final String mandal;
  final String village;
  final String? pinCode;
  final double? latitude;
  final double? longitude;
  final double landArea;
  final String landUnit;
  final String? soilType;
  final String? waterSource;
  final String? waterAvailability;
  final String? irrigationMethod;
  final bool isPrimary;

  /// IANA timezone identifier (e.g. 'Asia/Kolkata').
  /// Resolved server-side from farm coordinates. Nullable for
  /// backward compatibility with farms that have no timezone yet.
  final String? timezone;

  const FarmModel({
    required this.id,
    required this.farmerId,
    required this.farmName,
    required this.state,
    required this.district,
    required this.mandal,
    required this.village,
    this.pinCode,
    required this.latitude,
    required this.longitude,
    required this.landArea,
    required this.landUnit,
    required this.soilType,
    required this.waterSource,
    required this.waterAvailability,
    required this.irrigationMethod,
    required this.isPrimary,
    this.timezone,
  });

  factory FarmModel.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final farmName = json['farm_name']?.toString().trim() ?? '';

    if (id.isEmpty || farmName.isEmpty) {
      throw const FormatException(
        'Invalid farm response received from server.',
      );
    }

    return FarmModel(
      id: id,
      farmerId: json['farmer_id']?.toString() ?? '',
      farmName: farmName,
      state: json['state']?.toString().trim() ?? '',
      district: json['district']?.toString().trim() ?? '',
      mandal: json['mandal']?.toString().trim() ?? '',
      village: json['village']?.toString().trim() ?? '',
      pinCode: _toNullableString(json['pin_code']),
      latitude: _toNullableDouble(json['latitude']),
      longitude: _toNullableDouble(json['longitude']),
      landArea: _toNullableDouble(json['land_area']) ?? 0,
      landUnit: json['land_unit']?.toString().trim().isNotEmpty == true
          ? json['land_unit'].toString().trim()
          : 'Acres',
      soilType: _toNullableString(json['soil_type']),
      waterSource: _toNullableString(json['water_source']),
      waterAvailability: _toNullableString(json['water_availability']),
      irrigationMethod: _toNullableString(json['irrigation_method']),
      isPrimary: json['is_primary'] == true,
      timezone: _toNullableString(json['timezone']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'farmer_id': farmerId,
    'farm_name': farmName,
    'state': state,
    'district': district,
    'mandal': mandal,
    'village': village,
    'pin_code': pinCode,
    'latitude': latitude,
    'longitude': longitude,
    'land_area': landArea,
    'land_unit': landUnit,
    'soil_type': soilType,
    'water_source': waterSource,
    'water_availability': waterAvailability,
    'irrigation_method': irrigationMethod,
    'is_primary': isPrimary,
    'timezone': timezone,
  };

  String get locationLabel {
    final parts = [
      village,
      mandal,
      district,
      state,
    ].map((value) => value.trim()).where((value) => value.isNotEmpty).toList();

    return parts.join(', ');
  }

  /// True when the farm has missing/invalid coordinates or an unresolved
  /// timezone, meaning the farm location should be updated.
  bool get needsLocationUpdate {
    if (latitude == null || longitude == null) return true;
    if (timezone == null || timezone!.trim().isEmpty) return true;
    return false;
  }

  FarmModel copyWith({bool? isPrimary, String? timezone}) {
    return FarmModel(
      id: id,
      farmerId: farmerId,
      farmName: farmName,
      state: state,
      district: district,
      mandal: mandal,
      village: village,
      pinCode: pinCode,
      latitude: latitude,
      longitude: longitude,
      landArea: landArea,
      landUnit: landUnit,
      soilType: soilType,
      waterSource: waterSource,
      waterAvailability: waterAvailability,
      irrigationMethod: irrigationMethod,
      isPrimary: isPrimary ?? this.isPrimary,
      timezone: timezone ?? this.timezone,
    );
  }
}

class FarmDeletionPreview {
  final String farmId;
  final String farmName;
  final int cropSeasons;
  final int activities;
  final int cropStages;
  final int scheduledJobs;
  final int scheduledJobExecutions;
  final int notificationOutbox;

  const FarmDeletionPreview({
    required this.farmId,
    required this.farmName,
    required this.cropSeasons,
    required this.activities,
    this.cropStages = 0,
    this.scheduledJobs = 0,
    this.scheduledJobExecutions = 0,
    this.notificationOutbox = 0,
  });

  factory FarmDeletionPreview.fromJson(Map<String, dynamic> json) {
    return FarmDeletionPreview(
      farmId: json['farm_id']?.toString().trim() ?? '',
      farmName: json['farm_name']?.toString().trim() ?? '',
      cropSeasons: (json['crop_seasons'] as num?)?.toInt() ?? 0,
      activities: (json['activities'] as num?)?.toInt() ?? 0,
      cropStages: (json['crop_stages'] as num?)?.toInt() ?? 0,
      scheduledJobs: (json['scheduled_jobs'] as num?)?.toInt() ?? 0,
      scheduledJobExecutions:
          (json['scheduled_job_executions'] as num?)?.toInt() ?? 0,
      notificationOutbox: (json['notification_outbox'] as num?)?.toInt() ?? 0,
    );
  }

  int get totalRecords =>
      cropSeasons +
      activities +
      cropStages +
      scheduledJobs +
      scheduledJobExecutions +
      notificationOutbox;

  bool get hasRelatedRecords => totalRecords > 0;
}

class FarmCreateInput {
  final String farmName;
  final String state;
  final String district;
  final String mandal;
  final String village;
  final String? pinCode;
  final double? latitude;
  final double? longitude;
  final double landArea;
  final String landUnit;
  final String? soilType;
  final String? waterSource;
  final String? waterAvailability;
  final String? irrigationMethod;
  final bool isPrimary;

  /// Client-generated idempotency key for one logical submission. Reused on
  /// retry so a lost response cannot create a duplicate farm.
  final String? clientRequestId;

  const FarmCreateInput({
    required this.farmName,
    required this.state,
    required this.district,
    required this.mandal,
    required this.village,
    this.pinCode,
    required this.latitude,
    required this.longitude,
    required this.landArea,
    this.landUnit = 'Acres',
    this.soilType,
    this.waterSource,
    this.waterAvailability,
    this.irrigationMethod,
    this.isPrimary = false,
    this.clientRequestId,
  });

  Map<String, dynamic> toJson() {
    final payload = <String, dynamic>{
      'farm_name': farmName.trim(),
      'state': state.trim(),
      'district': district.trim(),
      'mandal': mandal.trim(),
      'village': village.trim(),
      'land_area': landArea,
      'land_unit': landUnit.trim(),
      'is_primary': isPrimary,
    };

    if (clientRequestId != null && clientRequestId!.trim().isNotEmpty) {
      payload['client_request_id'] = clientRequestId!.trim();
    }

    if (pinCode != null && pinCode!.trim().isNotEmpty) {
      payload['pin_code'] = pinCode!.trim();
    }

    if (latitude != null) {
      payload['latitude'] = latitude;
    }

    if (longitude != null) {
      payload['longitude'] = longitude;
    }

    _addOptional(payload, 'soil_type', soilType);
    _addOptional(payload, 'water_source', waterSource);
    _addOptional(payload, 'water_availability', waterAvailability);
    _addOptional(payload, 'irrigation_method', irrigationMethod);

    return payload;
  }

  void _addOptional(Map<String, dynamic> payload, String key, String? value) {
    final trimmed = value?.trim();

    if (trimmed != null && trimmed.isNotEmpty) {
      payload[key] = trimmed;
    }
  }
}

class FarmUpdateInput {
  final String? farmName;
  final String? state;
  final String? district;
  final String? mandal;
  final String? village;
  final String? pinCode;
  final double? latitude;
  final double? longitude;
  final double? landArea;
  final String? landUnit;
  final String? soilType;
  final String? waterSource;
  final String? waterAvailability;
  final String? irrigationMethod;
  final bool? isPrimary;

  /// Keys the user explicitly cleared. They are sent as JSON null so the
  /// backend PATCH clears them. Unchanged fields are simply omitted.
  final Set<String> clearFields;

  const FarmUpdateInput({
    this.farmName,
    this.state,
    this.district,
    this.mandal,
    this.village,
    this.pinCode,
    this.latitude,
    this.longitude,
    this.landArea,
    this.landUnit,
    this.soilType,
    this.waterSource,
    this.waterAvailability,
    this.irrigationMethod,
    this.isPrimary,
    this.clearFields = const {},
  });

  /// Partial update payload: only changed fields are sent. Clearable fields
  /// the user emptied are explicitly sent as null via [clearFields].
  Map<String, dynamic> toJson() {
    final payload = <String, dynamic>{};

    void put(String key, Object? value) {
      if (value == null) return;

      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isEmpty) return;
        payload[key] = trimmed;
        return;
      }

      payload[key] = value;
    }

    put('farm_name', farmName);
    put('state', state);
    put('district', district);
    put('mandal', mandal);
    put('village', village);
    put('pin_code', pinCode);
    put('latitude', latitude);
    put('longitude', longitude);
    put('land_area', landArea);
    put('land_unit', landUnit);
    put('soil_type', soilType);
    put('water_source', waterSource);
    put('water_availability', waterAvailability);
    put('irrigation_method', irrigationMethod);
    put('is_primary', isPrimary);

    for (final key in clearFields) {
      payload[key] = null;
    }

    return payload;
  }
}

// ============================================================
// FARM AREA AGGREGATION
// ============================================================

const double _acresPerHectare = 2.471053814671653;

/// Mixed-unit-safe land total.
///
/// Supported units are normalized instead of blindly summing numbers:
/// - one unit present: the total keeps that unit;
/// - Acres + Hectares: Hectares are converted to Acres and the result is
///   labelled "Acres total" (never "Acres" for a raw mixed sum);
/// - unknown/blank units are excluded from the total and reported.
class FarmAreaSummary {
  final double acres;
  final double hectares;
  final int unsupportedCount;

  const FarmAreaSummary({
    required this.acres,
    required this.hectares,
    required this.unsupportedCount,
  });

  bool get hasAcres => acres > 0;

  bool get hasHectares => hectares > 0;

  bool get isMixed => hasAcres && hasHectares;

  bool get isEmpty => !hasAcres && !hasHectares;

  double get totalAcres => acres + hectares * _acresPerHectare;

  String get value {
    if (isMixed) return formatAreaNumber(totalAcres);
    if (hasHectares) return formatAreaNumber(hectares);
    return formatAreaNumber(acres);
  }

  String get unit {
    if (isMixed) return 'Acres total';
    if (hasHectares) return 'Hectares';
    return 'Acres';
  }
}

FarmAreaSummary summarizeFarmAreas(List<FarmModel> farms) {
  var acres = 0.0;
  var hectares = 0.0;
  var unsupported = 0;

  for (final farm in farms) {
    final area = farm.landArea;

    if (!area.isFinite || area <= 0) {
      continue;
    }

    final unit = farm.landUnit.trim().toLowerCase();

    if (unit == 'acres' || unit == 'acre') {
      acres += area;
    } else if (unit == 'hectares' || unit == 'hectare') {
      hectares += area;
    } else {
      unsupported++;
    }
  }

  return FarmAreaSummary(
    acres: acres,
    hectares: hectares,
    unsupportedCount: unsupported,
  );
}

String formatAreaNumber(double value) {
  if (!value.isFinite) return '0';

  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }

  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

/// Human-readable label for enum-like farm values (`RAIN_FED` → `Rain-fed`,
/// `HIGH` → `High`). Used consistently by My Farms, Farm Details and Edit.
String humanizeFarmValue(String value) {
  final normalized = value.trim().replaceAll('_', ' ').toLowerCase();

  if (normalized == 'rain fed') {
    return 'Rain-fed';
  }

  return normalized
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');
}

String? _toNullableString(dynamic value) {
  if (value == null) {
    return null;
  }

  final text = value.toString().trim();

  return text.isEmpty ? null : text;
}

double? _toNullableDouble(dynamic value) {
  if (value == null) {
    return null;
  }

  if (value is num) {
    return value.toDouble();
  }

  return double.tryParse(value.toString().trim());
}
