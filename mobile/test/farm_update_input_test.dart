import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';

void main() {
  test('only supplied fields are sent (partial PATCH)', () {
    final payload = const FarmUpdateInput(
      farmName: '  North Field  ',
    ).toJson();

    expect(payload, {'farm_name': 'North Field'});
    expect(payload.containsKey('state'), isFalse);
    expect(payload.containsKey('latitude'), isFalse);
    expect(payload.containsKey('is_primary'), isFalse);
  });

  test('explicit clear fields are sent as null', () {
    final payload = const FarmUpdateInput(
      clearFields: {'pin_code', 'soil_type'},
    ).toJson();

    expect(payload, {'pin_code': null, 'soil_type': null});
  });

  test('false boolean is preserved, not dropped', () {
    final payload = const FarmUpdateInput(isPrimary: false).toJson();

    expect(payload, {'is_primary': false});
  });

  test('zero coordinates are preserved', () {
    final payload = const FarmUpdateInput(
      latitude: 0,
      longitude: 0,
    ).toJson();

    expect(payload, {'latitude': 0.0, 'longitude': 0.0});
  });

  test('blank strings are omitted', () {
    final payload = const FarmUpdateInput(
      farmName: '   ',
      state: '',
    ).toJson();

    expect(payload, isEmpty);
  });
}
