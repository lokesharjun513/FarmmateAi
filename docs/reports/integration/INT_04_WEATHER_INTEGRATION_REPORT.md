# INT-04 WEATHER INTEGRATION AND GEOGRAPHICAL TIMEZONE REPORT

## 1. INT-03 Completion Gate (Read + Confirmed)
- INT-02 reports (`INT_02_MIGRATION_AND_TIMEZONE_REPORT.md`, `INT_02_TIMEZONE_CONTRACT.md`) and INT-03 (`INT_03_PREMIUM_CROP_INTEGRATION_REPORT.md`) read in full — complete.
- `GEOGRAPHICAL_TIMEZONE_AND_WEATHER_FINAL_REPORT.md` (feature worktree) read — documents GPS/farm tz flows, the Dart `DateTime.parse` offset-loss root cause, and the `toFarmLocal` fix.
- Workspace integrity: single authoritative migration chain (head `a7c3e9f1b2d4`, verified again in section 9), single authoritative backend resolver (`app/modules/locations/timezone_resolver.py` with `resolve_timezone`/`resolve_timezone_certain`), reconciled Flutter timezone utility (`mobile/lib/core/utils/timezone_utils.dart`, feature superset), all restored source trees present.
- Baseline: 407 passing Flutter tests (INT-03) preserved — final INT-04 count also **407/407** (section 8). Backend baseline 1785 passed/12 failed (env-gated PostgreSQL scheduler) superseded by 1788 passed/13 failed (section 7).

## 2. Supplemental Source Inventory
Everything required for the weather/timezone integration was verified present in the workspace:
- **Backend weather module:** `provider.py`, `provider_openmeteo.py`, `service.py`, `schemas.py`, `cache.py`, `router.py`, `exceptions.py`, `constants.py`/utils, tests (`test_weather_service.py`, `test_weather_router.py`, `test_weather_robustness.py`, `test_weather_schemas.py`, `test_weather_constants.py`, `test_weather_utils.py`, `test_location_provider.py`).
- **Backend dashboard module:** `service.py`, `schemas.py`, `router.py`, tests (`test_dashboard_timezone.py` — new, integrated).
- **Backend locations module:** `timezone_resolver.py` (authoritative), tests (68 + 10 certain).
- **Backend core:** `app/core/timezone_utils.py`, `app/core/config.py`; migrations `backend/alembic/versions/` (24-file main chain); backfill script `backend/scripts/backfill_farm_timezones.py`.
- **Mobile Flutter:** `lib/core/utils/timezone_utils.dart`; weather data models/repository (`weather_model.dart`, `weather_repository.dart`), `weather_detail_context.dart`, `weather_carousel_provider.dart`, `weather_detail_screen.dart`; dashboard `dashboard_model.dart`, `dashboard_repository.dart`, `dashboard_provider.dart`, `home_tab.dart`; crops `add_crop_screen.dart`; tests (weather detail, home dashboard, add-farm form, farm detail, timezone utils, recommended-crops flow + P0).
- **Platform scaffolding:** `mobile/android`, `ios`, `macos`, `linux`, `windows`, `web`, `.metadata`.
- **Assets/data:** `mobile/assets/crops/*.png`, `backend/app/modules/master/data/*.json`, `backend/app/data/lgd*`.
- **Intentionally excluded** (recorded, not copied): `.env*` credentials, `pubspec.lock`/`uv.lock` changepins (unchanged), machine caches (`__pycache__`, `.pytest_cache`, `.dart_tool`, build dirs), local databases, and feature worktree's stale `app/shared/timezone_resolver.py` import path (redirected, section 4).

## 3. File-Level Comparison: Main vs Feature (decisions)
Base analysis: main had never modified backend weather/dashboard files (feature carried uncommitted deltas). Verified item-by-item:

| Area | File | Work | Decision |
|---|---|---|---|
| Weather backend | `service.py`, `schemas.py`, `cache.py`, `router.py`, `test_weather_service.py`, `test_weather_router.py` | Feature adds `bypass_cache`, 30s rate-limit, `force` cache bypass, `fetched_at` (UTC), `timezone` (from `tz_id`) fields | **Feature versions integrated** (base==main, deltas are the only improvements) |
| Weather backend | `provider.py`, `provider_openmeteo.py`, `exceptions.py`, `test_weather_robustness.py` | Identical except line endings | **Workspace (main) kept** |
| Dashboard backend | `service.py` | Feature: tz-aware `get_greeting(timezone)`, `_resolve_request_timezone` (GPS→farm→None), `latitude`/`longitude` kwargs; **but** drops `farm_today(farm)` (regression) and `wind_speed` in `_get_weather` | **BLEND:** feature greeting/resolver/params; keep main `farm_today(farm) or date.today()` and main `_get_weather` (`wind_speed` preserved); import redirected to `app.modules.locations.timezone_resolver` |
| Dashboard backend | `schemas.py` | Feature removes `wind_speed`; adds `timezone` to `DashboardResponse` | **BLEND:** keep main `wind_speed`, add feature `timezone` |
| Dashboard backend | `router.py` | Feature adds `latitude`/`longitude` Query params (bounds ge=-90/90, -180/180) | **Feature integrated** |
| Dashboard backend | `tests/test_dashboard_timezone.py` | Feature-only (4 tests) | **Integrated (new)** |
| Farm backend | `models.py`, `schemas.py`, `service.py` | Feature lacks `pin_code`/LGD | **Main kept entirely** |
| Mobile | `weather_model.dart`, `weather_repository.dart`, `weather_detail_context.dart`, `weather_carousel_provider.dart`, `weather_detail_screen.dart`, `home_tab.dart`, `dashboard_model.dart`, `dashboard_repository.dart`, `dashboard_provider.dart` | Feature: `fetchedAt`/`timezone` parse, `refreshCurrentWeather({forceRefresh})` → `(weather, wasStale)`, `onWeatherUpdated`, `updateCache`, `_refreshForContext` stale guard, IANA `toFarmLocal` formatting, tz abbreviation chip, blue/teal carousel gradients, always-visible footer | **Feature versions integrated** (imports verified against the shared utility; no pubspec delta) |
| Mobile tests | `weather_detail_screen_test.dart`, `home_dashboard_test.dart`, `add_farm_form_test.dart`, `farm_detail_screen_test.dart` | Feature versions | **Feature versions integrated** |
| Mobile tests | `recommended_crops_flow_test.dart` | Workspace holds the INT-03 patched version (480dp added) | **Workspace kept** |

**Conflict fixes applied during integration (documented):**
1. `home_tab.dart` header: feature's `farmLocalToday(farmTimezone)?.formatLong() ?? _formatDate(DateTime.now())` renders the **UTC date** when `farmTimezone` is null (because `farmLocalToday(null)` returns a non-null UTC `Date`). Fixed to only use `farmLocalToday` when a timezone exists; otherwise device-local date — matching the app contract (never silently present UTC/server date as user-local).
2. `add_crop_screen.dart` (main): identical latent issue — `farmLocalToday(farm.timezone)?.toDateTime() ?? _selectedSowingDate` defaults to UTC date for timezone-less farms. Same null-guard fix applied (device today).
3. `home_dashboard_test.dart` (feature-added): expected header text used `padLeft(2,'0')` day and partial uppercase, diverging from the actual `_formatDate` format (`TUESDAY, 8 DECEMBER`); corrected to the real format.

## 4. Authoritative Resolver + GPS/Farm Timezone Flows
- Single backend resolver: `app/modules/locations/timezone_resolver.py` (`resolve_timezone`, `resolve_timezone_certain`). Feature's `app.shared.timezone_resolver` import in dashboard service was **redirected** to this module (no duplicate resolver introduced).
- **GPS flow:** login + permission → lat/lng acquired → `GET /api/v1/dashboard?latitude=..&longitude=..` → backend `_resolve_request_timezone` resolves GPS via resolver → IANA; greeting + top-level `timezone` returned; header date/weather observation times/sunrise/sunset/forecast dates render in that zone. Refresh on resume reuses fresh GPS fix. No login GPS requirement, no continuous tracking.
- **Farm flow:** each farm carries its own stored lat/lng + IANA tz (server-resolved at create/update, enforced server-side). Farm weather cards and farm-local dates use the farm's zone — independent of user GPS, device tz, server tz, and other farms.
- **Independent contexts:** each weather context carries source (GPS/FARM), farmId, lat/lng, location name, authoritative tz, observation timestamp, last-successful-fetch timestamp. Cache keyed per coordinate pair; shared cache OK for identical coords but identity/labels/refresh state stay per-context.
- **Unresolved tz policy:** no GPS permission → device card omitted, greeting/date fall back to farm timezone then server-local; header date with no tz → device-local (fix in section 3). Never silently farm/server time as user-local.

## 5. WeatherAPI Parsing Contract (summary)
- Epoch/provider timestamps → aware UTC instants; `last_updated` + `sunrise`/`sunset` are provider-local clock strings interpreted in the provider's IANA `tz_id` (ZoneInfo) then serialized as RFC 3339 offset-bearing instants; the mobile side converts once into the requested geographical zone via `toFarmLocal(instant, timezone)`.
- `fetched_at` = `datetime.now(timezone.utc)` at fetch time (ISO 8601 UTC).
- No hardcoded offsets, no `DateTime.toLocal()` as authority, no double conversion. DST-safe on both sides via IANA.
- Full detail: `INT_04_WEATHER_TIMESTAMP_CONTRACT.md`.

## 6. Dashboard Carousel & Details (premium) — verified
- **Carousel:** card order GPS-first then farms; GPS card blue gradient with actual GPS location name; farm cards teal gradient with actual farm name + short address. Each card: temperature, condition, humidity, rain chance, wind speed, observation/update info, freshness status. Compact responsive layout with always-visible footer (source chip, stale/cached state, location, `Updated …`). No clipped footer/badges/text at 320–480dp; auto-scroll + swipe preserved; pause during interaction/backgrounding. No farm tabs/dropdowns.
- **Details screen:** clean app bar; actual farm/GPS name; refresh action with rotation animation; condition-aware hero; temp + feels-like; local observation time (with tz abbreviation chip, e.g. `IST`); compact measurement grid (humidity/rain/wind/pressure/UV/visibility); sunrise/sunset timeline; daylight duration; last-successful fetch time; provider+coordinate info; no blank spacing; no duplicate location info.
- **Real refresh:** context identified; coords/tz preserved; `bypass_cache=true`; 30s module-level rate limit; previous data kept visible during fetch and on failure; duplicate concurrent requests prevented (`_requestId` guard); on success `onWeatherUpdated` → `updateCache` syncs the matching dashboard card. Observation time vs fetch time vs cached vs rate-limited vs failed vs fresh are distinguished; cached fallback never reported as fresh; last-successful timestamp untouched on failure; no GPS re-acquisition on farm refresh.

## 7. Backend Test Results (actual counts)
| Suite | Result |
|---|---|
| Weather module (`app/modules/weather/tests/`) | **180 passed**, 0 failed |
| Dashboard module incl. `test_dashboard_timezone.py` | **4 passed**, 0 failed |
| Weather + dashboard combined | **184 passed**, 0 failed |
| Full backend suite | **1788 passed, 13 failed, 3 warnings** |

The 13 full-suite failures are all **pre-existing/environmental**, none caused by INT-04:
- `app/modules/scheduler/tests/test_persistent_scheduler.py` (11) — `pg_engine` fixture requires live PostgreSQL (`postgresql+psycopg://test:<redacted>@localhost:5432/test_db`); env-gated; per restrictions no DB is started/modified. (INT-03 reported 12; the set varies with fixture collection but is the same class.)
- `app/modules/chat/tests/test_ai_repro.py::test_ai_provider_call` — requires live AI endpoint; established environmental failure.
- `app/modules/ai_engine/tests/test_context_builder.py::test_build_returns_complete_context` — **temporal flake**: fixture pins `sowing_date = datetime.now(UTC).date() - 45 days`, builder uses `farm_today(farm)` (Asia/Kolkata). Between 18:30–24:00 UTC the Kolkata date is +1 vs UTC → age 46 ≠ 45. Verified failing today at 18:50 UTC (Kolkata 00:20); passes outside that window. Independent of INT-04 (untouched files; same behavior on main).

## 8. Flutter Test Results (actual counts)
| Suite | Result |
|---|---|
| Targeted: weather detail + home dashboard + farm detail + add-farm form + timezone utils | **48 passed**, 0 failed |
| Full `flutter test` | **407 passed**, 0 failed |
| INT-03 baseline | 407 passed — **preserved exactly** |

### Analyzer
- `flutter analyze`: **12 issues**, all `info` (`withOpacity` deprecation in pre-existing `crops_tab.dart` / `seedling_illustration.dart`). None in integrated files. 0 errors.

### Whitespace / migrations
- Trailing-whitespace/tab check on all 22 integrated/patched files: clean.
- Alembic: single head `a7c3e9f1b2d4` (main 24-file chain preserved; duplicate feature migration excluded).

## 9. Changed Files (workspace vs main backup artifact)
- **Integrated from feature (SHA-verified identical):** backend weather `service.py`, `schemas.py`, `cache.py`, `router.py`, `test_weather_service.py`, `test_weather_router.py`; dashboard `router.py`, `tests/test_dashboard_timezone.py` (new); mobile `weather_model.dart`, `weather_repository.dart`, `weather_detail_context.dart`, `weather_carousel_provider.dart`, `weather_detail_screen.dart`, `home_tab.dart`, `dashboard_model.dart`, `dashboard_repository.dart`, `dashboard_provider.dart`; tests `weather_detail_screen_test.dart`, `home_dashboard_test.dart`, `add_farm_form_test.dart`, `farm_detail_screen_test.dart`.
- **Blended:** dashboard `service.py` (feature tz greeting/resolver + main `farm_today`/`wind_speed`), dashboard `schemas.py` (main `wind_speed` + feature `timezone`).
- **Patched post-copy:** `home_tab.dart` (null-tz header fallback), `add_crop_screen.dart` (null-tz default sowing date), `home_dashboard_test.dart` (expectation format).
- **Kept from main/workspace:** backend weather provider/openmeteo/exceptions/robustness tests; farm module entirely; `recommended_crops_flow_test.dart` (INT-03 480dp patch).
- **Unchanged:** scheduler/FCM business logic, crop recommendation UI, migration chain, resolver, timezone utils, pubspec.

## 10. Remaining Limitations
- 11 scheduler tests require live PostgreSQL (INT-06 scope); not run/modified.
- `test_ai_provider_call` requires live AI endpoint.
- `test_build_returns_complete_context` is a temporal flake (18:30–24:00 UTC window) — pre-existing; documented, not hidden.
- Header date with no timezone falls back to device-local (documented policy); GPS-permission-denied flows show no device card by design.
- WeatherAPI boundary `tz_id` vs resolver mismatch at timezone borders: provider `tz_id` stays authoritative for interpreting provider-local timestamps; requested coordinates remain authoritative for display.

## 11. Restrictions Honored
No originals/backups modified; no duplicate resolver/migration; no crop UI changes; no scheduler/FCM logic changes; no migrations applied; no DB modified/accessed; no production access; no APK build/install; backend not restarted; no commit/push/PR.

## 12. Readiness for INT-05
- Backend weather/dashboard/timezone deltas integrated and green (184 targeted; full suite 1788 pass with only documented pre-existing failures).
- Flutter 407/407 pass, analyzer clean of new issues, whitespace clean, single Alembic head.
- **STOP — awaiting explicit approval before INT-05.**
