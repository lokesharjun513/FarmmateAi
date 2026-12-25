# FarmMate AI 1.0.4+6 — Android branding and first launch

Project root: `D:\Projects\Farmate_AI`. Paths below are relative to this root.

## Findings

The Android icon already matched the dashboard. The legacy startup drawable was blank, auth drew an independent leaf and dot, and onboarding used a sparkle. The About row was a placeholder. The dashboard and Intelligence already shared the mark, but switched its gradient in dark mode.

The original artwork is the `DashboardIconRole.brandLogo` mapping in `mobile/lib/features/dashboard/presentation/widgets/dashboard_icons.dart` (`Icons.grass_rounded`, Material Icons U+F7BE) with the light paddy gradient from `mobile/lib/app/theme/dashboard_tokens.dart`. The original `FarmMateBrandTile` moved from `liquid_header.dart` to the shared widget below. There is no independent Flutter logo PNG. Android continues to use `@mipmap/ic_launcher` and `@mipmap/ic_launcher_round`.

FCM registration asked for notification permission on authenticated startup and resume. The dashboard deliberately checked location without prompting; automatic requests were tied to onboarding, which established users bypass. A denied device-weather lookup was cached. Android now sequences optional foreground location and notifications before completing navigation, remembers decisions independently, and checks permissions silently on resume. The weather card retries a blocked lookup after access becomes available. Voice dictation owns the microphone prompt.

## Changed files

- `mobile/pubspec.yaml` — build 5 to 6.
- `mobile/android/app/src/main/res/drawable/launch_background.xml`, `mobile/android/app/src/main/res/values/styles.xml`, `mobile/android/app/src/main/res/values-night/styles.xml`; removed the blank override `mobile/android/app/src/main/res/drawable-v21/launch_background.xml`.
- `mobile/lib/shared/widgets/farm_mate_brand_tile.dart`, `mobile/lib/shared/widgets/ai_chat_bubble.dart`, `mobile/lib/features/ask_fm/intelligence_orb.dart`.
- `mobile/lib/features/auth/presentation/widgets/auth_widgets.dart`, `mobile/lib/features/auth/presentation/screens/password_changed_screen.dart`, `mobile/lib/features/onboarding/screens/post_login_onboarding_screen.dart`, `mobile/lib/features/farmer/presentation/screens/profile_tab_screen.dart`.
- `mobile/lib/features/dashboard/presentation/liquid/liquid_header.dart`, `mobile/lib/features/dashboard/presentation/widgets/dashboard_header.dart`, `mobile/lib/features/dashboard/presentation/liquid/liquid_dashboard_screen.dart`, `mobile/lib/features/dashboard/presentation/liquid/liquid_weather_card.dart`.
- `mobile/lib/main.dart`, `mobile/lib/core/startup_permissions.dart`, `mobile/lib/app/localization/strings/onboarding_strings.dart`, `mobile/lib/features/weather/providers/weather_carousel_provider.dart`.
- `mobile/lib/features/notifications/services/push_messaging_client.dart`, `mobile/lib/features/notifications/services/push_notification_service.dart`.
- `mobile/test/startup_permissions_test.dart`, `mobile/test/home_weather_fallback_test.dart`, `mobile/test/add_farm_form_test.dart`, `mobile/test/onboarding_lifecycle_test.dart`, `mobile/test/push_notification_service_test.dart`.
- `mobile/test/goldens/goldens/login_light.png`, `mobile/test/goldens/goldens/login_dark.png`, `mobile/test/goldens/goldens/liquid_header_dark.png`. Pixel differences were confined to the logo area.
- `docs/development/AI_AGENT_CONTEXT.md`, `docs/features/COMPLETE_FEATURES.md`, `docs/features/FEATURE_MATRIX.md`, and this report.

## Verification evidence

The [Flutter widget captures](../screenshots/Brand_1.0.4_6/widgets/) use test data and simulated voice input, not a live user session. They cover light and dark versions of the loading screen, permission explanation, login, registration, verification, password recovery, onboarding, Intelligence welcome and answer, and listening screen.

Flutter analysis: no issues. Full regression rerun: **1,063 passed**. The first run had three obsolete branding baselines and three farm onboarding tests whose location fake did not implement the new silent access check. Updated only those baselines and the simulated access state. Separate widget capture run: 20 passed. Some button text in widget captures uses the test font.

## Production installation

- Cleaned, resolved dependencies and built `--release --target-platform android-arm64 --dart-define=APP_ENV=production`. The build shell ended before the Flutter output-copy confirmation. The signed Gradle output `mobile/build/app/outputs/apk/release/app-release.apk` was copied to `mobile/build/app/outputs/flutter-apk/app-release.apk`.
- `com.example.mobile`, FarmMate AI, 1.0.4 (6), 25,569,172 bytes. ARM64 app and engine. Signing certificate SHA-256 `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` matches build 5.
- Local and installed APK SHA-256: `ed300d77049959965c69ae20a66a379d3d73d0b33d895872cd92651c3eee638e`. The owner removed build 5 before installation. `adb install -r` succeeded as a fresh install; the previous session was no longer present.
- All ten packaged launcher bitmaps matched the existing source pixels; the adaptive foreground matched the dashboard glyph. [Extracted standard and round icons](../screenshots/Brand_1.0.4_6/APK/). The compiled splash references the existing icon in the launch drawable and Android 12+ day/night themes.
- RMX3031: [native splash](../screenshots/Brand_1.0.4_6/RMX3031/native-splash.png), [location explanation](../screenshots/Brand_1.0.4_6/RMX3031/location-explanation.png), [login](../screenshots/Brand_1.0.4_6/RMX3031/login.png). [Android events](../screenshots/Brand_1.0.4_6/RMX3031/permission-order.txt) show the location dialog finished at 13:57:27.684, and notifications opened at 13:57:27.786. [Permission state](../screenshots/Brand_1.0.4_6/RMX3031/permissions.txt): foreground fine/coarse location and notifications granted; microphone unrequested. No camera or background location permission in the APK. Approximate-only, denial, settings and disabled services were not exercised on this phone.
- Production `https://farmate-ai-api.onrender.com/api/v1`: `/auth/me` returned the expected 401 without credentials. `/health/ready` recovered from 502 to 200, database connected. IPv4-bound request from `172.20.10.2` also returned 200. RMX3031 (`172.20.10.3`) pinged the PC with 0% packet loss. No service was listening at `172.20.10.2:8000`.
