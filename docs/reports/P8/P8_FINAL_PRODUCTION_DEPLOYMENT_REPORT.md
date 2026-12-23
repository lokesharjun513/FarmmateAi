# Phase 8 final - production upgrade, deployment, APK and device acceptance

**Date:** 2026-12-22
**Status: IN PROGRESS - EXECUTION BLOCKED ON OWNER-GATED ACTIONS.**
No push, deployment, migration, release publication or history rewrite has been
performed. No farmer data was modified. No secret is reproduced here.

## 1. Existing infrastructure baseline (verified)

| Item | Value |
|---|---|
| Local branch / HEAD | `main`, `c1a1d00` (6 commits ahead of `origin/main` `ba98b6e`) |
| Existing GitHub release | `v1.0.0` (prerelease), APK 55,714,134 bytes, SHA-256 `44fe05d5…18a8` |
| Published APK identity | `com.example.mobile`, versionCode 1, versionName 1.0.0 |
| Published signer | Android Debug certificate `63c479d5…afae` - key available locally |
| Existing Render URL | `https://farmate-ai-api.onrender.com` (root health 200) |
| Existing Supabase DB | PostgreSQL 17.12, revision `a1b2c3d4e5f6`, 30/30 tables with RLS, 58 policies, 0 invalid indexes |
| Database credential | Rotated by owner; TLS `require`; old password rejected |
| Installed device app | `com.example.mobile` 1.0.0 (1), `ceDataInode=155615`, RMX3031 connected |

## 2. Production environment checklist

`Required` is from `backend/app/core/config.py`; `Local` is the developer
dotenv (presence only, never values); `Render` is owner-managed and could not be
inspected from here.

| Variable | Purpose | Required | Local | Render | Where to configure | Redeploy needed |
|---|---|---|---|---|---|---|
| `APP_ENV` | Runtime mode | Optional (default dev) | development | `production` (render.yaml) | Render dashboard/yaml | yes if changed |
| `DATABASE_URL` | Supabase connection | **Mandatory** | set, `sslmode=require` | set (owner updated) | Render secret | yes |
| `JWT_SECRET_KEY` | Token signing | **Mandatory** | set (unchanged) | preserved by owner | Render secret | yes if changed |
| `AI_API_URL` | Gemini endpoint | **Mandatory** | set (HTTPS Gemini) | declared `sync:false` | Render secret | yes |
| `AI_API_KEY` | Gemini key | **Mandatory** | set | declared `sync:false` | Render secret | yes |
| `AI_MODEL` | Gemini model | **Mandatory** | set | declared `sync:false` | Render secret | yes |
| `WEATHERAPI_API_KEY` | Weather | Optional (feature needs it) | set | declared `sync:false` | Render secret | yes |
| `EMAIL_PROVIDER` | brevo/smtp/disabled | Optional | brevo | declared | Render env | yes |
| `BREVO_API_KEY`, `EMAIL_FROM` | Email delivery | Needed for Brevo | set | declared | Render secret | yes |
| `SMTP_*` | SMTP alternative | Only for smtp | unused | declared | Render secret | only if used |
| `NOMINATIM_USER_AGENT` | Geocoder contact | Production-validated | set | declared | Render env | yes |
| `TRUSTED_HOSTS` | Host allowlist | Recommended | empty | declared | Render env | yes |
| `ALLOWED_ORIGINS` | CORS origins | Optional for mobile | empty | declared | Render env | yes |
| `FIREBASE_SERVICE_ACCOUNT_KEY_PATH` | Push Admin | Optional (push needs it) | **missing** | declared | Private file mount + Render | yes |
| Android `google-services.json` | Push client | Needed for push | **missing** | n/a | `mobile/android/app/` (ignored) | APK rebuild |
| Google Maps Android key | Maps | Needed for maps | **placeholder** | n/a | Manifest (approved mechanism) | APK rebuild |
| `DB_POOL_SIZE` / `DB_MAX_OVERFLOW` / `DB_POOL_RECYCLE` | Pooling | Optional | defaults (5/10/-1) | not verified | Render env | yes |
| `SCHEDULER_ENABLED` | Background jobs | Optional | false | `false` | Render env | yes |
| `ADMIN_ENABLED` + `ADMIN_SESSION_SECRET` | Admin portal | Optional | enabled locally / secret set | disabled + secret declared | Render env | yes |
| `LOG_LEVEL` | Logging | Optional | INFO | INFO | Render env | yes |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | JWT lifetime | Optional | 30 | not verified | Render env | yes |

Recommended pool settings for one Render instance and one Uvicorn worker:
`DB_POOL_SIZE=5`, `DB_MAX_OVERFLOW=5`, `DB_POOL_RECYCLE=1800`,
`DB_POOL_PRE_PING=true`. These names exist in `Settings`.

Cloudinary: no Cloudinary setting exists in `Settings` and no Cloudinary asset
upload is used by the current backend - nothing to configure.

## 3. Supabase database protection (re-verified read-only)

Revision `a1b2c3d4e5f6`, 30 public tables all with RLS, 58 policies, 0 invalid
indexes, `sslmode` configured and client-to-pooler TLS previously verified as
TLSv1.3. Existing rows unchanged (users 2, farmers 2, farms 2, crop seasons 0,
stages 0, activities 0, notifications 0, device tokens 0, scheduled jobs 3,
outbox 0, Ask FM sessions 4). No migration is needed. Backup/PITR retention
still requires the owner dashboard and an approved export.

## 4. Git privacy and final repository preparation

- Personal information in the P5.3.3 and P4.14 reports is redacted in the
  working tree; a verified pre-redaction bundle is kept privately.
- The remote `v1.0.1` tag already exists on a published commit, so a GitHub
  release cannot reuse it.
- **Owner approval required** for the local history cleanup (soft reset of the
  unpublished commits and one new commit) and for the final push.

## 5. Regression results

| Check | Result |
|---|---|
| Flutter full suite | **998 passed**, 0 failed |
| Backend full suite (disposable PostgreSQL) | **2,514 passed**, 0 failed, 0 errors, 0 skipped (2,514.2 s; 2,510 baseline + 4 credential-redaction tests) |
| Flutter analyzer | **No issues found** |
| Dependency scans | Python/Pub/Maven clean at P8.2 (no dependency changed since) |
| Security/DB configuration tests | 94 passed (P8.3.2) |

## 6. APK artifacts (built and verified)

`mobile/pubspec.yaml` is now `1.0.1+2`. All builds used `APP_ENV=production`
(no `API_BASE_URL`, no LAN cleartext), package `com.example.mobile`, and the
preserved debug signing certificate.

| Artifact | Path | Size | SHA-256 |
|---|---|---:|---|
| Universal APK | `C:\Users\ramso\AppData\Local\Temp\opencode\p8\artifacts\FarmMate-1.0.1-universal-release.apk` | 71,152,990 | `6a28ef9bca5d9263ac3bfb242023ebd9d7e87961e1a575f121d5d5ddff652ccf` |
| ARM64 APK | `...\artifacts\FarmMate-1.0.1-arm64-release.apk` | 24,974,412 | `1d91dabf1605db7b2cdfbdacd1fd1f3a97a068961d21fba1ec16fd79a46741fd` |
| AAB (validation only) | `...\artifacts\FarmMate-1.0.1-validation.aab` | 67,795,307 | debug-signed, **not Play-ready** |

Verified on both APKs: package `com.example.mobile`, versionCode **2**,
versionName **1.0.1**, label `FarmMate AI`, signer `63c479d5…afae` (the original
certificate), `usesCleartextTraffic=0x0`, the production URL
`farmate-ai-api.onrender.com` embedded, no LAN/QA endpoint, 9 crop and 42
meteocons assets, and **none** of the backend secrets (DB password, JWT secret,
Gemini key, Brevo key, weather key) embedded. The ARM64 APK carries Flutter app
code only for arm64-v8a (plugin stubs exist for other ABIs).

## 7. Device installation (actual)

`adb install -r` of the universal APK succeeded: versionCode **2**,
versionName **1.0.1**, `ceDataInode=155615` unchanged, same signing identity,
no uninstall and no data clearing. Cold start 774 ms.

## 8. Live-backend connectivity finding (BLOCKER)

The installed production APK correctly targets
`https://farmate-ai-api.onrender.com`, but the **currently deployed Render
revision does not expose `/health`** (404), so the app's connectivity probe
reports "FarmMate AI is temporarily unavailable" and stays on the reconnect
screen. Live feature testing (login, dashboard, farms, crops, tasks, Ask AI,
weather, notifications) is therefore **blocked until the current backend is
deployed to the existing Render service**, which requires owner deployment
approval. This also confirms the app's online-first gate works as designed.

## 9. Deployment (attempted, FAILED on Render configuration - recovery required)

Git push: **PASS** - `ba98b6e..a421f11 main -> main` after the approved local
history cleanup and the single reviewed commit `a421f11` (979 files, 177,780
insertions, 14,031 deletions; the private pre-redaction bundle remains at
`D:\Projects\FarmMate-P6-Recovery\P8.3\`).

Render deployment: **FAILED at startup**, with the application's own fail-closed
validation:

```
ValidationError: DATABASE_URL must set sslmode=require (or verify-ca/verify-full)
in production for non-local database hosts.
```

Cause: the Render `DATABASE_URL` secret (updated by the owner) still lacks
`sslmode=require`, even though the local `backend/.env` has it. No code defect
is involved; the production configuration correctly refuses an unencrypted
database connection.

**Recovery (owner action, no rollback needed):**
1. Render dashboard -> `farmmate-backend` service -> Environment ->
   `DATABASE_URL` -> append `?sslmode=require` (or `&sslmode=require` if a
   query already exists), keeping the rotated password. Never paste the value
   here.
2. Save (triggers a redeploy).
3. If the deploy still fails, use Render -> Deploys -> previous healthy deploy
   -> Rollback, with owner approval.

After the fix the deployment must be re-verified for `/health`,
`/health/ready`, database connectivity, unchanged revision and preserved rows.

### Follow-up after the owner's `sslmode` correction (2026-12-22)

- `/health` -> **200** `{"status":"healthy","application":"FarmMate AI",...}`
  (the route now exists, so the new revision is serving) and `/` -> 200.
- `/health/ready` -> **503** `{"status":"not_ready","database":"disconnected"}`
  (sanitized; no credential shown). The deployed service still cannot reach
  Supabase, while the same database works locally with the rotated credential.
  The Render `DATABASE_URL` value is therefore still wrong or malformed
  (most likely the older password or unencoded special characters).
- Database itself (read-only check): revision `a1b2c3d4e5f6`, row counts
  unchanged - the production data is intact.
- Device (RMX3031, installed v1.0.1): the connection screen **recovered
  automatically** to the sign-in screen; the stored disposable QA session was
  rejected and cleared with "Session verification failed." - no data clear,
  no uninstall. Live feature testing cannot continue until readiness is 200.
- Deployed Git revision: still dashboard-only; `/health` presence is the
  observable evidence of the new revision.

**Root cause (from the Render startup log):** the deployed `DATABASE_URL` points
at the **direct Supabase database host** (`db.<project>.supabase.co`) over
**IPv6**, and Render reports `Network is unreachable` for that address. The
working local URL uses the IPv4 **Supabase pooler** instead. The log also shows
`Scheduler: Enabled` and `Admin Portal: Enabled` in production, contrary to the
Blueprint (`SCHEDULER_ENABLED=false`, `ADMIN_ENABLED=false`) - the dashboard
environment differs from `render.yaml`.

**Next owner actions:**
1. Replace the Render `DATABASE_URL` with the exact working value from
   `backend/.env` (pooler host, IPv4, `sslmode=require`; copy locally - never
   into chat), save, and let it redeploy.
2. In the same Render Environment page set `SCHEDULER_ENABLED=false` and
   `ADMIN_ENABLED=false` (free-tier scheduler must stay off; admin portal stays
   off unless separately approved).
3. Re-verify `/health/ready`.

## 10. Device acceptance

Upgrade installation: **PASS** (section 7).

### Deployment verification (final, 2026-12-22 13:07 UTC)

| Check | Result |
|---|---|
| Deployed Git revision | **PASS** - Render log: "Checking out commit `a421f11aa36cf3c924862eb9326d34d90a8f5fbb` in branch main" |
| Python runtime | **PASS** - 3.14.11 via `backend/.python-version` |
| Build | **PASS** - "Build successful"; 93 runtime packages |
| `/health` | **PASS** - 200 |
| `/health/ready` | **PASS** - 200 `{"status":"ready","database":"connected"}` |
| Database connectivity | **PASS** - Connected (Render banner + readiness) |
| Scheduler disabled | **PASS** - "Scheduler disabled in environment production (SCHEDULER_ENABLED=False)" |
| Admin portal disabled | **PASS** - `/admin` 404 and "Admin Portal: Disabled" |
| No startup migration | **PASS** - no migration output; revision read-only verified below |
| Database revision | **PASS** - `a1b2c3d4e5f6` unchanged |
| Farmer data preserved | **PASS** - users 2, farmers 2, farms 2, scheduled jobs 3, Ask FM sessions 4 (unchanged) |
| Canonical URL | **PASS** - `https://farmate-ai-api.onrender.com` |

Live feature acceptance on the device (owner signed in privately; the agent
never saw credentials):

| Area | Result |
|---|---|
| Authentication / session | **PASS** - signed in against the live backend; the stale QA session had been rejected and cleared first |
| Dashboard | **PASS** - farm card (1 farm, 1 acre, 0 crops, 0 tasks), quick actions, task summary |
| Live weather | **PASS** - WeatherAPI data (24 C, Fog, humidity, rain chance, wind, sunrise/sunset) |
| Ask FarmMate AI | **PASS** - a live Gemini reply was received |
| Dashboard AI advice card | **OBSERVED FAILURE** - "Advice unavailable ... could not generate advice right now" (transient; the Ask AI provider call succeeded) |
| Language | **PASS** - Telugu live verified, English restored |
| Theme | **PASS** - light live verified (dark verified on the QA build) |
| Online-first recovery | **PASS** - automatic recovery from the connection screen to sign-in when the backend returned |
| Crops / Tasks journeys | **NOT EXERCISED** - the live account has 0 crops and 0 tasks; creating production test records was not authorized |
| Firebase push / Maps | **BLOCKED** - credentials not configured |
| Wi-Fi vs mobile data | **NOT EXERCISED** - the device session runs over wireless ADB; switching the radio would drop control |

### Dashboard AI advice investigation (root cause identified)

`DashboardService._get_advisor` calls `AdvisorService.get_today_advice*`, which
raises `ValidationError("No active crop season found.")` when the primary farm
has no active crop (this account has 0 crops). It also raises for a missing
farm location or unresolved timezone. The dashboard catches **every** exception
and returns `available=false` with a generic message, so a normal context gap
looks like a provider outage; the cause is discarded and not logged. The
scheduler is not involved - advice is generated on demand. Ask AI succeeded
because it does not need an active crop.

**Approved fix - implemented:** `AdvisorCard.reason` now distinguishes
`no_farm`, `no_active_crop`, `farm_location_required`,
`farm_timezone_required` and `unavailable`; the dashboard logs only the reason
or exception type. The new `AdvisorStrip` shows an Add Farm action, an Add Crop
action, the advice, a compact loading state, or an error with Retry. Localized
in English, Telugu and Hindi. Regression tests:
`backend/app/modules/dashboard/tests/test_advisor_states.py`,
`backend/app/modules/advisor/tests/test_advisor_no_ai_without_context.py`
(proves no AI request without an active crop) and
`mobile/test/advisor_strip_test.dart`. No new AI calls or scheduler work.
Backend targeted suites: 102 passed. **Deployment of this backend change
requires owner approval**; until then the live app keeps the old server
behavior.

### Profile version fix (implemented)

The hardcoded `1.0.0` in the Profile About row was replaced by
`AppVersionLabel`, which reads `PackageInfo.fromPlatform()` (version and build
number) using the already-resolved `package_info_plus` dependency. Regression
tests in `mobile/test/app_version_label_test.dart` verify the installed version
format and the About formatting. Analyzer clean, full Flutter suite **998
passed**, and the APKs were rebuilt and re-verified (same signer, cleartext off,
production URL, no embedded secret). **Verified on the RMX3031 after `adb install -r`:** versionCode 2,
versionName 1.0.1, `ceDataInode=155615` preserved, cold start 521 ms, and the
Profile About row now displays **"Version 1.0.1 (2)"** from the installed
package. The app also auto-recovered from a transient connection screen to the
live dashboard during this check.

**Advice states on the live device:** the empty-state UI can only appear once
the backend `reason` change is deployed, so the live device still shows the old
generic unavailable state. The five states are covered by widget tests, and
the backend mapping by 8 backend tests. Deployment of that backend change
requires owner approval.

## 10b. Gemini cost estimate (reported before any billable call)

No billable AI request was made for this estimate. Configuration inspected
locally: model `gemini-3.1-flash-lite`, text pricing **$0.25 / 1M input** and
**$1.50 / 1M output** tokens (Google list price, cross-checked 2026-12-17/21;
output includes thinking tokens). FX reference on 2026-12-22: ~**₹92.5/USD**.

Measured prompts (built locally, no network): recommendation ~**957** input
tokens; planning ~**703** input tokens. Output caps: recommendation
**2,500**, planning **6,000**. Provider retries `MAX_ATTEMPTS=3`, and the
recommendation service retries 3 times, so the absolute worst case is
**9 recommendation + 3 planning = 12 provider requests**; the expected case is
**1 + 1 = 2**.

| Scenario | Input | Output | USD | INR |
|---|---|---:|---:|---:|
| Expected (2 requests, ~800 and ~2,500 output tokens) | 1,660 | 3,300 | **$0.0054** | **₹0.50** |
| One request each at the output caps | 1,660 | 8,500 | **$0.0132** | **₹1.22** |
| Absolute worst case (12 requests at caps) | 10,722 | 40,500 | **$0.0634** | **₹5.87** |

Uncertainty: exact output length is model-decided (capped above), thinking
tokens bill as output, retries occur only on transient failures, and the FX
rate moves. Even the absolute worst case is under **$0.07 (₹6)**.

**Requested approval:** confirm this cost estimate to proceed with one AI crop
recommendation and one AI crop planning operation on disposable records.

## 10c. Advisor fix release commit (2026-12-22)

- Reviewed the working tree: 18 approved entries were staged; **28 unrelated concurrent mobile edits** (theme font sizes, auth/layout files, two tests) that appeared in the tree during the session were deliberately **excluded** and left untouched for the owner.
- Final backend suite: **2,522 passed**; Flutter: **998 passed**; analyzer clean.
- Commit `c745511` "fix: advisor context states, installed version display and P8 release documentation" (18 files, 871 insertions, 158 deletions) was pushed normally to `main` (`a421f11..c745511`).
- Render auto-deploy is triggered by the push. The exact deployed commit line is visible only in the Render dashboard/logs (owner).

## 11. Remaining limitations

- Debug signing only; the APK is a pilot/prerelease artifact.
- Free-tier Render sleeps: scheduled notifications are not reliable.
- Firebase push and Google Maps credentials are missing.
- Supabase backup/PITR evidence and DAST remain open.

## 12. Owner approvals required

1. History cleanup + final commit.
2. Push + Render deployment.
3. Live-backend test credentials.
4. Firebase/Maps credentials (optional for this pilot).
5. Backup export/restore drill.
6. GitHub release publication.

## 13. Rollback

Render: dashboard -> Deploys -> last healthy deploy -> Rollback, then verify.
Database: Supabase backup/PITR restore only with separate authorization (a code
rollback does not reverse the credential rotation). Mobile: reinstall the
previous APK with the same certificate (`adb install -r -d`).

## 14. Final release decision

**NOT RELEASED YET - pilot candidate verified, pending owner-gated deployment
and live device acceptance.** The code, database and artifacts pass their
checks (backend 2,514, Flutter 991, analyzer clean, 94 security/DB tests, APKs
built, verified and installed over the existing app with data preserved). A
release cannot be accepted until the backend is deployed to the existing
Render service, the live providers and device journeys are tested, and the
remaining signing/security gates are resolved. No claim of live acceptance is
made.

## 15. GitHub release (prepared, NOT published)

Tag `v1.0.1-pilot` does not exist (checked with `git ls-remote --tags`), so it
is available. Existing `v1.0.0` and `v1.0.1` tags were not touched.

**Title:** FarmMate AI v1.0.1 - Pilot Release

**Prepared notes:**

> Upgrade of the existing FarmMate AI pilot app (`com.example.mobile`) to
> version 1.0.1 (versionCode 2).
>
> - Crop journey/Tasks separation: Crops shows the read-only crop journey and
>   Tasks owns activity execution, with exact farm/crop navigation and live
>   synchronization.
> - Online-first connectivity with automatic reconnect and durable task queue.
> - English, Telugu and Hindi; light, dark and system themes.
> - Backend security: rotated database credential, TLS enforced, sanitized
>   connection errors.
> - Assets: universal APK (`cd837d5a…8e88`) and ARM64 APK (`78c61e21…65b9`),
>   with SHA-256 checksums.
> - Pilot limitations: debug-signed (not Play-ready), free-tier Render may
>   sleep so scheduled notifications are not reliable, Firebase push and
>   Google Maps are not configured, and the dashboard advice card can be
>   temporarily unavailable.
> - No existing farmer data was modified.

**Publication requires explicit owner approval** - not requested yet because
the release notes and assets must be reviewed first.

## 16. Exact next approval

**Approve the local history cleanup and the final commit** (the working tree
currently has the redactions, the P8.3.x reports, the new credential-redaction
test and `pubspec 1.0.1+2` uncommitted), then **approve the push to `main` and
the Render deployment** of the reviewed commit. These are the two approvals
that unblock everything else; live testing credentials are needed immediately
afterwards.
