// Widget tests for FarmLocationPicker behavior:
// - Initial-location prefill and save round-trip
// - Warning banners (missing address, GPS denied, resolution error, conflict)
// - Synchronized two-way updates (PIN -> map camera + coordinates, map move -> reverse geocode + PIN)
// - Forward/reverse geocode error handling, multi-PIN dialog, debounce, and race guards.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/core/location/geocoding_client.dart';
import 'package:mobile/core/location/location_service.dart';
import 'package:mobile/core/location/locations_client.dart';
import 'package:mobile/features/farm/presentation/widgets/farm_location_picker.dart';

// ============================================================
// TEST DOUBLES
// ============================================================

class FakeLocationsClient extends LocationsClient {
  FakeLocationsClient({
    this.villagesByPin = const {},
    this.adminMatches = const [],
    this.pinError,
    this.pinCompleters = const {},
  });

  final Map<String, List<PincodeVillage>> villagesByPin;
  final List<PincodeVillage> adminMatches;
  Object? pinError;
  Map<String, Completer<List<PincodeVillage>>> pinCompleters;
  int lookups = 0;
  int adminMatchCalls = 0;

  @override
  Future<List<PincodeVillage>> pincodeVillages(String pinCode) async {
    lookups++;

    if (pinError != null) {
      throw pinError!;
    }

    final completer = pinCompleters[pinCode];

    if (completer != null) {
      return completer.future;
    }

    return villagesByPin[pinCode] ?? const [];
  }

  @override
  Future<List<PincodeVillage>> adminMatch({
    String? state,
    String? district,
    String? mandal,
    String? village,
  }) async {
    adminMatchCalls++;
    return adminMatches;
  }
}

class FakeDeviceLocationService extends LocationService {
  FakeDeviceLocationService({this.access = CoreLocationAccess.unknown});

  CoreLocationAccess access;
  int appSettingsCalls = 0;
  int locationSettingsCalls = 0;

  @override
  Future<CoreLocationAccess> checkAccess() async => access;

  @override
  Future<bool> openAppSettings() async {
    appSettingsCalls++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsCalls++;
    return true;
  }
}

class FakeNominatimClient extends NominatimClient {
  FakeNominatimClient({
    this.searchResults = const {},
    this.reverseResults = const {},
    this.defaultReverse,
    this.defaultSearch,
  });

  final Map<String, List<GeocodedPlace>> searchResults;
  final Map<String, GeocodedPlace?> reverseResults;
  final GeocodedPlace? defaultReverse;
  final List<GeocodedPlace>? defaultSearch;

  int searchCalls = 0;
  int reverseCalls = 0;
  Completer<GeocodedPlace?>? slowReverseCompleter;

  @override
  Future<List<GeocodedPlace>> search(String query) async {
    searchCalls++;
    for (final entry in searchResults.entries) {
      if (query.toLowerCase().contains(entry.key.toLowerCase())) {
        return entry.value;
      }
    }
    return defaultSearch ?? const [];
  }

  @override
  Future<GeocodedPlace?> reverse({
    required double latitude,
    required double longitude,
  }) async {
    reverseCalls++;
    if (slowReverseCompleter != null) {
      return slowReverseCompleter!.future;
    }
    final key =
        '${latitude.toStringAsFixed(4)},${longitude.toStringAsFixed(4)}';
    if (reverseResults.containsKey(key)) {
      return reverseResults[key];
    }
    return defaultReverse;
  }
}

List<PincodeVillage> _lgdVillages(String pin) {
  return [
    PincodeVillage(
      pinCode: pin,
      state: 'Andhra Pradesh',
      district: 'Sri Potti Sriramulu Nellore',
      mandal: 'Atmakur',
      village: 'Vasili',
      source: 'lgd',
    ),
    PincodeVillage(
      pinCode: pin,
      state: 'Andhra Pradesh',
      district: 'Sri Potti Sriramulu Nellore',
      mandal: 'Atmakur',
      village: 'Pamuru',
      source: 'lgd',
    ),
  ];
}

GeocodedPlace _vasiliGeocoded({double lat = 14.5123, double lon = 79.8123}) {
  return GeocodedPlace(
    latitude: lat,
    longitude: lon,
    displayName: 'Vasili, Atmakur, Sri Potti Sriramulu Nellore, Andhra Pradesh',
    village: 'Vasili',
    mandal: 'Atmakur',
    district: 'Sri Potti Sriramulu Nellore',
    state: 'Andhra Pradesh',
    postcode: '524308',
  );
}

GeocodedPlace _kandukurGeocoded({double lat = 15.21542, double lon = 79.9039}) {
  return GeocodedPlace(
    latitude: lat,
    longitude: lon,
    displayName: 'Kandukur, Prakasam, Andhra Pradesh',
    village: 'Kandukur',
    mandal: 'Kandukur',
    district: 'SPSR Nellore',
    state: 'Andhra Pradesh',
    postcode: '523105',
  );
}

// ============================================================
// MAIN TESTS
// ============================================================

void main() {
  Future<void> pumpPicker(
    WidgetTester tester, {
    FarmLocationData? initial,
    Future<FarmLocationData?> Function()? gpsProvider,
    LocationsClient? locationsClient,
    NominatimClient? geocoder,
    LocationService? locationService,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: FarmLocationPicker(
          initialLocation: initial,
          gpsProvider: gpsProvider,
          locationsClient: locationsClient,
          geocoder: geocoder,
          locationService: locationService,
        ),
      ),
    );
  }

  Future<void> submitPin(WidgetTester tester, String pin) async {
    await tester.enterText(find.byKey(const Key('picker_pin_field')), pin);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
  }

  testWidgets(
    'prefilled initial location is shown and confirm button is enabled',
    (tester) async {
      const initial = FarmLocationData(
        latitude: 15.21542,
        longitude: 79.9039,
        state: 'Andhra Pradesh',
        district: 'SPSR Nellore',
        mandal: 'Kandukur',
        village: 'Kandukur',
      );

      await pumpPicker(tester, initial: initial);
      await tester.pumpAndSettle();

      expect(find.text('Andhra Pradesh'), findsOneWidget);
      expect(find.text('SPSR Nellore'), findsOneWidget);

      final confirmButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('picker_confirm_button')),
      );
      expect(confirmButton.onPressed, isNotNull);
    },
  );

  testWidgets(
    'full address round-trip via FarmLocationPicker.open returns picked data',
    (tester) async {
      FarmLocationData? poppedValue;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  poppedValue = await FarmLocationPicker.open(
                    context,
                    initialLocation: const FarmLocationData(
                      latitude: 15.21542,
                      longitude: 79.9039,
                      state: 'Andhra Pradesh',
                      district: 'SPSR Nellore',
                      mandal: 'Kandukur',
                      village: 'Kandukur',
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('picker_confirm_button')));
      await tester.pumpAndSettle();

      expect(poppedValue, isNotNull);
      expect(poppedValue!.latitude, closeTo(15.21542, 1e-9));
      expect(poppedValue!.longitude, closeTo(79.9039, 1e-9));
      expect(poppedValue!.state, 'Andhra Pradesh');
      expect(poppedValue!.district, 'SPSR Nellore');
      expect(poppedValue!.mandal, 'Kandukur');
      expect(poppedValue!.village, 'Kandukur');
    },
  );

  testWidgets('missing address parts show the edit warning and stay editable', (
    tester,
  ) async {
    const initial = FarmLocationData(
      latitude: 15.21542,
      longitude: 79.9039,
      state: 'Andhra Pradesh',
      district: 'SPSR Nellore',
    );

    await pumpPicker(tester, initial: initial);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Some address details could not be auto-detected'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('picker_mandal_field')),
      'Kandukur',
    );
    await tester.enterText(
      find.byKey(const Key('picker_village_field')),
      'Kandukur',
    );

    expect(find.widgetWithText(TextField, 'Kandukur'), findsNWidgets(2));
  });

  testWidgets('GPS denied shows permission banner without crashing and '
      'fields remain empty/editable', (tester) async {
    await pumpPicker(
      tester,
      gpsProvider: () async => null,
      locationService: FakeDeviceLocationService(
        access: CoreLocationAccess.denied,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    expect(
      find.textContaining('Location permission is needed'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('picker_state_field')),
      'Telangana',
    );
    expect(find.widgetWithText(TextField, 'Telangana'), findsOneWidget);
  });

  // ============================================================
  // PIN CODE -> MAP SYNCHRONIZATION (Requirement 1)
  // ============================================================

  testWidgets(
    'PIN -> Vasili: forward-geocoding moves coordinates and enables confirm',
    (tester) async {
      // Initial map coordinates: Dubagrunta (15.22720, 79.87479)
      const initial = FarmLocationData(
        latitude: 15.22720,
        longitude: 79.87479,
        state: 'Andhra Pradesh',
        district: 'SPSR Nellore',
        mandal: 'Dubagrunta',
        village: 'Dubagrunta',
      );

      final locationsClient = FakeLocationsClient(
        villagesByPin: {'524308': _lgdVillages('524308')},
      );

      // Vasili forward-geocode resolves to 14.5123, 79.8123
      final geocoder = FakeNominatimClient(
        searchResults: {
          'Vasili': [_vasiliGeocoded(lat: 14.5123, lon: 79.8123)],
        },
      );

      FarmLocationData? confirmedLocation;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                confirmedLocation = await FarmLocationPicker.open(
                  context,
                  initialLocation: initial,
                  locationsClient: locationsClient,
                  geocoder: geocoder,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Verify initial Dubagrunta coords are shown
      expect(find.textContaining('15.22720'), findsOneWidget);

      // Enter PIN 524308
      await submitPin(tester, '524308');

      // Multi-village selector appears as a searchable sheet.
      expect(
        find.byKey(const Key('picker_pin_villages_button')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('picker_pin_villages_button')));
      await tester.pumpAndSettle();

      expect(find.text('Vasili'), findsOneWidget);
      expect(find.text('Pamuru'), findsOneWidget);

      // Select Vasili
      await tester.tap(find.text('Vasili'));
      await tester.pumpAndSettle();

      // Step through the animation frames and async resolution
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // The map coordinates MUST have moved from 15.22720 to 14.5123
      expect(find.textContaining('14.51230'), findsOneWidget);
      expect(find.textContaining('15.22720'), findsNothing);

      // The address fields MUST reflect Vasili, Atmakur, Nellore
      expect(find.text('Vasili'), findsOneWidget);
      expect(find.text('Atmakur'), findsOneWidget);
      expect(find.text('Sri Potti Sriramulu Nellore'), findsOneWidget);
      expect(find.text('Andhra Pradesh'), findsOneWidget);

      // Confirm the selection and verify the returned location data
      await tester.tap(find.byKey(const Key('picker_confirm_button')));
      await tester.pumpAndSettle();

      expect(confirmedLocation, isNotNull);
      expect(confirmedLocation!.latitude, closeTo(14.5123, 1e-4));
      expect(confirmedLocation!.longitude, closeTo(79.8123, 1e-4));
      expect(confirmedLocation!.village, 'Vasili');
      expect(confirmedLocation!.mandal, 'Atmakur');
      expect(confirmedLocation!.district, 'Sri Potti Sriramulu Nellore');
      expect(confirmedLocation!.state, 'Andhra Pradesh');
      expect(confirmedLocation!.pinCode, '524308');
    },
  );

  testWidgets(
    'PIN -> single-village auto-applies, animates camera and updates coordinates',
    (tester) async {
      const initial = FarmLocationData(latitude: 15.0, longitude: 79.0);

      final locationsClient = FakeLocationsClient(
        villagesByPin: {
          '524308': [_lgdVillages('524308').first],
        },
      );

      final geocoder = FakeNominatimClient(
        searchResults: {
          'Vasili': [_vasiliGeocoded(lat: 14.5123, lon: 79.8123)],
        },
      );

      await pumpPicker(
        tester,
        initial: initial,
        locationsClient: locationsClient,
        geocoder: geocoder,
      );
      await tester.pumpAndSettle();

      await submitPin(tester, '524308');
      await tester.pumpAndSettle();

      // No selector needed — auto-selected and resolved
      expect(find.textContaining('14.51230'), findsOneWidget);
      expect(find.text('Vasili'), findsOneWidget);
      expect(find.text('Atmakur'), findsOneWidget);
    },
  );

  testWidgets('invalid PIN shows an inline error and no lookup happens', (
    tester,
  ) async {
    const initial = FarmLocationData(latitude: 14.45, longitude: 79.98);

    final client = FakeLocationsClient();

    await pumpPicker(tester, initial: initial, locationsClient: client);
    await tester.pumpAndSettle();

    await submitPin(tester, '12345');

    expect(
      find.textContaining('Enter a valid 6-digit PIN code'),
      findsOneWidget,
    );
    expect(client.lookups, 0);
  });

  testWidgets('unknown PIN shows a no-records message and stays editable', (
    tester,
  ) async {
    const initial = FarmLocationData(latitude: 14.45, longitude: 79.98);

    final client = FakeLocationsClient();

    await pumpPicker(tester, initial: initial, locationsClient: client);
    await tester.pumpAndSettle();

    await submitPin(tester, '999999');

    expect(
      find.textContaining('No records found for PIN 999999'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('picker_state_field')),
      'Telangana',
    );
    expect(find.widgetWithText(TextField, 'Telangana'), findsOneWidget);
  });

  // ============================================================
  // FORWARD GEOCODING FAILURE -> CONFLICT BANNER & CONFIRM DISABLED
  // ============================================================

  testWidgets(
    'failed forward-geocoding shows conflict banner, disables confirm and does not retain old coords silently',
    (tester) async {
      const initial = FarmLocationData(
        latitude: 15.22720,
        longitude: 79.87479,
        state: 'Andhra Pradesh',
        district: 'SPSR Nellore',
        mandal: 'Dubagrunta',
        village: 'Dubagrunta',
      );

      final locationsClient = FakeLocationsClient(
        villagesByPin: {'524308': _lgdVillages('524308')},
      );

      // Geocoder returns EMPTY search results for Vasili
      final geocoder = FakeNominatimClient(searchResults: {'Vasili': []});

      await pumpPicker(
        tester,
        initial: initial,
        locationsClient: locationsClient,
        geocoder: geocoder,
      );
      await tester.pumpAndSettle();

      await submitPin(tester, '524308');

      await tester.tap(find.byKey(const Key('picker_pin_villages_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vasili'));
      await tester.pumpAndSettle();

      // Conflict banner appears
      expect(
        find.textContaining('Could not auto-locate "Vasili" precisely'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      // Official LGD address fields are preserved
      expect(find.text('Vasili'), findsOneWidget);
      expect(find.text('Atmakur'), findsOneWidget);

      // Confirm button is DISABLED because coordinates could not be verified
      final confirmButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('picker_confirm_button')),
      );
      expect(confirmButton.onPressed, isNull);
    },
  );

  // ============================================================
  // MAP -> PIN SYNCHRONIZATION (Requirement 2 & Debounce)
  // ============================================================

  testWidgets(
    'manual map move triggers debounce, reverse-geocodes and updates address + PIN',
    (tester) async {
      final geocoder = FakeNominatimClient(defaultReverse: _kandukurGeocoded());

      final locationsClient = FakeLocationsClient(
        adminMatches: [
          const PincodeVillage(
            pinCode: '523105',
            state: 'Andhra Pradesh',
            district: 'SPSR Nellore',
            mandal: 'Kandukur',
            village: 'Kandukur',
            source: 'lgd',
          ),
        ],
      );

      await pumpPicker(
        tester,
        initial: const FarmLocationData(
          latitude: 14.45,
          longitude: 79.98,
          village: 'Old Village',
          pinCode: '524308',
        ),
        locationsClient: locationsClient,
        geocoder: geocoder,
      );
      await tester.pumpAndSettle();

      // Find the FlutterMap widget and dispatch MapEventMoveEnd
      final mapFinder = find.byType(FlutterMap);
      expect(mapFinder, findsOneWidget);
      final flutterMap = tester.widget<FlutterMap>(mapFinder);

      final camera = MapCamera(
        crs: const Epsg3857(),
        center: const LatLng(15.21542, 79.9039),
        zoom: 14,
        rotation: 0,
        nonRotatedSize: const Size(400, 600),
      );

      flutterMap.options.onMapEvent?.call(
        MapEventMoveEnd(source: MapEventSource.dragEnd, camera: camera),
      );

      // Selection enters resolvingAddress
      await tester.pump();
      expect(find.textContaining('Fetching address...'), findsOneWidget);

      // Advance 300ms (debounce is 600ms — reverse should NOT have fired yet)
      await tester.pump(const Duration(milliseconds: 300));
      expect(geocoder.reverseCalls, 0);

      // Advance remaining 350ms to cross 600ms debounce
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      // Reverse geocode fired
      expect(geocoder.reverseCalls, 1);
      expect(locationsClient.adminMatchCalls, 1);

      // Coordinates updated to 15.21542
      expect(find.textContaining('15.21542'), findsOneWidget);

      // Stale fields replaced by Kandukur and PIN 523105
      expect(find.text('Old Village'), findsNothing);
      expect(find.text('Kandukur'), findsNWidgets(2)); // mandal + village
      expect(find.text('523105'), findsOneWidget);
    },
  );

  // ============================================================
  // MULTI-PIN SELECTION DIALOG (Requirement 2 & 4)
  // ============================================================

  testWidgets(
    'reverse geocoding matching multiple LGD PINs opens selection dialog',
    (tester) async {
      final geocoder = FakeNominatimClient(defaultReverse: _vasiliGeocoded());

      final locationsClient = FakeLocationsClient(
        adminMatches: [
          const PincodeVillage(
            pinCode: '524308',
            village: 'Vasili',
            mandal: 'Atmakur',
            district: 'Nellore',
            state: 'AP',
            source: 'lgd',
          ),
          const PincodeVillage(
            pinCode: '524322',
            village: 'Vasili',
            mandal: 'Atmakur',
            district: 'Nellore',
            state: 'AP',
            source: 'lgd',
          ),
        ],
      );

      await pumpPicker(
        tester,
        initial: const FarmLocationData(latitude: 14.0, longitude: 79.0),
        locationsClient: locationsClient,
        geocoder: geocoder,
      );
      await tester.pumpAndSettle();

      final mapFinder = find.byType(FlutterMap);
      final flutterMap = tester.widget<FlutterMap>(mapFinder);

      flutterMap.options.onMapEvent?.call(
        MapEventMoveEnd(
          source: MapEventSource.dragEnd,
          camera: MapCamera(
            crs: const Epsg3857(),
            center: const LatLng(14.5123, 79.8123),
            zoom: 14,
            rotation: 0,
            nonRotatedSize: const Size(400, 600),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 700));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Multi-PIN dialog appears
      expect(find.text('Multiple PIN codes found'), findsOneWidget);
      expect(find.text('524308'), findsOneWidget);
      expect(find.text('524322'), findsOneWidget);

      // Pick 524322
      await tester.tap(find.text('524322'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Dialog closed and PIN 524322 populated
      expect(find.text('Multiple PIN codes found'), findsNothing);
      final pinField = tester.widget<TextField>(
        find.byKey(const Key('picker_pin_field')),
      );
      expect(pinField.controller?.text, '524322');
    },
  );

  // ============================================================
  // REVERSE GEOCODING FAILURE -> ERROR BANNER & RETRY
  // ============================================================

  testWidgets(
    'failed reverse geocoding shows error banner with retry and blocks confirm',
    (tester) async {
      final geocoder = FakeNominatimClient(
        defaultReverse: null, // Fails reverse
      );

      await pumpPicker(
        tester,
        initial: const FarmLocationData(latitude: 14.0, longitude: 79.0),
        geocoder: geocoder,
      );
      await tester.pumpAndSettle();

      final flutterMap = tester.widget<FlutterMap>(find.byType(FlutterMap));
      flutterMap.options.onMapEvent?.call(
        MapEventMoveEnd(
          source: MapEventSource.dragEnd,
          camera: MapCamera(
            crs: const Epsg3857(),
            center: const LatLng(14.5123, 79.8123),
            zoom: 14,
            rotation: 0,
            nonRotatedSize: const Size(400, 600),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();

      // Error banner shown
      expect(
        find.textContaining('Could not fetch the address for this spot'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);

      // Confirm button disabled
      final confirmButton = tester.widget<ElevatedButton>(
        find.byKey(const Key('picker_confirm_button')),
      );
      expect(confirmButton.onPressed, isNull);
    },
  );

  // ============================================================
  // RAPID MAP MOVEMENT -> RACE GUARD (Requirement 3)
  // ============================================================

  testWidgets(
    'rapid map movement ignores stale responses and applies only the latest location',
    (tester) async {
      final slowCompleter = Completer<GeocodedPlace?>();
      final geocoder = FakeNominatimClient(defaultReverse: _kandukurGeocoded());
      geocoder.slowReverseCompleter = slowCompleter;

      await pumpPicker(
        tester,
        initial: const FarmLocationData(latitude: 14.0, longitude: 79.0),
        geocoder: geocoder,
      );
      await tester.pumpAndSettle();

      final flutterMap = tester.widget<FlutterMap>(find.byType(FlutterMap));

      // Move 1
      flutterMap.options.onMapEvent?.call(
        MapEventMoveEnd(
          source: MapEventSource.dragEnd,
          camera: MapCamera(
            crs: const Epsg3857(),
            center: const LatLng(14.1, 79.1),
            zoom: 14,
            rotation: 0,
            nonRotatedSize: const Size(400, 600),
          ),
        ),
      );

      // Debounce triggers Move 1
      await tester.pump(const Duration(milliseconds: 650));
      expect(geocoder.reverseCalls, 1);

      // Move 2 happens before Move 1 completes
      geocoder.slowReverseCompleter = null; // Move 2 will resolve immediately
      flutterMap.options.onMapEvent?.call(
        MapEventMoveEnd(
          source: MapEventSource.dragEnd,
          camera: MapCamera(
            crs: const Epsg3857(),
            center: const LatLng(15.21542, 79.9039),
            zoom: 14,
            rotation: 0,
            nonRotatedSize: const Size(400, 600),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 650));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Now Move 1 finishes late with a stale place
      slowCompleter.complete(_vasiliGeocoded(lat: 14.1, lon: 79.1));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The active coordinates MUST be Move 2 (15.21542), NOT the stale Move 1
      expect(find.textContaining('15.21542'), findsOneWidget);
      expect(find.textContaining('14.10000'), findsNothing);
    },
  );

  // ============================================================
  // PIN LOOKUP FAILURE / STALE RESPONSES
  // ============================================================

  const initial = FarmLocationData(
    latitude: 15.21542,
    longitude: 79.9039,
    state: 'Andhra Pradesh',
    district: 'SPSR Nellore',
    mandal: 'Kandukur',
    village: 'Kandukur',
  );

  testWidgets('PIN lookup network failure shows a friendly message', (
    tester,
  ) async {
    final locations = FakeLocationsClient(pinError: Exception('offline'));

    await pumpPicker(tester, initial: initial, locationsClient: locations);
    await tester.pumpAndSettle();

    await submitPin(tester, '524308');
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not look up PIN'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
  });

  testWidgets('stale PIN lookup cannot overwrite the newer PIN', (
    tester,
  ) async {
    final first = Completer<List<PincodeVillage>>();
    final second = Completer<List<PincodeVillage>>();

    final locations = FakeLocationsClient(
      pinCompleters: {'111111': first, '222222': second},
    );

    await pumpPicker(tester, initial: initial, locationsClient: locations);
    await tester.pumpAndSettle();

    await submitPin(tester, '111111');
    await submitPin(tester, '222222');

    second.complete([
      PincodeVillage(
        pinCode: '222222',
        state: 'Andhra Pradesh',
        district: 'Nellore',
        mandal: 'Kavali',
        village: 'Newer Village',
        source: 'lgd',
      ),
      PincodeVillage(
        pinCode: '222222',
        state: 'Andhra Pradesh',
        district: 'Nellore',
        mandal: 'Kavali',
        village: 'Newer Village Two',
        source: 'lgd',
      ),
    ]);

    await tester.pump();
    await tester.pump();

    await tester.tap(find.byKey(const Key('picker_pin_villages_button')));
    await tester.pumpAndSettle();

    expect(find.text('Newer Village'), findsOneWidget);

    first.complete([
      PincodeVillage(
        pinCode: '111111',
        state: 'Andhra Pradesh',
        district: 'Nellore',
        mandal: 'Kavali',
        village: 'Stale Village',
        source: 'lgd',
      ),
      PincodeVillage(
        pinCode: '111111',
        state: 'Andhra Pradesh',
        district: 'Nellore',
        mandal: 'Kavali',
        village: 'Stale Village Two',
        source: 'lgd',
      ),
    ]);

    await tester.pumpAndSettle();

    expect(find.text('Stale Village'), findsNothing);
    expect(find.text('Newer Village'), findsOneWidget);
  });

  // ============================================================
  // GPS ACCESS STATES
  // ============================================================

  testWidgets('permanent GPS denial offers settings instead of retry', (
    tester,
  ) async {
    final device = FakeDeviceLocationService(
      access: CoreLocationAccess.deniedForever,
    );

    await pumpPicker(
      tester,
      initial: initial,
      gpsProvider: () async => null,
      locationService: device,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('picker_gps_button')));
    await tester.pumpAndSettle();

    expect(find.text('Open settings'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    await tester.tap(find.text('Open settings'));
    await tester.pump();

    expect(device.appSettingsCalls, 1);
  });

  testWidgets('disabled location services offer the location settings', (
    tester,
  ) async {
    final device = FakeDeviceLocationService(
      access: CoreLocationAccess.serviceDisabled,
    );

    await pumpPicker(
      tester,
      initial: initial,
      gpsProvider: () async => throw Exception('GPS disabled'),
      locationService: device,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('picker_gps_button')));
    await tester.pumpAndSettle();

    expect(find.text('Turn on location'), findsOneWidget);

    await tester.tap(find.text('Turn on location'));
    await tester.pump();

    expect(device.locationSettingsCalls, 1);
  });

  testWidgets('GPS timeout clears the locating overlay and offers retry', (
    tester,
  ) async {
    await pumpPicker(
      tester,
      initial: initial,
      gpsProvider: () async => throw TimeoutException('gps timeout'),
      locationService: FakeDeviceLocationService(
        access: CoreLocationAccess.granted,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('picker_gps_button')));
    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
