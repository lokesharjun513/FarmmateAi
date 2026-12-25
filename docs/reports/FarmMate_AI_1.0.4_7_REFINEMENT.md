# FarmMate AI · 1.0.4+7 Android refinement

## Scope and audit

Baseline: the owner's signed-in RMX3031, Android 13, 1080 × 2400, build 6, System appearance. [Before captures](../screenshots/Refinement_1.0.4_7/before/) include the five navigation destinations, composer with keyboard, notification centre, profile settings and notification preferences. Personal identifiers and the location label are masked or cropped. This account had no farms, crops, tasks or notifications. Populated screens, form submissions and error branches use Flutter fixtures.

| Screen or flow | Review and changes |
|---|---|
| Native launch, Flutter splash | Existing launcher and brand tile; 280 ms entrance, reduced-motion status changes. Loading and routing timers are independent. |
| Login, registration, confirm email, forgot password, OTPs, reset and confirmation | Shared auth controls and text contrast, cubic entrances and code-state transitions. The login snapshots cover both themes. |
| Onboarding and add farm | Replaced a per-frame animation allocation with one transition per step. Press feedback on choices. Kept optional location and manual entry. |
| Main shell, dashboard, home and older dashboard views | Preserved section order, curved navigation, dimensions, carousel and Ask AI card. Softer elevation, drag-cancellable press and selection feedback. Replaced decorative emoji. |
| Weather carousel and details | Formatted temperatures, wind, humidity, rain chance, rainfall and range. Lowered glass blur. Refresh spin, timestamps, refresh interval and coordinates remain separate. |
| Farms, farm detail, add, edit and location picker | Initial rows stagger. Interactive headers release on drag. Area formatting is for labels; editable values, GPS and map interaction remain numeric. |
| Crops, selection, recommendations, analysis, plan, creation, season, edit and details | List and selection feedback, area and progress precision, anchored actions, reduced-motion UI. Kept progress and analysis timers. |
| Tasks overview, farm tasks, activity deep links, details and history | Progress cards, activity rows, grouped history and scroll-to-selection use shared feedback. Status and progress remain data-driven. |
| Intelligence and voice | Composer adapts to the keyboard, suggestions use the shared spring. The official tile powers the welcome orb, answers and voice screen. Dictation time and waveform use live state. |
| Notification centre and preferences | Staggered notification rows and feedback on time and value selectors. No read, delivery or schedule changes required. |
| Profile, edit, language, appearance, settings and About | Group radius, tinted neutrals, selection feedback and shared buttons. About uses the same mark. |
| Legacy and placeholder views | Included in theme and source review; no new routes or features. |

## Implementation

- `mobile/lib/app/theme/farm_motion.dart`: 240 ms standard, cubic out on entry, ease-in on exit (flipped when reversing), 32 ms per row up to 160 ms. First six positions tracked per scrollable to avoid re-entry during recycling. Android pages and button-anchored popup menus use the shared motion language. Full selection sheets keep their modal layout.
- `mobile/lib/shared/widgets/press_scale.dart`: 0.96 target over 90 ms, spring release, cancellation on drag, nested pointer ownership, reduced-motion bypass. Explicit card wrappers scale the surface. Material button themes apply feedback to the padded content inside fixed hit targets.
- `mobile/lib/app/theme/farmmate_theme.dart`, `dashboard_tokens.dart`: green-tinted backgrounds, stronger secondary text, softer shadows, 12-sigma glass, 4-point spacing steps, 22/18/14 dp radii and 24/16 dp dashboard radii. Material icon sizing and rounded vector replacements; the existing dashboard glyph registry remains authoritative.
- `mobile/lib/shared/farm_numbers.dart`: cached locale formatters, Indian grouping, up to two decimals for land, one for rainfall, whole degrees and percentage points. Rupees use two decimals with smaller fractional digits. No monetary field was found to replace. The formatter is exercised in English, Hindi and Telugu.
- `mobile/test/refinement_test.dart`: grouping, precision, nested press and drag, list recycling, reduced motion. Reviewed the changed visual baselines against build 6 before refreshing 20 of 28 goldens.

## Permissions and identity

The existing [first-install Android events](../screenshots/Brand_1.0.4_6/RMX3031/permission-order.txt) show the foreground location dialog closing at 13:57:27.684 and the notification request opening at 13:57:27.786. The [build 6 report](FarmMate_AI_1.0.4_6_BRANDING.md) documents the original fix. Build 7 reuses that gate. `startup_permissions_test.dart`, `onboarding_lifecycle_test.dart`, `farm_location_picker_widget_test.dart` and `home_weather_fallback_test.dart` cover denial, permanent denial, optional skip, disabled services, Settings and recovery. These are simulated branches; the owner's location grants and global GPS setting were preserved. `Dictation.start()` owns the Android microphone request. No startup audio request.

`FarmMateBrandTile` scales the original 44 dp dashboard artwork (`DashboardIconRole.brandLogo`, `Icons.grass_rounded`, #2BB078 → #13653F). Authentication aliases it directly; dashboard, startup, onboarding, Intelligence and About reuse it. Native splash and launcher use the existing mipmaps.

## Measurement method

Android SurfaceFlinger `--latency` for the app's Flutter BLAST surface, actual presentation timestamps, six alternating 510 ms dashboard swipes between y=1760 and y=650. Differences are taken only within each gesture window. Median and p95 describe presentation intervals, not Flutter build or raster CPU time. Intervals above 25 ms are a long-frame proxy on this 60 Hz display, not Android's official jank count. One run per build; variable refresh, cache warmth and network work can affect results.

## Automated checks

`flutter analyze --no-pub`: no issues. Full regression run: 1,067 passed, 1 failed. `farm_progress_card_test.dart` still expected the previous light orange and blue. After updating those two exact palette expectations, all 11 tests in the file passed, including narrow layout, large text, progress bounds and semantics. All 1,068 cases passed across the runs. Render `/health/ready` returned HTTP 200, database connected, via IPv4 `172.20.10.2`.

## RMX3031 release results

| Build | Intervals | Median | p95 | Over 25 ms |
|---|---:|---:|---:|---:|
| [6](../screenshots/Refinement_1.0.4_7/before/present-intervals-ms.json) | 398 | 16.924 ms | 17.063 ms | 7 (1.76%) |
| [7](../screenshots/Refinement_1.0.4_7/after/present-intervals-ms.json) | 412 | 16.911 ms | 17.034 ms | 1 (0.24%) |

Typical frame timing was nearly unchanged. Fewer long intervals were observed in the second run. Button response was checked through actual navigation and keyboard interactions; no separate touch-to-photon timing was measured.

- [Nine before/after pairs](../screenshots/Refinement_1.0.4_7/comparison.jpg) · [All build 7 captures](../screenshots/Refinement_1.0.4_7/after/) · [Changed source, tests, baselines and docs, absolute paths](../screenshots/Refinement_1.0.4_7/changed-files.txt).
- Wireless `adb install -r` succeeded on `com.example.mobile`. [Android package state](../screenshots/Refinement_1.0.4_7/APK/upgrade.txt) shows `arm64-v8a`, 1.0.4 (7), original first installation time `2026-12-24 13:56:47`. One internal numeric location flag differed after upgrade; fine and coarse location and notifications remained granted. The branded splash restored the signed-in dashboard without permission prompts. No uninstall or data reset.
- [APK verification](../screenshots/Refinement_1.0.4_7/APK/verification.txt): 25,569,172 bytes, local and installed SHA-256 `28f895d2f8cded41dca705faf66b35b2a1183f3b695878d7913c7cf142a018f0`. Certificate SHA-256 `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` matches build 6. ARM64-only app and Flutter engine; the JNI and DataStore dependencies also ship helper libraries for ARMv7 and x86-64. The compiled Render base and `/api/v1` suffix match `https://farmate-ai-api.onrender.com/api/v1`. All ten launcher PNGs and adaptive foreground matched source. No camera or background location permission.
- Current location: foreground access recorded by Android. [Weather detail](../screenshots/Refinement_1.0.4_7/after/forecast.png) showed 28°C, humidity 53%, wind 17 km/h and rain chance 10%. After refresh, the [fetch timestamp](../screenshots/Refinement_1.0.4_7/after/weather-fetch.png) read 2:53 PM. The observation age on the dashboard is separate. The narrow wind-direction label was ellipsized; scrolling the detail view also showed content behind the transparent header.
- The composer stayed visible above the keyboard, which dismissed normally. The [microphone prompt](../screenshots/Refinement_1.0.4_7/after/voice-permission.png) appeared only after tapping the mic. Back dismissed the request; [retry state](../screenshots/Refinement_1.0.4_7/after/voice-dismissed.png) displayed with 00:00 and no recording. Live transcription was not exercised.
- Checked Light, Dark and System, About version and mark, and restored [System](../screenshots/Refinement_1.0.4_7/after/restored-system.png). The original light floating navigation treatment remains in dark mode. The phone was returned to the dashboard. No new account, farm, task, notification or chat data was submitted.
