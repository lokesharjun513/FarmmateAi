# FarmMate AI · 1.0.4+8 — Full-Screen, Splash, Onboarding and Open UI Phase 1

**Scope:** Android and Flutter P0 + P1. The observations below distinguish the installed release candidate from subsequent local fixes.

## Selected Open UI references and design rationale

| Reference | Source app | Applied idea | Rejected parts |
|---|---|---|---|
| [Threads Splash Logo Animation (1606136448)](https://github.com/21ar/open-ui/blob/main/guides/references/1606136448/DESIGN.md) | Threads | Restrained centered mark reveal with concentric rings | Stroke-draw custom logo animation (official mark unchanged) |
| [Opal Splash Logo Reveal (1665044104)](https://github.com/21ar/open-ui/blob/main/guides/references/1665044104/DESIGN.md) | Opal | Mark → wordmark → natural handoff to the app, no artificial delay | Blur dissolve and decorative morph |
| [Bevel Intelligence Feature Cards Pop (1207759160)](https://github.com/21ar/open-ui/blob/main/guides/references/1207759160/DESIGN.md) | Bevel | Staggered floating feature chips around onboarding hero (32 ms, capped) | Floating decorative glow |
| [Bevel Onboarding Continue Page Transition (1912445398)](https://github.com/21ar/open-ui/blob/main/guides/references/1912445398/DESIGN.md) | Bevel | Directional, interruptible step transitions and progress indicator | Carousel card spring overshoot |
| [Dayrise Onboarding (1128074908)](https://github.com/21ar/open-ui/blob/main/guides/references/1128074908/DESIGN.md) | Dayrise | Simple, readable step cards with clear CTA | Simulated widget charts |
| [Google Photos Feature Intro Swipe (1807894780)](https://github.com/21ar/open-ui/blob/main/guides/references/1807894780/DESIGN.md) | Google Photos | Synchronized copy and tonal depth | Full-bleed photography and perimeter glow |
| [Apple Weather Watch Scroll (1109437125)](https://github.com/21ar/open-ui/blob/main/guides/references/1109437125/DESIGN.md) | Apple Weather | Scroll-linked header scrim and metric anchoring | 12-hour circular dial |
| [Airbnb Review Button Morph on Scroll (1294438621)](https://github.com/21ar/open-ui/blob/main/guides/references/1294438621/DESIGN.md) | Airbnb | Pinned controls keep contrast while content scrolls | Button morph |
| [Joi Pricing Plan Accordion (1191553532)](https://github.com/21ar/open-ui/blob/main/guides/references/1191553532/DESIGN.md) | Joi | Responsive metric layout without clipping at narrow widths / large text | Pricing accordion |
| [Todo CLI Task Complete (1234517672)](https://github.com/21ar/open-ui/blob/main/guides/references/1234517672/DESIGN.md) | Todo CLI | Ordered, restrained progress update on commitment | Neon glow/ticker |
| [Monogram Keyboard Icon → Chat Input (1537470026)](https://github.com/21ar/open-ui/blob/main/guides/references/1537470026/DESIGN.md) | Monogram | Stable composer docking and focus/keyboard continuity | Pill-to-dock morph |
| [Family Bottom Navigation (1975833472)](https://github.com/21ar/open-ui/blob/main/guides/references/1975833472/DESIGN.md) | Family | Directional 240 ms transitions (applied globally) | Sliding pill (curved nav preserved) |

Full interaction anatomy and the original P0/P1 audit remain in [OPEN_UI_INTERACTION_AUDIT.md](OPEN_UI_INTERACTION_AUDIT.md).

Reference review used public guide text, metadata and posters. The gallery required sign-in; source videos were not inspected frame by frame. The implementation uses existing FarmMate components and icons.

## P0 + P1 implementation

### P0 · Weather detail
- `mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart`: scroll-linked tinted `SliverAppBar` scrim driven by a `ValueNotifier` (no rebuild of the route or `BackdropFilter`), using the theme's own top palette color; status-bar contrast preserved.
- Responsive primary measurements, additional conditions and range metrics with `MediaQuery.textScalerOf` thresholds; three columns → two + one → single column. Removed ellipsis on metric labels; `FittedBox(scaleDown)` on values prevents overflow at 200% text scale.
- `mobile/lib/features/weather/widgets/weather_widgets.dart`: sunrise/sunset labels wrap when they cannot fit on one line. At 200% the former row overflowed by 66 logical pixels in the English, Telugu and Hindi fixtures. Nested horizontal forecasts no longer drive the vertical scrim.

### P1 · Intelligence composer
- `mobile/lib/features/ask_fm/ask_fm_screen.dart`: fixed composer height cap (112/176 dp) instead of a fraction of the shrinking keyboard viewport; header hidden on keyboard inset rather than a height threshold; focus listener snaps the latest message into view immediately; multiline input, voice and send unchanged.
- `mobile/lib/features/ask_fm/voice_screen.dart`: light system icons over the dark voice surface, including in Light mode. The composer reads the view inset because the parent Scaffold consumes the inherited bottom inset.

### P1 · Task completion feedback
- `mobile/lib/features/tasks/presentation/screens/activity_details_screen.dart`: `HapticFeedback.mediumImpact()` only on confirmed local enqueue; `heavyImpact()` on failure; duplicate taps blocked by `_busy`; optimistic status only after enqueue succeeds. Subtle 240 ms completion icon scale in `_Hero`.
- `mobile/lib/features/tasks/presentation/widgets/farm_progress_card.dart`: progress tween normalized to `FarmMotion.standard` (240 ms, `easeOutCubic`, zero for reduced motion).

### P1 · Page transitions
- `mobile/lib/app/theme/farm_motion.dart`: `easeOutCubic` forward, `easeIn` reverse (`reverseCurve` corrected), interruptible `CurvedAnimation`/`FadeTransition`/`SlideTransition`, reduced-motion bypass.
- `mobile/android/app/src/main/AndroidManifest.xml`: `android:enableOnBackInvokedCallback="true"` for Android 13+ predictive back; existing `PopScope` flows preserved.

## Full-screen experience

- `mobile/lib/main.dart`: `SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)` at startup; `AnnotatedRegion<SystemUiOverlayStyle>` resolved from `ThemeMode` (not the enclosing theme) with transparent status/navigation bars and light/dark icon brightness.
- `mobile/lib/features/auth/presentation/widgets/auth_widgets.dart` and `mobile/lib/features/dashboard/presentation/liquid/liquid_dashboard_screen.dart` now keep the navigation bar transparent in route-specific overrides. Weather applies its own icon brightness and protects the end of the scrollable content with `SliverSafeArea`.
- `mobile/android/app/src/main/res/values/styles.xml` and `values-night/styles.xml`: native splash and normal window backgrounds set to `#FFF3F6F4` / `#FF0E1411`, matching light/dark app surfaces and avoiding a white flash.
- `mobile/android/app/src/main/res/drawable/launch_background.xml` uses the same day/night color resource on older Android versions.
- `mobile/lib/features/auth/presentation/screens/splash_screen.dart`: `immersiveSticky` on splash, restored to `edgeToEdge` on dispose. The existing floating curved navigation still gives way to the keyboard.

## Splash redesign

- Single 240 ms `easeOutCubic` entrance of the unchanged `FarmMateBrandTile`, concentric rings, wordmark and tagline; no repeating breathing or fake progress spinner.
- The tile is visible from the first Flutter frame. Only the copy fades in. Navigation runs after layout, once the route is current, auth is settled and the entrance completes. The router waits for the startup gate before reaching `/dashboard`, `/onboarding` or `/login`.

## Onboarding redesign

- `mobile/lib/features/onboarding/screens/post_login_onboarding_screen.dart` and `mobile/lib/app/localization/strings/onboarding_strings.dart`: four progress segments with matching English, Telugu and Hindi labels. Both directions animate to full opacity from opposite sides. The 48 dp Back control delegates farm-form dismissal to its discard flow. The choice sheet scrolls at large text sizes.
- All fields, validation, state retention, location-before-notifications ordering, optional skips and backend contracts preserved.

## Device performance

RMX3031, Android 13, 1080 × 2400, three-button navigation. Each run used six alternating 510 ms dashboard swipes at x=505, y=1760 ↔ 650. Actual presentation timestamps came from SurfaceFlinger’s Flutter BLAST layer. Intervals are calculated within each swipe. These are display intervals, not Dart build or raster durations.

| Release / run | Intervals | Median ms | p95 ms | >25 ms |
|---|---:|---:|---:|---:|
| Build 7 baseline | 412 | 16.911 | 17.034 | 1 (0.24%) |
| [8 run 1](../screenshots/Experience_1.0.4_8/performance/after/run1.json) | 424 | 16.930 | 17.107 | 13 (3.07%) |
| [8 run 2](../screenshots/Experience_1.0.4_8/performance/after/run2.json) | 465 | 16.929 | 17.085 | 7 (1.51%) |
| [8 run 3](../screenshots/Experience_1.0.4_8/performance/after/run3.json) | 403 | 16.935 | 17.082 | 7 (1.74%) |
| Build 8 pooled | 1,292 | 16.932 | 17.089 | 27 (2.09%) |

Typical timing was similar, but longer intervals increased in every run. The longest was 50.951 ms. The baseline was one sample; account content and thermal conditions were not held constant across builds. This does not establish a speedup or isolate the cause. These measurements are for the installed `effc20d3…` candidate, before the last accessibility, routing and input fixes.

## Evidence

- [Before](../screenshots/Experience_1.0.4_8/before/) includes prior build 7 weather images and early build 8 dark-bar captures. [Device screens](../screenshots/Experience_1.0.4_8/performance/after/) show dashboard, farms, crops, tasks and Intelligence. Names and locations are masked.
- [Weather detail](../screenshots/Experience_1.0.4_8/device/weather-detail-dark-top.png), [pinned header](../screenshots/Experience_1.0.4_8/device/weather-scrolled-scrim.png), [keyboard](../screenshots/Experience_1.0.4_8/device/composer-keyboard.png). [Hourly forecast](../screenshots/Experience_1.0.4_8/recordings/weather-hourly.gif) and [composer](../screenshots/Experience_1.0.4_8/recordings/composer.gif) are low-rate ADB screenshot sequences from the installed candidate. The device lacks `screenrecord`; use these for state changes, not animation timing. The keyboard capture revealed a header that stayed visible, corrected subsequently.
- [Light/dark fixtures](../screenshots/Experience_1.0.4_8/widgets/) show splash, location denial, language, experience, farm setup, choice sheet and form. [Light launch](../screenshots/Experience_1.0.4_8/recordings/splash-light.gif), [dark launch](../screenshots/Experience_1.0.4_8/recordings/splash-dark.gif), [light onboarding](../screenshots/Experience_1.0.4_8/recordings/onboarding-light.gif), [dark onboarding](../screenshots/Experience_1.0.4_8/recordings/onboarding-dark.gif) use actual Flutter test frames at 40 ms increments with pauses at selections. These start at the Flutter frame, exclude Android’s native splash, and use fake services and test fonts.

## Verification

- `flutter test --no-pub --concurrency=3 -r expanded`: **1,083 passed** in 9:10. Includes a storage exception after two rapid completion taps, retry, retained multiline draft/focus across 150/320/490 dp insets, 48 dp Android tap-target checks at 200%, Back with retained selections, reduced-motion routing, and localized weather. This run started before the final system-bar and label edits.
- Two isolated Flutter capture cases passed. All six GIFs decoded, including 15 frames per splash and 47 frames per onboarding sequence. `git diff --check` found no whitespace errors in the reviewed changes.

- `mobile/pubspec.yaml`: 1.0.4+8. Built with `flutter build apk --release --target-platform android-arm64 --dart-define=APP_ENV=production --no-pub`. Package `com.example.mobile`, endpoint `https://farmate-ai-api.onrender.com/api/v1`.
- The Owner upgrade from build 7 used `adb install -r`. The installed candidate matched local SHA-256 `effc20d35814e82355dc7711a525c88a1e73ae0ff630847670216968fc304c2c` (25,569,204 bytes). [Package state](../screenshots/Experience_1.0.4_8/device/after-upgrade.txt) retained first install `2026-12-24 13:56:47`. The authenticated dashboard loaded without onboarding. Existing microphone, foreground location and notification grants remained present.
- Temporary Android user 10 started the package in the background with [independent ungranted permissions](../screenshots/Experience_1.0.4_8/device/isolated-grants.txt). Android profile setup was incomplete. No foreground fresh-install walkthrough was recorded. User 10 was removed and `pm list users` confirmed only Owner remained. [Earlier build 6 permission order](../screenshots/Brand_1.0.4_6/RMX3031/permission-order.txt) is historical evidence only.
- Regression coverage: `mobile/test/phase1_openui_test.dart`, `mobile/test/onboarding_lifecycle_test.dart`, `mobile/test/ask_fm_test.dart`, `mobile/test/activity_details_revision_test.dart` and existing startup, voice and queue tests. Backend, API, database and deployment work were outside this change.
- Device limits: Android predictive gesture previews and alternate cutout/navigation layouts were not verified on the three-button phone. No production task was completed and no production farm was submitted. Physical haptics and live voice recognition were not measured.
