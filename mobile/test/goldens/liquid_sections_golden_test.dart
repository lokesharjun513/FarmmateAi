import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_ask_ai_card.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_crop_overview.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_farms_section.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_header.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_quick_actions.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_tasks_section.dart';
import 'package:mobile/features/dashboard/presentation/liquid/liquid_view_models.dart';

Widget _host(
  Widget child, {
  ThemeData? theme,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    theme: theme ?? FarmMateTheme.light,
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ),
  );
}

Widget _headerBlock() {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LiquidHeader(
        farmerName: 'Ravi Kumar',
        initials: 'RK',
        unreadCount: 3,
        onProfile: _noop,
        onNotifications: _noop,
      ),
      SizedBox(height: 18),
      LiquidGreeting(
        name: 'Ravi Kumar',
        // Fixed clock: the greeting is time-of-day dependent.
        clock: () => DateTime(2026, 1, 1, 9),
      ),
    ],
  );
}

void _noop() {}

const _farms = [
  FarmCardView(
    id: 'farm-1',
    name: 'North Field',
    location: 'Ramapuram, Nellore',
    isPrimary: true,
    landLabel: '2.5 Acres',
    cropCount: 2,
    taskCount: 7,
    progressPercentage: 62,
  ),
  FarmCardView(
    id: 'farm-2',
    name: 'River Plot',
    location: 'Kavali, Nellore',
    isPrimary: false,
    landLabel: '1.2 Hectares',
    cropCount: 1,
    taskCount: 3,
    progressPercentage: 25,
  ),
];

const _crops = [
  CropCardView(
    id: 'crop-1',
    name: 'Paddy',
    stage: 'Tillering',
    daysSinceSowing: 42,
    seasonLabel: 'Kharif 2026',
    progressPercentage: 55,
  ),
  CropCardView(
    id: 'crop-2',
    name: 'Groundnut',
    stage: 'Flowering',
    daysSinceSowing: 28,
    seasonLabel: 'Kharif 2026',
    progressPercentage: 30,
  ),
];

const _tasks = [
  TaskTileView(
    id: 'a-1',
    title: 'Irrigate the paddy field',
    farmName: 'North Field',
    status: 'PENDING',
    cropName: 'Paddy',
  ),
  TaskTileView(
    id: 'a-2',
    title: 'Inspect leaf health',
    farmName: 'River Plot',
    status: 'COMPLETED',
    cropName: 'Groundnut',
  ),
];

void main() {
  final size = const Size(390, 844);

  Future<void> setUpView(WidgetTester tester) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });
  }

  testWidgets('liquid header and greeting - light', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(_host(_headerBlock()));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(Column).first,
      matchesGoldenFile('goldens/liquid_header_light.png'),
    );
  });

  testWidgets('liquid header and greeting - dark', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(_host(_headerBlock(), theme: FarmMateTheme.dark));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(Column).first,
      matchesGoldenFile('goldens/liquid_header_dark.png'),
    );
  });

  testWidgets('liquid quick actions - light', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidQuickActions(
          onAddCrop: _noop,
          onAddFarm: _noop,
          onTasks: _noop,
          onAskAi: _noop,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidQuickActions),
      matchesGoldenFile('goldens/liquid_quick_actions_light.png'),
    );
  });

  testWidgets('liquid farms - light', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidFarmsSection(
          farms: _farms,
          landSummary: '2.5 Acres + 1.2 Hectares',
          onViewAll: _noop,
          onAddFarm: _noop,
          onFarmTap: (_) {},
          onEditFarm: (_) {},
          onDeleteFarm: (_) {},
          onSetPrimary: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidFarmsSection),
      matchesGoldenFile('goldens/liquid_farms_light.png'),
    );
  });

  testWidgets('liquid farms - dark', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidFarmsSection(
          farms: _farms,
          landSummary: '2.5 Acres + 1.2 Hectares',
          onViewAll: _noop,
          onAddFarm: _noop,
          onFarmTap: (_) {},
          onEditFarm: (_) {},
          onDeleteFarm: (_) {},
          onSetPrimary: (_) {},
        ),
        theme: FarmMateTheme.dark,
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidFarmsSection),
      matchesGoldenFile('goldens/liquid_farms_dark.png'),
    );
  });

  testWidgets('liquid farms - Telugu', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidFarmsSection(
          farms: _farms,
          landSummary: '2.5 Acres + 1.2 Hectares',
          onViewAll: _noop,
          onAddFarm: _noop,
          onFarmTap: (_) {},
          onEditFarm: (_) {},
          onDeleteFarm: (_) {},
          onSetPrimary: (_) {},
        ),
        locale: const Locale('te'),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidFarmsSection),
      matchesGoldenFile('goldens/liquid_farms_telugu.png'),
    );
  });

  testWidgets('liquid farms - Hindi', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidFarmsSection(
          farms: _farms,
          landSummary: '2.5 Acres + 1.2 Hectares',
          onViewAll: _noop,
          onAddFarm: _noop,
          onFarmTap: (_) {},
          onEditFarm: (_) {},
          onDeleteFarm: (_) {},
          onSetPrimary: (_) {},
        ),
        locale: const Locale('hi'),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidFarmsSection),
      matchesGoldenFile('goldens/liquid_farms_hindi.png'),
    );
  });

  testWidgets('crop overview empty state', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidCropOverview(
          crops: const [],
          onAddCrop: _noop,
          onViewAdvice: _noop,
          onCropTap: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidCropOverview),
      matchesGoldenFile('goldens/liquid_crops_empty.png'),
    );
  });

  testWidgets('crop overview populated', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidCropOverview(
          crops: _crops,
          onAddCrop: _noop,
          onViewAdvice: _noop,
          onCropTap: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidCropOverview),
      matchesGoldenFile('goldens/liquid_crops_populated.png'),
    );
  });

  testWidgets('tasks section', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidTasksSection(
          tasks: _tasks,
          todayCount: 4,
          completedCount: 2,
          onViewAll: _noop,
          onTaskTap: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidTasksSection),
      matchesGoldenFile('goldens/liquid_tasks_section.png'),
    );
  });

  testWidgets('tasks section empty', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(
      _host(
        LiquidTasksSection(
          tasks: const [],
          todayCount: 0,
          completedCount: 0,
          onViewAll: _noop,
          onTaskTap: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidTasksSection),
      matchesGoldenFile('goldens/liquid_tasks_empty.png'),
    );
  });

  testWidgets('ask AI card', (tester) async {
    await setUpView(tester);
    await tester.pumpWidget(_host(LiquidAskAiCard(onTap: _noop)));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LiquidAskAiCard),
      matchesGoldenFile('goldens/liquid_ask_ai_card.png'),
    );
  });
}
