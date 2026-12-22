# Screen 02 — Premium Weather Details Report

**Scope:** `mobile/lib/features/weather/` (weather details screen, reusable widgets, carousel provider, context) + dashboard weather carousel sync (§9) + router wiring. Backend untouched.
**Workspace:** `.claude/integration_workspace` (original checkout and other worktrees untouched).
**Deliverable status:** Implementation complete, verified. No commit/push/APK built (manual by user).

---

## 1. Executive Summary

The Weather Details screen is now a premium, timezone-correct experience with a reusable widget kit (`WeatherHeroCard`, `WeatherMetricCard`, `SunDaylightCard`), an exact-location fetch path (farm or GPS), a manual refresh flow that bypasses the cache and keeps previous data visible, and a source/freshness footer. The dashboard carousel was updated to the same timezone-aware formatting contract.

**Root cause fixed (§1/§8):** the dashboard carousel and the details screen disagreed on sunrise because the carousel formatted the raw UTC hour (`12:54 AM`) while details converted to the farm's IANA timezone (`6:24 AM`). Both surfaces now render through the shared `formatSunTime` / `formatWeatherTime` → `toFarmLocal` contract, verified by the timezone matrix tests.

**Verification:** full suite **450/450 passing** (417 baseline + 33 new targeted tests), `flutter analyze` clean on all changed code (12 pre-existing infos only), `git diff --check` clean.

## 2. Files Changed (Screen 02 scope)

| File | Change |
|---|---|
| `mobile/lib/features/weather/widgets/weather_widgets.dart` | **New.** Reusable `WeatherHeroCard` (teal farm / blue GPS gradient, CustomPainter condition art, responsive 64sp temp, observation badge), `WeatherMetricCard` (soft-mint icon tile, FittedBox-safe at 3–1.5x text scale), `SunDaylightCard` (sunrise/sunset + gradient timeline with progress, before/during/after states), `formatWeatherTime` / `formatSunTime` (timezone-aware). |
| `mobile/lib/features/weather/weather_detail_context.dart` | **New.** `WeatherDetailContext` (lat/lon/label/source/farmName/onWeatherUpdated). |
| `mobile/lib/features/weather/providers/weather_carousel_provider.dart` | **Edited.** Carousel location carries `farmName`; coordinate-keyed cache + in-flight dedup + per-location sequence stale guard. |
| `mobile/lib/features/dashboard/presentation/widgets/dashboard_weather_carousel.dart` | **Rewritten.** Farm/GPS cards: small source label ("Farm Weather"/"Current Location"), actual farm-name title, short address (Village, District), Primary/Stale chip, separate Sunrise and Sunset metrics via `formatSunTime`, teal gradient matching the hero, `onWeatherUpdated` callback passed through navigation. |
| `mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart` | **Rewritten.** App bar "Weather Details" + back/refresh (48dp, tooltips, rotating spinner icon), skeleton loading, error/retry, exact-location load/refresh, stale guard, refresh outcome footer, single-render sections. `repository` injection seam for tests. |
| `mobile/lib/features/weather/data/models/weather_model.dart` | **Edited.** Timezone-aware surface; sunrise/sunset parsing preserved as UTC instants. |
| `mobile/lib/features/weather/data/models/weather_repository.dart` | **Edited.** `refreshCurrentWeather(forceRefresh: true)` bypasses the fresh-TTL cache; returns `(weather, wasStale)` for the backend's "showing last available" fallback. |
| `mobile/lib/app/router/app_router.dart` | **Edited.** `/weather` parses `farmName` + `onWeatherUpdated` from the carousel extra. |
| `mobile/test/weather_detail_regression_test.dart` | **New.** 33 tests: timezone matrix (6), details screen (7), refresh behavior (5), responsive matrix 320–480 × 1.0–1.5 (15). |
| `mobile/test/home_dashboard_test.dart`, `mobile/test/weather_detail_screen_test.dart` | **Edited.** Farm-name expectations updated for the new card title; existing behavior preserved. |

Supporting (earlier session, same weather architecture): `mobile/lib/core/utils/timezone_utils.dart` (`toFarmLocal`, `tzAbbreviation`, `farmLocalToday`), `mobile/lib/main.dart` IANA tz database init.

## 3. Root Cause — Dashboard vs Details Sunrise Mismatch

Observed: same farm, sunrise shown as **12:54 AM** on the dashboard card but **6:24 AM** on the details screen.

Trace:

1. Backend `service.py` builds an aware datetime `2026-12-08T06:24:00+05:30` (IST, correct wall clock).
2. Pydantic serializes it with the offset; `CurrentWeatherModel._toDateTime` runs `DateTime.tryParse`, which **drops the offset** and yields the UTC instant `00:54Z`.
3. **Details screen** (old `_formatTime`) converted via `toFarmLocal` → `6:24 AM` ✓.
4. **Dashboard carousel** (old `_formatSunTime`) formatted the raw `DateTime` hour → `12:54 AM` ✗ (UTC hour rendered as if local).

**Fix:** one authoritative contract — both surfaces call `formatSunTime(dt, timezone)` → `toFarmLocal` (geographical IANA tz, never device tz, never hardcoded +5:30, never double conversion). Verified by the matrix tests below.

**Before/after timestamp trace (frozen clock, Asia/Kolkata):**

| Input UTC | Old carousel | New carousel = details |
|---|---|---|
| `2026-12-08T01:06:00Z` (sunrise) | 1:06 AM | 6:36 AM IST |
| `2026-12-08T12:45:00Z` (sunset) | 12:45 PM | 6:15 PM IST |
| `2026-12-08T00:56:00Z` (fetched) | n/a | 6:26 AM IST |

## 4. Timezone Verification (§15)

`SunDaylightCard` renders UTC instants through `toFarmLocal` with the observation's IANA tz. Matrix (all passing):

| Timezone | UTC input | Rendered |
|---|---|---|
| Asia/Kolkata | 01:06Z / 12:45Z | 6:36 AM / 6:15 PM IST |
| America/New_York (EST) | 13:00Z / 22:30Z | 8:00 AM / 5:30 PM |
| America/New_York (EDT, DST) | 11:00Z / 23:30Z | 7:00 AM / 7:30 PM |
| Europe/London (GMT) | 07:30Z / 15:45Z | 7:30 AM / 3:45 PM |
| Australia/Sydney (AEDT) | 20:00Z / next-day 08:30Z | 7:00 AM / 7:30 PM |
| Midnight boundary (IST) | 18:30Z / next-day 06:45Z | 12:00 AM / 12:15 PM |

Daylight duration checks: 11h 39m for the Kolkata case; progress labels before sunrise ("Sun rises at …"), during ("…h …m until sunset"), and after ("Daylight ended") verified.

## 5. Refresh Behavior (§11)

Implemented in `_refreshForContext` (context path) and the repository's `refreshCurrentWeather`:

- **Force bypass:** `forceRefresh: true` → backend skips the fresh-TTL cache (`refreshBypassedCache` asserted in tests).
- **Keep previous data visible:** while in flight the old weather stays on screen; refresh icon spins (RotationTransition); button disabled (asserted).
- **Dedup:** `_requestId` stale guard + `_isLoading` gate reject duplicate concurrent requests.
- **Outcome handling:**
  - *Fresh success* → data replaced, `onWeatherUpdated` pushes to the matching dashboard card, footer shows absolute tz-local fetch time.
  - *Rate-limited / upstream fallback* (backend "showing last available") → amber notice, previous data kept, **no** dashboard push (asserted).
  - *Failure* → red "Refresh failed — showing previous data." notice, previous data + last successful fetch timestamp preserved, never "Fetched just now" (asserted).
- **No GPS re-acquisition** on farm refresh; unrelated farms untouched.

## 6. Responsive Verification (§16)

Matrix 320/360/390/412/480 dp × text scale 1.0/1.3/1.5 — **15/15 pass with zero overflow exceptions** (top and after scrolling to bottom). `WeatherMetricCard` uses `Flexible` + `FittedBox(scaleDown)` so value/unit/label never overflow at 1.5x. Hero temperature scales via `FittedBox`; the metric grid uses `SliverGridDelegateWithMaxCrossAxisExtent` (2 columns on narrow screens).

## 7. Test Counts

| Suite | Count |
|---|---|
| Baseline (pre-existing) | 417 |
| New Screen 02 regression tests (`weather_detail_regression_test.dart`) | 33 |
| **Total passing** | **450** |

New-test breakdown: timezone matrix 6 · details screen 7 (farm name header, GPS label/independence, missing measurements → `--` never zero, single render of every section in tall viewport, technical expand, daylight progress) · refresh 5 (bypass+keep, stale notice no-push, success push, failure keep last fetch time, initial-load retry) · responsive 15.

## 8. Analyzer / Diff

- `flutter analyze`: **0 errors, 0 warnings** in changed code; 12 pre-existing `withOpacity` infos (crops_tab.dart, seedling_illustration.dart — untouched).
- `git diff --check`: clean (single benign LF→CRLF notice).

## 9. Remaining Limitations

- Refresh rate limit is enforced backend-side; the app surfaces the "showing last available" fallback rather than pre-empting it.
- Weather source is WeatherAPI.com (provider location may abbreviate a village name); the technical section always shows the full address from the farm record.
- iOS/desktop not acceptance-tested; Android checklist below.

## 10. Android Acceptance Checklist

1. Open dashboard → weather carousel shows "Farm Weather" + farm name + short address + Sunrise/Sunset as separate rows.
2. Sunrise/sunset on the card **match** the details screen for the same farm (same tz).
3. Tap farm card → details: teal hero, "Current Weather", farm name, local observation time with IST abbreviation, large temperature, condition, feels-like.
4. GPS card → blue hero, "Current Location", resolved GPS name, expanded technical section shows full address, provider location, lat/lon, IANA tz.
5. Measurements grid: six cards, no clipped/overflowing labels at 1.5x accessibility text scale.
6. Sun & Daylight card shows sunrise/sunset times and a progress timeline; label changes before/during/after daylight.
7. Pull refresh: spinner rotates, previous data stays, button disabled; on success the dashboard card updates to the same temperature.
8. Rate-limited refresh shows the amber "showing last available" notice and does not update the dashboard card.
9. Airplane-mode refresh keeps previous data + shows the red failure notice; fetch time unchanged.
10. Back button returns to the dashboard with the carousel intact.
