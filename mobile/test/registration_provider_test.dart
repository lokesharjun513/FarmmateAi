import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/data/models/auth_response.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';

class _FakeTokenStorage extends TokenStorage {
  String? token;
  String? refreshToken;
  int saveCalls = 0;

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> saveToken(String token) async {
    saveCalls++;
    this.token = token;
  }

  @override
  Future<String?> getRefreshToken() async => refreshToken;

  @override
  Future<void> saveRefreshToken(String token) async {
    refreshToken = token;
  }

  @override
  Future<void> saveTokens({
    required String accessToken,
    String? refreshToken,
  }) async {
    await saveToken(accessToken);
    if (refreshToken != null && refreshToken.trim().isNotEmpty) {
      await saveRefreshToken(refreshToken);
    }
  }

  @override
  Future<void> deleteToken() async {
    token = null;
    refreshToken = null;
  }
}

class _FakeOnboardingProvider extends OnboardingProvider {
  _FakeOnboardingProvider() : super(repository: _FakeOnboardingRepository());

  @override
  Future<bool> checkProfileExists() async => false;
}

class _FakeOnboardingRepository extends OnboardingRepository {
  _FakeOnboardingRepository() : super(apiClient: ApiClient());

  @override
  Future<bool> checkProfileExists() async => false;
}

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository() : super(apiClient: ApiClient());

  int registerCalls = 0;
  int getMeCalls = 0;
  int verifyCalls = 0;
  Map<String, dynamic> verifyResult = const {
    'success': true,
    'data': {'access_token': 'verify-token', 'token_type': 'bearer'},
  };
  Object? getMeError;

  UserModel user = UserModel(
    id: 'user-1',
    fullName: 'Test Farmer',
    mobile: '9876543210',
    email: 'farmer@example.com',
    isActive: true,
  );

  @override
  Future<RegistrationData> register({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) async {
    registerCalls++;
    return RegistrationData(
      user: UserModel(
        id: 'user-1',
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        isActive: false,
        isEmailVerified: false,
      ),
      maskedEmail: 'fa****@example.com',
      deliveryChannel: 'email',
      deliveryStatus: 'failed',
    );
  }

  @override
  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    verifyCalls++;
    return verifyResult;
  }

  @override
  Future<UserModel> getMe({bool forceRefresh = false}) async {
    getMeCalls++;
    if (getMeError != null) throw getMeError!;
    return user;
  }
}

({AuthProvider auth, _FakeAuthRepository repo, _FakeTokenStorage storage})
buildProvider() {
  final repo = _FakeAuthRepository();
  final storage = _FakeTokenStorage();
  final onboarding = _FakeOnboardingProvider();
  final auth = AuthProvider(
    authRepository: repo,
    tokenStorage: storage,
    onboardingProvider: onboarding,
  );
  addTearDown(() {
    auth.dispose();
    onboarding.dispose();
  });
  return (auth: auth, repo: repo, storage: storage);
}

void main() {
  test(
    'registration draft stays in memory and is dropped after success',
    () async {
      final setup = buildProvider();
      setup.auth.saveRegistrationDraft(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );
      expect(setup.auth.registrationDraft?.password, 'Password123!');
      expect(setup.storage.token, isNull);

      setup.auth.requestRegistrationEmailEdit();
      expect(setup.auth.registrationDraft?.focusEmail, isTrue);

      final ok = await setup.auth.register(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );

      expect(ok, isTrue);
      expect(setup.repo.registerCalls, 1);
      expect(setup.auth.registrationDraft, isNull);
      expect(setup.auth.registrationMaskedEmail, 'fa****@example.com');
      expect(setup.auth.registrationDeliveryStatus, 'failed');
      expect(setup.auth.isAuthenticated, isFalse);
      expect(setup.auth.isUnauthenticated, isTrue);
      expect(setup.storage.token, isNull);
    },
  );

  test(
    'verification token establishes authenticated session and clears draft',
    () async {
      final setup = buildProvider();
      setup.auth.saveRegistrationDraft(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );
      await setup.auth.register(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );

      final result = await setup.auth.verifyEmailOtp(
        email: 'farmer@example.com',
        otp: '123456',
      );

      expect(result['success'], isTrue);
      expect(setup.repo.verifyCalls, 1);
      expect(setup.storage.token, 'verify-token');
      expect(setup.repo.getMeCalls, 1);
      expect(setup.auth.isAuthenticated, isTrue);
      expect(setup.auth.user?.email, 'farmer@example.com');
      expect(setup.auth.registrationDraft, isNull);
      expect(setup.auth.registrationMaskedEmail, isNull);
      expect(setup.auth.registrationDeliveryStatus, isNull);
    },
  );

  test('verification persists the refresh token for silent renewal', () async {
    final setup = buildProvider();
    setup.repo.verifyResult = const {
      'success': true,
      'data': {
        'access_token': 'verify-access',
        'refresh_token': 'verify-refresh',
        'expires_in': 1800,
        'token_type': 'bearer',
      },
    };

    final result = await setup.auth.verifyEmailOtp(
      email: 'farmer@example.com',
      otp: '123456',
    );

    expect(result['success'], isTrue);
    expect(setup.storage.token, 'verify-access');
    expect(setup.storage.refreshToken, 'verify-refresh');
    expect(setup.auth.isAuthenticated, isTrue);
  });

  test('verification without access token never authenticates', () async {
    final setup = buildProvider();
    setup.repo.verifyResult = const {
      'success': true,
      'data': {
        'user_id': 'user-1',
        'email': 'farmer@example.com',
        'is_active': true,
      },
    };

    final result = await setup.auth.verifyEmailOtp(
      email: 'farmer@example.com',
      otp: '123456',
    );

    expect(result['status'], 'error');
    expect(
      result['detail'],
      'Verification succeeded but no session token was received.',
    );
    expect(setup.storage.token, isNull);
    expect(setup.repo.getMeCalls, 0);
    expect(setup.auth.isAuthenticated, isFalse);
    expect(setup.auth.errorMessage, contains('no session token'));
  });

  test(
    'failed verification retains unauthenticated state and clears token',
    () async {
      final setup = buildProvider();
      setup.auth.saveRegistrationDraft(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );
      await setup.auth.register(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );
      setup.auth.saveRegistrationDraft(
        fullName: 'Test Farmer',
        mobile: '9876543210',
        email: 'farmer@example.com',
        password: 'Password123!',
      );
      setup.repo.getMeError = Exception('profile unavailable');

      final result = await setup.auth.verifyEmailOtp(
        email: 'farmer@example.com',
        otp: '123456',
      );

      expect(result['status'], 'error');
      expect(setup.auth.isAuthenticated, isFalse);
      expect(setup.auth.isUnauthenticated, isTrue);
      expect(setup.storage.token, isNull);
      expect(setup.auth.registrationDraft?.email, 'farmer@example.com');
    },
  );

  test('clearRegistrationDraft removes all pending registration fields', () {
    final setup = buildProvider();
    setup.auth.saveRegistrationDraft(
      fullName: 'Test Farmer',
      mobile: '9876543210',
      email: 'farmer@example.com',
      password: 'Password123!',
    );

    setup.auth.clearRegistrationDraft();

    expect(setup.auth.registrationDraft, isNull);
    expect(setup.auth.registrationMaskedEmail, isNull);
    expect(setup.auth.registrationDeliveryStatus, isNull);
  });
}
