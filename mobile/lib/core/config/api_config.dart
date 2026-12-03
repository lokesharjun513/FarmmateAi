import 'package:flutter/foundation.dart';

class ApiConfig {
  ApiConfig._();

  /// Compile-time environment, e.g. --dart-define=APP_ENV=production.
  static const String _appEnv = String.fromEnvironment('APP_ENV');

  /// Production Render backend. Pinned by [resolveBaseUrl] whenever
  /// APP_ENV=production so a release APK can never accidentally target
  /// localhost or a test server, even if API_BASE_URL is mis-set.
  static const String _productionBaseUrl = 'https://farmate-ai-api.onrender.com';

  /// Resolves the API base URL for the compile-time environment.
  ///
  /// - APP_ENV=production → the production Render backend
  ///   (API_BASE_URL is deliberately ignored).
  /// - Any other/missing APP_ENV → the API_BASE_URL override when
  ///   provided (e.g. `http://192.168.1.10:8000`), otherwise the
  ///   platform default. Pass the host WITHOUT a path — /api/v1 is
  ///   appended automatically by [normalizeBaseUrl].
  ///
  /// Defaults: web/desktop/iOS simulator use 127.0.0.1; the Android
  /// emulator reaches the host machine's localhost via 10.0.2.2.
  static String get baseUrl =>
      resolveBaseUrl(_appEnv, const String.fromEnvironment('API_BASE_URL'));

  @visibleForTesting
  static String resolveBaseUrl(String appEnv, String override) {
    if (appEnv == 'production') {
      return normalizeBaseUrl(_productionBaseUrl);
    }
    final raw = override.isNotEmpty ? override : _localDefault();
    return normalizeBaseUrl(raw);
  }

  static String _localDefault() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  /// Ensures the API base URL ends in exactly one `/api/v1` prefix.
  /// Strips trailing slashes and leaves already-prefixed URLs unchanged.
  @visibleForTesting
  static String normalizeBaseUrl(String url) {
    var trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (!trimmed.toLowerCase().endsWith('/api/v1')) {
      trimmed = '$trimmed/api/v1';
    }
    return trimmed;
  }


  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration sendTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 15);

  // AI operations may legitimately run up to the backend's 60 second
  // AI_REQUEST_TIMEOUT. Allow a small network/serialization buffer.
  static const Duration aiRequestTimeout = Duration(seconds: 75);
  // Auth
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String me = '/auth/me';

  // Password reset
  static const String forgotPassword = '/auth/forgot-password';
  static const String verifyResetOtp = '/auth/verify-reset-otp';
  static const String resendResetOtp = '/auth/resend-reset-otp';
  static const String resetPassword = '/auth/reset-password';

  // Farmer
  static const String farmerProfile = '/farmer/profile';

  // Farm
  static const String farms = '/farms';

  // Crop seasons
  static const String cropSeasons = '/crop-seasons';
  static const String activeCropSeasons = '/crop-seasons/active';
  static const String activeCropSeasonsAcrossFarms = '/crop-seasons/active/all';
  static const String plannedCropSeasons = '/crop-seasons/planned';
  static const String harvestedCropSeasons = '/crop-seasons/harvested';
  static const String cancelledCropSeasons = '/crop-seasons/cancelled';
  static const String latestCropSeason = '/crop-seasons/latest';

  // Crop planning
  static const String cropRecommendation = '/crop-recommendation';
  static const String cropStages = '/crop-stages';
  static const String activities = '/activities';

  static String cropSeason(String cropSeasonId) {
    return '/crop-seasons/${cropSeasonId.trim()}';
  }

  static String cropSeasonStart(String cropSeasonId) {
    return '${cropSeason(cropSeasonId)}/start';
  }

  static String cropSeasonHarvest(String cropSeasonId) {
    return '${cropSeason(cropSeasonId)}/complete';
  }

  static String cropSeasonCancel(String cropSeasonId) {
    return '${cropSeason(cropSeasonId)}/cancel';
  }

  static String cropStageComplete(String stageId) {
    return '/crop-stages/${stageId.trim()}/complete';
  }

  static String cropStageSkip(String stageId) {
    return '/crop-stages/${stageId.trim()}/skip';
  }

  static String activityStart(String activityId) {
    return '/activities/${activityId.trim()}/start';
  }

  static String activityComplete(String activityId) {
    return '/activities/${activityId.trim()}/complete';
  }

  static String activitySkip(String activityId) {
    return '/activities/${activityId.trim()}/skip';
  }

  static String activity(String activityId) {
    return '/activities/${activityId.trim()}';
  }

  static String cropPlanGenerate(String cropSeasonId) {
    return '/crop-planner/${cropSeasonId.trim()}/generate';
  }

  // Onboarding
  static const String onboardingNext = '/onboarding/next';

  // Weather
  static const String weatherCurrent = '/weather/current';

  // Dashboard
  static const String dashboard = '/dashboard';

  // Ask FM
  static const String askFm = '/ask-fm';

  // Push notifications
  static const String deviceTokens = '/notifications/devices';

  static String deviceToken(String fid) {
    return '/notifications/devices/${Uri.encodeComponent(fid.trim())}';
  }

}
