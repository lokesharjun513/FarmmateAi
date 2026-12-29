# FarmMate AI — Weather Final Release Verification

**Final release decisions:**

| Area | Decision |
|---|---|
| Mobile application internal testing | **GO** — 1.0.8+27 frozen; all completed client, layout and physical-device checks passed |
| Production backend | **NO-GO for full sign-off** — health/readiness and connected DB verified; deployed Git commit and Auto-Deploy state not independently confirmed |
| Admin Portal security | **NO-GO for full sign-off** — enabled portal, confirmed TOTP, fresh password+TOTP login after restart, RBAC and AI Gateway safeguards verified; `ADMIN_MFA_REQUIRED=true` effective value and unconfirmed-admin redirect remain owner-reported only |
| Full production sign-off | **NO-GO** — pending independent Render configuration/commit/Auto-Deploy verification and backup exception |
| Public APK distribution | **NO-GO** — debug-signed APK is restricted to internal distribution |

The 1.0.8+27 hotfix passed all completed client and physical-device checks.
Render `ADMIN_MFA_REQUIRED=true` after restart remains **independently unverified**,
and backup/recovery readiness remains **UNVERIFIED / not passed** under the
owner-approved exception.

**Date:** 2026-12-29

## Final verification — 1.0.8+27

### Root cause and correction

`_HourlyForecastSection` in
`mobile/lib/features/weather/presentation/screens/weather_detail_screen.dart`
appended literal ASCII `?` (U+003F) to the formatted hourly temperature.
Production `/api/v1/weather/current` returned numeric values; the Flutter
model and `FarmNumbers.whole` handled them correctly, and other temperature
widgets already used U+00B0. This was a client source display defect, not
encoding, localization, font rendering or a backend defect.

Commit `970a616` replaced the literal character with existing
`_temperatureValue`, which emits `\u00B0`, and added six language/theme
formatting tests. Commit `b95ba6b` fixed the fixed-height hourly row that
reproduced a 13px Telugu unavailable-label vertical overflow by allowing
cards to size to their tallest content with a 136dp minimum height and 70dp
width. Commit `8027ede` bumped the version to `1.0.8+27`. No backend
redeployment was performed.

### Test results

- Focused weather/localization suite: **124 passed, 0 failed** (48 new
  responsive cases across English/Telugu/Hindi, 320/360/390/412/480dp and
  1.0/1.3/1.5x text scaling, available/zero/unavailable rain probability,
  positive/zero/negative and decimal temperatures, Light/Dark/System themes).
- `flutter analyze`: **No issues found**.
- Full `flutter test`: **1,212 passed, 2 failed**. Both failures are the two
  previously accepted historical crop-overview goldens in
  `liquid_sections_golden_test.dart`; there are no new regressions.

### Hotfix APK

| Property | Verified result |
|---|---|
| APK | `mobile/.local-testing/FarmMate-AI-1.0.8-27-PRODUCTION.apk` |
| Version / package | `1.0.8+27` / `com.example.mobile` |
| Architecture | `arm64-v8a` only (4 native libs) |
| Size | 25,961,932 bytes |
| SHA-256 | `A772FD4119B28AA6A380B0A55ABA8B3E8DB46AA3AEDEE27C3307A899C8FAD764` |
| Signature | APK v2 verified; existing Android Debug certificate unchanged |
| Certificate SHA-256 | `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` |
| Production endpoint | `https://farmate-ai-api.onrender.com` present in AOT; dev/local URLs absent |
| Install | `adb install -r` succeeded; no uninstall or data clear |
| Data preservation | `firstInstallTime` unchanged (`2026-12-28 11:28:39`); existing session and data intact |

All prior APK artifacts were retained.

### Physical-device verification — RMX3031

Evidence directory: `docs/screenshots/Production_1.0.8_27/` (28 PNG captures).

| Check | Result |
|---|---|
| Existing session and data | Pass. Authenticated dashboard resumed as Bharath Mamidi; Test farm (1 Acre), 1 active Black Gram crop and 11 tasks preserved. |
| Corrected hourly temperature | Pass. `24°`, `23°` render across English, Telugu and Hindi, Light and Dark; `04_hour_details_en.png` shows `24°`. |
| Weather Details metrics | Pass. Current 26°C, feels-like 28°C, high/low 29°/23°, humidity 85%, wind 9.4 km/h/gust 15 km/h/East 83°, pressure 1,017.0 mb, visibility 10.0 km, cloud cover 84%, UV 0, dew point 23°, heat index 28°, wind chill 26°, sunrise 6:35 AM, sunset 5:49 PM, moon phase 62%. |
| Hourly/daily forecasts and rain | Pass. Hourly probabilities 14%/15%/31%/30%/30%/37%; current-hour rain 28% vs daily 71%, rainfall 2.4 mm, daily average humidity 82%; daily rows Today/Wed/Thu visible with distinct probabilities. |
| Coordinate-based accuracy | Pass. Technical details show requested `15.2270274°, 79.8748206°` and WeatherAPI resolved Pokur, Andhra Pradesh; separate farm and Current Location weather cards. |
| Farm/location switching and refresh | Pass with one saved farm: carousel switches between `Test farm` and `Current Location` (Pokur / Kanigiri Road); manual refresh updates weather cards and data status remains Recent. Multi-farm switching not exercised because only one farm exists. |
| AI chat | Pass. Ask FarmMate AI answered a farm-weather question with local farm summary (Test farm, Clay, 1.0 Acre, Borewell, Rain-fed, Black Gram); external AI remains disabled/unproven. |
| Localization | Pass. English, Telugu and Hindi dashboard and Weather Details captured; three-language degree and unavailable handling also verified in widget tests. |
| Themes | Pass. Profile reports `Appearance\nLight`, `Dark` and `System`; System followed device night-mode toggle. |
| Scrolling/layout/clipping/crashes | No clipping, overflow or crash observed across scrolled Weather Details, tabs, chat and settings; focused logcat showed no `RenderFlex overflowed` or fatal exceptions. |

Representative screenshots: `01_dashboard_light_en.png`,
`03_weather_details_top_en.png`, `04_hour_details_en.png`,
`05_weather_metrics_en.png`, `06_weather_lower_en.png`,
`07_weather_bottom_en.png`, `08_weather_card2_en.png`,
`09_weather_card2_technical_en.png`, `10_farms_en.png`,
`11_crops_en.png`, `12_tasks_en.png`, `15_ask_ai_response_en.png`,
`16_profile_light_en.png`, `18_dashboard_te.png`,
`19_weather_details_te.png`, `21_dashboard_hi.png`,
`22_weather_details_hi.png`, `24_dashboard_dark_en.png`,
`25_weather_details_dark_en.png`, `26_profile_system_en.png`,
`28_profile_system_night_en.png`.

### 2026-12-29 14:53 UTC Render restart report (owner-supplied logs)

The owner supplied Render restart logs from `2026-12-29 14:53 UTC` confirming:
production backend startup successful, database connected, Admin Portal
enabled, Scheduler disabled, Render service live, root/health/readiness HTTP
200, and no startup exceptions. These are owner-supplied log findings; they do
not by themselves establish `ADMIN_MFA_REQUIRED=true`, the deployed Git commit
or Auto-Deploy state. Independent read-only checks at `14:50 UTC` confirmed
`/`, `/health`, `/health/ready` HTTP 200, Alembic `f2a3b4c5d6e7`, confirmed
Super Admin TOTP, 10 unused recovery codes, 15 permissions, provider
`approved=false`, 0 models, and `303` redirects from unauthenticated
`/admin/*` routes to `/admin/login`.

### Git publication status

The three verified mobile hotfix commits were pushed to `origin/main` after
an outgoing-diff secret-pattern scan (zero matches):

- `970a616` — degree symbol formatting fix
- `b95ba6b` — hourly card layout correction + responsive tests
- `8027ede` — version bump `1.0.8+27`

Local `main`, `origin/main` and `8027ede042abb58dae483b1cf6ba8902c6c2aca0`
match exactly. No unrelated working-tree changes were committed or pushed.

### Final sign-off checks (post-14:53 restart)

- **Fresh MFA login:** read-only audit at `15:02 UTC` (after the owner-reported
  `14:53 UTC` restart) shows `admin.mfa.challenge_issued` at `15:02:06`,
  `admin.mfa.challenge_succeeded` and `admin.login.succeeded` at `15:02:16`.
  The Security page shows `Enabled`, `A 6-digit authenticator code is required
  at every sign-in.` and `Unused recovery codes: 10`, with no setup key
  displayed.
- **Protected routes before authentication:** unauthenticated GET to `/admin`,
  `/admin/security`, `/admin/ai-gateway`, `/admin/audit` and `/admin/users`
  returned `303` to `/admin/login?next=...`; `/admin/login` returned `200` with
  a `Secure` CSRF cookie. The password stage does not create an admin session
  and the running service issues an MFA challenge for the confirmed account.
- **AI Gateway access and safeguards:** authenticated GET `/admin/ai-gateway`
  returned HTTP `200`; no provider-approval control was rendered, API keys are
  environment-managed only, and the database provider remains `approved=false`,
  `free_tier_verified=false`, `discovery_status=PENDING`, `0` models and `1`
  combo with `0` members. Super Admin holds all 15 permissions including
  `ai_gateway.view` and `ai_gateway.manage`.
- **Owner-reported configuration:** the owner stated "Both are enabled true"
  for the portal/MFA flags. The connected tool browser could not authenticate
  to the Render Dashboard, so `ADMIN_MFA_REQUIRED=true`, the deployed backend
  Git commit and Auto-Deploy disabled remain **owner-reported, not
  independently verified**. Source code in `app/admin/auth.py` enforces
  `/admin/security` redirection for unconfirmed admins when the flag is true,
  but no unconfirmed admin exists to exercise this behavior without modifying
  production admin data.

### Remaining limitations

- `ADMIN_MFA_REQUIRED=true` effective runtime value after restart,
  unconfirmed-admin route restriction, deployed backend Git commit and
  Render Auto-Deploy state were not independently verified from the Render
  Dashboard. Successful startup logs are not treated as proof of these values.
- Two previously accepted historical crop-overview golden failures remain in
  `liquid_sections_golden_test.dart`; no new regressions.
- Multi-farm switching was not physically verified because only one saved farm
  exists; dashboard/current-location weather carousel switching was verified.
- Production backup/recovery readiness remains **UNVERIFIED / not passed**
  under the owner-approved exception.
- External AI providers remain unapproved; local-first AI chat was verified
  and does not prove external Gateway inference.
- The `1.0.8+27` APK is debug-signed and restricted to internal distribution.

## Earlier 1.0.7+26 verification

This section supersedes the historical status and proposed operations below.
Final acceptance is **incomplete**, pending remaining device checks and
mandatory-MFA configuration verification after restart.

- Production administrator audit confirmed password/TOTP login success at
  `2026-12-29T12:34:04Z`. TOTP enrollment remains confirmed from
  `2026-12-29T09:55:22Z`; 10 unused recovery codes remain.
- Previously verified: AI Gateway management HTTP 200, all 15 Super Admin
  permissions, and production health/readiness HTTP 200. Provider approval
  safeguards remain unapproved; external inference is not proven by local-first chat.
- The AI Gateway permission catalog is committed in `main`. The narrow
  operator seed script exists locally but is untracked; catalog presence alone
  does not establish an automatic upgrade-time seed correction.
- Render authentication was owner-reported, but the connected tool browser
  opened the sign-in page. `ADMIN_MFA_REQUIRED=true` after a Render restart
  remains **unverified**, distinct from this account's successful TOTP login.
- Completed migration verification and recovery operations were not repeated.
  Production backup/recovery readiness remains **UNVERIFIED / not passed**
  under the owner-approved exception.

### Built and installed artifact

| Property | Verified result |
|---|---|
| APK | `mobile/.local-testing/FarmMate-AI-1.0.7-26-PRODUCTION.apk` |
| Version / package | `1.0.7+26` / `com.example.mobile` |
| Architecture | `arm64-v8a` only |
| Size | 25,961,932 bytes |
| SHA-256 | `022DF5AB2E3E4ABD96216D74194472994EB27EADA02DC14F6BE5064B645AB33B` |
| Signing | APK v2 verification passed; existing Android Debug certificate preserved |
| Certificate SHA-256 | `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` |
| Endpoint | Production Render origin present in AOT; localhost, 127.0.0.1 and 10.0.2.2 development endpoints absent |
| Install | `adb install -r` succeeded on RMX3031; no uninstall or data clear |
| Data-preservation evidence | First-install timestamp unchanged; existing authenticated dashboard, farm, crop and task counts visible |

This is a production-endpoint **internal-testing APK**, not a store-signed
release. Previous APK artifacts were retained.

### Actual physical-device observations

- Initial startup took several minutes and showed the reconnecting state;
  the app subsequently reached the existing authenticated dashboard.
- Dashboard displayed the existing Test farm, one crop, 11 tasks, and live
  weather: 26°C, humidity 81%, current-hour rain chance 20%, wind 12 km/h.
- Manual weather refresh was tapped; the card remained usable. The displayed
  update age did not change, so a fresh provider fetch is not certified.
- Actual screenshots:
  `docs/screenshots/Production_1.0.7_26/02_dashboard_light_en.png` and
  `docs/screenshots/Production_1.0.7_26/03_dashboard_manual_refresh.png`.
- Remaining checks: full Weather Details and forecast traversal, farm/location
  switching, profile/crops/tasks detail preservation, AI chat, Telugu/Hindi,
  Dark/System modes, layout inspection and crash review.
- On resume, ADB reported no connected device and mDNS discovered no services.
  Further physical testing is blocked until RMX3031 is reconnected.

### Resumed physical verification — final internal decision: NO-GO

The already-installed `1.0.7+26` was brought to the foreground without
rebuild, reinstall, uninstall or data clearing. RMX3031 initially connected,
then disconnected during the next Weather Details interaction. ADB mDNS
subsequently discovered no services.

| Check | Actual result |
|---|---|
| Existing session | PASS: dashboard resumed without authentication |
| Existing data | Existing Test farm, one acre, one crop and 11 tasks remained visible; full record-by-record preservation not reverified |
| Redesigned Weather Details | Opened successfully; location, observation time, condition, temperature, feels-like and daily high/low rendered |
| Current conditions | Dashboard showed 26°C, feels-like 28°C, humidity 84%, wind 10 km/h, sunrise 6:35 AM and sunset 5:49 PM |
| Rain distinction | Dashboard explicitly showed current-hour probability 21%; daily forecast showed 71%, 2.4 mm rainfall and average humidity 82% |
| Hourly forecast | Cards rendered with hourly probabilities, but temperatures visibly displayed `24?` rather than `24°`: confirmed presentation defect |
| Daily forecast | Today and Wednesday visible; Today 23°/29°, Wednesday 24°/29° with 56% rain probability; remaining rows not traversed |
| Coordinate accuracy | Farm locality displayed as Dubagrunta, Prakasam; prior API coordinate comparisons remain historical evidence, not a new device/request correlation |
| Refresh / farm switching | Earlier refresh tap recorded; multi-farm switching not verified (only one saved farm visible) |
| Layout | Weather hero and visible forecast cards inspected; full scrolling, metric grid, responsiveness and overflow checks incomplete |
| AI chat / languages / themes | Pending on this installed build; no new pass claimed |
| Crash freedom | No crash observed during the short successful navigation; full crash-log review and acceptance run incomplete |
| Render mandatory MFA | No connected browser tabs available on resume; runtime `ADMIN_MFA_REQUIRED=true` after restart still unverified |

Actual new device evidence:
[`04_weather_top.png`](../screenshots/Production_1.0.7_26/04_weather_top.png).
The screenshot visibly confirms the hourly temperature punctuation defect.
An attempted hourly-details capture did not execute after the ADB disconnect;
there is no successful `05_hour_details.png` evidence from this attempt.

**Final internal release decision: NO-GO for acceptance of 1.0.7+26.**
The confirmed hourly-temperature defect and incomplete mandatory checks prevent
a GO. This does not imply data loss or a failed installation. The installed app
and its data remain in place. Remaining acceptance requires a stable device
connection and authenticated Render access; correcting the display defect would
require a separately authorized source/build cycle.

### Targeted temperature hotfix investigation — build gate blocked

**Root cause:** `_HourlyForecastSection` appended a literal ASCII question
mark (U+003F) to the formatted number. The evidence screenshot shows that
same character and correctly renders degree signs elsewhere. This is a
source display-string defect, not a missing font glyph or API unit.

A fresh read-only production weather GET for `15.22704,79.87483` returned
HTTP 200: numeric current temperature 25.8, feels-like 28.4, first hourly
temperature 23.9, daily minimum 23.4 and maximum 28.8. The model parses these
as doubles; `FarmNumbers.whole` rounds and localizes numbers without units.
Missing hourly temperatures are omitted by the model, not changed to zero.

**Correction:** hourly cards now call existing `_temperatureValue`, whose
suffix is explicitly `\u00B0`. No layout, calculations, API or font changes.
Targeted source, regression tests and known-issue note committed locally as
`970a616`; no push or backend deployment performed.
Audit of Home, hero, feels-like, daily min/max, dew point, heat index,
wind chill and temperature summary found existing degree signs. Compact
labels retain `°`; dashboard and localized feels-like retain `°C`.
English, Telugu and Hindi feels-like resources already use U+00B0.

**Tests:** new six-case widget matrix covers positive, zero, negative,
decimal rounding (including +/-2.5), missing hourly/summary values, daily
min/max, explicit Celsius and compact units, three languages and both app
themes. The focused command was:

```text
flutter test test/weather_temperature_format_test.dart test/weather_detail_regression_test.dart test/weather_detail_screen_test.dart test/weather_model_test.dart test/weather_card_theme_test.dart test/home_weather_fallback_test.dart test/localization_coverage_test.dart
```

`flutter analyze`: **No issues found**. New test formatting and targeted
`git diff --check` passed.

Result: **71 passed, 2 failed**. Both failures are Telugu hourly-card
vertical overflow (13px with application themes) when rain probability is
unavailable. All degree/rounding assertions passed before the no-exception
assertion failed. These failures have not been suppressed or waived.

**Layout correction (owner-approved, commit `b95ba6b`):** the fixed 136dp
horizontal `SizedBox` constrained the hourly cards. It was replaced with a
horizontally scrollable `SingleChildScrollView` + `IntrinsicHeight` row where
each card keeps its 70dp width and 136dp minimum height, and grows vertically
only when localized unavailable labels require it. Typography, spacing,
alignment, card design and missing-value labels are preserved; no zero
substitution or truncation.

**Verification after layout correction:**

- Focused weather/localization suite: **124 passed, 0 failed**, including six
  unit/widget cases for degree symbols, positive/zero/negative/decimal
  rounding, missing values, English/Telugu/Hindi and Light/Dark; 48 new
  responsive cases across 320/360/390/412/480dp and 1.0/1.3/1.5x scaling;
  existing hourly/daily/responsive/overflow regressions.
- `flutter analyze`: **No issues found**.
- Full `flutter test`: **1,212 passed, 2 failed**. Both failures are the two
  previously accepted historical crop-overview goldens in
  `liquid_sections_golden_test.dart` (`crop overview empty state` and
  `crop overview populated`). There are no new regressions or golden failures
  in weather or hourly/daily forecasts.

### Hotfix APK 1.0.8+27

| Property | Verified result |
|---|---|
| APK | `mobile/.local-testing/FarmMate-AI-1.0.8-27-PRODUCTION.apk` |
| Version / package | `1.0.8+27` / `com.example.mobile` |
| Architecture | `arm64-v8a` only (4 native libs) |
| Size | 25,961,932 bytes |
| SHA-256 | `A772FD4119B28AA6A380B0A55ABA8B3E8DB46AA3AEDEE27C3307A899C8FAD764` |
| Signature | APK v2 verified; existing debug certificate unchanged |
| Certificate SHA-256 | `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae` |
| Endpoint | Production Render origin present in AOT; dev/local URLs absent |
| Commits | `970a616` formatting, `b95ba6b` layout, `8027ede` version bump |

All prior APK artifacts remain preserved. In-place installation and full
physical-device verification subsequently completed; see **Final verification —
1.0.8+27** above. Render mandatory MFA remains unverified.

## Historical audit record
**Scope:** Read-only production probes and local release/security checks. No
production database writes, push, deploy, environment change, APK build or
installation was performed.

## Executive result

The reported deployment is still commit
`2279388018ea7405fe0de8370d09c9178200ef15` (`Refresh final dashboard release
evidence`). The approved weather/security stack exists on local `main`, but is
not present on `origin/main` or in that deployment. The Render dashboard is not
authenticated in the connected browser, so deployment logs, environment,
database schema/revision and runtime behavior cannot be inspected or changed.

This is a release blocker. Health responses are not evidence that weather,
Gateway or Admin Portal functionality is correct.

## Git audit and integration state

- Current branch: `main`, HEAD `3414c39` (`docs(weather): record release
  readiness audit`).
- `origin/main`: `2279388` (`Refresh final dashboard release evidence`).
- Local `main` is **9 commits ahead**, with no divergence from `origin/main`.
  `git ls-remote` returned the same remote `main` commit.
- Every required weather/security commit is an ancestor of local `main`:
  `0499930`, `5ecabeb`, `89f84ff`, `d13101e`, full commit
  `0f7c1e22fbae5972b90c1daf60b99ae3729ea61e`, `a69a08d`, `1685b86`, and
  `3414c39`.
- The reported deployed commit is the exact base at which the local approved
  stack begins. The corrections were committed locally but were not pushed;
  therefore they were absent from remote and production.
- Other visible branches include `verification/final-rc` (`a99edd9`),
  `verification/final-regression` (`9761f04`), and
  `backup/pre-v101-cleanup` (`c1a1d00`). None was merged into this release
  candidate.
- Existing unrelated modified dashboard files and untracked workspace files
  remain untouched and unstaged.

**Integration recommendation:** local `main` already contains the approved
weather stack in dependency order. Do not cherry-pick it again. Before any
push, confirm the candidate with the owner and obtain authenticated Render
access so a connected deployment can be monitored. No force push is needed.

## Production endpoint probes

Read-only GET requests to `https://farmate-ai-api.onrender.com` returned:

| Endpoint | Result |
|---|---|
| `/` | HTTP 200, `status=healthy`, application version `1.0.0` |
| `/health` | HTTP 200, `status=healthy`, application version `1.0.0` |
| `/health/ready` | HTTP 200, `status=ready`, `database=connected` |

The readiness response indicates a database connection, not schema parity or
feature readiness. No production WeatherAPI authentication or fresh weather
response was verified in this audit.

## Credential scan

A tracked-working-tree pattern scan was run without printing credential
contents:

- No private-key header, GitHub token, AWS access-key or Slack-token pattern
  matches.
- Five tracked `WEATHERAPI_API_KEY` assignments were reviewed; **zero**
  non-placeholder assignments were found.
- The generated Firebase client key is public client configuration and was
  excluded from the private Google-key finding count.
- 44 inline database-URL/password pattern matches were confined to test files
  and documentation examples/reports; no production application/config file
  was among the matches. This pattern scan does not certify all Git history or
  ignored local files.
- No tracked `.env` file exists. `backend/.env` and `backend/.env.test` remain
  ignored by Git.
- No key from `backend/.env` was read or printed. Production secret presence
  could not be independently inspected without Render access.
- Cleanup commit `0f7c1e2` is present in local `main`; old Git history was not
  rewritten.

## Admin Portal

The portal already exists in source; no source change is needed to mount it.
`backend/render.yaml` sets **`ADMIN_ENABLED=false`**, and
`app.admin.setup.mount_admin` registers no admin routes unless that setting is
true. The supported production switch is:

- `ADMIN_ENABLED=true`
- `ADMIN_BASE_PATH=/admin` (existing default)
- A unique, secret `ADMIN_SESSION_SECRET` of at least 32 characters, different
  from `JWT_SECRET_KEY`
- Keep `ADMIN_COOKIE_SECURE` unset or true in production; secure cookies default
  on there.

The current code uses separate admin identities/sessions and server-side
permission dependencies. Local targeted admin auth, security, permissions and
bootstrap tests passed **62 tests**. This is not a production authentication
smoke test.

Admin data requires an approved schema before enabling routes. The migration
history includes `d1a2b3c4d5e6` (admin portal schema), `e2b3c4d5f6a7` (deletion
coordination), and later admin MFA/security revisions. At the time of that
initial audit the source Alembic head was `f1e2d3c4b5a6`; after the follow-up
security migration described below, the local source-tree head is
`f2a3b4c5d6e7`. The deployment database’s actual revision was not observable
at that point.
No admin migration or account creation was run. The existing administrator
account and production login remain unverified. The repository’s guarded
`create_super_admin.py` is an explicit operator action; it does not create a
default account at startup.

**Required owner/operator action:** inspect production revision and admin
tables read-only, take the approved backup, and separately authorize any
required migration and existing-admin bootstrap. Then configure the variables
above in Render and verify auth/RBAC using the existing authorized account.
Do not enable the portal against an unverified schema.

## AI Gateway `ProgrammingError`

The source logs only the exception class in
`app/modules/ai_gateway/lifecycle.py`; it intentionally does not log SQL or
exception text. The warning therefore does not identify the exact database
error or statement. Render logs and production DB access are required to
determine that.

The maintenance loop calls `gateway.discover(due_only=True)` when
`AI_AUTO_DISCOVERY=true`; discovery begins with `Maintenance.initialize`.
Otherwise it calls `initialize` directly, and can run benchmarks when
`AI_AUTO_BENCHMARK=true`. Initialization reads/upserts provider/model rows,
prunes metrics and synchronizes the `farmmate-auto` combo.

Local source expects Gateway migration `e9f0a1b2c3d4`, after
`b3c4d5e6f7a8`. It creates six tables:
`ai_providers`, `ai_models`, `ai_combos`, `ai_combo_models`,
`ai_model_metrics`, and `ai_model_benchmarks`. At that point the local
source-tree Alembic head was `f1e2d3c4b5a6` (now `f2a3b4c5d6e7` after the
security migration described below). The subsequent read-only audit confirmed
production is at `b3c4d5e6f7a8` and all six Gateway tables are absent; see the
follow-up sections.

**Classification:** unresolved and potentially AI-chat blocking. Gateway chat
loads approved combo members from the database and fails closed when registry
access fails. It is not safe to label this warning non-blocking without exact
Render exception/log evidence and a read-only schema/revision inspection. Do
not apply the Gateway migration or suppress the exception based on inference.

## Scheduler

`SCHEDULER_ENABLED=false` is explicitly set in `backend/render.yaml`, and
`app.modules.scheduler.jobs.start_scheduler()` returns without starting the
dispatcher when it is false. Keep it disabled; there was no separate owner
approval to enable it.

The existing persistent dispatcher handles scheduled farm/advisory work and
notification outbox delivery (including reminders and related scheduled
notifications). Enabling it on a sleeping/free-tier service can make delivery
unreliable and introduces background DB/provider work. No scheduler config was
changed.

## Local verification

| Check | Result |
|---|---:|
| Backend weather suite, project virtual environment | **201 passed**, 1 existing Starlette/httpx deprecation warning |
| Flutter focused: Phase 1, Weather Details regression, Home weather fallback | **57 passed** |
| `flutter analyze` | **No issues found** |
| Targeted admin auth/security/permissions/bootstrap tests | **62 passed**, 1 existing Starlette/httpx deprecation warning |
| Full Flutter suite | Last verified at `3414c39`: **1,155 passed, 2 failed, 0 skipped**; both accepted historical crop-overview goldens |

An initial backend run with the global Python interpreter failed because that
interpreter lacked `pytest-asyncio`; it was rerun successfully using
`backend/.venv`. No test failures were waived or tests disabled.

## Weather and client release verification

Not performed against production after the reported deployment. The following
remain unverified here:

- Fresh WeatherAPI-vs-backend comparisons for both `15.22704,79.87483` and
  `13.75,79.87`, including coordinate precision, hourly/daily rain, forecasts,
  metrics, timestamps, timezone and cache isolation.
- Production Admin Portal URL/login/authorization smoke test.
- Current Render deployment commit, runtime logs, AI Gateway state and secret
  configuration.
- APK build, signature/identity/checksum, RMX3031 in-place install, data
  preservation, physical-device feature checks and actual screenshots.

No APK was built or installed. No production farm data was changed.

## Blockers and next safe sequence

1. Obtain authenticated Render access. The connected browser currently shows
   the Render sign-in page.
2. With owner/operator approval, inspect deployment logs and the production
   Alembic revision/schema read-only; identify the exact Gateway `ProgrammingError`
   and establish its effect on chat. Do not migrate until separately approved.
3. Verify admin schema and existing admin account. Only then configure the
   supported Admin Portal settings and verify server-side auth/RBAC.
4. Keep `SCHEDULER_ENABLED=false` unless separately approved.
5. Reconfirm the candidate stack and credential scan, then push local `main`
   without force only when a monitored Render deployment can be completed.
6. Verify the exact deployed commit and feature behavior before any APK build.

**Release decision: BLOCKED.** No deployment, database migration, push, APK
build or device installation was performed in this verification.

## Follow-up blocker-resolution check

**Verified after the initial audit:**

- `origin/main` remains an ancestor of `main`; no remote divergence was found.
- `git push --dry-run origin main` succeeded as a normal fast-forward from
  `2279388` to `3414c39`. This is a dry run only; no remote ref was changed.
- The outgoing committed diff pattern scan found zero private-key, GitHub,
  AWS, or Slack token patterns, and zero non-placeholder added
  `WEATHERAPI_API_KEY` assignments. Secret values were not printed.
- Local reruns: **201 backend weather tests passed**, **57 focused Flutter
  regressions passed**, **62 admin auth/security/permission/bootstrap tests
  passed**, and `flutter analyze` reported no issues.

**Still blocked:**

- The connected Render browser is at `/login-next` and has no authenticated
  owner session. The owner has since confirmed Auto-Deploy is manually disabled
  for production service `farmate-ai-api`; this is owner-reported, not
  independently verified in the dashboard. Service environment, deployed
  commit, logs, and database target identity remain unverified.
- `backend/render.yaml` declares service `farmmate-backend` and root `backend`,
  but it does not establish the live dashboard's connected branch or
  auto-deploy toggle. Both must be checked in Render service settings before
  any push.
- No push was made: an automatic Render deployment could begin while the
  production DB schema and Gateway warning are still unverified.

### Exact owner/operator checks needed in Render

1. Sign in at `https://dashboard.render.com`; open production service
   `farmate-ai-api`. In **Settings → Build & Deploy**, confirm the GitHub
   repository, branch `main`, and that **Auto-Deploy** remains disabled. Record
   the result; do not paste secrets into chat.
2. In **Deploys/Events**, record the currently live commit. In **Logs**, inspect
   startup around the Gateway `ProgrammingError`; keep tokens, URLs with
   credentials, user data, and provider response bodies redacted. The current
   app warning logs only the exception class, so also inspect the managed
   database's error logs if Render's application log omits the SQLSTATE/detail.
3. In **Environment**, verify variable names/presence without exposing values:
   `APP_ENV`, `DATABASE_URL`, `JWT_SECRET_KEY`, `WEATHERAPI_API_KEY`,
   `ADMIN_ENABLED`, `ADMIN_SESSION_SECRET`, and existing AI/email config.
   Keep `SCHEDULER_ENABLED=false`. Admin requires `ADMIN_ENABLED=true` and a
   unique secret of at least 32 characters distinct from `JWT_SECRET_KEY`;
   do not reveal or transmit either secret.
4. For read-only DB inspection using the already-authorized connection, collect
   `SELECT version_num FROM alembic_version;`, the presence of the six
   `ai_*` Gateway tables, their columns, indexes and constraints, and the
   `admin_*` tables. Do not run `alembic upgrade`, stamp revisions, create an
   administrator, or alter grants/tables as part of this inspection.
5. Return the sanitized deployed commit, auto-deploy setting, migration
   revision/table metadata and exact sanitized DB error. Do not include any
   secret values or credential-bearing database URLs.

After those checks, compare the observed revision with the local Alembic head
`f1e2d3c4b5a6` and expected Gateway revision `e9f0a1b2c3d4`. Any migration
proposal must list the exact pending revisions, operations, backup/restore
plan, compatibility, rollback/recovery and downtime, then stop for separate
owner approval before execution.

## Read-only configured remote database readiness audit

**No migration or write was executed.** A PostgreSQL connection was opened
using the ignored local `backend/.env` configuration and every inspection
transaction began with `SET TRANSACTION READ ONLY`; transaction read-only mode
was verified as `on`. The connection URL and all credentials were withheld.
`backend/.env` and `backend/.env.test` both exist locally and remain Git-ignored.

### Target identity caveat

- The configured endpoint is remote Supabase PostgreSQL, database `postgres`,
  schema `public`; the connected role is `postgres`.
- `APP_ENV` loaded from the local backend config is `development`. The URL was
  not present in the process environment before dotenv preload; it came from
  ignored `backend/.env`.
- Render is still unauthenticated, so this endpoint cannot yet be matched
  against the production service's `DATABASE_URL`. Treat the schema results
  below as a read-only audit of the configured remote Supabase database, not an
  independently attested Render-production target.
- The direct connection role is `postgres`, not a least-privilege read-only
  role. The transaction was read-only and rolled back; no DDL/DML was issued.
  Prefer a dedicated read-only database role for further inspections.

### Migration state and Gateway schema on the configured remote target

| Check | Read-only result |
|---|---|
| Database `alembic_version` | `b3c4d5e6f7a8` |
| Local Alembic head at that audit | `f1e2d3c4b5a6` (now `f2a3b4c5d6e7`) |
| Pending local revisions at that audit, in order | `e9f0a1b2c3d4`, then `f1e2d3c4b5a6` (plus later `f2a3b4c5d6e7`) |
| Gateway migration `e9f0a1b2c3d4` | **Not applied** |
| `ai_providers`, `ai_models`, `ai_combos`, `ai_combo_models`, `ai_model_metrics`, `ai_model_benchmarks` | **All six absent** |
| `f1e2d3c4b5a6` knowledge tables | All five absent |

Read-only `SELECT * ... LIMIT 0` probes against each expected Gateway table
returned PostgreSQL **SQLSTATE `42P01`, `UndefinedTable`**, with primary error
`relation "ai_providers" does not exist` for the first probe (and the analogous
missing-relation error for each other table).

**ProgrammingError cause if Render points at this same database:** the
configured database is at the Gateway
migration's parent revision, and the Gateway tables do not exist. In
`Maintenance.initialize`, the first DB operation selects `AIProvider`; with
this schema that operation fails because `ai_providers` is absent. This is a
direct, reproducible schema mismatch explaining the observed ProgrammingError.
The exact production log statement cannot be authenticated against Render
without its logs, but the read-only catalog and SQLSTATE evidence strongly
match the startup warning. The Render target itself remains unverified.

### Admin Portal schema and account readiness on the configured remote target

At database revision `b3c4d5e6f7a8`, the schema includes all expected admin
tables: `admin_users`, `admin_roles`, `admin_permissions`, `admin_user_roles`,
`admin_role_permissions`, `admin_sessions`, `admin_audit_logs`,
`admin_login_attempts`, and `admin_recovery_codes`. The read-only inspection
found the expected MFA/session fields, primary/foreign/unique constraints,
unique email/permission/token indexes, login-attempt indexes, and audit/session
indexes. All nine admin tables have RLS enabled and deny-all policies for
Supabase `anon` and `authenticated` roles.

Aggregate account check (no email, name, identifier or password hash read or
returned): **1 active admin**, **1 active Super Admin**, **0 active admins with
confirmed TOTP enrollment**. This confirms an active Super Admin row exists in
the inspected database, but not that this is the Render production database or
the identity of the authorized human. The production `ADMIN_ENABLED` and
session-secret configuration remain unverified. No account or session was
modified.

### Proposed migration plan — approval required

Precondition: first correlate this target with Render's production
`DATABASE_URL`, confirm runtime-role ownership/privileges, and take a managed
backup with a verified restore path. Current Alembic revision `b3c4d5e6f7a8`
matches the direct parent of `e9f0a1b2c3d4`; do not stamp or skip revisions.

1. **`e9f0a1b2c3d4` — Universal AI Gateway persistence.** Creates the six
   missing Gateway tables; primary/foreign/unique/check constraints; nine
   explicit secondary indexes plus indexes implied by PK/unique constraints;
   enables RLS and revokes `PUBLIC`, `anon`, `authenticated`, and
   `service_role` table access as defined by the migration. It contains no
   data backfill. This is the revision that resolves the observed missing-table
   condition. Before approval, verify that the Render runtime DB role retains
   the owner/permissions required by this migration.
2. **`f1e2d3c4b5a6` — Hybrid Intelligence V1 knowledge base.** Creates five
   knowledge tables, their primary/foreign keys, ten explicit secondary
   indexes, and PostgreSQL RLS/revokes for the Supabase API roles. It contains
   no data backfill.
3. **`f2a3b4c5d6e7` — Security hardening (added by the follow-up audit).**
   Revokes all table privileges from `PUBLIC` and existing
   `anon`/`authenticated`/`service_role` on `public.refresh_tokens` and
   `public.alembic_version`, enables RLS on both, and adds deny-all policies for
   `anon`/`authenticated`; preserves owner/backend access and data, does not
   force RLS, does not change global default privileges, and has a no-op
   downgrade. This is now the local Alembic head.

The upgrades are additive and do not alter existing farmer rows. Before
execution, check for unexpected/pre-existing objects again, take a managed
snapshot/PITR marker, verify restore into a disposable target, and record
revision/table counts. Run the candidate migrations once, sequentially, only
after separate owner approval; then verify current revision `f2a3b4c5d6e7`,
table definitions, RLS/policies, zero non-owner API-role grants on
`refresh_tokens` and `alembic_version`, and runtime-role access before
deploying the matching application code.

**Rollback/recovery:** prefer rolling application code back while retaining
the additive tables. Downgrading `f2a3b4c5d6e7` to `f1e2d3c4b5a6` is a
deliberate no-op that does not re-grant privileges. Downgrading
`f1e2d3c4b5a6` to `e9f0a1b2c3d4` drops all five knowledge tables; downgrading
`e9f0a1b2c3d4` to `b3c4d5e6f7a8` drops all six Gateway tables and their
registry/benchmark/metric data. After any application writes, those downgrades
are destructive; use only with separate approval and a verified
backup/restore plan. No production rows were changed during this audit. The
pre-security plan in the preceding subsections is preserved as history; the
final approved-candidate sequence is
`b3c4d5e6f7a8 -> e9f0a1b2c3d4 -> f1e2d3c4b5a6 -> f2a3b4c5d6e7`.

The upgrades create new tables/indexes plus additive privilege/RLS operations.
No planned application downtime is inherent in these additive changes, but
execution duration and Render/runtime-role compatibility were rehearsed only
on disposable PostgreSQL 18.6, not measured against production 17.12.
Coordinate a monitored deployment window and account for a brief
transaction/DDL lock; do not promise zero interruption without production
staging evidence.

**Stop point:** read-only audit complete. No revisions were applied, the Admin
Portal was not enabled, no credentials were exposed, and no push/deploy/build
was performed. Await separate owner approval for the migration plan and
confirmation that the inspected remote Supabase target is the Render production
database.

### Manual secure target correlation

1. An owner with authenticated Render access opens service `farmate-ai-api` →
   **Environment** and confirms that `DATABASE_URL` is set. Do not copy its
   value into chat, a ticket, shell history, or the report.
2. Compare the Render DB host/database name privately with the ignored local
   `backend/.env` target. If they differ or cannot be safely compared, use an
   owner-approved read-only database role/connection for the Render target;
   inject it through a local secret manager or process environment, never a
   tracked file, and rerun only catalog/SELECT checks in explicit read-only
   transactions.
3. Return only a sanitized match confirmation, current Alembic revision,
   expected object presence/metadata, and sanitized SQLSTATE/error detail.
   Do not provide hostnames if considered sensitive, connection strings,
   usernames, secrets, administrator identifiers, or password hashes.
4. Keep Auto-Deploy disabled during the audit. Migration execution, admin
   enablement/account action, push, and deployment each remain separate
   approval gates.

## Approved migration/release attempt — stopped at preflight

The owner later authorized a production backup, the two revisions above, and
release publication/deployment. Owner-reported target identity and disabled
Render Auto-Deploy are recorded as owner-reported; the Render dashboard remains
unauthenticated here.

### Rechecked preflight

- The local configured remote database still reports database `postgres`,
  schema `public`, server PostgreSQL 17.12, read-only transaction mode, and
  Alembic revision `b3c4d5e6f7a8`. This connection was not independently
  compared to Render's service environment.
- At that time Local Alembic had one head, `f1e2d3c4b5a6` (now
  `f2a3b4c5d6e7`). Local `main` is `3414c39`; `origin/main` is `2279388`, and
  the remote is an ancestor of local.
- The migration files were reviewed: both upgrades are additive `CREATE TABLE`,
  indexes/constraints/foreign keys and PostgreSQL RLS/privilege operations.
  They do not drop or alter existing application tables. The downgrade code
  drops the newly created tables and is destructive after application data is
  written.
- The standard Alembic command refused the remote database because this local
  process has `APP_ENV=development`; the safety guard explicitly refuses remote
  migrations in development. No guard override was attempted.

### Critical blocker: unclassified existing schema differences

A read-only Alembic metadata comparison returned **90 differences**:

- 11 expected missing target tables and 19 target-table indexes, corresponding
  to the two authorized revisions.
- 60 other differences outside those target tables: 10 additional proposed
  indexes, 4 indexes reported for removal, 1 constraint reported for removal,
  and 45 column type/default/nullability/comment differences across existing
  tables (including notification outbox, user/auth, admin, Ask FM, and
  challenge tables).

Some may be model-vs-database comparator noise or expected historical
differences, but they have not been individually reconciled with the complete
migration history and live application behavior. The pending two revisions do
not themselves alter those existing tables, but the requested “no unexpected
schema drift” gate has not passed. Therefore no backup or migration was
started, and no data-changing command was issued.

### Stop status

Phases completed: read-only target/revision check, local-head/ref check,
migration source review, and read-only drift detection. Phases not completed:
backup, migration, publish, Render deployment, Admin activation, weather
comparison, APK build/install, and final device verification.

**Release is stopped.** Before resuming, reconcile and approve the 60
non-target metadata differences (or establish which are benign comparator
artifacts), then confirm backup destination/encryption and restore procedure.
After that, repeat a production-mode target-confirmed preflight and create and
verify the backup before any migration. No migration, push, deployment, admin
change, or APK action occurred in this attempt.

## Schema reconciliation follow-up

The detailed read-only audit and full 90-entry matrix are in
`docs/reports/FARMATE_AI_PRODUCTION_SCHEMA_DRIFT_AUDIT.md`; privilege analysis
is in `docs/reports/FARMATE_AI_REFRESH_TOKENS_PRIVILEGE_CONCERN.md`; rehearsal,
test, and backup-validation evidence is in
`docs/reports/FARMATE_AI_ISOLATED_MIGRATION_REHEARSAL.md`.

### Completed three-state reconciliation

- **A — production catalog** (read-only metadata via the ignored local
  `backend/.env`, `SET TRANSACTION READ ONLY`): PostgreSQL 17.12, database
  `postgres`, Alembic revision `b3c4d5e6f7a8`, 31 `public` base tables.
- **B — reconstructed baseline** (`farmmate_audit_baseline`, fresh guarded
  replay on disposable PostgreSQL 18.6): revision `b3c4d5e6f7a8`, 31 public
  tables.
- **C — pre-security expected head** (`farmmate_audit_rehearsal`): revision
  `f1e2d3c4b5a6`, 42 public tables.
- **A vs B:** zero differences across `public` tables, columns, constraints,
  indexes, policies, and triggers.
- **B vs C:** additive-only differences — 11 new tables (6 AI Gateway, 5
  Knowledge Base) and 119 new columns with their constraints/indexes/policies;
  no changes to existing tables.
- **All 60 existing-schema entries (31–90) are A=B=C: zero genuine production
  drift.** The 90 original entries classify as:

| Classification | Count | Entries |
|---|---:|---|
| Expected pending-migration addition | 30 | 1–30 |
| Genuine production drift | 0 | — |
| Migration-history gap | 18 | 31–32, 61–70, 71–72, 73–74, 85–86 |
| ORM metadata mismatch (defaults/comments) | 35 | 33–41, 44–53, 55–56, 75–84, 87–90 |
| Comparator rendering / semantic-equivalence artifact | 2 | 42, 54 |
| Existing index/constraint ORM expects removed (metadata mismatch) | 5 | 43, 57–60 |

The 21 additional ORM comparator `modify_default` differences seen at C on new
AI Gateway tables are recorded separately in the drift audit as metadata
mismatch/migration-history issues, not production drift. None of these is
auto-synced or bundled into the security migration; each has a per-row
required correction in the drift audit.

Production target identity remains owner-reported: the Render dashboard is
unauthenticated, so the inspected remote Supabase database has not been
independently attested as Render's production `DATABASE_URL`.

### Confirmed security defect and additive migration

- `public.refresh_tokens` and `public.alembic_version` both have RLS enabled in
  production with **0 policies**, `FORCE RLS` false, and **all eight** table
  privileges (`SELECT`, `INSERT`, `UPDATE`, `DELETE`, `TRUNCATE`, `REFERENCES`,
  `TRIGGER`, `MAINTAIN`) granted to each of `anon`, `authenticated`, and
  `service_role`. `service_role` has `BYPASSRLS`. `PUBLIC` has no direct grant.
  These are confirmed authorization defects; no evidence of misuse was found.
- Root cause: `refresh_tokens` was created in `b3c4d5e6f7a8` after the earlier
  API-role hardening sweep (`e5f6a7b8c9d0`) and relies on Supabase's managed
  `ensure_rls` trigger for RLS, with no migration-level revoke. `alembic_version`
  was never hardened. Global default privileges still grant ALL on new public
  tables to the API roles and were intentionally **not** changed.
- Backend auth uses SQLAlchemy with owner role `postgres`; none of
  `anon`/`authenticated`/`service_role` needs direct access. `service_role` has
  no verified required operation on either table.
- Additive migration
  `backend/alembic/versions/f2a3b4c5d6e7_harden_refresh_tokens_and_alembic_version_privileges.py`
  (`revision=f2a3b4c5d6e7`, revises `f1e2d3c4b5a6`, now local head): revokes all
  table privileges from `PUBLIC` and existing API roles on both tables, enables
  RLS, creates deny-all policies for `anon`/`authenticated`, preserves owner
  access/data, does not force RLS, does not alter global default privileges,
  and has a no-op downgrade.

### Isolated verification (disposable PostgreSQL 18.6 only)

- Migration applied cleanly on disposable clone `farmmate_audit_security`
  (seeded synthetic data): guard output reached `f2a3b4c5d6e7`; verification
  script `PASS` — RLS true, 2 deny policies per table, zero API/PUBLIC grants on
  all public tables, owner privileges/data preserved, all 30 direct probes by
  API roles and 10 public-only probe probes denied `42501` across
  SELECT/INSERT/UPDATE/DELETE/TRUNCATE; rolled-back re-grant test confirmed deny
  policies block `anon`/`authenticated` DML; `service_role` `BYPASSRLS` residual
  demonstrated, confirming revoke is the required control; global default
  privileges unchanged.
- New regression test
  `backend/tests/test_migration_harden_refresh_tokens_privileges.py`:
  **4 passed** in 20.94s.
- Auth/admin regression suites: **34 passed** (refresh/token invalidation
  SQLite+PostgreSQL), **33 passed** (admin auth/migrations/prior pincode
  privilege regression), **10 passed** (admin PostgreSQL integration). Zero
  failures/skips; no privilege regressions.
- Isolated backup/restore: synthetic `pg_dump -Fc` (174,772 bytes) restored with
  `pg_restore --exit-on-error` in 2.309s into `farmmate_restore_audit`;
  post-restore revision `f2a3b4c5d6e7`, RLS/policies/zero API grants and
  synthetic rows preserved, verification script `PASS`. Temporary dump removed.
- Disposable cluster was stopped cleanly (`pg_ctl -m fast stop`, exit 0);
  port `55433` no longer listens, PID `24220` gone; persistent PostgreSQL on
  `5432` (PID `6380`) remains listening and untouched. Production `17.12` was
  not written to.

### Backup/recovery readiness

Production backup readiness remains **UNVERIFIED / not passed**: no
authenticated Supabase or Render session is available locally, so the actual
Supabase plan (Free vs Pro/Team/Enterprise), automatic daily backup availability
and retention, PITR add-on state, backup recency, and Render database target
could not be confirmed. Supabase documentation states daily automatic backups
exist for Pro/Team/Enterprise (7/14/30-day retention), PITR is a paid add-on
(~2-minute RPO; replaces daily backups when enabled), and Free plan has no
automated backups and requires off-site logical dumps (e.g. `supabase db
dump`/`pg_dump`). Backup listing/restore requires an authenticated Supabase
personal access token and dashboard/Management API access; backups exclude
custom role passwords and Storage object contents; restore replaces project
state with downtime. The logical dump/restore procedure itself was validated
only on disposable synthetic data. An authenticated, secured, restorable backup
(or verified PITR) must be confirmed before any production migration.

### Exact production migration sequence (not executed; owner approval required)

Current production revision is `b3c4d5e6f7a8`; local Alembic head is
`f2a3b4c5d6e7`. With `APP_ENV=production`, `MIGRATION_ALLOW_NONLOCAL=1`, and
exact `MIGRATION_CONFIRM_TARGET=<host>:<port>/<database>` supplied securely
(never printed), from `backend/`:

```powershell
python -m alembic current                  # confirm b3c4d5e6f7a8 first
python -m alembic upgrade e9f0a1b2c3d4     # AI Gateway (6 tables + indexes)
python -m alembic upgrade f1e2d3c4b5a6     # Knowledge Base v1 (5 tables + indexes)
python -m alembic upgrade f2a3b4c5d6e7     # security hardening on refresh_tokens + alembic_version
python -m alembic current                  # confirm f2a3b4c5d6e7
```

`alembic upgrade head` applies the same three revisions in order. Render
`render.yaml` does not run Alembic automatically. After migration verify
revision `f2a3b4c5d6e7`, 42 public tables, all 11 new tables/19 pending indexes,
RLS + 2 deny policies + zero API-role grants on both hardened tables, no
invalid public indexes, and backend/admin auth smoke behavior. If migration
fails, stop and restore the verified backup; `f2a3b4c5d6e7` downgrade is a
no-op that does not re-grant privileges.

### Final decision

**NO-GO for production migration, push, deployment, Admin Portal activation,
or APK work.** Required gates before resuming: (1) owner review/approval of the
completed 90-entry reconciliation and separate cleanup items; (2) owner
review/approval of additive migration `f2a3b4c5d6e7` including the
`alembic_version` hardening and deliberate non-change of global default
privileges; (3) authenticated Supabase/Render confirmation of target identity,
plan/backup/PITR state, and a secured restorable backup; (4) execution of the
exact guarded migration sequence above with a monitored deploy window; (5)
post-migration verification and auth/admin smoke checks. No production
database writes, privilege changes, production migrations, guard bypasses,
Git push, Render deployment, Admin Portal activation, or APK build/install were
performed during this follow-up.
