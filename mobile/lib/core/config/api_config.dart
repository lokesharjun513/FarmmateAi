import 'package:flutter/foundation.dart';

class ApiConfig {
  ApiConfig._();

  /// Compile-time environment, e.g. --dart-define=APP_ENV=production.
  static const String _appEnv = String.fromEnvironment('APP_ENV');

  /// Production Render backend. Pinned by [resolveBaseUrl] whenever
  /// APP_ENV=production so a release APK can never accidentally target
  /// localhost or a test server, even if API_BASE_URL is mis-set.
  static const String _productionBaseUrl =
      'https://farmate-ai-api.onrender.com';

  /// Resolves the API base URL for the compile-time environment.
  ///
  /// - APP_ENV=production -> the production Render backend
  ///   (API_BASE_URL is deliberately ignored).
  /// - Any other/missing APP_ENV in a release build -> fails validation
  ///   instead of silently falling back to a development URL.
  /// - Any other/missing APP_ENV in debug/profile -> the API_BASE_URL
  ///   override when provided (e.g. `http://192.168.1.10:8000`),
  ///   otherwise the platform default. Pass the host WITHOUT a path —
  ///   /api/v1 is appended automatically by [normalizeBaseUrl].
  ///
  /// Defaults: web/desktop/iOS simulator use 127.0.0.1; the Android
  /// emulator reaches the host machine's localhost via 10.0.2.2.
  static String get baseUrl => resolveBaseUrl(
    _appEnv,
    const String.fromEnvironment('API_BASE_URL'),
    isReleaseBuild: kReleaseMode,
  );

  @visibleForTesting
  static String resolveBaseUrl(
    String appEnv,
    String override, {
    bool isReleaseBuild = false,
  }) {
    if (appEnv == 'production') {
      final productionUrl = normalizeBaseUrl(_productionBaseUrl);
      validateProductionBaseUrl(productionUrl);
      return productionUrl;
    }
    if (isReleaseBuild) {
      throw StateError(
        'Release builds require --dart-define=APP_ENV=production; '
        'refusing to fall back to a development API URL.',
      );
    }
    final raw = override.isNotEmpty ? override : _localDefault();
    return normalizeBaseUrl(raw);
  }

  /// Production API URLs must be HTTPS and must never target a local host.
  @visibleForTesting
  static void validateProductionBaseUrl(String url) {
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    final isLocalHost =
        host == 'localhost' ||
        host == '0.0.0.0' ||
        host == '::1' ||
        host == '10.0.2.2' ||
        host.startsWith('127.');
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        host.isEmpty ||
        isLocalHost) {
      throw StateError(
        'Production API URL must use HTTPS and a non-local host: $url',
      );
    }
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

  /// Lightweight backend liveness endpoint (outside the `/api/v1` prefix).
  ///
  /// Derived from the configured base URL so a probe can never target a
  /// different host than the app itself.
  static String get healthUrl => '$_apiOrigin/health';

  /// Database-backed readiness endpoint, checked after liveness before the
  /// application declares the backend ready.
  static String get readyUrl => '$_apiOrigin/health/ready';

  static String get _apiOrigin {
    final base = baseUrl;
    final marker = base.toLowerCase().indexOf('/api/v1');
    return marker == -1 ? base : base.substring(0, marker);
  }

  // AI operations may legitimately run up to the backend's 60 second
  // AI_REQUEST_TIMEOUT. Allow a small network/serialization buffer.
  static const Duration aiRequestTimeout = Duration(seconds: 75);
  // Auth
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String me = '/auth/me';
  static const String refresh = '/auth/refresh';
  static const String logout = '/auth/logout';

  // Password reset
  static const String forgotPassword = '/auth/forgot-password';
  static const String verifyResetOtp = '/auth/verify-reset-otp';
  static const String resendResetOtp = '/auth/resend-reset-otp';
  static const String resetPassword = '/auth/reset-password';

  // Email verification (registration)
  static const String verifyEmailOtp = '/auth/verify-email-otp';
  static const String resendEmailOtp = '/auth/resend-email-otp';

  // Locations
  static const String locations = '/locations';
  static String pincodeVillages(String pinCode) {
    return '/locations/pincode/${pinCode.trim()}/villages';
  }

  static String pincodeDetails(String pinCode) {
    return '/locations/pincode/${pinCode.trim()}';
  }

  static String reverseGeocode() => '/locations/reverse';

  static String locationSearch() => '/locations/search';

  static String adminMatch() => '/locations/admin-match';

  // Farmer
  static const String farmerProfile = '/farmer/profile';

  // Farm
  static const String farms = '/farms';

  static String farmDeletionPreview(String farmId) {
    return '/farms/${farmId.trim()}/deletion-preview';
  }

  static String farm(String farmId) {
    return '/farms/${farmId.trim()}';
  }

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

  // In-app notification centre
  static const String notifications = '/notifications';
  static const String notificationsUnread = '/notifications/unread';
  static const String notificationsUnreadCount = '/notifications/unread-count';
  static const String notificationsReadAll = '/notifications/read-all';
  static const String notificationsPreferences = '/notifications/preferences';

  static String notificationRead(String notificationId) {
    return '/notifications/${notificationId.trim()}/read';
  }

  // ============================================================
  // SCHEDULE / TASKS WORKSPACE
  // ============================================================

  static const String scheduleTasks = '/schedule/tasks';

  static String farmTaskSummary(String farmId) {
    return '/schedule/farms/${farmId.trim()}/summary';
  }

  static String farmTimeline(String farmId) {
    return '/schedule/farms/${farmId.trim()}/timeline';
  }

  static String cropSchedule(String cropId) {
    return '/schedule/crops/${cropId.trim()}';
  }

  static String schedulePreview(String cropId) {
    return '/schedule/crops/${cropId.trim()}/preview';
  }

  static String scheduleApply(String cropId) {
    return '/schedule/crops/${cropId.trim()}/apply';
  }

  static String scheduleAiProposal(String cropId) {
    return '/schedule/crops/${cropId.trim()}/ai-proposal';
  }

  static String scheduleAiConfirm(String cropId) {
    return '/schedule/crops/${cropId.trim()}/ai-proposal/confirm';
  }

  static String activitySchedule(String activityId) {
    return '/schedule/activities/${activityId.trim()}';
  }

  static String activityReschedule(String activityId) {
    return '/schedule/activities/${activityId.trim()}/reschedule';
  }

  static String activityReminder(String activityId) {
    return '/schedule/activities/${activityId.trim()}/reminder';
  }

  static String activityScheduleComplete(String activityId) {
    return '/schedule/activities/${activityId.trim()}/complete';
  }

  static String activityScheduleSkip(String activityId) {
    return '/schedule/activities/${activityId.trim()}/skip';
  }

  static String activityRestore(String activityId) {
    return '/schedule/activities/${activityId.trim()}/restore';
  }

  static String activityReopen(String activityId) {
    return '/schedule/activities/${activityId.trim()}/reopen';
  }

  static String activityCorrect(String activityId) {
    return '/schedule/activities/${activityId.trim()}/correct';
  }

  static String activityHistory(String activityId) {
    return '/schedule/activities/${activityId.trim()}/history';
  }

  static String stageStart(String stageId) {
    return '/schedule/stages/${stageId.trim()}/start';
  }

  static String stageReschedule(String stageId) {
    return '/schedule/stages/${stageId.trim()}/reschedule';
  }
}
