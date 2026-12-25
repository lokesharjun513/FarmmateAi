import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/app/theme/farm_motion.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/farmer/data/farmer_repository.dart';
import 'package:mobile/features/farmer/data/models/farmer_profile_model.dart';
import 'package:mobile/features/onboarding/screens/post_login_onboarding_screen.dart';
import 'package:mobile/features/weather/location_service.dart';
import 'package:provider/provider.dart';

// ============================================================
// FAKES
// ============================================================

class FakeOnboardingAuthProvider extends ChangeNotifier
    implements AuthProvider {
  bool profileCreated = false;
  int markCalls = 0;

  @override
  AuthStatus get status => AuthStatus.authenticated;

  @override
  Future<void> Function()? get onBeforeLogout => null;

  @override
  UserModel? get user => null;

  @override
  String? get errorMessage => null;

  @override
  bool get isAuthenticated => true;

  @override
  bool get isUnauthenticated => false;

  @override
  bool get isLoading => false;

  @override
  bool get isInitial => false;

  @override
  bool get hasUser => false;

  @override
  bool get hasFarmerProfile => profileCreated;

  @override
  bool get needsFarmerOnboarding => !profileCreated;

  @override
  Future<void> checkAuthStatus() async {}

  @override
  Future<Map<String, dynamic>> forgotPassword({
    required String identifier,
  }) async {
    return {'status': 'success'};
  }

  @override
  Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    return {'status': 'error'};
  }

  @override
  Future<Map<String, dynamic>> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    return {'status': 'error'};
  }

  @override
  Future<Map<String, dynamic>> resendResetOtp({required String email}) async {
    return {'status': 'success'};
  }

  @override
  bool canResendResetOtp(String email) => true;

  @override
  String resendCooldownText(String email) => '';

  @override
  bool get verificationRequired => false;

  @override
  String? get maskedEmailFromLogin => null;

  @override
  RegistrationDraft? get registrationDraft => null;

  @override
  String? get registrationDeliveryStatus => null;

  @override
  String? get registrationMaskedEmail => null;

  @override
  void saveRegistrationDraft({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) {}

  @override
  void requestRegistrationEmailEdit() {}

  @override
  void clearRegistrationDraft() {}

  @override
  bool canResendEmailOtp(String email) => true;

  @override
  String resendEmailOtpCooldownText(String email) => '';

  @override
  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    return {'status': 'success'};
  }

  @override
  Future<Map<String, dynamic>> resendEmailOtp({required String email}) async {
    return {'status': 'success'};
  }

  @override
  Future<bool> login({
    required String identifier,
    required String password,
  }) async {
    return false;
  }

  @override
  Future<bool> register({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) async {
    return false;
  }

  @override
  Future<bool> refreshFarmerProfile() async => profileCreated;

  @override
  void markFarmerProfileCreated() {
    markCalls++;
    profileCreated = true;
    notifyListeners();
  }

  @override
  Future<void> logout() async {}

  @override
  void clearError() {}
}

FarmerProfileModel profile({required bool onboardingCompleted}) {
  return FarmerProfileModel(
    id: 'farmer-1',
    userId: 'user-1',
    preferredLanguage: 'English',
    experienceYears: 2,
    profileCompletion: onboardingCompleted ? 100 : 20,
    onboardingCompleted: onboardingCompleted,
  );
}

class FakeFarmerRepository extends FarmerRepository {
  FarmerProfileModel? existing;

  /// Returned by the next force-refreshed GET, simulating a profile that
  /// was committed by a request whose response was lost.
  FarmerProfileModel? existingAfterRace;

  Object? getError;
  Object? createError;
  Object? updateError;

  Completer<FarmerProfileModel>? createCompleter;
  Completer<FarmerProfileModel>? updateCompleter;

  int getCalls = 0;
  int createCalls = 0;
  int updateCalls = 0;

  bool? lastCompleteOnboarding;

  @override
  Future<FarmerProfileModel?> getProfile({bool forceRefresh = false}) async {
    getCalls++;

    if (getError != null) {
      throw getError!;
    }

    if (forceRefresh && existingAfterRace != null) {
      existing = existingAfterRace;
    }

    return existing;
  }

  @override
  Future<FarmerProfileModel> createProfile({
    required String preferredLanguage,
    required int experienceYears,
    bool completeOnboarding = false,
  }) async {
    createCalls++;
    lastCompleteOnboarding = completeOnboarding;

    if (createCompleter != null) {
      return createCompleter!.future;
    }

    if (createError != null) {
      throw createError!;
    }

    final created = profile(onboardingCompleted: completeOnboarding);
    existing = created;
    return created;
  }

  @override
  Future<FarmerProfileModel> updateProfile({
    required String preferredLanguage,
    required int experienceYears,
    bool completeOnboarding = false,
  }) async {
    updateCalls++;
    lastCompleteOnboarding = completeOnboarding;

    if (updateCompleter != null) {
      return updateCompleter!.future;
    }

    if (updateError != null) {
      throw updateError!;
    }

    final updated = profile(onboardingCompleted: completeOnboarding);
    existing = updated;
    return updated;
  }
}

class FakeLocationService extends LocationService {
  FakeLocationService({
    this.location,
    this.access = DeviceLocationAccess.granted,
    this.error,
  });

  LocationData? location;
  DeviceLocationAccess access;
  Object? error;
  Completer<LocationData?>? completer;

  int calls = 0;
  int appSettingsCalls = 0;
  int locationSettingsCalls = 0;

  @override
  Future<LocationData?> getCurrentLocation() async {
    calls++;

    if (completer != null) {
      return completer!.future;
    }

    if (error != null) {
      throw error!;
    }

    return location;
  }

  @override
  Future<DeviceLocationAccess> checkAccess() async => access;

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

const detectedLocation = LocationData(
  latitude: 14.9167,
  longitude: 79.9944,
  locationName: 'Ramapuram, Nellore',
  state: 'Andhra Pradesh',
  district: 'Nellore',
  mandal: 'Kavali',
  village: 'Ramapuram',
);

// ============================================================
// HARNESS
// ============================================================

void setPhoneSize(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;

  addTearDown(() {
    tester.view
      ..resetPhysicalSize()
      ..resetDevicePixelRatio();
  });
}

Widget buildApp({
  required FakeFarmerRepository farmerRepository,
  required FakeOnboardingAuthProvider authProvider,
  required FakeLocationService locationService,
}) {
  final router = GoRouter(
    initialLocation: '/onboarding',
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => PostLoginOnboardingScreen(
          locationService: locationService,
          farmerRepository: farmerRepository,
        ),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (_, _) =>
            const Scaffold(body: Center(child: Text('Dashboard Route'))),
      ),
    ],
  );

  addTearDown(router.dispose);

  return ChangeNotifierProvider<AuthProvider>.value(
    value: authProvider,
    child: MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
  );
}

Future<void> reachFarmStep(WidgetTester tester) async {
  await tester.pumpAndSettle();

  await tester.tap(find.text('English'));
  await tester.pump();

  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  await tester.tap(find.text('1–3 years'));
  await tester.pump();

  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
}

Future<void> finishSkippingFarm(WidgetTester tester) async {
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();

  await tester.tap(find.text('Yes, Go to Dashboard'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    AuthSession.reset();
  });

  testWidgets(
    'system and toolbar Back leave earlier choices visible and reusable',
    (tester) async {
      setPhoneSize(tester);
      final repo = FakeFarmerRepository();
      await tester.pumpWidget(
        buildApp(
          farmerRepository: repo,
          authProvider: FakeOnboardingAuthProvider(),
          locationService: FakeLocationService(location: detectedLocation),
        ),
      );
      await reachFarmStep(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('1–3 years'), findsOneWidget);
      final fade = find
          .descendant(
            of: find.byType(FarmEntrance),
            matching: find.byType(FadeTransition),
          )
          .first;
      expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('English'), findsOneWidget);
      expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      await finishSkippingFarm(tester);
      expect(repo.createCalls, 1);
    },
  );

  testWidgets(
    'onboarding choices have accessible targets at double text size',
    (tester) async {
      setPhoneSize(tester);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: buildApp(
            farmerRepository: FakeFarmerRepository(),
            authProvider: FakeOnboardingAuthProvider(),
            locationService: FakeLocationService(location: detectedLocation),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['English', '1–3 years']) {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add My Farm'));
      await tester.pumpAndSettle();
      expect(find.text('Add My Farm').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('new account completes onboarding through the backend', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmerRepository = FakeFarmerRepository();
    final authProvider = FakeOnboardingAuthProvider();
    final locationService = FakeLocationService(location: detectedLocation);

    await tester.pumpWidget(
      buildApp(
        farmerRepository: farmerRepository,
        authProvider: authProvider,
        locationService: locationService,
      ),
    );

    await reachFarmStep(tester);
    await finishSkippingFarm(tester);

    expect(farmerRepository.createCalls, 1);
    expect(farmerRepository.lastCompleteOnboarding, isTrue);
    expect(authProvider.profileCreated, isTrue);
    expect(find.text('Dashboard Route'), findsOneWidget);
  });

  testWidgets('existing profile is completed with an idempotent update', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmerRepository = FakeFarmerRepository()
      ..existing = profile(onboardingCompleted: false);
    final authProvider = FakeOnboardingAuthProvider();
    final locationService = FakeLocationService(location: detectedLocation);

    await tester.pumpWidget(
      buildApp(
        farmerRepository: farmerRepository,
        authProvider: authProvider,
        locationService: locationService,
      ),
    );

    await reachFarmStep(tester);
    await finishSkippingFarm(tester);

    expect(farmerRepository.createCalls, 0);
    expect(farmerRepository.updateCalls, 1);
    expect(farmerRepository.lastCompleteOnboarding, isTrue);
    expect(find.text('Dashboard Route'), findsOneWidget);
  });

  testWidgets('failed submission stays on onboarding with a friendly error', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmerRepository = FakeFarmerRepository()
      ..existing = profile(onboardingCompleted: false)
      ..updateError = Exception('Unable to connect. Please try again.');
    final authProvider = FakeOnboardingAuthProvider();
    final locationService = FakeLocationService(location: detectedLocation);

    await tester.pumpWidget(
      buildApp(
        farmerRepository: farmerRepository,
        authProvider: authProvider,
        locationService: locationService,
      ),
    );

    await reachFarmStep(tester);
    await finishSkippingFarm(tester);

    expect(find.text('Unable to connect. Please try again.'), findsOneWidget);
    expect(find.text('Dashboard Route'), findsNothing);
    expect(authProvider.profileCreated, isFalse);
    expect(authProvider.markCalls, 0);
  });

  testWidgets('lost response is recovered without creating a duplicate', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmerRepository = FakeFarmerRepository()
      ..createError = const FarmerProfileAlreadyExistsException()
      ..existingAfterRace = profile(onboardingCompleted: false);
    final authProvider = FakeOnboardingAuthProvider();
    final locationService = FakeLocationService(location: detectedLocation);

    await tester.pumpWidget(
      buildApp(
        farmerRepository: farmerRepository,
        authProvider: authProvider,
        locationService: locationService,
      ),
    );

    await reachFarmStep(tester);
    await finishSkippingFarm(tester);

    expect(farmerRepository.createCalls, 1);
    expect(farmerRepository.updateCalls, 1);
    expect(find.text('Dashboard Route'), findsOneWidget);
  });

  testWidgets('delayed response after a session switch is discarded', (
    tester,
  ) async {
    setPhoneSize(tester);

    final completer = Completer<FarmerProfileModel>();
    final farmerRepository = FakeFarmerRepository()
      ..createCompleter = completer;
    final authProvider = FakeOnboardingAuthProvider();
    final locationService = FakeLocationService(location: detectedLocation);

    await tester.pumpWidget(
      buildApp(
        farmerRepository: farmerRepository,
        authProvider: authProvider,
        locationService: locationService,
      ),
    );

    await reachFarmStep(tester);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Yes, Go to Dashboard'));
    await tester.pump();

    // Logout / account switch while the request is in flight.
    AuthSession.reset();

    completer.complete(profile(onboardingCompleted: true));

    // Fixed pumps: the submit spinner keeps animating because the screen
    // is intentionally not mutated after the session changed, so
    // pumpAndSettle would time out.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(authProvider.markCalls, 0);
    expect(authProvider.profileCreated, isFalse);
    expect(find.text('Dashboard Route'), findsNothing);
  });

  testWidgets('denied location offers retry and continue without location', (
    tester,
  ) async {
    setPhoneSize(tester);

    final farmerRepository = FakeFarmerRepository();
    final authProvider = FakeOnboardingAuthProvider();
    final locationService = FakeLocationService(
      access: DeviceLocationAccess.denied,
    );

    await tester.pumpWidget(
      buildApp(
        farmerRepository: farmerRepository,
        authProvider: authProvider,
        locationService: locationService,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Try Again'), findsOneWidget);
    expect(find.text('Continue Without Location'), findsOneWidget);
    expect(find.textContaining('Which language'), findsNothing);
    expect(locationService.calls, 0);

    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(locationService.calls, 1);

    await tester.tap(find.text('Continue Without Location'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Which language'), findsOneWidget);
  });

  testWidgets('permanent denial offers settings instead of retrying', (
    tester,
  ) async {
    setPhoneSize(tester);

    final locationService = FakeLocationService(
      access: DeviceLocationAccess.deniedForever,
    );

    await tester.pumpWidget(
      buildApp(
        farmerRepository: FakeFarmerRepository(),
        authProvider: FakeOnboardingAuthProvider(),
        locationService: locationService,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Open Settings'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
    expect(find.text('Continue Without Location'), findsOneWidget);

    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();

    expect(locationService.appSettingsCalls, 1);
    expect(locationService.calls, 0);
  });

  testWidgets('disabled location services offer settings', (tester) async {
    setPhoneSize(tester);

    final locationService = FakeLocationService(
      access: DeviceLocationAccess.serviceDisabled,
      error: Exception('Please turn on GPS/location services and try again.'),
    );

    await tester.pumpWidget(
      buildApp(
        farmerRepository: FakeFarmerRepository(),
        authProvider: FakeOnboardingAuthProvider(),
        locationService: locationService,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Turn On Location'), findsOneWidget);

    await tester.tap(find.text('Turn On Location'));
    await tester.pumpAndSettle();

    expect(locationService.locationSettingsCalls, 1);
  });

  testWidgets('GPS timeout never leaves an infinite loading state', (
    tester,
  ) async {
    setPhoneSize(tester);

    final locationService = FakeLocationService(
      access: DeviceLocationAccess.granted,
      error: TimeoutException('location timed out'),
    );

    await tester.pumpWidget(
      buildApp(
        farmerRepository: FakeFarmerRepository(),
        authProvider: FakeOnboardingAuthProvider(),
        locationService: locationService,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.textContaining('took too long'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.text('Continue Without Location'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
