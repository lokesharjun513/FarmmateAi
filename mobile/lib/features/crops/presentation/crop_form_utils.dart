import 'dart:math';

import '../data/models/crop_season_model.dart';
import '../../farm/data/models/farm_model.dart';

/// One idempotency key per logical crop-creation submission. Reused across
/// retries so a lost response resolves to the already-created crop season.
String newCropRequestId() {
  final random = Random.secure();
  final buffer = StringBuffer();

  for (var i = 0; i < 16; i++) {
    buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }

  return buffer.toString();
}

/// Shared formatting/validation helpers for the crop creation flow
/// (Screens 05 and 05A). Kept in one place so both forms behave identically.

DateTime dateOnly(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}

/// Season normally associated with a sowing date. Used only as a fallback or
/// for the mismatch warning — never to silently overwrite an AI-recommended
/// season (see the Rabi regression fix in Screen 05/05A).
FarmingSeason seasonForDate(DateTime date) {
  if (date.month >= 6 && date.month <= 9) {
    return FarmingSeason.kharif;
  }

  if (date.month >= 10 || date.month <= 3) {
    return FarmingSeason.rabi;
  }

  return FarmingSeason.zaid;
}

String normalizeLandUnit(String? unit) {
  final normalized = unit?.trim().toLowerCase();

  if (normalized == 'hectares' || normalized == 'hectare') {
    return 'Hectares';
  }

  return 'Acres';
}

bool sameLandUnit(String first, String second) {
  return normalizeLandUnit(first) == normalizeLandUnit(second);
}

const double acresPerHectare = 2.471053814671653;

/// Strict conversion to acres. Returns null for unsupported units so callers
/// never compare incompatible numbers.
double? landAreaInAcres(double area, String? unit) {
  final normalized = unit?.trim().toLowerCase();

  if (normalized == 'acres' || normalized == 'acre') {
    return area;
  }

  if (normalized == 'hectares' || normalized == 'hectare') {
    return area * acresPerHectare;
  }

  return null;
}

/// True when [area] allocated in [unit] exceeds the farm's own area.
/// Mixed units are converted; unsupported/unknown units are not compared.
bool exceedsFarmArea({
  required FarmModel farm,
  required double area,
  required String unit,
}) {
  final farmAcres = landAreaInAcres(farm.landArea, farm.landUnit);
  final cropAcres = landAreaInAcres(area, unit);

  if (farmAcres == null || cropAcres == null || farmAcres <= 0) {
    return false;
  }

  return cropAcres > farmAcres + 1e-6;
}

String farmAreaText(FarmModel? farm) {
  if (farm == null || farm.landArea <= 0) {
    return '';
  }

  return formatNumber(farm.landArea);
}

String formatNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }

  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String formatDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

String farmLocation(FarmModel? farm) {
  if (farm == null) {
    return '';
  }

  return [farm.village, farm.mandal, farm.district, farm.state]
      .whereType<String>()
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .join(', ');
}
