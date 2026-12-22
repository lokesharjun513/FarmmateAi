// Unit tests for the Nominatim geocoding client's response mapping.
//
// These use a fake Dio HTTP adapter (no network), so the admin-field
// mapping (state/district/mandal/village) can be verified
// deterministically.
import 'dart:async';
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

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this._handle);

  final Future<ResponseBody> Function(RequestOptions options) _handle;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handle(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(
  Object data, {
  int status = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: {
      'content-type': [Headers.jsonContentType],
      ...?headers,
    },
  );
}

NominatimClient _scriptedClient(
  _ScriptedAdapter adapter, {
  Duration throttleInterval = Duration.zero,
  int maxRetries = 0,
}) {
  final dio = Dio(BaseOptions())..httpClientAdapter = adapter;

  return NominatimClient(
    dio: dio,
    throttleInterval: throttleInterval,
    maxRetries: maxRetries,
    retryBaseDelay: Duration.zero,
  );
}

NominatimClient _client(Object Function() respond) {
  final dio = Dio(BaseOptions())..httpClientAdapter = _FakeAdapter(respond);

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
  String? postcode,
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
  add('postcode', postcode);

  return {
    'lat': '15.21542',
    'lon': '79.90390',
    'display_name': 'Test Place, Test District, Test State, India',
    'address': address,
  };
}

void main() {
  test(
    'reverse maps district from state_district and mandal from county',
    () async {
      final client = _client(
        () => _addressJson(
          state: 'Andhra Pradesh',
          stateDistrict: 'Kurnool',
          county: 'Peddavadugur',
          village: 'Nandyal',
        ),
      );

      final place = await client.reverse(
        latitude: 15.21542,
        longitude: 79.9039,
      );

      expect(place, isNotNull);
      expect(place!.state, 'Andhra Pradesh');
      expect(place.district, 'Kurnool');
      expect(place.mandal, 'Peddavadugur');
      expect(place.village, 'Nandyal');
    },
  );

  test(
    'reverse keeps direct district tag when county holds no mandal',
    () async {
      final client = _client(
        () => _addressJson(
          state: 'Telangana',
          district: 'Siddipet',
          village: 'Cherial',
        ),
      );

      final place = await client.reverse(latitude: 18.1, longitude: 78.7);

      expect(place!.district, 'Siddipet');
      expect(place.mandal, isNull);
      expect(place.village, 'Cherial');
    },
  );

  test('mandal never duplicates district, state, or village', () async {
    // county == district and suburb == village: both must be dropped
    // from the mandal slot.
    final client = _client(
      () => _addressJson(
        state: 'Andhra Pradesh',
        stateDistrict: 'Nellore',
        county: 'Nellore',
        suburb: 'Muthukur',
      ),
    );

    final place = await client.reverse(latitude: 14.5, longitude: 79.9);

    expect(place!.district, 'Nellore');
    expect(place.village, 'Muthukur');
    expect(
      place.mandal,
      isNull,
      reason:
          'county equals district; suburb '
          'already used as village',
    );
  });

  test('mandal falls back to municipality', () async {
    final client = _client(
      () => _addressJson(
        state: 'Andhra Pradesh',
        stateDistrict: 'Guntur',
        municipality: 'Sattenapalli',
        village: 'Piduguralla',
      ),
    );

    final place = await client.reverse(latitude: 16.4, longitude: 80.1);

    expect(place!.mandal, 'Sattenapalli');
  });

  test('reverse extracts a valid six-digit PIN code', () async {
    final client = _client(
      () => _addressJson(
        state: 'Andhra Pradesh',
        stateDistrict: 'Nellore',
        village: 'Vasili',
        postcode: '524308',
      ),
    );

    final place = await client.reverse(latitude: 14.85, longitude: 79.55);

    expect(place!.postcode, '524308');
  });

  test('reverse rejects malformed or foreign postcodes', () async {
    for (final bad in ['52430', '5243080', 'ABCDEF', '052308', '5243AB']) {
      final client = _client(
        () => _addressJson(state: 'Andhra Pradesh', postcode: bad),
      );

      final place = await client.reverse(latitude: 14.85, longitude: 79.55);

      expect(place!.postcode, isNull, reason: '"$bad" must not pass');
    }
  });

  test('reverse leaves postcode null when address has none', () async {
    final client = _client(
      () => _addressJson(state: 'Andhra Pradesh', village: 'Vasili'),
    );

    final place = await client.reverse(latitude: 14.85, longitude: 79.55);

    expect(place!.postcode, isNull);
  });

  test('search returns places with coordinates and admin parts', () async {
    final client = _client(
      () => [
        _addressJson(
          state: 'Andhra Pradesh',
          stateDistrict: 'Nellore',
          village: 'Nellore',
        ),
      ],
    );

    final results = await client.search('Nellore');

    expect(results, hasLength(1));
    expect(results.first.latitude, closeTo(15.21542, 0.00001));
    expect(results.first.village, 'Nellore');
  });

  test('sends identifying headers even with an injected Dio', () async {
    final adapter = _ScriptedAdapter(
      (_) async => _jsonBody(_addressJson(state: 'Andhra Pradesh')),
    );
    final client = _scriptedClient(adapter);

    await client.reverse(latitude: 15.2, longitude: 79.9);

    expect(adapter.requests, hasLength(1));
    final headers = adapter.requests.first.headers;
    expect(headers['User-Agent'], contains('FarmMateAI/1.0'));
    expect(headers['Accept'], 'application/json');
    expect(NominatimClient.attribution, contains('OpenStreetMap'));
  });

  test('serves repeated reverse lookups from cache', () async {
    final adapter = _ScriptedAdapter(
      (_) async => _jsonBody(_addressJson(village: 'Vasili')),
    );
    final client = _scriptedClient(adapter);

    await client.reverse(latitude: 14.85, longitude: 79.55);
    await client.reverse(latitude: 14.85, longitude: 79.55);

    expect(adapter.requests, hasLength(1));
  });

  test('coalesces concurrent identical reverse requests', () async {
    final gate = Completer<void>();
    final adapter = _ScriptedAdapter((_) async {
      await gate.future;
      return _jsonBody(_addressJson(village: 'Vasili'));
    });
    final client = _scriptedClient(adapter);

    final first = client.reverse(latitude: 14.85, longitude: 79.55);
    final second = client.reverse(latitude: 14.85, longitude: 79.55);

    gate.complete();
    final results = await Future.wait([first, second]);

    expect(adapter.requests, hasLength(1));
    expect(results[0]?.village, 'Vasili');
    expect(results[1]?.village, 'Vasili');
  });

  test('retries a rate-limited request after Retry-After', () async {
    var calls = 0;
    final adapter = _ScriptedAdapter((_) async {
      calls++;
      if (calls == 1) {
        return _jsonBody(
          {},
          status: 429,
          headers: {
            'retry-after': ['0'],
          },
        );
      }
      return _jsonBody(_addressJson(village: 'Vasili'));
    });
    final client = _scriptedClient(adapter, maxRetries: 1);

    final place = await client.reverse(latitude: 14.85, longitude: 79.55);

    expect(adapter.requests, hasLength(2));
    expect(place?.village, 'Vasili');
  });

  test('serializes throttled requests so spacing is enforced', () async {
    final timestamps = <DateTime>[];
    final adapter = _ScriptedAdapter((_) async {
      timestamps.add(DateTime.now());
      return _jsonBody(_addressJson(village: 'Vasili'));
    });
    final client = _scriptedClient(
      adapter,
      throttleInterval: const Duration(milliseconds: 50),
    );

    await Future.wait([
      client.reverse(latitude: 14.85, longitude: 79.55),
      client.reverse(latitude: 14.86, longitude: 79.56),
    ]);

    expect(adapter.requests, hasLength(2));
    final gap = timestamps[1].difference(timestamps[0]);
    expect(gap.inMilliseconds, greaterThanOrEqualTo(35));
  });
}
