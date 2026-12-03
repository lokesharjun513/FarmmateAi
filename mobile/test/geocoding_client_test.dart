// Unit tests for the Nominatim geocoding client's response mapping.
//
// These use a fake Dio HTTP adapter (no network), so the admin-field
// mapping (state/district/mandal/village) can be verified
// deterministically.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/core/location/geocoding_client.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._respond);

  final Object Function() _respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(_respond()),
      200,
      headers: {
        'content-type': [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

NominatimClient _client(Object Function() respond) {
  final dio = Dio(BaseOptions())
    ..httpClientAdapter = _FakeAdapter(respond);

  return NominatimClient(
    dio: dio,
    throttleInterval: const Duration(milliseconds: 1),
  );
}

Map<String, Object> _addressJson({
  String? state,
  String? stateDistrict,
  String? county,
  String? district,
  String? municipality,
  String? township,
  String? cityDistrict,
  String? suburb,
  String? village,
  String? town,
  String? hamlet,
  String? city,
}) {
  final address = <String, Object>{};

  void add(String key, String? value) {
    if (value != null && value.isNotEmpty) {
      address[key] = value;
    }
  }

  add('state', state);
  add('state_district', stateDistrict);
  add('county', county);
  add('district', district);
  add('municipality', municipality);
  add('township', township);
  add('city_district', cityDistrict);
  add('suburb', suburb);
  add('village', village);
  add('town', town);
  add('hamlet', hamlet);
  add('city', city);

  return {
    'lat': '15.21542',
    'lon': '79.90390',
    'display_name': 'Test Place, Test District, Test State, India',
    'address': address,
  };
}

void main() {
  test('reverse maps district from state_district and mandal from county',
      () async {
    final client = _client(() => _addressJson(
          state: 'Andhra Pradesh',
          stateDistrict: 'Kurnool',
          county: 'Peddavadugur',
          village: 'Nandyal',
        ));

    final place = await client.reverse(latitude: 15.21542, longitude: 79.9039);

    expect(place, isNotNull);
    expect(place!.state, 'Andhra Pradesh');
    expect(place.district, 'Kurnool');
    expect(place.mandal, 'Peddavadugur');
    expect(place.village, 'Nandyal');
  });

  test('reverse keeps direct district tag when county holds no mandal',
      () async {
    final client = _client(() => _addressJson(
          state: 'Telangana',
          district: 'Siddipet',
          village: 'Cherial',
        ));

    final place = await client.reverse(latitude: 18.1, longitude: 78.7);

    expect(place!.district, 'Siddipet');
    expect(place.mandal, isNull);
    expect(place.village, 'Cherial');
  });

  test('mandal never duplicates district, state, or village', () async {
    // county == district and suburb == village: both must be dropped
    // from the mandal slot.
    final client = _client(() => _addressJson(
          state: 'Andhra Pradesh',
          stateDistrict: 'Nellore',
          county: 'Nellore',
          suburb: 'Muthukur',
        ));

    final place = await client.reverse(latitude: 14.5, longitude: 79.9);

    expect(place!.district, 'Nellore');
    expect(place.village, 'Muthukur');
    expect(place.mandal, isNull, reason: 'county equals district; suburb '
        'already used as village');
  });

  test('mandal falls back to municipality', () async {
    final client = _client(() => _addressJson(
          state: 'Andhra Pradesh',
          stateDistrict: 'Guntur',
          municipality: 'Sattenapalli',
          village: 'Piduguralla',
        ));

    final place = await client.reverse(latitude: 16.4, longitude: 80.1);

    expect(place!.mandal, 'Sattenapalli');
  });

  test('search returns places with coordinates and admin parts', () async {
    final client = _client(() => [
          _addressJson(
            state: 'Andhra Pradesh',
            stateDistrict: 'Nellore',
            village: 'Nellore',
          ),
        ]);

    final results = await client.search('Nellore');

    expect(results, hasLength(1));
    expect(results.first.latitude, closeTo(15.21542, 0.00001));
    expect(results.first.village, 'Nellore');
  });
}
