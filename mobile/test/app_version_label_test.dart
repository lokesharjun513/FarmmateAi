import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/shared/widgets/app_version_label.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('shows the installed package version and build number', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'FarmMate AI',
      packageName: 'com.example.mobile',
      version: '1.0.1',
      buildNumber: '2',
      buildSignature: '',
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppVersionLabel())),
    );
    await tester.pumpAndSettle();

    expect(find.text('1.0.1 (2)'), findsOneWidget);
  });

  testWidgets('about row formats the actual build through the builder', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'FarmMate AI',
      packageName: 'com.example.mobile',
      version: '9.9.9',
      buildNumber: '42',
      buildSignature: '',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppVersionLabel(
            builder: (context, value) => Text('Version $value'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Version 9.9.9 (42)'), findsOneWidget);
  });
}
