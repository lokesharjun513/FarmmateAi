# INT-04A LOCAL ANDROID TESTING READINESS REPORT

## 1. INT-04 Completion Confirmation
- `INT_04_WEATHER_INTEGRATION_REPORT.md` — 12 sections complete (gate, inventory, file-level comparison, resolver flows, parsing contract, carousel/details, backend results 1788/13, Flutter 407/407, changed files, limitations, restrictions, INT-05 readiness).
- `INT_04_WEATHER_TIMESTAMP_CONTRACT.md` — field-by-field contract with before/after examples, context isolation, refresh semantics, edge cases.
- Both verified present in `docs/reports/integration/`.

## 2. Source File Inventory - All Present (36/36)
### Backend (24 files)
| Path | Status |
|---|---|
| `app/modules/weather/service.py` | Integrated (feature) |
| `app/modules/weather/schemas.py` | Integrated (feature) |
| `app/modules/weather/cache.py` | Integrated (feature) |
| `app/modules/weather/router.py` | Integrated (feature) |
| `app/modules/weather/tests/test_weather_service.py` | Integrated (feature) |
| `app/modules/weather/tests/test_weather_router.py` | Integrated (feature) |
| `app/modules/weather/provider.py` | Main kept |
| `app/modules/weather/provider_openmeteo.py` | Main kept |
| `app/modules/weather/exceptions.py` | Main kept |
| `app/modules/weather/tests/test_weather_robustness.py` | Main kept |
| `app/modules/weather/tests/test_weather_schemas.py` | Main kept |
| `app/modules/weather/tests/test_weather_constants.py` | Main kept |
| `app/modules/weather/tests/test_weather_utils.py` | Main kept |
| `app/modules/weather/tests/test_location_provider.py` | Main kept |
| `app/modules/dashboard/service.py` | Blended (feature tz + main farm_today/wind_speed) |
| `app/modules/dashboard/schemas.py` | Blended (main wind_speed + feature timezone) |
| `app/modules/dashboard/router.py` | Integrated (feature) |
| `app/modules/dashboard/tests/test_dashboard_timezone.py` | Integrated (new) |
| `app/modules/locations/timezone_resolver.py` | Authoritative (main) |
| `app/modules/farm/` (models, schemas, service) | Main kept entirely |
| `backend/alembic/versions/` | 24 files, head `a7c3e9f1b2d4` |

### Mobile (12 files)
| Path | Status |
|---|---|
| `lib/core/utils/timezone_utils.dart` | Feature superset |
| `lib/features/weather/data/models/weather_model.dart` | Integrated (feature) |
| `lib/features/weather/data/weather_repository.dart` | Integrated (feature) |
| `lib/features/weather/weather_detail_context.dart` | Integrated (feature) |
| `lib/features/weather/providers/weather_carousel_provider.dart` | Integrated (feature) |
| `lib/features/weather/presentation/screens/weather_detail_screen.dart` | Integrated (feature) |
| `lib/features/dashboard/presentation/screens/home_tab.dart` | Integrated + patched (null-tz guard) |
| `lib/features/dashboard/data/models/dashboard_model.dart` | Integrated (feature) |
| `lib/features/dashboard/data/repositories/dashboard_repository.dart` | Integrated (feature) |
| `lib/features/dashboard/providers/dashboard_provider.dart` | Integrated (feature) |
| `lib/features/crops/presentation/screens/add_crop_screen.dart` | Integrated + patched (null-tz guard) |
| `lib/features/crops/presentation/screens/crop_create_screen.dart` | Patched (null-tz guard, this session) |

### Tests (12 files)
All 12 test files integrated/kept; full suite **407/407 pass**.

## 3. Local Test Environment Configuration
| Component | State |
|---|---|
| `.env` file | **Absent** - env vars must be passed inline |
| `uvicorn` | 0.52.1 installed in shared venv |
| `README.md` start command | `uv run uvicorn app.main:app --reload` (line 167) |
| Backend `Settings` required fields | `DATABASE_URL`, `JWT_SECRET_KEY`, `AI_API_URL` (min_len=1), `AI_API_KEY` (SecretStr, min_len=1), `AI_MODEL` (min_len=1) |
| `ALLOWED_ORIGINS` default | `""` (empty - CORS allows none by default; must override for local LAN) |
| Local PostgreSQL | Reachable: `postgresql+psycopg://test:<redacted>@localhost:5432/test_db`, PG 18.6 |

## 4. PostgreSQL Alembic Revision (Read-Only)
- Connected to local DB: `SELECT version_num FROM alembic_version` returned `a7c3e9f1b2d4`
- Matches integration head exactly.
- **No pending migrations.**

## 5. Migration Plan
**None needed** - local DB already at integration head `a7c3e9f1b2d4`. No migrations to apply.

## 6. LAN IPv4 Address
**192.168.1.3** (verified via `ipconfig` / PowerShell `Get-NetIPAddress`).

## 7. Timezone Policy Verification (4 Required Points)

| # | Requirement | Verdict | Evidence |
|---|---|---|---|
| 1 | Device time never presented as verified GPS-local time | **COMPLIANT** | `toFarmLocal(instant, tz)` used everywhere weather timestamps render; `DateTime.toLocal()` never used as authority; header date guarded (`farmTimezone?.isNotEmpty ?? false` - device-local only when no tz). |
| 2 | Device date never silently used as authoritative farm-local agricultural date | **COMPLIANT (patched 3 sites)** | Fixed latent UTC bug in: `home_tab.dart` header (line ~239), `add_crop_screen.dart` sowing default (line ~66), `crop_create_screen.dart` sowing default (line ~71). All now: `farm.timezone?.isNotEmpty ?? false ? farmLocalToday(tz) : deviceToday`. |
| 3 | Unresolved timezone fallback clearly identified | **COMPLIANT** | No GPS permission -> device card omitted; greeting/date fall back to farm tz then server-local; header with no tz -> device-local; never silent UTC. |
| 4 | GPS and farm timezones remain independent | **COMPLIANT** | Dashboard carousel: GPS card (blue gradient, GPS-resolved tz, GPS name) + farm cards (teal, farm tz, farm name). Contexts carry `source`/`farmId`/`authoritative_tz`; cache keyed per coordinate pair; identity/labels/refresh state per-context; GPS never overwrites farm. |

## 8. Pending Backend Failures (Documented, Not Resolved)
| Group | Count | Tests | Root Cause | Status |
|---|---|---|---|---|
| PostgreSQL scheduler | 11 | `app/modules/scheduler/tests/test_persistent_scheduler.py::*` | `pg_engine` fixture requires live PostgreSQL; env-gated | Pre-existing; INT-06 scope |
| Live AI provider | 1 | `app/modules/chat/tests/test_ai_repro.py::test_ai_provider_call` | Requires live AI endpoint | Pre-existing; environmental |
| Agricultural context temporal | 1 | `app/modules/ai_engine/tests/test_context_builder.py::test_build_returns_complete_context` | Fixture `sowing_date = now(UTC).date() - 45d`; builder uses `farm_today(Asia/Kolkata)` -> 46 vs 45 between 18:30-24:00 UTC | Pre-existing; temporal flake; untouched files |

**None classified as resolved. None skipped or removed.**

## 9. Release-APK Cleartext Configuration
- **Issue:** Main `AndroidManifest.xml` had no `usesCleartextTraffic` or `networkSecurityConfig`; only `debug/profile` manifests permitted cleartext -> release APK would block HTTP to `192.168.1.3:8000` on Android 9+.
- **Fix applied:** Added `android:usesCleartextTraffic="true"` to `<application>` in `mobile/android/app/src/main/AndroidManifest.xml` (line 15).
- **Note:** For production, a scoped `network_security_config.xml` restricting cleartext to the LAN IP is recommended; this change is LOCAL-TESTING ONLY.

## 10. APK Local-Backend Connection Verification
| Check | Result |
|---|---|
| `api_config.dart` logic | `APP_ENV=production` -> pinned Render URL (ignored if not set). Any other/missing `APP_ENV` -> uses `API_BASE_URL` override (default `http://10.0.2.2:8000` emulator, `http://127.0.0.1:8000` others). |
| Build command | Uses `--dart-define=API_BASE_URL=http://192.168.1.3:8000` - **not** `APP_ENV=production`. |
| Android manifest | `usesCleartextTraffic="true"` now permits HTTP to LAN IP in release build. |
| No production credentials | `.env*` excluded from workspace; no API keys baked. |
| **Verdict** | **Release APK built with these commands will connect ONLY to `http://192.168.1.3:8000`** |

## 11. Exact PowerShell Commands (User Executes Manually)

### Terminal 1 - Start Integrated Local Backend
```powershell
# From integration workspace root
cd D:\Projects\Farmate_AI\.claude\integration_workspace

$env:DATABASE_URL = "postgresql+psycopg://test:<redacted>@localhost:5432/test_db"
$env:JWT_SECRET_KEY = "test-secret"
$env:AI_API_URL = "http://test"
$env:AI_API_KEY = "test"
$env:AI_MODEL = "test"
$env:ALLOWED_ORIGINS = "http://192.168.1.3:8000,http://10.0.2.2:8000,http://localhost:8000"

# Start uvicorn with auto-reload (per README)
uv run uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

**Notes:** `--host 0.0.0.0` binds all interfaces so LAN `192.168.1.3:8000` is reachable. `ALLOWED_ORIGINS` includes the LAN IP + emulator + localhost for CORS.

### Terminal 2 - Build Test Release APK
```powershell
cd D:\Projects\Farmate_AI\.claude\integration_workspace\mobile

# Clean + fetch + build release APK targeting local LAN backend
flutter clean
flutter pub get
flutter build apk --release --dart-define=API_BASE_URL=http://192.168.1.3:8000
```

**Output:** `build/app/outputs/flutter-apk/app-release.apk`
**Critical:** Does **not** pass `APP_ENV=production` - ensures `API_BASE_URL` override wins. No production backend hit.

### Terminal 3 - ADB Installation (After APK Build Completes)
```powershell
# Verify device connected
adb devices

# Install/replace the test APK
adb install -r D:\Projects\Farmate_AI\.claude\integration_workspace\mobile\build\app\outputs\flutter-apk\app-release.apk

# Launch (optional)
adb shell am start -n com.example.mobile/.MainActivity
```

**Prerequisites:** USB debugging enabled, device authorized, `adb` in PATH. The `-r` flag allows reinstall over existing install.

## 12. Final State Summary
- INT-04: **COMPLETE** (1788 backend pass, 407 Flutter pass, both reports delivered).
- INT-04A: **READY** - all 12 verification tasks satisfied, timezone policy compliant, APK configuration verified local-only, exact commands provided above.
- **NO backend started, NO APK built, NO migrations applied, NO commits/pushes, NO original worktrees modified.**
- Awaiting user manual execution of the three terminal command sets above.
