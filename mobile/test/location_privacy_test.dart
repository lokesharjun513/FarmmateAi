import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/location/location_service.dart' as farm;
import 'package:mobile/features/weather/location_service.dart' as weather;

void main() {
  test('diagnostic interpolation never discloses GPS or address fields', () {
    const point = farm.FarmLocationData(
      latitude: 12.34567,
      longitude: 76.54321,
      village: 'Private village',
    );
    const forecast = weather.LocationData(
      latitude: 12.34567,
      longitude: 76.54321,
      locationName: 'Private forecast location',
    );
    final log = '$point / $forecast';
    for (final value in ['12.34567', '76.54321', 'Private']) {
      expect(log, isNot(contains(value)));
    }
  });
}
