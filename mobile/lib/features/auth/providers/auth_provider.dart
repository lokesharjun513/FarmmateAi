import 'package:flutter/material.dart';

import '../../../core/session/auth_session.dart';
import '../../../core/session/session_refresher.dart';
import '../../../core/storage/token_storage.dart';
import '../../onboarding/providers/onboarding_provider.dart';
import '../data/auth_error_mapper.dart';
import '../data/auth_repository.dart';
import '../data/models/user_model.dart';

// ============================================================
// PASSWORD RESET STATUS
// ============================================================

enum PasswordResetStatus {
  initial,
  sendingOtp,
  verified,
  resendingOtp,
  resetSuccessful,
}

// ============================================================
// REGISTRATION DRAFT (in-memory only)
// ============================================================

class RegistrationDraft {
  final String fullName;
  final String mobile;
  final String email;
  final String password;
  final bool focusEmail;

  const RegistrationDraft({
    required this.fullName,
    required this.mobile,
    required this.email,
    required this.password,
    this.focusEmail = false,
  });

  RegistrationDraft copyWith({bool? focusEmail}) {
    return RegistrationDraft(
      fullName: fullName,
      mobile: mobile,
      email: email,
      password: password,
      focusEmail: focusEmail ?? this.focusEmail,
    );
  }
}

// ============================================================
// AUTH PROVIDER
// ============================================================

enum AuthStatus { initial, loading, unauthenticated, authenticated }

// ============================================================
// AUTH PROVIDER
// ============================================================

class AuthProvider extends ChangeNotifier {
  final AuthRepository _authRepository;
  final TokenStorage _tokenStorage;
  final OnboardingProvider _onboardingProvider;
  final Future<void> Function()? onBeforeLogout;

  AuthStatus _status = AuthStatus.initial;

  UserModel? _user;

  String? _errorMessage;

  bool _hasFarmerProfile = false;

  // In-memory cooldown tracking for OTP resend (per email address)
  final Map<String, DateTime> _resendCooldownUntil = {};

  // ============================================================
  // CONSTRUCTOR
  // ============================================================

  AuthProvider({
    AuthRepository? authRepository,
    TokenStorage? tokenStorage,
    required OnboardingProvider onboardingProvider,
    this.onBeforeLogout,
  }) : _authRepository = authRepository ?? AuthRepository(),
       _tokenStorage = tokenStorage ?? TokenStorage(),
       // ignore: prefer_initializing_formals
       _onboardingProvider = onboardingProvider {
    // A definitively rejected refresh credential ends the session; the
    // refresher has already cleared the stored tokens at this point.
    SessionRefresher.instance.onSessionExpired = _handleSessionExpired;
  }

  // ============================================================
  // GETTERS
  // ============================================================

  AuthStatus get status => _status;

  UserModel? get user => _user;

  String? get errorMessage => _errorMessage;

  bool get isAuthenticated => _status == AuthStatus.authenticated;

  bool get isUnauthenticated => _status == AuthStatus.unauthenticated;

  bool get isLoading => _status == AuthStatus.loading;

  bool get isInitial => _status == AuthStatus.initial;

  bool get hasUser => _user != null;

  bool get hasFarmerProfile => _hasFarmerProfile;

  bool get needsFarmerOnboarding => isAuthenticated && !_hasFarmerProfile;

  // True when the last login attempt succeeded but email verification
  // is required before the account can be used.
  bool get verificationRequired => _verificationRequired;

  bool _verificationRequired = false;

  /// Server-authoritative masked email returned when email verification
  /// is required. Always originates from the backend — never from the identifier
  /// the user typed.
  String? _maskedEmailFromLogin;

  String? get maskedEmailFromLogin => _maskedEmailFromLogin;

  RegistrationDraft? _registrationDraft;
  String? _registrationDeliveryStatus;
  String? _registrationMaskedEmail;

  RegistrationDraft? get registrationDraft => _registrationDraft;
  String? get registrationDeliveryStatus => _registrationDeliveryStatus;
  String? get registrationMaskedEmail => _registrationMaskedEmail;

  void saveRegistrationDraft({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) {
    _registrationDraft = RegistrationDraft(
      fullName: fullName,
      mobile: mobile,
      email: email,
      password: password,
    );
    _registrationDeliveryStatus = null;
    _registrationMaskedEmail = null;
    notifyListeners();
  }

  void requestRegistrationEmailEdit() {
    if (_registrationDraft == null) return;
    _registrationDraft = _registrationDraft!.copyWith(focusEmail: true);
    notifyListeners();
  }

  void clearRegistrationDraft() {
    if (_registrationDraft == null &&
        _registrationDeliveryStatus == null &&
        _registrationMaskedEmail == null) {
      return;
    }
    _registrationDraft = null;
    _registrationDeliveryStatus = null;
    _registrationMaskedEmail = null;
    notifyListeners();
  }

  // ============================================================
  // CHECK AUTH STATUS
  // ============================================================

  Future<void> checkAuthStatus() async {
    final generation = AuthSession.currentGeneration;
    _setLoading();

    try {
      // --------------------------------------------------------
      // 1. Check stored JWT
      // --------------------------------------------------------

      final token = await _tokenStorage.getToken();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return;
      }

      if (token == null || token.trim().isEmpty) {
        AuthSession.reset();
        _clearInMemoryState();

        _status = AuthStatus.unauthenticated;

        notifyListeners();

        return;
      }

      // --------------------------------------------------------
      // 2. Validate JWT using /auth/me
      // --------------------------------------------------------

      final userModel = await _authRepository.getMe();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return;
      }

      _user = userModel;

      // --------------------------------------------------------
      // 3. Check farmer profile
      // --------------------------------------------------------
      //
      // Authentication and farmer onboarding are separate.
      //
      // Valid JWT + valid user:
      //
      //     authenticated = true
      //
      // Profile exists:
      //
      //     hasFarmerProfile = true
      //
      // Profile doesn't exist:
      //
      //     hasFarmerProfile = false
      //
      // --------------------------------------------------------

      final hasFarmerProfile = await _checkFarmerProfileSafely();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return;
      }

      _hasFarmerProfile = hasFarmerProfile;

      // --------------------------------------------------------
      // 4. Authentication successful
      // --------------------------------------------------------

      _errorMessage = null;

      _status = AuthStatus.authenticated;

      notifyListeners();
    } catch (e) {
      if (!AuthSession.isCurrentGeneration(generation)) {
        return;
      }

      // --------------------------------------------------------
      // Temporary failure (no connection, timeout, server error)
      //
      // The stored token is deliberately kept and the app stays in its
      // initial state. The connectivity gate shows the connection
      // experience and retries the restore when the backend is ready.
      // A temporary network loss must never force a re-login.
      // --------------------------------------------------------

      if (_isTransientAuthFailure(e)) {
        _errorMessage = _extractErrorMessage(
          e,
          unknownMessage: 'Unable to verify your session. Please try again.',
        );
        _status = AuthStatus.initial;
        notifyListeners();
        return;
      }

      // --------------------------------------------------------
      // JWT invalid / expired / /auth/me failed
      // --------------------------------------------------------

      await _runBeforeLogoutSafely();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return;
      }

      await _clearStoredTokenSafely();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return;
      }

      AuthSession.reset();

      _clearInMemoryState();

      _errorMessage = _extractErrorMessage(
        e,
        unknownMessage: 'Something went wrong. Please try again.',
      );

      _status = AuthStatus.unauthenticated;

      notifyListeners();
    }
  }

  /// Transport and server failures leave the session unverified, not invalid.
  bool _isTransientAuthFailure(Object error) {
    final message = error is AuthException
        ? error.message
        : _extractErrorMessage(error);

    return message == AuthErrorMapper.networkUnavailable ||
        message == AuthErrorMapper.requestTimeout ||
        message == AuthErrorMapper.serverError;
  }

  // ============================================================
  // FORGOT PASSWORD
  // ============================================================

  Future<Map<String, dynamic>> forgotPassword({
    required String identifier,
  }) async {
    _setLoading();

    try {
      final cleanIdentifier = identifier.trim();

      final authResponse = await _authRepository.forgotPassword(
        identifier: cleanIdentifier,
      );

      if (authResponse['success'] == true) {
        _startResendCooldown(cleanIdentifier);
        return authResponse;
      } else {
        return authResponse;
      }
    } catch (e) {
      return {
        'status': 'error',
        'detail': _extractErrorMessage(
          e,
          unknownMessage: 'Something went wrong. Please try again.',
        ),
      };
    } finally {
      _clearInMemoryState();
    }
  }

  // ============================================================
  // VERIFY RESET OTP
  // ============================================================

  Future<Map<String, dynamic>> verifyResetOtp({
    required String email,
    required String otp,
  }) async {
    _setLoading();

    try {
      return await _authRepository.verifyResetOtp(
        email: email.trim(),
        otp: otp,
      );
    } catch (e) {
      return {'status': 'error', 'detail': _extractErrorMessage(e)};
    } finally {
      _clearInMemoryState();
    }
  }

  // ============================================================
  // RESET PASSWORD
  // ============================================================

  Future<Map<String, dynamic>> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    _setLoading();

    try {
      if (newPassword.trim().length < 8) {
        _setUnauthenticated(
          errorMessage: 'Password must be at least 8 characters.',
        );
        return {
          'status': 'error',
          'detail': 'Password must be at least 8 characters.',
        };
      }

      return await _authRepository.resetPassword(
        resetToken: resetToken,
        newPassword: newPassword,
      );
    } catch (e) {
      return {
        'status': 'error',
        'detail': _extractErrorMessage(
          e,
          unknownMessage: 'Something went wrong. Please try again.',
        ),
      };
    } finally {
      _clearInMemoryState();
    }
  }

  // ============================================================
  // RESEND RESET OTP
  // ============================================================

  Future<Map<String, dynamic>> resendResetOtp({required String email}) async {
    _setLoading();

    try {
      return await _authRepository.resendResetOtp(email: email.trim());
    } catch (e) {
      return {'status': 'error', 'detail': _extractErrorMessage(e)};
    } finally {
      _clearInMemoryState();
    }
  }

  // ============================================================
  // CAN RESEND RESET OTP
  // ============================================================

  /// Returns true if no cooldown is active (or cooldown has expired) for
  /// the given email.  A 60-second cooldown starts after each OTP send.
  bool canResendResetOtp(String email) {
    final cooldown = _resendCooldownUntil[email.trim().toLowerCase()];
    if (cooldown == null) {
      return true;
    }
    return DateTime.now().isAfter(cooldown);
  }

  // ============================================================
  // RESEND COOLDOWN TEXT
  // ============================================================

  /// Human-readable remaining cooldown time for the given email.
  String resendCooldownText(String email) {
    final cooldown = _resendCooldownUntil[email.trim().toLowerCase()];
    if (cooldown == null) {
      return '';
    }
    final remaining = cooldown.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) {
      return '';
    }
    return '$remaining second${remaining == 1 ? '' : 's'}';
  }

  void _startResendCooldown(String email) {
    _resendCooldownUntil[email.trim().toLowerCase()] = DateTime.now().add(
      const Duration(seconds: 60),
    );
  }

  // ============================================================
  // LOGIN
  // ============================================================

  Future<bool> login({
    required String identifier,
    required String password,
  }) async {
    var activeGeneration = AuthSession.currentGeneration;
    var startedNewSession = false;
    _setLoading();

    try {
      // --------------------------------------------------------
      // 1. Clean input
      // --------------------------------------------------------

      final cleanIdentifier = identifier.trim();

      if (cleanIdentifier.isEmpty) {
        _setUnauthenticated(
          errorMessage: 'Please enter your mobile number or email.',
        );

        return false;
      }

      if (password.trim().isEmpty) {
        _setUnauthenticated(errorMessage: 'Please enter your password.');

        return false;
      }

      // --------------------------------------------------------
      // 2. Login
      // --------------------------------------------------------

      final loginData = await _authRepository.login(
        identifier: cleanIdentifier,
        password: password,
      );

      if (!AuthSession.isCurrentGeneration(activeGeneration)) {
        return false;
      }

      // --------------------------------------------------------
      // 3. Email verification required?
      //
      // If the account exists and the password is correct but email
      // is not yet verified, no token is issued. The caller must
      // navigate to the email verification screen.
      // --------------------------------------------------------

      if (loginData.verificationRequired) {
        _verificationRequired = true;
        _maskedEmailFromLogin = loginData.maskedEmail;
        _errorMessage = null;
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return true; // verificationRequired handled by caller
      }

      _verificationRequired = false;
      _maskedEmailFromLogin = null;
      _registrationDraft = null;
      _registrationDeliveryStatus = null;
      _registrationMaskedEmail = null;

      // --------------------------------------------------------
      // 4. Save access token
      // --------------------------------------------------------

      final accessToken = loginData.accessToken.trim();

      if (accessToken.isEmpty) {
        throw Exception('Login succeeded but no access token was received.');
      }

      // A successful credential exchange starts a fresh account session.
      // Bump the generation before storing the new token so any account-A
      // requests still in flight are discarded and cannot reuse their
      // dedup slots for account B.
      AuthSession.reset();
      activeGeneration = AuthSession.currentGeneration;
      startedNewSession = true;

      await _tokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: loginData.refreshToken,
      );

      if (!AuthSession.isCurrentGeneration(activeGeneration)) {
        return false;
      }

      // --------------------------------------------------------
      // 5. Get authenticated user
      // --------------------------------------------------------

      final userModel = await _authRepository.getMe();

      if (!AuthSession.isCurrentGeneration(activeGeneration)) {
        return false;
      }

      _user = userModel;

      // --------------------------------------------------------
      // 6. Check farmer profile
      // --------------------------------------------------------

      final hasFarmerProfile = await _checkFarmerProfileSafely();

      if (!AuthSession.isCurrentGeneration(activeGeneration)) {
        return false;
      }

      _hasFarmerProfile = hasFarmerProfile;

      // --------------------------------------------------------
      // 7. Authentication complete
      // --------------------------------------------------------

      _errorMessage = null;

      _status = AuthStatus.authenticated;

      notifyListeners();

      return true;
    } catch (e) {
      if (!AuthSession.isCurrentGeneration(activeGeneration)) {
        return false;
      }

      // --------------------------------------------------------
      // Login failed.
      //
      // If token was already saved, remove it.
      // --------------------------------------------------------

      await _clearStoredTokenSafely();

      if (!AuthSession.isCurrentGeneration(activeGeneration)) {
        return false;
      }

      if (startedNewSession) {
        AuthSession.reset();
      }

      _clearInMemoryState();

      _errorMessage = _extractErrorMessage(
        e,
        unknownMessage: 'Something went wrong. Please try again.',
      );

      _status = AuthStatus.unauthenticated;

      notifyListeners();

      return false;
    }
  }

  // ============================================================
  // EMAIL VERIFICATION (Registration)
  // ============================================================

  Future<Map<String, dynamic>> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    var generation = AuthSession.currentGeneration;
    var startedNewSession = false;
    _setLoading();

    try {
      final result = await _authRepository.verifyEmailOtp(
        email: email.trim(),
        otp: otp,
      );

      if (result['success'] != true) {
        _status = AuthStatus.unauthenticated;
        notifyListeners();
        return result;
      }

      final data = result['data'];
      final accessToken = data is Map
          ? (data['access_token']?.toString().trim() ?? '')
          : '';
      final refreshToken = data is Map
          ? (data['refresh_token']?.toString().trim() ?? '')
          : '';

      if (accessToken.isEmpty) {
        _status = AuthStatus.unauthenticated;
        _errorMessage =
            'Verification succeeded but no session token was received.';
        notifyListeners();
        return {'status': 'error', 'detail': _errorMessage!};
      }

      AuthSession.reset();
      generation = AuthSession.currentGeneration;
      startedNewSession = true;

      await _tokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
      );

      if (!AuthSession.isCurrentGeneration(generation)) {
        return {
          'status': 'error',
          'detail': 'Session changed. Please try again.',
        };
      }

      final userModel = await _authRepository.getMe();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return {
          'status': 'error',
          'detail': 'Session changed. Please try again.',
        };
      }

      _user = userModel;

      final hasFarmerProfile = await _checkFarmerProfileSafely();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return {
          'status': 'error',
          'detail': 'Session changed. Please try again.',
        };
      }

      _hasFarmerProfile = hasFarmerProfile;
      _errorMessage = null;
      _verificationRequired = false;
      _maskedEmailFromLogin = null;
      _registrationDraft = null;
      _registrationDeliveryStatus = null;
      _registrationMaskedEmail = null;
      _status = AuthStatus.authenticated;
      notifyListeners();

      return result;
    } catch (e) {
      if (!AuthSession.isCurrentGeneration(generation)) {
        return {
          'status': 'error',
          'detail': 'Session changed. Please try again.',
        };
      }

      await _clearStoredTokenSafely();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return {
          'status': 'error',
          'detail': 'Session changed. Please try again.',
        };
      }

      if (startedNewSession) {
        AuthSession.reset();
      }

      _clearInMemoryState();
      final message = _extractErrorMessage(e);
      _errorMessage = message;
      _status = AuthStatus.unauthenticated;
      notifyListeners();

      return {'status': 'error', 'detail': message};
    }
  }

  Future<Map<String, dynamic>> resendEmailOtp({required String email}) async {
    _setLoading();

    try {
      return await _authRepository.resendEmailOtp(email: email.trim());
    } catch (e) {
      return {'status': 'error', 'detail': _extractErrorMessage(e)};
    } finally {
      _clearInMemoryState();
    }
  }

  // ============================================================
  // CAN RESEND EMAIL OTP
  // ============================================================

  /// Returns true if no cooldown is active (or cooldown has expired) for
  /// the given email. A 60-second cooldown starts after each OTP send.
  bool canResendEmailOtp(String email) {
    final cooldown = _resendCooldownUntil[email.trim().toLowerCase()];
    if (cooldown == null) {
      return true;
    }
    return DateTime.now().isAfter(cooldown);
  }

  // ============================================================
  // RESEND EMAIL OTP COUNTDOWN TEXT
  // ============================================================

  String resendEmailOtpCooldownText(String email) {
    final cooldown = _resendCooldownUntil[email.trim().toLowerCase()];
    if (cooldown == null) {
      return '';
    }
    final remaining = cooldown.difference(DateTime.now()).inSeconds;
    if (remaining <= 0) {
      return '';
    }
    return '$remaining second${remaining == 1 ? '' : 's'}';
  }

  // ============================================================
  // REGISTER
  // ============================================================

  Future<bool> register({
    required String fullName,
    required String mobile,
    required String email,
    required String password,
  }) async {
    _setLoading();

    try {
      // --------------------------------------------------------
      // Clean input
      // --------------------------------------------------------

      final cleanFullName = fullName.trim();

      final cleanMobile = mobile.trim();

      final cleanEmail = email.trim();

      if (cleanFullName.isEmpty) {
        _setUnauthenticated(errorMessage: 'Please enter your full name.');

        return false;
      }

      if (cleanMobile.isEmpty) {
        _setUnauthenticated(errorMessage: 'Please enter your mobile number.');

        return false;
      }

      if (cleanEmail.isEmpty) {
        _setUnauthenticated(errorMessage: 'Please enter your email address.');

        return false;
      }

      if (password.trim().isEmpty) {
        _setUnauthenticated(errorMessage: 'Please enter a password.');

        return false;
      }

      // --------------------------------------------------------
      // Register user
      // --------------------------------------------------------

      final registration = await _authRepository.register(
        fullName: cleanFullName,
        mobile: cleanMobile,
        email: cleanEmail,
        password: password,
      );

      // --------------------------------------------------------
      // Registration does not automatically authenticate.
      // Passwords are no longer needed once the server has accepted
      // the registration; drop the in-memory draft immediately.
      // --------------------------------------------------------

      _registrationDraft = null;
      _registrationMaskedEmail = registration.maskedEmail;
      _registrationDeliveryStatus = registration.deliveryStatus;

      _clearInMemoryState();

      _errorMessage = null;
      _status = AuthStatus.unauthenticated;

      notifyListeners();

      return true;
    } catch (e) {
      _setUnauthenticated(
        errorMessage: _extractErrorMessage(
          e,
          unknownMessage: 'Something went wrong. Please try again.',
        ),
      );

      return false;
    }
  }

  // ============================================================
  // REFRESH FARMER PROFILE
  // ============================================================

  Future<bool> refreshFarmerProfile() async {
    if (!isAuthenticated) {
      return false;
    }

    final generation = AuthSession.currentGeneration;
    _errorMessage = null;

    try {
      final exists = await _onboardingProvider.checkProfileExists();

      if (!AuthSession.isCurrentGeneration(generation)) {
        return false;
      }

      _hasFarmerProfile = exists;

      notifyListeners();

      return exists;
    } catch (e) {
      if (!AuthSession.isCurrentGeneration(generation)) {
        return false;
      }

      _errorMessage = _extractErrorMessage(
        e,
        unknownMessage: 'Something went wrong. Please try again.',
      );

      notifyListeners();

      return false;
    }
  }

  // ============================================================
  // MARK FARMER PROFILE CREATED
  // ============================================================
  //
  // Call this after successful farmer-profile creation.
  //
  // This avoids making another API request immediately after
  // onboarding succeeds.
  // ============================================================

  void markFarmerProfileCreated() {
    _hasFarmerProfile = true;

    _errorMessage = null;

    notifyListeners();
  }

  // ============================================================
  // LOGOUT
  // ============================================================

  Future<void> logout() async {
    _status = AuthStatus.loading;

    _errorMessage = null;

    notifyListeners();

    // Session isolation: immediately advance the generation, drop every
    // in-flight dedup slot, and notify session-scoped providers so no
    // account data or stale responses survive the logout transition.
    AuthSession.reset();
    final generation = AuthSession.currentGeneration;

    await _runBeforeLogoutSafely();

    if (!AuthSession.isCurrentGeneration(generation)) {
      return;
    }

    await _revokeRefreshTokenSafely();

    if (!AuthSession.isCurrentGeneration(generation)) {
      return;
    }

    await _clearStoredTokenSafely();

    if (!AuthSession.isCurrentGeneration(generation)) {
      return;
    }

    _clearInMemoryState();
    _registrationDraft = null;
    _registrationDeliveryStatus = null;
    _registrationMaskedEmail = null;

    _onboardingProvider.reset();

    _status = AuthStatus.unauthenticated;

    notifyListeners();
  }

  // ============================================================
  // CLEAR ERROR
  // ============================================================

  void clearError() {
    if (_errorMessage == null) {
      return;
    }

    _errorMessage = null;

    notifyListeners();
  }

  // ============================================================
  // FARMER PROFILE CHECK
  // ============================================================

  Future<bool> _checkFarmerProfileSafely() async {
    try {
      return await _onboardingProvider.checkProfileExists();
    } catch (_) {
      // --------------------------------------------------------
      // IMPORTANT:
      //
      // A farmer-profile failure must NOT log the user out.
      //
      // Authentication and onboarding are independent states.
      // --------------------------------------------------------

      return false;
    }
  }

  // ============================================================
  // SET LOADING
  // ============================================================

  void _setLoading() {
    _status = AuthStatus.loading;

    _errorMessage = null;

    notifyListeners();
  }

  // ============================================================
  // SET UNAUTHENTICATED
  // ============================================================

  void _setUnauthenticated({String? errorMessage}) {
    _status = AuthStatus.unauthenticated;

    _errorMessage = errorMessage;

    notifyListeners();
  }

  // ============================================================
  // CLEAR IN-MEMORY STATE
  // ============================================================

  void _clearInMemoryState() {
    _user = null;
    _hasFarmerProfile = false;
    _status = AuthStatus.unauthenticated;
    _verificationRequired = false;
    _maskedEmailFromLogin = null;
  }

  // ============================================================
  // BEFORE LOGOUT
  // ============================================================

  Future<void> _runBeforeLogoutSafely() async {
    final callback = onBeforeLogout;

    if (callback == null) {
      return;
    }

    try {
      await callback().timeout(const Duration(seconds: 4));
    } catch (_) {
      // Device-registration cleanup must never block sign-out.
    }
  }

  // ============================================================
  // CLEAR STORED TOKEN
  // ============================================================

  Future<void> _clearStoredTokenSafely() async {
    try {
      await _tokenStorage.deleteToken();
    } catch (_) {
      // Ignore local storage errors.
      //
      // Authentication state is still cleared in memory.
    }
  }

  // ============================================================
  // REVOKE REFRESH TOKEN
  // ============================================================

  Future<void> _revokeRefreshTokenSafely() async {
    try {
      final refreshToken = await _tokenStorage.getRefreshToken();
      if (refreshToken == null || refreshToken.trim().isEmpty) {
        return;
      }
      await _authRepository
          .revokeRefreshToken(refreshToken)
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // Best effort: local logout always proceeds.
    }
  }

  // ============================================================
  // SESSION EXPIRED
  // ============================================================

  /// The refresh credential was definitively rejected (invalid, expired or
  /// revoked). Stored tokens were already cleared by [SessionRefresher].
  void _handleSessionExpired() {
    if (!isAuthenticated && _user == null) {
      return;
    }

    AuthSession.reset();
    _clearInMemoryState();
    _onboardingProvider.reset();
    _errorMessage = 'Your session has expired. Please sign in again.';
    notifyListeners();
  }

  // ============================================================
  // EXTRACT ERROR MESSAGE
  // ============================================================

  String _extractErrorMessage(
    Object error, {
    String unknownMessage = AuthErrorMapper.unknownVerification,
  }) {
    return AuthErrorMapper.messageFor(error, unknownMessage: unknownMessage);
  }
}
