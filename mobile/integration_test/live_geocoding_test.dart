// LIVE network tests for the real Nominatim geocoding client.
//
// These are NOT mocked: they hit the public Nominatim (OpenStreetMap)
// endpoint and require outbound network access. They verify the actual
// production client code path (URLs, headers, throttling, response
// mapping) against the real provider.
//
// Run explicitly:  flutter test test/live_geocoding_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/core/location/geocoding_client.dart';

void main() {
  // A real reverse-geocode of a known Indian rural point (near
  // Kandukur, SPSR Nellore district, Andhra Pradesh).
  test('live reverse geocode returns Indian admin parts for a known point',
      () async {
    final client = NominatimClient();
    final place = await client.reverse(latitude: 15.21542, longitude: 79.9039);

    expect(place, isNotNull,
        reason: 'Nominatim should resolve a point in Andhra Pradesh');
    expect(place!.displayName.trim(), isNotEmpty);

    // The admin mapping contract: at least the state must be present
    // for a well-covered Indian area; district is commonly present.
    expect(place.state, isNotNull, reason: 'state must be resolved');
    expect(place.state!.trim(), isNotEmpty);

    // Never invent values: every returned part must be non-empty.
    for (final part in [place.district, place.mandal, place.village]) {
      if (part != null) {
        expect(part.trim(), isNotEmpty);
      }
    }
  });

  test('live forward search returns Indian places with coordinates', () async {
    final client = NominatimClient();
    final results = await client.search('Nellore');

    expect(results, isNotEmpty, reason: 'search must find Nellore');
    expect(results.length, lessThanOrEqualTo(6));

    final first = results.first;
    expect(first.latitude, isNonZero);
    expect(first.longitude, isNonZero);
    expect(first.displayName.trim(), isNotEmpty);
  });

  test('live search is restricted to India (countrycodes=in)', () async {
    final client = NominatimClient();
    final results = await client.search('Chennai');

    expect(results, isNotEmpty);
    for (final place in results) {
      // Nominatim display_name for Indian results includes "India".
      expect(place.displayName, contains('India'),
          reason: 'countrycodes=in restricts results to India');
    }
  });

  test('cache returns the same object for repeated identical calls',
      () async {
    final client = NominatimClient();
    final a = await client.reverse(latitude: 15.21542, longitude: 79.9039);
    final b = await client.reverse(latitude: 15.21542, longitude: 79.9039);

    expect(identical(a, b), isTrue,
        reason: 'second reverse call must hit the in-memory cache');
  });
}
