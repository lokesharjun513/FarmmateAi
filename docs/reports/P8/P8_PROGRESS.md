# P8 progress

| Step | Status | Result |
|---|---|---|
| P8.1 Release readiness audit | **DONE - PREPARED, NOT READY TO DEPLOY** | [P8.1 report](P8.1_RELEASE_READINESS_REPORT.md), [deployment checklist](P8_DEPLOYMENT_CHECKLIST.md) |
| P8.2 Repository freeze / release candidate | **PREPARED - AWAITING OWNER APPROVAL** | [Freeze report](P8.2_REPOSITORY_FREEZE_REPORT.md), [RC manifest](P8.2_RELEASE_CANDIDATE_MANIFEST.md), [signing guide](P8.2_SIGNING_SETUP_GUIDE.md), [secret scan](P8.2_SECRET_SCAN_REPORT.md). Backend 2,510 and Flutter 991 passed; no commit created |
| P8.3 Secrets, Supabase and Render readiness | **PREPARED - AWAITING OWNER INPUT** | [Production config](P8.3_PRODUCTION_CONFIGURATION_REPORT.md), [Supabase](P8.3_SUPABASE_READINESS_REPORT.md), [backup](P8.3_BACKUP_RESTORE_GUIDE.md), [Render](P8.3_RENDER_DEPLOYMENT_GUIDE.md), [env checklist](P8.3_ENVIRONMENT_VARIABLE_CHECKLIST.md). Read-only DB inspection; no migration, export, deploy or credential change |
| P8.3.1 Final production configuration / blockers | **PREPARED - OWNER ACTIONS REQUIRED** | [Blocker report](P8.3.1_DEPLOYMENT_BLOCKER_RESOLUTION_REPORT.md), [credential rotation](P8.3.1_CREDENTIAL_ROTATION_GUIDE.md), [privacy cleanup](P8.3.1_GITHUB_PRIVACY_CLEANUP_PLAN.md), [owner guide](P8.3.1_OWNER_CONFIGURATION_GUIDE.md). Canonical Render host verified; PII redacted; recovery bundle created; no rotation, rewrite, push or deploy |
| P8.3.2 Credential rotation and TLS remediation | **DONE - VERIFIED (device + Render revision checks blocked)** | [P8.3.2 report](P8.3.2_DATABASE_CREDENTIAL_SECURITY_REPORT.md). Owner rotated the Supabase password and updated Render; agent verified new credential + `sslmode=require`, TLSv1.3, revision `a1b2c3d4e5f6`, identical row counts, old credential rejected, JWT secret unchanged, 94 tests passed, logs/backup cleaned |
| P8 FINAL Production upgrade | **IN PROGRESS - DEPLOYED, ACCEPTANCE PARTIAL** | [Final report](P8_FINAL_PRODUCTION_DEPLOYMENT_REPORT.md). Commit `a421f11` pushed and deployed to the existing Render service (verified from Render logs; `/health` and `/health/ready` 200, scheduler/admin disabled, revision and farmer data unchanged). APK 1.0.1+2 installed with data preserved; live dashboard, weather, Ask AI and Telugu verified. Version-display fix and advisor context states implemented (Flutter 998, targeted backend 102). Remaining: advisor backend deploy approval, crops/tasks live records, Firebase/Maps, release publication |
| P8.4 Database backup / migration decision | NOT STARTED | Needs backup/PITR evidence and separate migration authorization |
| P8.5 Render deployment | NOT STARTED | Needs explicit deployment authorization |
| P8.6 Scheduler / push enablement | NOT STARTED | Needs always-on hosting, Firebase configuration and real-push approval |
| P8.7 Mobile signing and store release | NOT STARTED | Needs keystore custody, Play identity and signed ARM64 APK/AAB |
| P8.8 Security sign-off | NOT STARTED | Needs independent DAST/pen test |

## P8.1 evidence summary

- Regular LAN backend restored: `/health` 200 and `/health/ready` 200 on loopback and `192.168.1.11:8000` (scheduler disabled).
- Device session resolution and farmer sign-in: **BLOCKED** - the RMX3031 is not connected to ADB and no test credentials were supplied.
- Repository audit: 528 changed/untracked entries (653 tracked files); no tracked secrets, keystores, service accounts or APK/AAB; a scan of non-ignored files found only test placeholders and mock Firebase client options.
- Migration head: `a1b2c3d4e5f6` (single head). Pool defaults: 5 + 10 overflow.
- Render: single web service, no migration on start, scheduler and admin disabled, secrets `sync: false`.
- Signing: debug only; release keystore absent.

## P8.2 evidence summary

- 1,006 staged paths after the final cleanup (959 diff files; 172,266 insertions,
  14,632 deletions); every one of the 50 deletions has a preserved destination
  (Phase 6 organization intact). 31 unreviewable/sensitive/generated files were
  archived outside the repository or removed as authorized; no untracked file
  remains.
- No tracked/untracked/history secret found; ignored material excluded.
- Backend 2,510 passed; Flutter 991 passed; analyzer clean; dependency scans
  clean (Python 94, Pub 131, Maven 110).
- Single migration head `a1b2c3d4e5f6`; 201 documentation links resolve.
- Conditional release signing added; no key generated.
- Device sign-in still blocked (RMX3031 not connected, no credentials).

## P8.3 evidence summary

- RC commit `c1a1d00` verified (959 files, 172,312 insertions, 14,632 deletions; clean tree).
- Supabase read-only: PostgreSQL 17.12, revision `a1b2c3d4e5f6` (head), 30/30 tables with RLS, 58 policies, 0 invalid indexes, 60 max connections, existing rows counted and preserved.
- Found: `sslmode` absent (libpq `prefer`; server supports TLS and `require` connects), pooler on 5432, `alembic_version` grants to `anon`/`authenticated`, `DB_POOL_RECYCLE` unset.
- Render: Blueprint valid; free tier sleeps so scheduler stays disabled; Python runtime pin needs confirmation.
- Providers: Gemini/weather/Brevo configured locally; Firebase Admin and Android Firebase config missing; Maps key is a placeholder.
- Mobile: production URL pinning and cleartext rejection verified.
- No backup of real data was taken (approval required).

## P8.3.1 evidence summary

- Canonical API host verified live: `https://farmate-ai-api.onrender.com` (root 200 healthy); `farmmate-backend.onrender.com` returns 404; the live revision still returns 404 on `/health` and needs a redeploy. Mobile already pins the canonical host.
- Credential exposure located in 4 local files (source `.env`, opencode log, 2 shell outputs) - none in Git or reports. Rotation procedure prepared; **not rotated**.
- TLS: server supports TLS, `sslmode=require` connects, `verify-full` needs the Supabase CA. Production URL must add `sslmode`.
- PII redacted in the working tree; pre-redaction bundle at `D:\Projects\FarmMate-P6-Recovery\P8.3\pre_redaction_all_refs.bundle`; no history rewrite.
- Pool recommendation: 5 + 5, recycle 1800, pre-ping on - 15 of 60 connections with reserves.
- Firebase app id `com.example.mobile` (placeholder); Maps debug SHA-1 recorded; signing transition documented.

## P8.3.2 evidence summary

- Old credential verified invalid; new credential connects with `sslmode=require`.
- Client-to-pooler TLS verified by libpq: TLSv1.3, TLS_AES_256_GCM_SHA384, 256-bit (the pooler-to-database leg is separate and reported `false`).
- Revision `a1b2c3d4e5f6`; all row counts identical to the pre-rotation baseline; JWT secret fingerprint unchanged.
- Regular LAN backend restarted: `/health` 200, `/health/ready` 200.
- Render public service healthy (200); deployed Git revision confirmation is owner-only.
- Device APK smoke test blocked (RMX3031 not connected).
- Cleanup: shell outputs deleted, harness log redacted, obsolete `.env` backup removed.
- Security/DB configuration tests: 94 passed.

## Next approval

P8.3.2 stops here. The owner must execute the configuration actions in order
(see the [owner guide](P8.3.1_OWNER_CONFIGURATION_GUIDE.md#8-execution-order-for-the-owner)):
hostname/redeploy decision, credential rotation + TLS, final app ID + signing,
Firebase/Maps credentials, backup/PITR + restore drill, pool and Render plan,
then PII history cleanup and the first push.
**P8.4 has not been started.**
