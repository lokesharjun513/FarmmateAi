import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app/theme/app_theme.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/network/request_dedup.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/ask_fm/ask_fm_screen.dart';
import 'package:mobile/features/ask_fm/data/ask_fm_repository.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/data/models/auth_response.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/dashboard/data/models/dashboard_model.dart';
import 'package:mobile/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobile/features/farm/data/farm_repository.dart';
import 'package:mobile/features/farm/data/models/farm_model.dart';
import 'package:mobile/features/farm/providers/farm_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';
import 'package:mobile/features/weather/data/models/weather_model.dart';
import 'package:mobile/features/weather/data/models/weather_repository.dart';
import 'package:mobile/features/weather/providers/weather_provider.dart';

import 'fake_farm_repository.dart';
import 'home_dashboard_test.dart' show FakeDashboardRepository, testDashboard;

const _newWeather = CurrentWeatherModel(
  location: 'New session location',
  latitude: 16.0,
  longitude: 80.0,
  temperature: 29.0,
  hasTemperature: true,
  humidity: 60,
  windSpeed: 8.0,
  pressure: 1010.0,
  weatherCode: 1,
  weatherCondition: 'Partly Cloudy',
  rainProbability: 10,
);

FarmModel _farm(String id, String name) {
  return FarmModel(
    id: id,
    farmerId: 'farmer-$id',
    farmName: name,
    state: 'Andhra Pradesh',
    district: 'Nellore',
    mandal: 'Kavali',
    village: 'Ramapuram',
    latitude: null,
    longitude: null,
    landArea: 2.5,
    landUnit: 'Acres',
    soilType: 'Clay',
    waterSource: 'Borewell',
    waterAvailability: 'HIGH',
    irrigationMethod: 'Drip',
    isPrimary: true,
  );
}

class _QueuedFarmRepository extends FarmRepository {
  final List<Completer<List<FarmModel>>> requests = [];

  @override
  Future<List<FarmModel>> getFarms({bool forceRefresh = false}) {
    final completer = Completer<List<FarmModel>>();
    requests.add(completer);
    return completer.future;
  }
}

class _QueuedWeatherRepository extends WeatherRepository {
  final List<Completer<CurrentWeatherModel>> requests = [];

  @override
  Future<CurrentWeatherModel> getCurrentWeather({
    required double latitude,
    required double longitude,
    required String location,
  }) {
    final completer = Completer<CurrentWeatherModel>();
    requests.add(completer);
    return completer.future;
  }
}

class _FakeTokenStorage extends TokenStorage {
  String? token;

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> saveToken(String token) async {
    this.token = token;
  }

  @override
  Future<void> deleteToken() async {
    token = null;
  }
}

class _FakeOnboardingRepository extends OnboardingRepository {
  _FakeOnboardingRepository() : super(apiClient: ApiClient());

  bool hasProfile = false;

  @override
  Future<bool> checkProfileExists() async => hasProfile;
}

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository() : super(apiClient: ApiClient());

  Completer<UserModel>? getMeCompleter;
  UserModel user = UserModel(
    id: 'user-1',
    fullName: 'Test Farmer',
    mobile: '9999999999',
    email: 'farmer@example.com',
    isActive: true,
    isEmailVerified: true,
  );

  @override
  Future<LoginData> login({
    required String identifier,
    required String password,
  }) async {
    return LoginData(accessToken: 'token-1', tokenType: 'bearer');
  }

  @override
  Future<UserModel> getMe({bool forceRefresh = false}) async {
    if (getMeCompleter != null) {
      return getMeCompleter!.future;
    }
    return user;
  }
}

class _FakeAskFmRepository extends AskFmRepository {
  Completer<String> completer = Completer<String>();

  @override
  Future<String> sendMessage(
    String message,
    String farmId, {
    String? language,
  }) {
    return completer.future;
  }
}

void main() {
  setUp(() {
    AuthSession.reset();
  });

  test(
    'RequestDedup epoch isolates old in-flight slots from a new session',
    () async {
      final oldRequest = Completer<String>();
      final newRequest = Completer<String>();

      final oldFuture = RequestDedup.shared.execute(
        'session-key',
        () => oldRequest.future,
      );

      AuthSession.reset();

      final newFuture = RequestDedup.shared.execute(
        'session-key',
        () => newRequest.future,
      );

      expect(identical(oldFuture, newFuture), isFalse);

      oldRequest.complete('old account');
      await oldFuture;

      final duplicateNewFuture = RequestDedup.shared.execute(
        'session-key',
        () => Future.value('third'),
      );
      expect(identical(newFuture, duplicateNewFuture), isTrue);

      newRequest.complete('new account');
      expect(await newFuture, 'new account');
    },
  );

  test(
    'FarmProvider discards old-account response and accepts new session',
    () async {
      final repository = _QueuedFarmRepository();
      final provider = FarmProvider(repository: repository);
      addTearDown(provider.dispose);

      final oldLoad = provider.loadFarms();
      await Future<void>.delayed(Duration.zero);
      expect(provider.isLoading, isTrue);

      AuthSession.reset();
      expect(provider.isLoading, isFalse);
      expect(provider.hasLoaded, isFalse);

      repository.requests.first.complete([_farm('old', 'Old Farm')]);
      await oldLoad;

      expect(provider.farms, isEmpty);
      expect(provider.hasLoaded, isFalse);

      final newLoad = provider.loadFarms();
      expect(repository.requests.length, 2);
      repository.requests.last.complete([_farm('new', 'New Farm')]);
      await newLoad;

      expect(provider.farms.map((farm) => farm.id), ['new']);
      expect(provider.isLoading, isFalse);
    },
  );

  test(
    'WeatherProvider discards old-account response after session reset',
    () async {
      final repository = _QueuedWeatherRepository();
      final provider = WeatherProvider(
        weatherRepository: repository,
        farmLocationResolver: () async => const WeatherFarmLocation(
          latitude: 14.4,
          longitude: 79.9,
          label: 'Old Farm',
        ),
      );
      addTearDown(provider.dispose);

      final oldLoad = provider.loadCurrentWeather();
      await Future<void>.delayed(Duration.zero);
      expect(provider.isLoading, isTrue);

      AuthSession.reset();
      expect(provider.isLoading, isFalse);
      expect(provider.weather, isNull);

      repository.requests.first.complete(_newWeather);
      await oldLoad;

      expect(provider.weather, isNull);
      expect(provider.isLoading, isFalse);

      final newLoad = provider.loadCurrentWeather();
      await Future<void>.delayed(Duration.zero);
      expect(repository.requests.length, 2);
      repository.requests.last.complete(_newWeather);
      await newLoad;

      expect(provider.weather, _newWeather);
    },
  );

  test(
    'DashboardProvider discards old-account response after session reset',
    () async {
      final completer = Completer<DashboardModel>();
      final repository = FakeDashboardRepository(completer: completer);
      final provider = DashboardProvider(repository: repository);
      addTearDown(provider.dispose);

      final oldLoad = provider.loadDashboard();
      await Future<void>.delayed(Duration.zero);

      expect(provider.isLoading, isTrue);

      AuthSession.reset();

      expect(provider.isLoading, isFalse);
      expect(provider.dashboard, isNull);

      completer.complete(testDashboard(weatherAvailable: false));
      await oldLoad;

      expect(provider.dashboard, isNull);
      expect(provider.isLoading, isFalse);
    },
  );

  testWidgets('AskFMScreen discards pending answer after session reset', (
    tester,
  ) async {
    final repository = _FakeAskFmRepository();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: AskFMScreen(
          repository: repository,
          farmRepository: FakeFarmRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('ask_fm_input')),
      'Old account question',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('ask_fm_send_button')));
    await tester.pump();
    expect(find.text('FarmMate AI is thinking…'), findsOneWidget);

    AuthSession.reset();
    await tester.pump();

    expect(find.text('Old account question'), findsNothing);
    expect(find.text('FarmMate AI is thinking…'), findsNothing);

    repository.completer.complete('Old account private answer');
    await tester.pumpAndSettle();

    expect(find.text('Old account private answer'), findsNothing);
    expect(find.text('How can I help your farm?'), findsOneWidget);
  });

  test(
    'AuthProvider login/logout invalidates session and stale login cannot restore',
    () async {
      final tokenStorage = _FakeTokenStorage();
      final onboarding = OnboardingProvider(
        repository: _FakeOnboardingRepository(),
      );
      final authRepository = _FakeAuthRepository();
      final auth = AuthProvider(
        authRepository: authRepository,
        tokenStorage: tokenStorage,
        onboardingProvider: onboarding,
      );
      addTearDown(() {
        auth.dispose();
        onboarding.dispose();
      });

      final generationBefore = AuthSession.currentGeneration;
      expect(
        await auth.login(identifier: 'farmer@example.com', password: 'secret'),
        isTrue,
      );
      expect(auth.isAuthenticated, isTrue);
      expect(AuthSession.currentGeneration, greaterThan(generationBefore));
      expect(tokenStorage.token, 'token-1');

      final generationAfterLogin = AuthSession.currentGeneration;
      await auth.logout();
      expect(auth.isUnauthenticated, isTrue);
      expect(tokenStorage.token, isNull);
      expect(AuthSession.currentGeneration, greaterThan(generationAfterLogin));

      authRepository.getMeCompleter = Completer<UserModel>();
      final staleLogin = auth.login(
        identifier: 'farmer@example.com',
        password: 'secret',
      );
      await Future<void>.delayed(Duration.zero);
      await auth.logout();
      authRepository.getMeCompleter!.complete(authRepository.user);
      expect(await staleLogin, isFalse);
      expect(auth.isUnauthenticated, isTrue);
      expect(auth.user, isNull);
    },
  );
}
