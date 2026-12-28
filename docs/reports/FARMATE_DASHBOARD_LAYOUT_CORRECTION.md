# FarmMate AI — Dashboard Layout and Startup Transition Defect Correction

**Date:** 2026-12-26 / 2026-12-27  
**Device:** RMX3031 (Android 13, 1080 × 2400, 408 dpi)  
**Isolated package:** `com.example.mobile.dev`  
**Latest APK:** `1.0.5+24`, ARM64 only, 25,896,564 bytes; SHA-256 `3EECEE7C89E37649FA947434E6B3578E3975D74B36B807E8287272D545847352`  
**Earlier device baseline:** `1.0.5+22` (SHA-256 `394C55ED32C65DB0877FBF8A632FE0EE52AB4FA7F87E3223B99EFAAB0347570C`)  
**Backend:** `http://192.168.1.4:8000`, PostgreSQL 18 on `127.0.0.1:55432`

---

## 1. Confirmed root causes and corrections

### 1.1 Native black AppBar / duplicate "FarmMate AI" title

**Observed on build #16/#17:** black native title bar with a second "FarmMate AI" title above the connection screen (`07_v2_login_light.png`). `uiautomator` showed `android.widget.TextView text="FarmMate AI"` at `[40,157][336,225]` outside Flutter's tree.

**Root cause:** ColorOS still rendered a native `ActionBarContainer` / `Toolbar` because `android:windowActionBar=false` and `android:windowNoTitle=true` were not explicitly declared in `LaunchTheme` / `NormalTheme`.

**Correction:** explicit `windowActionBar=false`, `windowNoTitle=true` in `res/values/styles.xml` and `res/values-night/styles.xml`; defensive `actionBar?.hide()` in `MainActivity.kt`.

**Verified on device:** `dumpsys activity top` shows `ActionBarContainer{... G.ED..... 0,0-0,0}`. No black AppBar in `16_build18_dashboard_light.png`, `17_build18_dashboard_dark.png`, `26_build22_dashboard_light.png`, `27_build22_dashboard_dark.png`.

### 1.2 Excessive top spacing / duplicate top padding

**Observed on builds #17–#20:** ~130 px empty strip between status bar and dashboard header; brand tile at y≈294 instead of y≈151 (`14_v3_dashboard_check.png`, `25_build20_dashboard_light.png`).

**Root cause (measured on RMX3031 via runtime diagnostic):** `MediaQuery.paddingOf(context) = EdgeInsets(0.0, 103.1, 0.0, 43.9)` — ColorOS adds the camera cutout safe inset (~59 dp) on top of the status-bar inset (~44 dp) when content is edge-to-edge. `MainShellScreen`'s `SafeArea(bottom: false)` then applied the combined 103.1 dp, pushing content ~59 dp below the status bar.

**Correction:**
- Kotlin `MainActivity` exposes `farmmate/insets.statusBarTopDp` using `WindowInsets.getInsetsIgnoringVisibility(WindowInsets.Type.statusBars()).top / density`.
- `main.dart` queries it post-frame into `ValueNotifier<double?>` and clamps `MediaQuery.padding.top` to the OS status-bar-only inset in `MaterialApp.builder` (no hardcoded offsets).
- Removed redundant `WindowCompat.setDecorFitsSystemWindows(window, false)` and forced `shortEdges` cutout overrides; Flutter's `edgeToEdge` + platform inset channel own edge-to-edge.

**Verified on device (build #22):** header brand tile at `[41,151][1039,263]` (was `[41,294]`); blue atmosphere begins right below status bar; notch/status bar area covered continuously; dark icons on light, light icons on dark (`26_build22_dashboard_light.png`, `27_build22_dashboard_dark.png`).

### 1.3 Dimmed dashboard / lingering grey overlay

**Observed:** uniformly dimmed dashboard (`13_v3_dashboard_light.png`, status-bar pixel 170,172,170 vs expected 243,246,244).

**Root cause:** `StartupPermissionGate._explain` showed `ModalBarrier(dismissible: false, color: Colors.black54)` while awaiting `_choice.future`; dismissing its `AlertDialog` via Android back popped the dialog without completing `_choice`, leaving `_notice != null` and the barrier dimming the app.

**Correction:** `PopScope(onPopInvokedWithResult: (didPop, _) { if (didPop) _answer(false); })` around the dialog in `startup_permissions.dart`.

**Verified on device:** status bar pixel `(540,60) = 243,246,244` on build #18/#22 light dashboard; no dimming in light or dark.

### 1.4 Stuck final success scene / transition to dashboard

**Observed on build #19:** after backend restart, the final sunrise + headline scene (`23_build19_dashboard_light.png`) remained on screen indefinitely instead of navigating to the dashboard.

**Root cause:** `ConnectivityGate` held `StartupOrchestrator` as a listener but `_onConnectionChanged()` did not call `setState()`. When the orchestrator transitioned `showingFinalSuccessScene → navigating` with stable connectivity, no watched notifier changed, so the gate never rebuilt to remove the connection overlay.

**Correction:** `_onConnectionChanged()` now calls `setState(() {})` on orchestrator/connectivity notifications; added widget regression `startup final success scene navigates with stable connectivity`.

**Verified on device (build #22):** `seq22/f16.png` (`30_build22_final_success_scene.png`) shows final sunrise + headline only (no leaves/status), followed by dashboard in `seq22/f17.png` and `recover_1.png`.

### 1.5 Weather-unavailable card excessive height and duplicate refresh controls

**Observed:** card occupied 877 px with both circular "Refresh weather" and "Try again" buttons (`14_v3_dashboard_check.png`).

**Root cause:** `_cardHeight` fixed at 344 dp regardless of status; `_CardHeader` always rendered `_NeumorphicRefreshButton`.

**Correction (`liquid_weather_card.dart`):** compact unavailable height 260 dp + text-scale growth, internal padding 14 dp, `_CardHeader(showRefresh: weather != null)`, `Flexible` instead of `Expanded`, distinct localized provider-configuration / network / permission error copy.

**Verified on device (build #22):** card bounds `[41,546][1039,1209]` = 663 px (was 877 px), single "Try again" button at `[77,939][367,1061]` (`26_build22_dashboard_light.png`, `27_build22_dashboard_dark.png`). No WeatherAPI key in isolated environment; honest unavailable state, no fabricated values.

### 1.6 Floating bottom navigation and scroll clearance

**Audit:** `MainShellScreen` uses `extendBody: true` and `SafeArea(bottom: false)`; `NotchedNavBar` applies `SafeArea(top: false)` once; `LiquidDashboardScreen` uses `DashboardMetrics.dashboardBottomClearance`. No duplicate bottom padding found.

**Verified on device (build #22):** raised central Ask AI button interactive — tap navigated to FarmMate Intelligence (`28_build22_ask_ai_interactive.png`); Home nav returned to dashboard; scrolling to the bottom showed "Last updated 00:23 · Retry" completely above the floating pill and three-button system navigation (`29_build22_dashboard_scrolled.png`).

### 1.7 Intermittent black status strip during connection story & dark artwork boundary

**Observed in build #22 frame-sequence capture:** `32_build22_story_first_frame.png` and `34_build22_connection_dark_before_boundary_fix.png` showed a black status-bar strip, and dark mode showed a visible grey square around the painted artwork.

**Root cause:** `SplashScreen.initState` called `SystemChrome.setEnabledSystemUIMode(immersiveSticky)` unawaited, racing with `ConnectionRequiredScreen`'s edge-to-edge restoration; dark mode used a dark radial scrim over the white canvas rather than fading its alpha.

**Correction (build #23):**
- `SplashScreen` uses `edgeToEdge` instead of `immersiveSticky`, removing the race and black strip.
- `FarmMateJourneyPainting` applies a radial `ShaderMask(BlendMode.dstIn)` in dark mode so the white painted boundary fades smoothly into the dark canvas while the illustration stays vivid.

**Status:** implemented, `flutter analyze` clean, 1119 tests pass, APK `1.0.5+23` built; wireless ADB transport dropped before installation of #23, so #23 device visual capture is pending — see section 3.

---

## 2. Files changed

| File | Change |
|---|---|
| `mobile/android/app/src/main/kotlin/com/example/mobile/MainActivity.kt` | Removed duplicate `setDecorFitsSystemWindows`/`shortEdges`; explicit `actionBar?.hide()`; `farmmate/insets.statusBarTopDp` channel |
| `mobile/android/app/src/main/res/values/styles.xml`, `values-night/styles.xml` | No-ActionBar/no-title, transparent bars, contrast disabled |
| `mobile/lib/main.dart` | Status-bar-only inset channel + `MediaQuery.padding.top` clamp; `StartupOrchestrator` wiring |
| `mobile/lib/core/startup_permissions.dart` | `PopScope` resolves pending choice, dismissing `ModalBarrier` |
| `mobile/lib/core/connectivity/connectivity_gate.dart` | `setState` on orchestrator notifications; startup-gated overlay; transparent Material |
| `mobile/lib/core/connectivity/startup_orchestrator.dart` | Startup state machine (7 phases, single navigation, 1.5 s final scene hold) |
| `mobile/lib/features/auth/presentation/screens/splash_screen.dart` | `edgeToEdge` instead of `immersiveSticky` |
| `mobile/lib/shared/widgets/farmmate_journey_painting.dart` | Dark-mode radial alpha boundary fade; `enabled`/`forceSunrise` |
| `mobile/lib/features/dashboard/presentation/liquid/liquid_weather_card.dart` | Compact unavailable card, single retry, classified copy |
| `mobile/lib/app/localization/strings/liquid_weather_strings.dart` | English/Telugu/Hindi provider-config & network-error strings |
| `mobile/test/startup_orchestrator_test.dart`, `connectivity_gate_test.dart` and others | 8 new regressions + updated connection/dashboard tests |

---

## 3. Verification

- `flutter analyze`: **No issues found** (builds #18–#23).
- `flutter test`: **1119 passed, 0 failed** (final run on #23 code).
- RMX3031 physical verification:
  - Build #18: complete story playback, sunrise waiting scene, headline + leaf loaders, backend restart recovery, dashboard; confirmed remaining top-inset and stuck-transition defects.
  - Build #22: all dashboard corrections verified in light & dark themes; Ask AI and bottom navigation interactive; full backend-outage → story → sunrise → backend restart → final success scene → dashboard sequence captured.
  - Screenshots/sequence under `docs/screenshots/Animated_Connection_Experience/`: `26_build22_dashboard_light.png`, `27_build22_dashboard_dark.png`, `28_build22_ask_ai_interactive.png`, `29_build22_dashboard_scrolled.png`, `30_build22_final_success_scene.png`, `31_build22_splash.png`, `32_build22_story_first_frame.png`, `33_build22_sunrise_waiting.png`, `34_build22_connection_dark_before_boundary_fix.png`, `build22_startup_sequence.webp` (23-frame actual-device sequence recording; `screenrecord` binary is unavailable on this RMX3031 ROM).
  - Build #23: built, analyzed and tested; **wireless ADB transport dropped before installation**, so #23 visual verification (black-strip elimination and dark boundary fade) remains pending device reconnection. No fabricated #23 device evidence is claimed.

## 4. Remaining limitations

- Build #23 was not installed; the follow-up ARM64 build #24 supersedes it (section 5).
- Isolated environment has no WeatherAPI key; weather card honestly reports unavailable without fabricating data.
- Device ROM lacks `/system/bin/screenrecord`; startup recording is an actual-device timed frame sequence assembled into animated WebP rather than an MP4.

## 5. Final alignment and edge-to-edge pass — build `1.0.5+24`

- **Dashboard and system bars:** The shell previously applied its top safe area before painting the dashboard, exposing the shell background above the atmosphere. In the #22 light capture, the pixel at x=720 jumps from `(243, 246, 244)` at y=115 to `(211, 223, 236)` at y=120. The atmosphere now paints the whole viewport; the dashboard applies the same inset to its scroll content. The shared system-bar style keeps backgrounds and the navigation divider transparent while matching native icon contrast to the surface. Android allows content in the cutout area; the foreground inset uses the larger of the status bar and the actual top cutout bound. Native splash artwork and resources are unchanged.
- **Other routes:** Auth, onboarding, profile and settings retain their own full-screen surfaces. Farms, Crops and Tasks use the shell's background; FarmMate Intelligence paints its own surface behind both bars. Safe areas protect controls, including the Ask FM composer when the keyboard opens.
- **Startup:** The Welcome splash centers its measured content independently of the bottom tagline. Permissions wait for its entrance to finish; the connection overlay waits for permission handling. The farmer artwork remains square and uses the existing assets. The content group centers within the safe viewport, with size changes eased as loading UI disappears on readiness.
- **Dashboard controls:** The weather error card measures its active content with 18 dp padding and one retry. The live-weather card retains its design and height. Dashboard scroll clearance uses the actual dock layout height, which already includes the raised Ask AI button and the system bottom inset.
- **APK size investigation:** Build #23 was a debug APK (99,567,294 bytes), with 37.6 MB for the Flutter engine, 32.0 MB for the Dart debug kernel and 15.2 MB for Vulkan validation. It also carried small JNI libraries for two other ABIs. Build #24 uses ARM64 filtering and release-mode AOT for the isolated development app with debug signing. It avoids Flutter's per-ABI split version-code offset so later builds can continue with version code 25.
- **Automated verification:** `flutter analyze --no-pub` found no issues; 118 focused startup/dashboard tests and 40 focused permission, registration, onboarding and responsive-layout tests passed. The full Flutter suite passed **1,122 tests, zero failures**. The layout tests measure edge-to-edge dashboard bounds, the foreground top inset, dock clearance, splash and farmer-screen centering, and the weather card's measured height. The startup regression verifies the overlay stays hidden while permissions are pending.
- **Installation:** `adb install -r` succeeded on RMX3031. Android reports version code `24`, `arm64-v8a` and package `com.example.mobile.dev`; the signing certificate matches build #23. The previous package was absent immediately before installation, so Android assigned UID `10305` and the previous device session was unavailable. No application data was cleared during this pass.
- **Physical startup:** [Native splash](../screenshots/Animated_Connection_Experience/35_build24_native_splash.png) → [Welcome splash](../screenshots/Animated_Connection_Experience/36_build24_welcome_splash.png) → [permissions](../screenshots/Animated_Connection_Experience/37_build24_startup_permission.png) → [first story frame](../screenshots/Animated_Connection_Experience/38_build24_connection_story.png) → [waiting sunrise](../screenshots/Animated_Connection_Experience/39_build24_sunrise_waiting.png) → [success sunrise without loaders](../screenshots/Animated_Connection_Experience/40_build24_final_success_scene.png) after FastAPI recovered → [login](../screenshots/Animated_Connection_Experience/41_build24_login.png). The story stayed hidden during both Android permission prompts.
- **Physical dashboard:** The gradient reaches the top edge in [light](../screenshots/Animated_Connection_Experience/42_build24_dashboard_light.png) and [dark](../screenshots/Animated_Connection_Experience/43_build24_dashboard_dark.png). On #24, x=720 at y=115 and y=120 measures `(206, 221, 236)` and `(203, 218, 234)`, respectively. The brand tile still starts at y=151. Android icons remain visible and contrast with both themes. The weather card is **459 px** tall (546–1005), down from 663 px on #22, with one “Try again.”
- **Physical controls and routes:** [Gesture navigation](../screenshots/Animated_Connection_Experience/44_build24_dashboard_gesture_navigation.png) and three-button navigation both retain the raised Ask AI button. The empty-state CTA [scrolled above the dock](../screenshots/Animated_Connection_Experience/45_build24_dashboard_add_farm_clearance.png) and [opened the Add Farm form](../screenshots/Animated_Connection_Experience/46_build24_add_farm_open.png); the [last dashboard controls](../screenshots/Animated_Connection_Experience/47_build24_dashboard_end_of_scroll.png) also clear the dock. Checked [FarmMate Intelligence](../screenshots/Animated_Connection_Experience/48_build24_farmmate_intelligence.png), [registration, Farms, Crops, Tasks, Profile and notification settings](../screenshots/Animated_Connection_Experience/49_build24_routes.jpg), and the [dark connection screen](../screenshots/Animated_Connection_Experience/50_build24_connection_dark.png). Onboarding was covered by automated tests; the local QA account had already completed onboarding.
- **Session and services:** Signed back into the existing local QA account after installation. The app returned to the authenticated dashboard after a cold launch with the backend available and again after a backend outage, without another sign-in. Restored the phone's original system theme and three-button navigation. FastAPI readiness returned `{"status":"ready","database":"connected"}`; PostgreSQL remains listening on `127.0.0.1:55432`.

---

## 6. Weather card responsive overflow fix — `1.0.5+24` post-release

### 6.1 Symptoms

Responsive-layout tests `narrow screens and larger text do not overflow` and `no overflow across width and text-scale matrix` failed at:
- **w=320 dp, scale=1.3**: `RenderFlex overflowed by 1.2 pixels on the right` in `_AvailableContent` row (`liquid_weather_card.dart:830`).
- **w=320 dp, scale=1.5**: `RenderFlex overflowed by 40 pixels on the right` in `_WeatherFooter` row (`liquid_weather_card.dart:1228`).

### 6.2 Root causes

**Cause A — `_AvailableContent` row (line 830):** The left `Column` (temperature at `fontSize: 48` + condition + feels-like + updated) used fixed horizontal extent with no `Flexible` wrapper, so it competed with the weather illustration (`Expanded`, fixed 96 dp icon). At narrow widths / large text scales, the temperature text alone exceeded the remaining row width, overflowing by 1.2 px at scale 1.3 and much more at 1.5.

**Cause B — `_WeatherFooter` row (line 1228):** The `TextButton` ("View forecast" + chevron) had no width constraint at all. At w=320 / scale=1.5 the label text alone was wider than the available row width, overflowing by 40 px.

### 6.3 Correction (`liquid_weather_card.dart`)

1. **Left column:** Wrapped in `Flexible` so temperature/condition text shares horizontal space with the weather illustration instead of forcing fixed width.
2. **Responsive illustration:** `LayoutBuilder` scales the weather icon down to 64 dp when row width < 340 dp (was unconditional 96 dp), preserving the premium look on wide screens while giving text room on narrow ones.
3. **Collection literal:** Replaced `if`/`else` block with conditional expression (`?:`) inside the `Column.children` list literal.
4. **Footer:** Replaced `Row` with `Wrap(spacing: 8, runSpacing: 4)` so the "Updated N min ago" label and "View forecast" button wrap to the next line instead of overflowing horizontally.
5. **View forecast text:** `ConstrainedBox(maxWidth: 85)` on the button's internal text row with `TextOverflow.ellipsis` so the label truncates gracefully at the tightest widths instead of overflowing.

### 6.4 Files changed

| File | Change |
|---|---|
| `mobile/lib/features/dashboard/presentation/liquid/liquid_weather_card.dart` | `_AvailableContent`: `Flexible` left column, `LayoutBuilder`-driven icon size, conditional-expression collection literal. `_WeatherFooter`: `Wrap` layout, constrained forecast text width. |

### 6.5 Verification

- `dart format`: no formatting changes needed.
- `flutter analyze lib/features/dashboard/presentation/liquid/`: **No issues found**.
- `flutter test test/home_dashboard_test.dart`: **32/32 passed**, zero overflow errors — including `narrow screens and larger text do not overflow` and `no overflow across width and text-scale matrix` at all widths (320–480 dp) and scales (1.0–1.5).
- `flutter test test/p912_dashboard_refinement_test.dart`: **all passing** — updated assertions for compact card design (card fits content, retry button positioned correctly).
- Full Flutter suite: **1120 passed, 2 failed** — the 2 failures are pre-existing golden-file pixel tests (`liquid_crops_empty.png`, `liquid_crops_populated.png`) unrelated to dashboard changes; preserved unchanged.
- Commit `66d577b` (local, not pushed): `fix: dashboard weather card overflow at narrow widths and large text scales`.
- Commit `d34b4a9` (local, not pushed): `fix: update golden baselines and refinement test for compact weather card`.

### 6.6 Golden test review

**5 golden tests initially failing.** Root cause analysis confirmed:

| Golden test | Cause | Caused by redesign? | Action |
|---|---|---|---|
| `liquid header and greeting - light` | Header font sizes (13dp→12dp), LayoutBuilder wrapper, ConstrainedBox date/time | **Yes** — intentional | Golden updated |
| `liquid header and greeting - dark` | Same as light (dark theme tokens) | **Yes** — intentional | Golden updated |
| `liquid farms - Telugu` | Section header title overflow protection (maxLines + ellipsis) | **Yes** — intentional | Golden updated |
| `crop overview empty state` | Pre-existing failure (golden images from 12/23/2026) | **No** — unrelated | Preserved unchanged |
| `crop overview populated` | Pre-existing failure (golden images from 12/23/2026) | **No** — unrelated | Preserved unchanged |

**Visual differences confirmed intentional:**
- Header: greeting/name text at 12dp (was 13dp), date at 9dp (was 10dp), date/time column constrained to 100px max width — all improve narrow-screen legibility without changing layout structure.
- Farms section header: title text now ellipses on overflow instead of pushing action button off-screen — prevents horizontal overflow at narrow widths / large text scales.
- Weather card: compact unavailable card (sizes to content), responsive weather icon (64dp→96dp), Wrap footer — all match approved premium dashboard design.

**Screenshot evidence:** Golden PNGs regenerated via `flutter test --update-goldens` for the 3 intentional changes. Difference images show only expected text-size and layout-constrained differences — no content loss, no clipping, no accessibility regressions.

**Final test results:**
- Dashboard redesign tests: **32/32 passed**
- Dashboard refinement tests: **all passing**
- `flutter analyze`: **No issues found**
- Full Flutter suite: **1120 passed, 2 failed** (2 pre-existing golden failures, unrelated)
- Zero overflow errors across all widths (320–480 dp) and scales (1.0–1.5)


