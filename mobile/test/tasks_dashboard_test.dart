import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/farmmate_theme.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/tasks/data/models/task_models.dart';
import 'package:mobile/features/tasks/presentation/screens/tasks_dashboard_screen.dart';
import 'package:mobile/features/tasks/providers/task_provider.dart';
import 'package:provider/provider.dart';

import 'fake_task_services.dart';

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

Widget _wrap({
  required TaskProvider taskProvider,
  required AuthProvider authProvider,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TaskProvider>.value(value: taskProvider),
      ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
    ],
    child: MaterialApp(
      theme: FarmMateTheme.light,
      home: const Scaffold(body: TasksDashboardScreen()),
    ),
  );
}

void main() {
  testWidgets('shows counts and farm progress cards', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final taskProvider = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(taskProvider.dispose);

    final authProvider = _FakeAuthProvider(
      UserModel(
        id: 'user-1',
        fullName: 'Ravi Kumar',
        mobile: '9999999999',
        email: 'ravi@example.com',
        isActive: true,
      ),
    );
    addTearDown(authProvider.dispose);

    await tester.pumpWidget(
      _wrap(taskProvider: taskProvider, authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tasks'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
    expect(find.text('Overdue'), findsWidgets);
    expect(find.text('Completed'), findsWidgets);
    expect(find.text('My Farms'), findsOneWidget);
    expect(find.text('North Field'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('empty farm list has an honest empty state', (tester) async {
    final taskProvider = TaskProvider(
      repository: FakeTaskRepository()
        ..overview = const TasksOverviewModel(
          farms: [],
          totals: ActivityProgressModel(),
        ),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(taskProvider.dispose);

    final authProvider = _FakeAuthProvider(
      UserModel(
        id: 'user-1',
        fullName: 'Ravi',
        mobile: '9',
        email: 'a@b.c',
        isActive: true,
      ),
    );
    addTearDown(authProvider.dispose);

    await tester.pumpWidget(
      _wrap(taskProvider: taskProvider, authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('No farms yet'), findsOneWidget);
  });

  testWidgets('dashboard never lists individual activities', (tester) async {
    final taskProvider = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(taskProvider.dispose);

    final authProvider = _FakeAuthProvider(
      UserModel(
        id: 'user-1',
        fullName: 'Ravi',
        mobile: '9',
        email: 'a@b.c',
        isActive: true,
      ),
    );
    addTearDown(authProvider.dispose);

    await tester.pumpWidget(
      _wrap(taskProvider: taskProvider, authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    expect(find.text('Irrigate field'), findsNothing);
  });

  testWidgets('tapping a farm opens its timeline', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    final taskProvider = TaskProvider(
      repository: FakeTaskRepository(),
      offlineStore: FakeTaskOfflineStore(),
    );
    addTearDown(taskProvider.dispose);

    final authProvider = _FakeAuthProvider(
      UserModel(
        id: 'user-1',
        fullName: 'Ravi',
        mobile: '9',
        email: 'a@b.c',
        isActive: true,
      ),
    );
    addTearDown(authProvider.dispose);

    await tester.pumpWidget(
      _wrap(taskProvider: taskProvider, authProvider: authProvider),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farm_progress_farm-1')));
    await tester.pumpAndSettle();

    expect(find.text('Timeline'), findsOneWidget);
    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('Irrigate field'), findsOneWidget);
  });
}
