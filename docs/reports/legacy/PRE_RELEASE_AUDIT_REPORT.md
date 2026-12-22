# FarmMate AI — Pre-Release Audit Report

**Project:** FarmMate AI (`D:\Projects\Farmate_AI`)
**Branch:** `main`
**Audit date:** 2026-12-02
**Scope:** Git + security + functional + automated verification of the current working tree.
**Constraints honored during this audit:** no commit, no push, no Render deployment, no production database access, no APK rebuild, no destructive Git operations; all existing user changes preserved; Brevo functionality untouched; no credentials or API keys appear in this report.

---

## 1. Executive summary

FarmMate AI is a FastAPI backend + Flutter mobile app. The working tree contains substantial uncommitted work spanning five areas: backend test-environment isolation, WeatherAPI integration with dashboard weather cards, a new farm map-location picker with Nominatim address auto-fill, a premium weather dashboard/provider architecture, and backend test improvements. Also present are temporary diagnostic scripts that must **not** be committed.

**One critical security issue was found and fixed during this audit:** the FastAPI backend's default `httpx` INFO logging printed full outbound request URLs — including the WeatherAPI key in the query string — into the live server log. The fix (silencing `httpx`/`httpcore` loggers) is in the working tree and was re-verified live with zero key matches.

**Automated verification (all fresh, post-fix):**

| Suite | Result |
|---|---|
| `flutter analyze` | 1 warning (pre-existing, trivial); exit 0 |
| `flutter test` (full mobile suite) | **215 passed, 0 failed**; exit 0 |
| Backend `pytest -q` | **1558 passed, 1 failed, 1 error** (both pre-existing); exit 1 |
| Live Nominatim geocoding tests | 4/4 passed |
| `flutter build web --debug` | success |
| Live WeatherAPI E2E (`APP_ENV=test`) | provider_location + last_updated verified |
| Live credential-redaction re-check | 0 key matches in logs (post-fix) |

**Final readiness verdict: NOT READY** — see Section 16. No blocking code defect was found in the new features; the blockers are packaging/CI items (orphaned screen, one analyzer warning, two pre-existing test-suite breakages, a Render env-var gap) plus unverified on-device E2E.

---

## 2. Root causes and implemented fixes

### 2.1 CRITICAL — API key leaked into server logs via httpx
- **Root cause:** `httpx` logs every outbound request URL at INFO level, including query strings. The weather provider's live request appeared in the log as
  `httpx | HTTP Request: GET https://api.weatherapi.com/v1/forecast.json?key=<WEATHERAPI key>&q=... "HTTP/1.1 200 OK"`.
- **Fix (in working tree):** `backend/app/core/logging.py` now sets `httpx` and `httpcore` loggers to WARNING after `basicConfig`, so outbound request URLs never reach logs.
- **Verification:** captured live logs before the fix (key present) and after (0 key matches; only `weather provider ok [correlation=...] attempt=1 status=200` lines). Unit test `test_provider_api_key_never_logged` additionally asserts the key never appears in captured logs.

### 2.2 WeatherProvider request details
- Provider logs only correlation id + status; key is read from `settings.WEATHERAPI_API_KEY` as a `SecretStr`; 401/403/429/5xx/4xx paths never log request parameters.

### 2.3 ProviderNotFoundError (prior work, regression-tested)
- Weather state was created with the wrong Provider context. Fixed with the `MultiProvider` creation-context pattern; guarded by `test/main_shell_provider_regression_test.dart` (no `ProviderNotFoundException` across farm-switch, fallback, and initial-load paths).

### 2.4 Weather source priority (prior work)
- `WeatherProvider.loadCurrentWeather` implements farm → device → manual priority; `reloadForFarmSwitch` refetches on farm change; request-id dedup plus `_pendingReload` prevent duplicate concurrent requests. Covered by `weather_provider_test.dart`.

### 2.5 Reverse-geocoding null safety (prior work)
- Nominatim reverse-geocode can return places with missing admin parts; the client returns partial results with `null` parts rather than throwing; the picker degrades gracefully (editable warning banner) and never invents values.

---

## 3. Complete file-by-file Git classification

State: **all changes unstaged** (nothing staged/committed). `git diff --check` clean (no whitespace errors). Temporary diagnostic files are listed but **excluded** from all commit groups.

### 3.1 Backend — modified
| File | Classification → commit group |
|---|---|
| `backend/app/core/logging.py` | **CRITICAL fix** (httpx/httpcore redaction) → **group 2** |
| `backend/app/main.py` | env-isolation wiring → **group 1** |
| `backend/app/modules/scheduler/jobs.py` | scheduler disabled under `is_local_test` → **group 1** |
| `backend/app/modules/notifications/fcm_service.py` | no FCM pushes in test env + empty-FID early return → **group 1** |
| `backend/tests/test_env_isolation.py` | hermetic env isolation (monkeypatch delenv) → **group 1** |
| `backend/app/modules/weather/service.py` | `provider_location`, `last_updated` (ZoneInfo-aware) → **group 2** |
| `backend/app/modules/weather/schemas.py` | weather response fields → **group 2** |
| `backend/app/modules/dashboard/service.py` | weather/farm card fields (`location_label`, `provider_location`, `last_updated`, `has_coordinates`, `latitude`/`longitude`) → **group 2** |
| `backend/app/modules/dashboard/schemas.py` | dashboard response schemas → **group 2** |
| `backend/app/modules/advisor/tests/test_advisor_service.py` | test improvements → **group 5** |
| `backend/app/modules/ai_engine/tests/test_context_builder.py` | test improvements → **group 5** |

### 3.2 Backend — untracked temporary (EXCLUDE from commits)
- `backend/run_migrations.py` (wraps `alembic upgrade head`)
- `backend/test_check_migration.py`, `backend/test_check_tables.py`, `backend/test_enum_check.py` (DB diagnostics)
- These are diagnostic scripts; keep uncommitted or delete. Delete after deploy or keep in a scratch dir.

### 3.3 Mobile — modified
| File | Classification → commit group |
|---|---|
| `mobile/lib/core/config/api_config.dart` | production URL pinning + `resolveBaseUrl` → **group 4** |
| `mobile/lib/core/location/location_service.dart` | location core → **group 3** |
| `mobile/lib/features/farm/presentation/widgets/add_farm_form.dart` | picker launch + editable address fields → **group 3** |
| `mobile/lib/features/farm/presentation/screens/add_farm_screen.dart` | wiring → **group 3** |
| `mobile/lib/features/dashboard/**` (models, repository, home_tab, main_shell, provider) | premium weather UI + provider architecture → **group 4** |
| `mobile/lib/features/weather/**` (model, repository, location_service, provider) | weather source priority + fields → **group 4** |
| `mobile/lib/features/auth/presentation/screens/register_screen.dart` | UI refinement → **group 4** |
| `mobile/lib/features/onboarding/screens/post_login_onboarding_screen.dart` | UI refinement → **group 4** |
| `mobile/pubspec.yaml`, `mobile/pubspec.lock` | deps: `flutter_map ^8.2.2`, `latlong2 ^0.9.1` → **group 3** |
| `mobile/test/api_config_test.dart`, `mobile/test/home_dashboard_test.dart` | tests → **group 4** |

### 3.4 Mobile — untracked new
| File | Classification → commit group |
|---|---|
| `mobile/lib/core/location/geocoding_client.dart` | `NominatimClient` (throttle, cache, Indian admin mapping) → **group 3** |
| `mobile/lib/features/farm/presentation/widgets/farm_location_picker.dart` | full-screen map picker → **group 3** |
| `mobile/lib/features/weather/presentation/` (includes `weather_detail_screen.dart`) | **ORPHANED — no route references it** (grep-verified) → **group 4, but drop or wire up first** |
| `mobile/test/farm_location_picker_widget_test.dart` | 4 widget tests → **group 3** |
| `mobile/test/live_geocoding_test.dart` | 4 live network tests → **group 3** |
| `mobile/test/home_weather_fallback_test.dart` | fallback coverage → **group 4** |
| `mobile/test/weather_repository_test.dart` | envelope parsing → **group 4** |
| `mobile/test/main_shell_provider_regression_test.dart` | provider regression → **group 4** |

### 3.5 Mobile — untracked temporary (EXCLUDE from commits)
- `mobile/fix_test.py` (one-off test-repair script; not valid Dart test)

### 3.6 Scripts — untracked new (KEEP — group 1)
- `scripts/deployment/build-production-apk.ps1`, `scripts/development/start-backend-test.ps1`, `scripts/development/start-flutter-web.ps1`

### 3.7 Deployment config
- `backend/render.yaml` (tracked, clean — no secrets committed; all secrets are `sync: false`). **Gap:** does **not** declare `WEATHERAPI_API_KEY` (see Section 14).

---

## 4. Security audit and credential redaction verification

**Verified (live):**
1. **CRITICAL httpx leak — confirmed and fixed.** Live server log before fix contained the full WeatherAPI URL including `?key=<redacted>`. After the `logging.py` fix: **0 key matches**, no `httpx`/`httpcore` lines at all.
2. Weather creds are `SecretStr`; provider error paths (401/403/429/5xx/4xx) never log parameters; only correlation id + status are logged.
3. Unit test `test_provider_api_key_never_logged` asserts the key string absent from `caplog`.
4. `render.yaml` contains **no secrets** (all `sync: false`, prompted at deploy).
5. `backend/.env.example` contains only placeholder values; `.env*` are gitignored (confirmed via `git check-ignore`). No real keys appear in tracked or staged content.
6. No credentials or API keys appear anywhere in this report.

**Local-test policy:** local testing never connects to the production database; APP_ENV `test`/`testing` forces email provider to `disabled` and refuses Supabase production hosts (Section 5).

**Unverified:** external-service secret rotation is out of scope; the WeatherAPI key and Brevo keys were not rotated (not requested).

---

## 5. Environment isolation verification

**Verified (live boot + tests):**
- `APP_ENV=test` boots the app with scheduler disabled, Firebase/FCM push creation suppressed, and email provider forced to `disabled`.
- `backend/app/core/config.py` validator rejects `pooler.supabase.com` (production Supabase host) when `APP_ENV == test`; `.env.test` is loaded on top of `.env` (real env vars win).
- pytest forces `APP_ENV=testing` + per-test in-memory SQLite (`sqlite:///:memory:` with StaticPool) via `backend/conftest.py`/`backend/app/conftest.py`.
- Hermetic `tests/test_env_isolation.py` monkeypatch-delenvs `BREVO_API_KEY`/`EMAIL_FROM` to prove no accidental leak of dev values.
- Production URL pinning: `ApiConfig.resolveBaseUrl` returns `https://farmate-ai-api.onrender.com/api/v1` when `APP_ENV=production`, ignoring `API_BASE_URL` overrides — unit-tested in `mobile/test/api_config_test.dart`.

---

## 6. Map picker and geocoding verification

**Software:** `fluttermap` + `NominatimClient` (Dio), 1 req/s throttle, 30-min in-memory cache (cap 120), `countrycodes=in`, conservative Indian admin mapping (state → state_district/county → municipality/township/city_district/suburb → village/town/hamlet/city), never invents values.

**Automated (all pass):**
- **Picker widget tests — 4/4** (`farm_location_picker_widget_test.dart`):
  1. Initial-location prefill shown; confirm button enabled.
  2. Full save round-trip via `FarmLocationPicker.open` returns exact coordinates + all four address parts.
  3. Missing mandal/village → editable-warning banner; fields still manual-editable.
  4. GPS denied → permission banner, **no exception**, fields empty but editable.
- **Live Nominatim tests — 4/4** (`live_geocoding_test.dart`, real public API, throttled):
  1. Reverse-geocode 15.21542,79.9039 (near Kandukur, Andhra Pradesh) → non-empty state AP; district/mandal/village non-empty where present.
  2. Forward search `Nellore` ≤ 6 results with nonzero coordinates.
  3. `Chennai` results restricted to India (`countrycodes=in`).
  4. Cache identity (identical object on repeat call).
  - One transient 10 s receive-timeout on `search('Nellore')` occurred during a combined run (network flake) and passed cleanly on immediate re-run.

**Unverified:** interactive map pan/drop → live reverse-geocode auto-fill inside a running app (no browser/device E2E available headlessly). The exact client code path used for auto-fill is covered by the live tests above; the in-app wiring is covered by code-path audit + widget tests, but not by a live UI run.

---

## 7. Weather and dashboard verification

**Automated + live:**
- Live WeatherAPI round-trip against the local test server (`APP_ENV=test`, port 8010, since stopped): `GET /weather/current` returned current weather with **`provider_location`** and **`last_updated`** populated (ZoneInfo-aware parse of `"YYYY-MM-DD HH:MM"` + `tz_id`).
- Dashboard response verified to include weather card fields (`location_label`, `provider_location`, `last_updated`, `has_coordinates`) and farm card `latitude`/`longitude`.
- `weather_repository_test.dart` (5 tests) covers envelope parsing, integer measurements incl. zero, `success=false` messages, missing data envelope, and server-error surfacing.
- `weather_provider_test.dart` covers source priority (farm → device → manual), request-id dedup, `_pendingReload`, farm-switch reload, and clear.
- No `ProviderNotFoundError`; no repeated/duplicate requests (dedup verified in provider tests).

**Unverified:** on-device live weather with real GPS location.

---

## 8. Flutter analyze and test results

```
$ flutter analyze
Analyzing mobile...
warning - The value of the local variable 'farmScrollable' isn't used.
        - test\main_shell_provider_regression_test.dart:278:11
1 issue found. (ran in ~60s)
```
Exit code 0. The single warning is pre-existing (leftover variable from an unapplied one-off fix script) and trivial to remove.

```
$ flutter test
215 passed, 0 failed        (full mobile suite, ~62s)
```
Exit code 0. Includes the 4 picker widget tests and 4 live geocoding tests. No assertion leaks, no `takeException` failures.

Known caveats: `testWidgets` mocks `HttpClient` (returns 400) so widget tests cannot hit network; plain `test()` uses the real network (used for the live geocoding tests).

---

## 9. Backend test results

```
$ cd backend && python -m pytest -q
1 failed, 1558 passed, 1 error, 1 warning in ~55s
```
Exit code 1 due to the failure + error below — **both pre-existing and unrelated to this change set**:
1. **FAILED** `test_ai_connectivity.py::test_ai` — `async def` test without an async plugin marker (pytest-asyncio). Needs `@pytest.mark.asyncio` (or `pytest.mark.skip`) — it currently errors at run time as "async def functions are not natively supported".
2. **ERROR** `scripts/test_smtp.py::test_smtp` — references a nonexistent `recipient` fixture. This diagnostic script should be excluded from the test path (it lives under `scripts/` and matches pytest's `test_*.py`).
3. **WARNING** `StarletteDeprecationWarning` — `httpx` together with `starlette.testclient` is deprecated upstream; non-blocking.

`test_env_isolation.py`, weather, dashboard, advisor, and ai_engine suites all pass.

---

## 10. Manual runtime verification results

| Check | Result |
|---|---|
| Backend boot under `APP_ENV=test` (uvicorn 127.0.0.1:8010) | ✅ clean boot; scheduler/FCM/email isolation confirmed; server stopped after verification |
| Live WeatherAPI E2E | ✅ `provider_location` + `last_updated` returned |
| Log redaction before/after fix | ✅ key leaked before (captured), 0 matches after |
| Live Nominatim (reverse + search + cache) | ✅ 4/4 |
| `flutter build web --debug` | ✅ success (Web smoke) |
| Native Android/iOS build | ❌ not run (no Android SDK/Visual Studio toolchain in environment) |
| In-app interactive map pan/drop + GPS, address auto-fill on a device | ❌ **unverified** (no interactive device/browser available) |
| APK build | ⛔ not performed (explicit constraint) |

---

## 11. Remaining bugs and limitations

1. **Orphaned screen (new):** `mobile/lib/features/weather/presentation/weather_detail_screen.dart` is not referenced by any route or navigator — dead code if shipped. Wire it up or exclude it.
2. **Analyzer warning:** unused `farmScrollable` local var at `main_shell_provider_regression_test.dart:278`.
3. **Test suite breakages (pre-existing):** `test_ai_connectivity.py::test_ai` (async marker) and `scripts/test_smtp.py` (missing fixture). Fix or exclude before CI is green.
4. **Live-geocoding tests depend on network** — if CI runs on offline runners, gate them (e.g. `skip` tag or a separate shard).
5. **On-device interactive E2E unverved** — map picker + GPS + auto-fill must be exercised on a real device before release.
6. **Nominatim 1 req/s throttle + receive timeout:** one live search aborted after 10 s during testing (transient). Consider raising the client `receiveTimeout` (10 s default) for slow geocoder responses.

---

## 12. Database migration requirements

- **This change set requires no new database migration.** Season/weather data is computed on the fly and served read-mostly through dashboard/weather services; nothing new is persisted.
- Farm coordinates are already persisted: the `farms` table includes `latitude`/`longitude` (migration `6ec7e914bce7_create_farms_table.py`), predating this audit.
- Before any production deploy, run `uv run alembic upgrade head` in `backend/` to bring the database to the latest revision (includes the legacy PostgreSQL enum-name normalization from commit `dec7ac8`). This must be run against the **production** DB as part of the deploy **after** approval — it was **not** run during this audit (production DB access was forbidden).
- `backend/run_migrations.py` wraps this exact command and is the local helper for it (kept out of commits as a diagnostic).

---

## 13. Exact PowerShell staging and commit commands

Run from `D:\Projects\Farmate_AI` (PowerShell), **in order**. These were **not executed** during the audit (no-commit constraint) — review and run only after approval.

**Group 1 — env isolation + scripts**
```powershell
git add backend/app/main.py backend/app/modules/scheduler/jobs.py `
        backend/app/modules/notifications/fcm_service.py backend/tests/test_env_isolation.py scripts/
git commit -m "chore(backend): isolate test env (scheduler, FCM, email) and add run scripts
Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

**Group 2 — weather backend + credential redaction (critical)**
```powershell
git add backend/app/core/logging.py backend/app/modules/weather backend/app/modules/dashboard
git commit -m "fix(backend): silence httpx request logging; add weather dashboard fields
Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

**Group 3 — farm location picker + address resolution**
```powershell
git add mobile/lib/core/location mobile/lib/features/farm/presentation/widgets/farm_location_picker.dart `
        mobile/lib/features/farm/presentation/widgets/add_farm_form.dart `
        mobile/lib/features/farm/presentation/screens/add_farm_screen.dart `
        mobile/pubspec.yaml mobile/pubspec.lock `
        mobile/test/farm_location_picker_widget_test.dart mobile/test/live_geocoding_test.dart
git commit -m "feat(farm): map location picker with Nominatim address auto-fill
Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

**Group 4 — premium dashboard/weather UI + provider architecture**
```powershell
git add mobile/lib/features/dashboard mobile/lib/features/weather mobile/lib/features/auth `
        mobile/lib/features/onboarding mobile/lib/core/config `
        mobile/test/api_config_test.dart mobile/test/home_dashboard_test.dart `
        mobile/test/home_weather_fallback_test.dart mobile/test/weather_repository_test.dart `
        mobile/test/main_shell_provider_regression_test.dart
# If weather_detail_screen.dart remains unwired, drop it first:
#   git reset mobile/lib/features/weather/presentation/weather_detail_screen.dart
git commit -m "feat(dashboard): premium weather UI with farm/device source priority
Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

**Group 5 — remaining backend test improvements**
```powershell
git add backend/app/modules/advisor/tests/test_advisor_service.py `
        backend/app/modules/ai_engine/tests/test_context_builder.py
git commit -m "test(backend): improve advisor and context builder tests
Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

**Excluded temp files (leave uncommitted or delete):**
`backend/run_migrations.py`, `backend/test_check_migration.py`, `backend/test_check_tables.py`, `backend/test_enum_check.py`, `mobile/fix_test.py`.

---

## 14. Render deployment checklist

Config file: `backend/render.yaml` (web service `farmmate-backend`, Python, `uv sync --frozen`, start `uv run uvicorn app.main:app --host 0.0.0.0 --port $PORT`, health check `/`).

Checklist (do **not** run until approved — deployment forbidden during audit):
1. **Add `WEATHERAPI_API_KEY`** (secret env var) — currently **missing** from `render.yaml`'s envVars; the weather feature will fail to start/respond in production without it.
2. Confirm all `sync: false` secrets are set in the Render dashboard before first deploy: `DATABASE_URL` (external URL recommended), `JWT_SECRET_KEY`, `AI_API_URL`, `AI_API_KEY`, `AI_MODEL`, `SMTP_*`, `ALLOWED_ORIGINS`, `FIREBASE_SERVICE_ACCOUNT_KEY_PATH`.
3. Confirm `APP_ENV=production` (set in `render.yaml`) — the mobile app pins the production base URL to `https://farmate-ai-api.onrender.com/api/v1`.
4. Run `uv run alembic upgrade head` as part of the deploy (see Section 12).
5. Verify the health check (`/`) returns 200 after deploy.
6. Smoke a live `GET /weather/current` and confirm **no** URL/query-string/key appears in Render runtime logs (redaction fix shipped in Group 2).
7. Brevo: `EMAIL_PROVIDER=brevo` with verified `EMAIL_FROM` (production startup fails if missing/invalid) — **do not modify Brevo setup**.
8. Set `ALLOWED_ORIGINS` to the real production web origin(s).

---

## 15. Production APK build commands

Per `scripts/deployment/build-production-apk.ps1` (run on a machine with the Android toolchain — unavailable in this environment):

```powershell
# From D:\Projects\Farmate_AI
powershell -ExecutionPolicy Bypass -File scripts/deployment/build-production-apk.ps1
```

Equivalent manual step (compile-time env pinning):
```powershell
cd mobile
flutter build apk --release --dart-define=APP_ENV=production
# output: build/app/outputs/flutter-apk/app-release.apk
```
Notes: the production base URL is pinned via `ApiConfig.resolveBaseUrl` when `APP_ENV=production`; `APP_ENV` is consumed with `String.fromEnvironment`. **Not executed during audit (explicit constraint + no Android SDK).**

---

## 16. Final production readiness verdict

**NOT READY.** No critical functional defect remains in the new features and the credential-leak is fixed, but the following must be resolved before release:

1. **Fix or drop the orphaned `weather_detail_screen.dart`** (dead code if shipped).
2. **Remove the one analyzer warning** (`farmScrollable`, `main_shell_provider_regression_test.dart:278`).
3. **Fix/clean the two pre-existing pytest failures** (`test_ai_connectivity.py::test_ai` async marker; exclude `scripts/test_smtp.py` from the test path) so CI is green.
4. **Add `WEATHERAPI_API_KEY` to Render env config** before production deploy.
5. **Exercise the map picker + GPS + address auto-fill on a real device** (interactive E2E unverified this audit).
6. Decide whether the network-dependent live geocoding tests stay in the standard `flutter test` run (gate for offline CI).

**Blocker severity:** 0 critical code defects; 1 security issue fixed and verified; remaining items are packaging/CI/deployment-config and one unverified interactive UX path. After items 1–5 above, re-run the suites and the release is ready to commit (Groups 1–5, Section 13) and deploy (Section 14).

---

*Report generated by the pre-release audit. No commits, pushes, deployments, production database access, or APK builds were performed. Brevo configuration was not modified.*
