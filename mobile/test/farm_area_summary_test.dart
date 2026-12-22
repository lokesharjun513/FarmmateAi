import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';

FarmModel _farm({
  required double area,
  required String unit,
  String id = 'farm-1',
}) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-1',
    farmName: 'Farm $id',
    state: 'Andhra Pradesh',
    district: 'Nellore',
    mandal: 'Kavali',
    village: 'Ramapuram',
    latitude: null,
    longitude: null,
    landArea: area,
    landUnit: unit,
    soilType: null,
    waterSource: null,
    waterAvailability: null,
    irrigationMethod: null,
    isPrimary: false,
  );
}

void main() {
  test('empty and all-zero farms summarize to zero acres', () {
    final summary = summarizeFarmAreas(const []);

    expect(summary.isEmpty, isTrue);
    expect(summary.value, '0');
    expect(summary.unit, 'Acres');
  });

  test('acres-only farms sum in acres', () {
    final summary = summarizeFarmAreas([
      _farm(id: 'a', area: 2.5, unit: 'Acres'),
      _farm(id: 'b', area: 1.5, unit: 'acres'),
    ]);

    expect(summary.isMixed, isFalse);
    expect(summary.value, '4');
    expect(summary.unit, 'Acres');
  });

  test('hectares-only farms sum in hectares', () {
    final summary = summarizeFarmAreas([
      _farm(id: 'a', area: 2, unit: 'Hectares'),
      _farm(id: 'b', area: 1, unit: 'hectare'),
    ]);

    expect(summary.isMixed, isFalse);
    expect(summary.value, '3');
    expect(summary.unit, 'Hectares');
  });

  test('mixed units are converted, never labelled as raw acres', () {
    final summary = summarizeFarmAreas([
      _farm(id: 'a', area: 2, unit: 'Acres'),
      _farm(id: 'b', area: 1, unit: 'Hectares'),
    ]);

    expect(summary.isMixed, isTrue);
    expect(summary.unit, 'Acres total');
    // 2 acres + 1 hectare (2.4710538... acres) = 4.47105... acres
    expect(summary.value, '4.47');
  });

  test('unsupported units are excluded and reported', () {
    final summary = summarizeFarmAreas([
      _farm(id: 'a', area: 2, unit: 'Acres'),
      _farm(id: 'b', area: 4, unit: 'Guntha'),
    ]);

    expect(summary.unsupportedCount, 1);
    expect(summary.value, '2');
    expect(summary.unit, 'Acres');
  });

  test('non-finite and non-positive areas are ignored', () {
    final summary = summarizeFarmAreas([
      _farm(id: 'a', area: double.nan, unit: 'Acres'),
      _farm(id: 'b', area: double.infinity, unit: 'Acres'),
      _farm(id: 'c', area: 0, unit: 'Acres'),
      _farm(id: 'd', area: -3, unit: 'Hectares'),
      _farm(id: 'e', area: 1, unit: 'Acres'),
    ]);

    expect(summary.value, '1');
    expect(summary.unit, 'Acres');
  });
}
