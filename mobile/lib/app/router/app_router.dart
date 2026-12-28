import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/confirm_email_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/verify_email_otp_screen.dart';
import '../../features/auth/presentation/screens/verify_otp_screen.dart';
import '../../features/auth/presentation/screens/set_new_password_screen.dart';
import '../../features/auth/presentation/screens/password_changed_screen.dart';
import '../../features/auth/providers/auth_provider.dart';

import '../../features/dashboard/presentation/screens/main_shell_screen.dart';
import '../../features/notifications/presentation/screens/notification_centre_screen.dart';
import '../../features/tasks/presentation/screens/activity_deep_link_screen.dart';

import '../../features/ask_fm/ask_fm_screen.dart';

import '../../features/farm/presentation/screens/add_farm_screen.dart';
import '../../features/farm/presentation/screens/farm_detail_screen.dart';
import '../../features/farm/presentation/screens/edit_farm_screen.dart';

import '../../features/weather/data/models/weather_model.dart';
import '../../features/weather/presentation/screens/weather_detail_screen.dart';
import '../../features/weather/weather_detail_context.dart';

import '../../features/farmer/presentation/screens/edit_profile_screen.dart';
import '../../features/farmer/presentation/screens/profile_tab_screen.dart';

import '../../features/onboarding/screens/post_login_onboarding_screen.dart';

GoRouter createRouter(
  AuthProvider authProvider, {
  Future<void>? restoration,
  VoidCallback? onWelcomeShown,
}) {
  return GoRouter(
    initialLocation: '/',
    refreshListenable: authProvider,

    // ==========================================================
    // REDIRECT
    // ==========================================================
    redirect: (context, state) async {
      if (state.matchedLocation != '/' && restoration != null) {
        await restoration;
      }
      final status = authProvider.status;
      final location = state.matchedLocation;

      // ========================================================
      // ROUTE FLAGS
      // ========================================================

      final isSplash = location == '/';
      final isLogin = location == '/login';
      final isRegister = location == '/register';
      final isConfirmEmail = location == '/confirm-email';

      // Password recovery is reached while logged out, so the recovery
      // routes are part of the unauthenticated whitelist.
      final isForgotPassword =
          location == '/forgot-password' ||
          location == '/verify-email-otp' ||
          location == '/verify-otp' ||
          location == '/set-new-password' ||
          location == '/password-changed';

      final isOnboarding = location == '/onboarding';

      final isWeather = location == '/weather';

      final isDashboard = location == '/dashboard';
      final isEditProfile = location == '/edit-profile';
      final isProfile = location == '/profile';
      final isAddFarm = location == '/add-farm';
      final isFarmDetail = location.startsWith('/farm/');
      final isAskFm = location == '/ask-fm';
      final isActivityDeepLink = location.startsWith('/activity/');
      final isNotifications = location == '/notifications';
      final isTasks = location == '/tasks';

      final isAuthScreen =
          isLogin || isRegister || isConfirmEmail || isForgotPassword;

      // ========================================================
      // SPLASH
      // ========================================================

      if (isSplash) {
        return null;
      }

      // ========================================================
      // WAIT FOR AUTH INITIALIZATION / LOGIN
      // ========================================================

      if (status == AuthStatus.initial || status == AuthStatus.loading) {
        return null;
      }

      // ========================================================
      // AUTHENTICATION STATUS
      // ========================================================

      final isAuthenticated = status == AuthStatus.authenticated;

      // ========================================================
      // NOT AUTHENTICATED
      // ========================================================

      if (!isAuthenticated) {
        if (isAuthScreen) {
          return null;
        }

        return '/login';
      }

      // ========================================================
      // AUTHENTICATED
      //
      // No farmer profile:
      //     → Post-login AI onboarding
      //
      // Farmer profile exists:
      //     → Dashboard
      // ========================================================

      if (!authProvider.hasFarmerProfile) {
        if (isOnboarding) {
          return null;
        }

        return '/onboarding';
      }

      // ========================================================
      // FARMER PROFILE EXISTS
      // ========================================================

      if (isWeather) {
        return null;
      }

      if (isDashboard) {
        return null;
      }

      if (isEditProfile) {
        return null;
      }

      if (isProfile) {
        return null;
      }

      if (isAddFarm) {
        return null;
      }

      if (isFarmDetail) {
        return null;
      }

      if (isAskFm) {
        return null;
      }

      if (isActivityDeepLink || isNotifications || isTasks) {
        return null;
      }

      // ========================================================
      // DEFAULT
      // ========================================================

      return '/dashboard';
    },

    // ==========================================================
    // ROUTES
    // ==========================================================
    routes: [
      // ========================================================
      // SPLASH
      // ========================================================
      GoRoute(
        path: '/',
        builder: (context, state) {
          return SplashScreen(onEntranceComplete: onWelcomeShown);
        },
      ),

      // ========================================================
      // LOGIN
      // ========================================================
      GoRoute(
        path: '/login',
        builder: (context, state) {
          return const LoginScreen();
        },
      ),

      // ========================================================
      // REGISTER
      // ========================================================
      GoRoute(
        path: '/register',
        builder: (context, state) {
          return const RegisterScreen();
        },
      ),

      // ========================================================
      // CONFIRM EMAIL (before account creation)
      // ========================================================
      GoRoute(
        path: '/confirm-email',
        builder: (context, state) {
          return const ConfirmEmailScreen();
        },
      ),

      // ========================================================
      // POST-LOGIN AI ONBOARDING
      //
      // Flow:
      //
      // Login
      //   ↓
      // Location
      //   ↓
      // Language
      //   ↓
      // Experience
      //   ↓
      // Profile Created
      //   ↓
      // Add Farm?   ← we will design this next
      // ========================================================
      GoRoute(
        path: '/onboarding',
        builder: (context, state) {
          return const PostLoginOnboardingScreen();
        },
      ),

      // ========================================================
      // DASHBOARD
      // ========================================================
      GoRoute(
        path: '/dashboard',
        builder: (context, state) {
          return const MainShellScreen(useExistingProviders: true);
        },
      ),

      // ========================================================
      // EDIT PROFILE
      // ========================================================
      GoRoute(
        path: '/edit-profile',
        builder: (context, state) {
          return const EditProfileScreen();
        },
      ),

      // ========================================================
      // PROFILE / SETTINGS
      // ========================================================
      GoRoute(
        path: '/profile',
        builder: (context, state) {
          return const ProfileTabScreen();
        },
      ),

      // ========================================================
      // ADD FARM
      // ========================================================
      GoRoute(
        path: '/add-farm',
        builder: (context, state) {
          final extra = state.extra;
          final isPrimary = extra is Map
              ? extra['isPrimary'] as bool? ?? true
              : true;

          return AddFarmScreen(isPrimary: isPrimary);
        },
      ),

      // ========================================================
      // ASK FM
      // ========================================================
      GoRoute(
        path: '/ask-fm',
        builder: (context, state) {
          return const AskFMScreen();
        },
      ),

      // ========================================================
      // FARM DETAIL
      // ========================================================
      GoRoute(
        path: '/farm/:farmId',
        builder: (context, state) {
          return FarmDetailScreen(farmId: state.pathParameters['farmId'] ?? '');
        },
      ),

      // ========================================================
      // ACTIVITY DEEP LINK (from a notification tap)
      // ========================================================
      GoRoute(
        path: '/activity/:activityId',
        builder: (context, state) {
          return ActivityDeepLinkScreen(
            activityId: state.pathParameters['activityId'] ?? '',
          );
        },
      ),

      // ========================================================
      // TASKS TAB / NOTIFICATION CENTRE (notification destinations)
      // ========================================================
      GoRoute(
        path: '/tasks',
        builder: (context, state) {
          return const MainShellScreen(
            useExistingProviders: true,
            initialTabIndex: 4,
          );
        },
      ),

      GoRoute(
        path: '/notifications',
        builder: (context, state) {
          return NotificationCentreScreen(
            onOpenActivity: (activityId) =>
                Future<void>.sync(() => context.go('/activity/$activityId')),
          );
        },
      ),

      // ========================================================
      // EDIT FARM
      // ========================================================
      GoRoute(
        path: '/farm/:farmId/edit',
        builder: (context, state) {
          return EditFarmScreen(farmId: state.pathParameters['farmId'] ?? '');
        },
      ),

      // ========================================================
      // WEATHER DETAILS
      // ========================================================
      GoRoute(
        path: '/weather',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final latitude = extra?['latitude'];
          final longitude = extra?['longitude'];
          return WeatherDetailScreen(
            initialContext: extra != null
                ? WeatherDetailContext(
                    latitude: latitude is num ? latitude.toDouble() : null,
                    longitude: longitude is num ? longitude.toDouble() : null,
                    label: extra['label']?.toString() ?? '',
                    source:
                        WeatherDetailSource.values
                            .where((source) => source.name == extra['source'])
                            .firstOrNull ??
                        WeatherDetailSource.farm,
                    farmName: extra['farmName']?.toString(),
                    onWeatherUpdated:
                        extra['onWeatherUpdated']
                            as void Function(CurrentWeatherModel)?,
                  )
                : null,
          );
        },
      ),

      // ========================================================
      // FORGOT PASSWORD
      // ========================================================
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) {
          final args = state.extra as Map<String, dynamic>?;
          return ForgotPasswordScreen(
            initialIdentifier: args?['email']?.toString() ?? '',
          );
        },
      ),

      // ========================================================
      // VERIFY EMAIL OTP (Registration)
      // ========================================================
      GoRoute(
        path: '/verify-email-otp',
        builder: (context, state) {
          final args = state.extra as Map<String, dynamic>?;
          // masked_email: server-authoritative delivery destination.
          // login_identifier: the identifier used to sign in (for resend/verify
          // API calls). The identifier is stored separately so it is never
          // conflated with the display destination.
          return VerifyEmailOtpScreen(
            initialEmail: args?['login_identifier']?.toString() ?? '',
            maskedEmail: args?['masked_email']?.toString(),
            deliveryStatus: args?['delivery_status']?.toString(),
            initialCodeSent: args?['code_sent'] != false,
          );
        },
      ),

      // ========================================================
      // VERIFY OTP
      // ========================================================
      GoRoute(
        path: '/verify-otp',
        builder: (context, state) {
          final args = state.extra as Map<String, dynamic>?;
          return VerifyOtpsScreen(
            initialEmail:
                args?['identifier']?.toString() ??
                args?['email']?.toString() ??
                '',
            maskedEmail: args?['masked_email']?.toString(),
            deliveryStatus: args?['delivery_status']?.toString(),
          );
        },
      ),

      // ========================================================
      // SET NEW PASSWORD
      // ========================================================
      GoRoute(
        path: '/set-new-password',
        builder: (context, state) {
          final args = state.extra as Map<String, dynamic>?;
          return SetNewPasswordScreen(
            resetToken: args?['reset_token']?.toString() ?? '',
            expiresAt: args?['expires_at']?.toString() ?? '',
            email: args?['email']?.toString() ?? '',
          );
        },
      ),

      // ========================================================
      // PASSWORD CHANGED
      // ========================================================
      GoRoute(
        path: '/password-changed',
        builder: (context, state) {
          final args = state.extra as Map<String, dynamic>?;
          return PasswordChangedScreen(email: args?['email']?.toString() ?? '');
        },
      ),
    ],
  );
}
