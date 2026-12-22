import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/session/auth_session.dart';
import 'package:mobile/core/storage/token_storage.dart';
import 'package:mobile/features/auth/data/auth_error_mapper.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/data/models/user_model.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/onboarding/data/onboarding_repository.dart';
import 'package:mobile/features/onboarding/providers/onboarding_provider.dart';

class _MemoryTokenStorage extends TokenStorage {
  String? token;

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> saveToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async => token = null;
}

class _FakeOnboardingRepository implements OnboardingRepository {
  @override
  Future<bool> checkProfileExists() async => true;
}

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this.result);

  final Object? result;

  @override
  Future<UserModel> getMe({bool forceRefresh = false}) async {
    final value = result;
    if (value is Object) throw value;
    return UserModel(
      id: 'user-1',
      fullName: 'Test Farmer',
      mobile: '9999999999',
      email: 'farmer@example.com',
      isActive: true,
      isEmailVerified: true,
    );
  }
}

AuthProvider _provider(Object? result, _MemoryTokenStorage tokens) {
  return AuthProvider(
    authRepository: _FakeAuthRepository(result),
    tokenStorage: tokens,
    onboardingProvider: OnboardingProvider(
      repository: _FakeOnboardingRepository(),
    ),
  );
}

void main() {
  setUp(() {
    AuthSession.reset();
  });

  for (final (name, error) in [
    (
      'network failure',
      const AuthException(AuthErrorMapper.networkUnavailable),
    ),
    ('timeout', const AuthException(AuthErrorMapper.requestTimeout)),
    ('server error', const AuthException(AuthErrorMapper.serverError)),
  ]) {
    test('$name during session restore keeps the stored token', () async {
      final tokens = _MemoryTokenStorage()..token = 'jwt-account-a';
      final provider = _provider(error, tokens);
      addTearDown(provider.dispose);

      await provider.checkAuthStatus();

      expect(tokens.token, 'jwt-account-a');
      expect(provider.status, AuthStatus.initial);
      expect(provider.errorMessage, isNotNull);
      expect(provider.user, isNull);
    });
  }

  test('a confirmed auth rejection clears the session', () async {
    final tokens = _MemoryTokenStorage()..token = 'jwt-account-a';
    final provider = _provider(
      const AuthException(AuthErrorMapper.unauthorized),
      tokens,
    );
    addTearDown(provider.dispose);

    await provider.checkAuthStatus();

    expect(tokens.token, isNull);
    expect(provider.status, AuthStatus.unauthenticated);
  });

  test('a successful restore authenticates normally', () async {
    final tokens = _MemoryTokenStorage()..token = 'jwt-account-a';
    final provider = _provider(null, tokens);
    addTearDown(provider.dispose);

    await provider.checkAuthStatus();

    expect(tokens.token, 'jwt-account-a');
    expect(provider.status, AuthStatus.authenticated);
    expect(provider.user?.id, 'user-1');
  });
}
