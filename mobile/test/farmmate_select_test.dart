import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/shared/widgets/selection/farmmate_select.dart';

Widget _host(Widget child, {double textScale = 1}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    builder: (context, appChild) {
      return MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: appChild!,
      );
    },
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

const _fruits = [
  FarmMateSelectOption(value: 'mango', label: 'Mango'),
  FarmMateSelectOption(value: 'banana', label: 'Banana'),
  FarmMateSelectOption(value: 'guava', label: 'Guava', enabled: false),
];

void main() {
  testWidgets('compact select shows options and reports the selection', (
    tester,
  ) async {
    String? selected;

    await tester.pumpWidget(
      _host(
        FarmMateSelectField<String>(
          value: 'mango',
          label: 'Fruit',
          options: _fruits,
          onChanged: (value) => selected = value,
        ),
      ),
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();

    expect(find.text('Banana'), findsOneWidget);

    await tester.tap(find.text('Banana'));
    await tester.pumpAndSettle();

    expect(selected, 'banana');
  });

  testWidgets('compact select renders the selected check in the menu', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        FarmMateSelectField<String>(
          value: 'mango',
          label: 'Fruit',
          options: _fruits,
          onChanged: (_) {},
        ),
      ),
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('disabled compact select cannot be opened', (tester) async {
    await tester.pumpWidget(
      _host(
        FarmMateSelectField<String>(
          value: 'mango',
          label: 'Fruit',
          enabled: false,
          options: _fruits,
          onChanged: (_) {},
        ),
      ),
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();

    expect(find.text('Banana'), findsNothing);
  });

  testWidgets('compact select keeps long labels inside narrow layouts', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 800)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _host(
        FarmMateSelectField<String>(
          value: 'very-long',
          label: 'A very long agricultural selection label',
          options: const [
            FarmMateSelectOption(
              value: 'very-long',
              label:
                  'A very long selected option label that must not overflow the field',
            ),
          ],
          onChanged: (_) {},
        ),
        textScale: 1.5,
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('searchable sheet filters locally and returns the selection', (
    tester,
  ) async {
    String? chosen;

    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              chosen = await showFarmMateSearchableSheet<String>(
                context,
                title: 'Select fruit',
                options: _fruits,
                selected: 'mango',
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Select fruit'), findsOneWidget);
    expect(find.text('Mango'), findsOneWidget);
    expect(find.text('Banana'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('farmmate_sheet_search')),
      'ban',
    );
    await tester.pumpAndSettle();

    expect(find.text('Banana'), findsOneWidget);
    expect(find.text('Mango'), findsNothing);

    await tester.tap(find.text('Banana'));
    await tester.pumpAndSettle();

    expect(chosen, 'banana');
  });

  testWidgets('searchable sheet shows the empty search state', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              showFarmMateSearchableSheet<String>(
                context,
                title: 'Select fruit',
                options: _fruits,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('farmmate_sheet_search')),
      'zzz',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('No results for'), findsOneWidget);
  });

  testWidgets('searchable sheet renders loading and retryable error states', (
    tester,
  ) async {
    var retried = false;

    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              showFarmMateSearchableSheet<String>(
                context,
                title: 'Select fruit',
                options: const [],
                errorMessage: 'Could not load options.',
                onRetry: () => retried = true,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Could not load options.'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();

    expect(retried, isTrue);
  });

  testWidgets('searchable sheet survives narrow width and large text', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              showFarmMateSearchableSheet<String>(
                context,
                title: 'Select a village from the LGD records',
                searchHint: 'Search village, mandal or district',
                options: const [
                  FarmMateSelectOption(
                    value: 'a',
                    label: 'A very long village name that needs wrapping',
                    description:
                        'A very long mandal name, a very long district name',
                  ),
                  FarmMateSelectOption(value: 'b', label: 'Short'),
                ],
              );
            },
            child: const Text('open'),
          ),
        ),
        textScale: 1.5,
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('very long village'), findsOneWidget);
  });
}
