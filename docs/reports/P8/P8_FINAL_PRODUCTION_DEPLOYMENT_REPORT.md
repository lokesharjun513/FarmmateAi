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
| Flutter full suite | **991 passed**, 0 failed |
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
| Universal APK | `C:\Users\ramso\AppData\Local\Temp\opencode\p8\artifacts\FarmMate-1.0.1-universal-release.apk` | 71,152,990 | `cd837d5aa09266684696f71804328011b8e37bdeb8cdff0eef442bcefa708e88` |
| ARM64 APK | `...\artifacts\FarmMate-1.0.1-arm64-release.apk` | 24,974,412 | `78c61e214a261540dab87e6d7f42c896cd1dd6a5b701fca68d4eac0756b165b9` |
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

## 9. Deployment (owner-gated)

Render service, GitHub repo and canonical URL stay unchanged. Deployment
requires one explicit owner approval for the push + Render deploy. No
deployment has been made. The app is installed and running, but its live
features stay behind the connectivity gate until this deployment happens.

## 10. Device acceptance

Upgrade installation: **PASS** (section 7). Live feature acceptance: **BLOCKED**
by the stale deployed revision and by the absence of live-backend test
credentials; the RMX3031 is connected and ready.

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

## 15. Exact next approval

**Approve the local history cleanup and the final commit** (the working tree
currently has the redactions, the P8.3.x reports, the new credential-redaction
test and `pubspec 1.0.1+2` uncommitted), then **approve the push to `main` and
the Render deployment** of the reviewed commit. These are the two approvals
that unblock everything else; live testing credentials are needed immediately
afterwards.
