// Widget tests for FarmLocationPicker behavior: initial-location prefill,
// save round-trip via FarmLocationPicker.open, missing address warning,
// and graceful degradation when GPS is denied.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile/core/location/location_service.dart';
import 'package:mobile/features/farm/presentation/widgets/farm_location_picker.dart';

void main() {
  Future<void> pumpPicker(
    WidgetTester tester, {
    FarmLocationData? initial,
    Future<FarmLocationData?> Function()? gpsProvider,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: FarmLocationPicker(
          initialLocation: initial,
          gpsProvider: gpsProvider,
        ),
      ),
    );
  }

  testWidgets('prefilled initial location is shown and confirm button is enabled',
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

    // Fields are prefilled from initial location.
    expect(find.text('Andhra Pradesh'), findsOneWidget);
    expect(find.text('SPSR Nellore'), findsOneWidget);

    // Confirm button is present and enabled.
    final confirmButton = tester.widget<ElevatedButton>(
      find.byKey(const Key('picker_confirm_button')),
    );
    expect(confirmButton.onPressed, isNotNull);
  });

  testWidgets('full address round-trip via FarmLocationPicker.open returns picked data',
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
  });

  testWidgets('missing address parts show the edit warning and stay editable',
      (tester) async {
    const initial = FarmLocationData(
      latitude: 15.21542,
      longitude: 79.9039,
      state: 'Andhra Pradesh',
      district: 'SPSR Nellore',
    );

    await pumpPicker(tester, initial: initial);
    await tester.pumpAndSettle();

    // Warning banner for missing parts is visible.
    expect(
      find.textContaining('Some address details could not be auto-detected'),
      findsOneWidget,
    );

    // Missing fields remain manually editable.
    await tester.enterText(
      find.byKey(const Key('picker_mandal_field')),
      'Kandukur',
    );
    await tester.enterText(
      find.byKey(const Key('picker_village_field')),
      'Kandukur',
    );

    expect(
      find.widgetWithText(TextField, 'Kandukur'),
      findsNWidgets(2),
    );
  });

  testWidgets('GPS denied shows permission banner without crashing and '
      'fields remain empty/editable', (tester) async {
    await pumpPicker(
      tester,
      gpsProvider: () async => null,
    );
    await tester.pumpAndSettle();

    // No exception thrown.
    expect(tester.takeException(), isNull);

    // Permission banner is shown.
    expect(
      find.textContaining('Location permission is needed'),
      findsOneWidget,
    );

    // Address fields are empty but editable.
    await tester.enterText(
      find.byKey(const Key('picker_state_field')),
      'Telangana',
    );
    expect(find.widgetWithText(TextField, 'Telangana'), findsOneWidget);
  });
}
