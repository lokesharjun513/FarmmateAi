import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/localization/app_localizations.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/notifications/data/models/notification_model.dart';
import 'package:mobile/features/notifications/data/notification_repository.dart';
import 'package:mobile/features/notifications/presentation/screens/notification_centre_screen.dart';
import 'package:mobile/features/notifications/providers/notification_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/tasks/presentation/screens/activity_details_screen.dart';
import 'package:mobile/features/tasks/presentation/screens/tasks_dashboard_screen.dart';
import 'package:mobile/features/tasks/presentation/widgets/farm_progress_card.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:mobile/shared/widgets/ios/ios_layout.dart';
import 'package:provider/provider.dart';

import '../fake_task_services.dart';

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

class _FakeAuthProvider extends AuthProvider {
  _FakeAuthProvider(this._fakeUser)
    : super(
        onboardingProvider: OnboardingProvider(
          repository: _FakeOnboardingRepository(),
        ),
      );

  final UserModel? _fakeUser;

  @override
  UserModel? get user => _fakeUser;
}

class _FakeNotificationRepository extends NotificationRepository {
  @override
  Future<List<AppNotification>> list({bool unreadOnly = false}) async => [
    AppNotification(
      id: 'n-1',
      title: 'Irrigation due today',
      message: 'Your rice field irrigation is due.',
      type: AppNotificationType.system,
      priority: 'HIGH',
      isRead: false,
      createdAt: DateTime(2026, 12, 20, 6),
    ),
    AppNotification(
      id: 'n-2',
      title: 'Rain expected',
      message: 'Light rain is expected this evening.',
      type: AppNotificationType.weather,
      priority: 'MEDIUM',
      isRead: true,
      createdAt: DateTime(2026, 12, 19, 18),
    ),
  ];

  @override
  Future<int> unreadCount() async => 1;
}

void _setViewport(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

Widget _screenApp(Widget screen, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? FarmMateTheme.light,
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: screen,
  );
}

Widget _app(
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
      body: Center(child: SizedBox(width: 360, child: child)),
    ),
  );
}

void main() {
  testWidgets('farm progress card - light 50%', (tester) async {
    await tester.pumpWidget(_app(FarmProgressCard(farm: farmFixture())));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(FarmProgressCard),
      matchesGoldenFile('goldens/farm_progress_light_50.png'),
    );
  });

  testWidgets('farm progress card - dark 50%', (tester) async {
    await tester.pumpWidget(
      _app(FarmProgressCard(farm: farmFixture()), theme: FarmMateTheme.dark),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(FarmProgressCard),
      matchesGoldenFile('goldens/farm_progress_dark_50.png'),
    );
  });

  testWidgets('farm progress card - light 100%', (tester) async {
    final farm = farmFixture(
      progress: progressFixture(
        total: 2,
        completed: 2,
        pending: 0,
        overdue: 0,
        today: 0,
        percentage: 100,
        label: '100%',
      ),
    );

    await tester.pumpWidget(_app(FarmProgressCard(farm: farm)));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(FarmProgressCard),
      matchesGoldenFile('goldens/farm_progress_light_100.png'),
    );
  });

  testWidgets('farm progress card - no activities', (tester) async {
    final farm = farmFixture(
      progress: progressFixture(
        total: 0,
        completed: 0,
        pending: 0,
        overdue: 0,
        today: 0,
        percentage: null,
        label: 'No activities planned',
      ),
      crops: const [],
    );

    await tester.pumpWidget(_app(FarmProgressCard(farm: farm)));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(FarmProgressCard),
      matchesGoldenFile('goldens/farm_progress_no_activities.png'),
    );
  });

  testWidgets('farm progress card - Telugu layout', (tester) async {
    await tester.pumpWidget(
      _app(FarmProgressCard(farm: farmFixture()), locale: const Locale('te')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FarmProgressCard), findsOneWidget);
    expect(find.textContaining('4లో 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('farm progress card - Hindi layout', (tester) async {
    await tester.pumpWidget(
      _app(FarmProgressCard(farm: farmFixture()), locale: const Locale('hi')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FarmProgressCard), findsOneWidget);
    expect(find.textContaining('4 में से 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('grouped settings section - light', (tester) async {
    final content = ListView(
      padding: const EdgeInsets.all(20),
      children: [
        IOSGroupedSection(
          title: 'Preferences',
          footer: 'Changes are saved to your account.',
          children: [
            IOSSettingsRow(
              title: 'Language',
              subtitle: 'English · తెలుగు · हिन्दी',
              icon: Icons.translate_rounded,
              onTap: () {},
            ),
            IOSSwitchRow(
              title: 'Morning briefing',
              subtitle: 'A short plan for the day',
              value: true,
              onChanged: (_) {},
            ),
            IOSSettingsRow(
              title: 'Appearance',
              icon: Icons.brightness_6_outlined,
              trailing: const Text('System'),
              showChevron: false,
              onTap: () {},
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(_app(content));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(IOSGroupedSection),
      matchesGoldenFile('goldens/grouped_section_light.png'),
    );
  });

  testWidgets('grouped settings section - dark', (tester) async {
    final content = ListView(
      padding: const EdgeInsets.all(20),
      children: [
        IOSGroupedSection(
          title: 'Preferences',
          children: [
            IOSSettingsRow(
              title: 'Language',
              subtitle: 'English · తెలుగు · हिन्दी',
              icon: Icons.translate_rounded,
              onTap: () {},
            ),
            IOSSwitchRow(
              title: 'Morning briefing',
              value: true,
              onChanged: (_) {},
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(_app(content, theme: FarmMateTheme.dark));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(IOSGroupedSection),
      matchesGoldenFile('goldens/grouped_section_dark.png'),
    );
  });

  // ==========================================================
  // FULL-SCREEN RENDERINGS
  // ==========================================================

  Future<void> pumpLogin(WidgetTester tester, {required bool dark}) async {
    _setViewport(tester);

    final auth = _FakeAuthProvider(null);
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: _screenApp(
          const LoginScreen(),
          theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpTasks(WidgetTester tester, {required bool dark}) async {
    _setViewport(tester);

    final tasks = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(tasks.dispose);

    final auth = _FakeAuthProvider(
      UserModel(
        id: 'user-1',
        fullName: 'Ravi Kumar',
        mobile: '9999999999',
        email: 'ravi@example.com',
        isActive: true,
      ),
    );
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<TaskProvider>.value(value: tasks),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: _screenApp(
          const TasksDashboardScreen(),
          theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpNotifications(
    WidgetTester tester, {
    required bool dark,
  }) async {
    _setViewport(tester);

    final notifications = NotificationProvider(
      repository: _FakeNotificationRepository(),
    );
    addTearDown(notifications.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<NotificationProvider>.value(
        value: notifications,
        child: _screenApp(
          NotificationCentreScreen(
            now: () => DateTime(2026, 12, 20, 7, 14),
          ),
          theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpActivityDetails(
    WidgetTester tester, {
    required bool dark,
  }) async {
    _setViewport(tester);

    final tasks = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(tasks.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<TaskProvider>.value(
        value: tasks,
        child: _screenApp(
          ActivityDetailsScreen(activity: activityFixture()),
          theme: dark ? FarmMateTheme.dark : FarmMateTheme.light,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('login - light', (tester) async {
    await pumpLogin(tester, dark: false);
    await expectLater(
      find.byType(LoginScreen),
      matchesGoldenFile('goldens/login_light.png'),
    );
  });

  testWidgets('login - dark', (tester) async {
    await pumpLogin(tester, dark: true);
    await expectLater(
      find.byType(LoginScreen),
      matchesGoldenFile('goldens/login_dark.png'),
    );
  });

  testWidgets('tasks dashboard - light', (tester) async {
    await pumpTasks(tester, dark: false);
    await expectLater(
      find.byType(TasksDashboardScreen),
      matchesGoldenFile('goldens/tasks_dashboard_light.png'),
    );
  });

  testWidgets('tasks dashboard - dark', (tester) async {
    await pumpTasks(tester, dark: true);
    await expectLater(
      find.byType(TasksDashboardScreen),
      matchesGoldenFile('goldens/tasks_dashboard_dark.png'),
    );
  });

  testWidgets('notification centre - light', (tester) async {
    await pumpNotifications(tester, dark: false);
    await expectLater(
      find.byType(NotificationCentreScreen),
      matchesGoldenFile('goldens/notifications_light.png'),
    );
  });

  testWidgets('notification centre - dark', (tester) async {
    await pumpNotifications(tester, dark: true);
    await expectLater(
      find.byType(NotificationCentreScreen),
      matchesGoldenFile('goldens/notifications_dark.png'),
    );
  });

  testWidgets('activity details - light', (tester) async {
    await pumpActivityDetails(tester, dark: false);
    await expectLater(
      find.byType(ActivityDetailsScreen),
      matchesGoldenFile('goldens/activity_details_light.png'),
    );
  });

  testWidgets('activity details - dark', (tester) async {
    await pumpActivityDetails(tester, dark: true);
    await expectLater(
      find.byType(ActivityDetailsScreen),
      matchesGoldenFile('goldens/activity_details_dark.png'),
    );
  });
}
