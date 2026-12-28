# FarmMate AI — Flutter Weather Regression Verification

**Date:** 2026-12-29
**Scope:** Weather Details, dashboard weather fallback, Flutter-to-local-backend live requests, and focused regressions. No credential values are present in this report.

> **Superseded disposition:** This report records the earlier `a69a08d`
> checkpoint. The final regression audit and corrected failure classifications
> are in [`FARMATE_AI_WEATHER_RELEASE_READINESS.md`](FARMATE_AI_WEATHER_RELEASE_READINESS.md).

## Summary

- All four reported failures were reproduced independently.
- Three were stale test expectations/fixtures; one async request lifecycle race was an actual screen-state bug and was fixed.
- The Flutter widget-test HTTP environment does not support live backend access. A temporary Chrome debug runtime using the local backend verified the real Flutter repository/model path and Weather Details screen request without changing production network/authentication behavior.
- The local live backend was stopped after verification.
- The full Flutter suite completed with **1,150 passed and 6 failed**. All six failures are outside the weather regression changes (two crop-overview golden mismatches; four `phase1_openui_test.dart` expectations).

## Four reported failures: reproduction and root causes

| Test | Before: expected / actual | Root cause and fix | After |
|---|---|---|---|
| `weather_detail_regression_test.dart` — `technical section expands to requested coordinates and provider info` | Expected the literal `14.6?, 79.6?`; found no matching text. Failure at the coordinate `expect`, with the stack ending at `weather_detail_regression_test.dart:216` then Flutter’s `testWidgets` runner. | Test string was stale/mis-encoded. The screen correctly renders degree symbols (`14.6°, 79.6°`). Updated only the expectation. | Passed independently; full regression file passed. |
| `weather_detail_regression_test.dart` — `refresh bypasses cache and keeps previous data visible` | Expected `28Â°`; found no matching text at line 246. Once corrected, a second stale expectation (`31Â°`) also needed correction. Stack ended at the failing `expect` and Flutter’s test runner. | Mojibake test literals did not match the screen’s correct `°` output. Updated both initial and refreshed temperature expectations; refresh behavior itself was correct. | Passed independently; full regression file passed. |
| `weather_detail_regression_test.dart` — `refresh failure keeps previous data and last fetch time` | Expected `28Â°`; found no matching text at line 334. Stack ended at the failing `expect` and Flutter’s test runner. | Same stale mojibake temperature expectation; updated it to the rendered `28°`. | Passed independently; full regression file passed. |
| `home_weather_fallback_test.dart` — `shows device-location weather when dashboard weather is unavailable` | Expected `57%`; found no matching text at line 105. Stack ended at the failing `expect` and Flutter’s test runner. | The fixture populated daily `rainProbability` only. The dashboard intentionally reads `currentHourRainProbability`, so the displayed hourly probability was unavailable. Added the intended hourly fixture value and a regression test proving daily probability is not substituted when the hourly value is missing. No dashboard layout or fallback code changed. | Passed independently; all weather fallback tests passed. |

### Actual asynchronous state bug found during investigation

When a selected farm changed while the prior farm request was pending, `didUpdateWidget` invalidated the old request and started a new one. The old request’s unconditional `finally` could then set `_isLoading = false` while the new request was still pending. The old response was already prevented from replacing current weather, but the loading state could be cleared prematurely.

`WeatherDetailScreen` now only clears loading/stops refresh animation when the completing request ID is still current. A deterministic regression test completes the stale request first and confirms Farm B remains loading until its own response completes.

## Live smoke timeout and data-flow diagnosis

The earlier 10-minute run was a `testWidgets` smoke test making an unbounded real `Dio` request from the widget-test fake-async zone. `TestWidgetsFlutterBinding` replaces `HttpClient`; the runner itself warns that HTTP requests in that environment return status 400 rather than reaching the network. `tester.runAsync` does not remove that HTTP override. The unbounded request therefore never produced a usable live response and the test ended with the default 10-minute timeout.

The first live widget attempt also ran while the local backend was stopped. These were test/runtime setup failures, not a production repository or JSON-model failure. The real `ApiClient` already has 15-second connect/send/receive timeouts; no production timeout or authentication setting was weakened.

Windows desktop Flutter could not be launched because this host has no suitable Visual Studio toolchain. The Chrome debug runtime was available and used instead.

## Trace and live evidence

The trace followed:

1. Dashboard farm synchronization copies each saved farm’s `latitude` / `longitude` into its `WeatherCarouselLocation`.
2. The farm detail context uses those coordinates. Device GPS is only used for the separate device-location card.
3. `WeatherRepository` sends the unrounded `latitude` and `longitude` to `/weather/current`; `ApiClient` uses the debug-only local base URL. No provider key is present in Flutter.
4. The local backend weather route accepts coordinates; its WeatherAPI provider uses coordinate query `q`. Farm labels are not used as upstream weather search keys.
5. `CurrentWeatherModel.fromJson` parses current, hourly, daily, rain-probability, astronomy, timezone, provider-location, and timestamp fields. Nullable fields remain nullable; numeric zero is retained.
6. `WeatherDetailScreen` loads by the supplied farm context and ignores responses whose request ID is stale. Loading errors settle into the existing retry state.

The isolated backend used the ignored `backend/.env`, loopback only, in-memory SQLite, and disabled scheduler/AI background discovery. `/health` and `/health/ready` both returned HTTP 200. The variable’s value was never printed.

Actual Flutter Chrome debug-runtime evidence, via the production `WeatherRepository` and `ApiClient` with no stored session token:

- Farm A and Farm B each returned HTTP 200 / `success=true`.
- Model coordinate invariants matched each requested pair exactly.
- Both models contained 72 hourly rows and 3 daily rows; current-hour and daily rain probabilities were present.
- Manual refresh completed fresh (`stale=false`) for both farms.
- The real Weather Details screen then made its Farm A request and received HTTP 200 / `success=true`.
- The earlier direct-provider/backend comparison remains in `docs/reports/FARMATE_AI_WEATHER_LIVE_LOCAL_VERIFICATION.md`: both farms matched all normalized current fields, 72 hourly rows, and 3 daily dates; coordinate-specific backend cache isolation and rollover selection passed.

No screenshot was captured. The in-app browser’s separate web-server debug session did not produce a usable rendered capture; the actual Chrome runtime’s successful request/model logs were captured without credential values. No physical-device verification was performed.

## Rain fallback and freshness

- Carousel UI reads only `currentHourRainProbability`; it displays unavailable when that value is absent and preserves `0%`.
- Daily probability remains available on Weather Details and in the daily forecast, but is not used as the dashboard’s current-hour value.
- Existing stale/fresh behavior was preserved: repository fallback can return cached weather on transport/server errors, and screen refresh continues to distinguish stale refresh from fresh provider data.
- Missing coordinates do not trigger farm-name, district-name, provider-coordinate, or device-GPS weather substitutions.

## Test results

### Before

- The four independent reproductions above failed with stale text/fixture expectations.
- The live widget smoke could not use real HTTP under `TestWidgetsFlutterBinding`; the unbounded fake-async request timed out after ten minutes.

### After

- Four reported tests: **4/4 pass independently**.
- `weather_detail_regression_test.dart`: **35 passed**, including stale-request loading-state and superseded-refresh-animation regressions.
- `home_weather_fallback_test.dart`: **9 passed**, including missing-current-hour/no-daily-substitution coverage.
- `home_dashboard_test.dart`: **36 passed**; no layout changes.
- Combined Weather Details, theme, model, repository, and provider tests: **40 passed**.
- Carousel provider/accessibility, localization coverage, condition/theme resolvers, and card theme tests: **58 passed**.
- Backend weather regression tests: **201 passed**, one pre-existing Starlette/httpx deprecation warning.
- `flutter analyze`: **No issues found**.
- Full Flutter suite: **1,150 passed, 6 failed**:
  - `goldens/liquid_sections_golden_test.dart`: `crop overview empty state`, `crop overview populated`.
  - `phase1_openui_test.dart`: `wide weather detail puts all three range cards on one row`; `wind direction and metrics do not clip at 1.0 x`, `1.4 x`, and `2.0 x` (each expected `Northeast`, which was not found).
  - These files were not changed for this weather fix. The crop overview implementation already had unrelated workspace modifications; no baseline run was made, so these are recorded as out-of-scope suite failures, not asserted to be pre-existing.

## Files changed

- `mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart` — guard async finalization against superseded request IDs and stop superseded refresh animation on farm change.
- `mobile/test/weather_detail_regression_test.dart` — correct stale displayed-text expectations and cover stale-load and superseded-refresh races.
- `mobile/test/home_weather_fallback_test.dart` — correct the hourly fixture and add missing-hour/no-daily-fallback regression.
- `docs/reports/FARMATE_AI_WEATHER_FLUTTER_REGRESSION_VERIFICATION.md` — this report.

## Remaining blockers and readiness

- The full suite has six out-of-scope failures listed above. Weather-focused tests, live Flutter requests, backend weather tests, and analyzer pass.
- Production Render configuration was not accessed; this is not a local verification blocker but remains a production release check.
- No Home or Weather Details redesign was performed. No production deployment, Git push, release APK build, or device installation occurred.

**Local readiness:** focused weather regressions, live backend-to-Flutter repository/model loading, manual refresh, analyzer, and backend weather tests pass. The full suite is not green due to the six out-of-scope failures listed above. No production release readiness is claimed; owner review remains required.
