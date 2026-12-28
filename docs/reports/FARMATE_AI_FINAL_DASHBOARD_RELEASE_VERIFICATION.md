# FarmMate AI — Final Dashboard Release Verification

**Decision: NO-GO.** Dashboard refinement integration is complete, and the
weather palette work below is implemented, but the release gates are not met.
The final full Flutter suite has eight golden failures, complete final visual
evidence was not captured, and no final APK was built or installed.

## Integration and source state

- Release branch: `main`, fast-forwarded from `341282a` to `e5e0a2c`.
- Integrated source commit: `e5e0a2c` — `Refine premium dashboard weather card`.
- Parent: `341282a` — `Fix localized land area formatting`.
- Earlier accepted history remains in ancestry: `e71bace`, `e31b344`.
- No merge conflict, reset, stash, force operation, push, or deployment.
- At start, `main` was 8 commits ahead of `origin/main`; after integration it
  was 9 ahead. The working tree already held unrelated edits and untracked
  content. These remain untouched and are excluded from this report commit.

## Scope changes in this phase

- `mobile/lib/features/dashboard/presentation/liquid/weather_theme.dart`:
  approved day gradients for sunny, partly cloudy, cloudy/overcast, rainy,
  thunderstorm, fog, clear night, and snow; neutral slate fallback; dark-theme
  variants; low-opacity condition-specific atmosphere painter.
- `mobile/lib/features/dashboard/presentation/liquid/liquid_weather_card.dart`:
  applies the dark palette and adds the static atmosphere behind card content.
- `mobile/test/weather_card_theme_test.dart`: exact gradient and light/dark
  foreground contrast assertions, including composited storm overlay.
- The source commit `e5e0a2c` also contains the greeting/weather-card layout
  refinements, regression coverage, and two deterministic screenshots.
- The bell was not redesigned. Its existing widget assertions pass. No
  dependency, backend, database, production endpoint, package ID, signing key,
  or version change was made.

## Requirement matrix

| Area | Result |
|---|---|
| Greeting and local clock | Existing device-local clock, greeting boundaries, resume behavior, and responsive/localized coverage remain in place. Full device visual check not performed. |
| Weather card layout | Content-measured card sizing, location/refresh, hero, three metrics, sunrise/sunset, divider, observation-age footer, and forecast action are present. |
| Weather palettes | Required light gradients are present. Fog, rain, clouds, snow, clear-night stars, sunlight, and subtle cloud/rain/fog layers are implemented. |
| Dark theme | Explicit dark treatment retains weather hues and uses high-contrast light foregrounds. The contrast test passes for resolved condition variants and composited surfaces. |
| Unknown/unavailable | Unknown uses neutral slate; unavailable state remains explicit and does not fabricate weather data. |
| Wind atmosphere | No separate windy condition was invented; current UI does not add wind streaks based on speed alone. |
| Motion/performance | New decorative layers are static and low-opacity. They do not add timers or controllers. Requested gentle decorative motion, RMX3031 frame profiling, and lifecycle motion checks for these new layers are not completed. Existing weather-icon motion/reduced-motion gating remains. |
| Accessibility/responsiveness | Dashboard and weather responsive tests cover the requested widths/scales in existing test matrices; no new exception was seen in the targeted widget run. Full locale × theme × palette screenshot matrix is not complete. |
| Notification bell | No bell source styling changed; the dedicated style assertions passed. |
| Land-area formatting | Existing `1 Acre`, plural and decimal formatter/tests were preserved. |

## Verification results

- `dart format --output=none --set-exit-if-changed` on the seven in-scope Dart
  files: **passed, 0 files changed**.
- `flutter analyze`: **passed, no issues**.
- `flutter test test/weather_card_theme_test.dart`: **7 passed**.
- Targeted dashboard/weather/startup/API/localization run: **111 passed,
  1 failed**. The single failing test is the stale dashboard screenshot
  evidence; its widget assertions ran, but the stored image differs.
- Final full `flutter test --reporter expanded`: **1,136 passed, 8 failed**.

The eight failures are:

1. `goldens/design_system_golden_test.dart`: Hindi farm progress card.
2. `goldens/design_system_golden_test.dart`: Telugu farm progress card.
3. `goldens/liquid_sections_golden_test.dart`: light greeting/header.
4. `goldens/liquid_sections_golden_test.dart`: dark greeting/header.
5. `goldens/liquid_sections_golden_test.dart`: crop overview empty.
6. `goldens/liquid_sections_golden_test.dart`: crop overview populated.
7. `home_dashboard_test.dart`: premium dashboard visual evidence.
8. `premium_dashboard_visual_evidence_test.dart`: weather palette visual
   evidence.

The two crop-overview golden failures were documented before this phase. Their
current expected/actual image sizes differ, but the working tree already had
uncommitted edits to `liquid_crop_overview.dart`; therefore this run cannot
prove those failures are unchanged or unrelated. The Hindi/Telugu progress
goldens and the two greeting goldens also differ from their stored captures.
Dashboard and palette captures are stale relative to the integrated/refined
visuals. No golden baseline was regenerated. Consequently, zero new failures
and zero golden changes are **not** established.

## APK and device gate

- Version/package settings remain `1.0.6+25` / `com.example.mobile`.
- Final requested artifact
  `mobile/.local-testing/FarmMate-AI-1.0.6-25-FINAL-RC.apk`: **not created**.
- SHA-256, package/ABI, endpoint strings, signing certificate, asset bundle,
  and install compatibility: **not verified for a new artifact**.
- Existing `.local-testing` APKs were not overwritten or modified.
- ADB initially reported an RMX3031 with installed version `1.0.6`, code `25`,
  first install `2026-12-28 11:28:39`, last update `2026-12-28 15:11:02`.
  On the later release-gate check, ADB reported no connected devices.
- No `adb install`, uninstall, data clear, app launch, backend request, session
  verification, smoke test, or device screenshot was performed.
- Existing signing configuration was not changed. As no new APK was built,
  the expected certificate fingerprint was not checked.

## Screenshot evidence and limitations

Existing deterministic evidence remains under
`docs/screenshots/Premium_Dashboard_Redesign/`, including
`dashboard_390x844.png` and `weather_card_refinement_390x844.png`. The
dashboard/palette goldens no longer match the final source, and no complete
matrix was captured or visually reviewed for both themes, all weather states,
loading/unavailable, large text, narrow layout, Telugu, and Hindi.

`docs/screenshots/Final_Dashboard_Device_Verification/` has no new evidence.
The required nine actual-device screenshots were not captured. Existing older
device screenshots in other directories were not represented as evidence for
this build.

## Release limitations / next gate

1. Resolve or explicitly disposition the eight golden mismatches without
   blindly regenerating baselines; first isolate the pre-existing dirty crop
   overview and navigation edits.
2. Capture and inspect the requested final deterministic light/dark, palette,
   locale, loading/unavailable, narrow and large-text screenshots.
3. Re-run analyzer and the full suite with zero new failures.
4. Only then build to the separate `FINAL-RC.apk` path, inspect AAB/APK
   metadata, production endpoint and signing, and install on a connected
   RMX3031 without clearing app data.
5. Perform the authenticated smoke test and save actual-device evidence.

No push or Render deployment was performed. Public distribution would still
require a release-signing decision; the existing direct-distribution debug
certificate was not replaced.
