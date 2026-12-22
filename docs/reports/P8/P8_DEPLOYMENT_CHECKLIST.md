# P8 deployment checklist

Every item is an approval gate. A checked box requires recorded evidence in
the P8 reports; tests passing elsewhere do not satisfy a gate. Nothing in this
list authorizes deployment by itself.

## P8.2 evidence (2026-12-22)

Verified during the freeze audit: no tracked secret/keystore/service account/APK
in the working tree; ignore rules exclude env, signing and private recovery
files; 222 documentation links resolve; single migration head `a1b2c3d4e5f6`;
Render uses frozen runtime dependencies and no startup migration; production
API pinning and cleartext defaults are correct; conditional release signing is
configurable from an ignored `key.properties`. Items still unchecked below
require owner action (commit, secrets, keystore, backup, device, DAST).

See [P8.2 freeze report](P8.2_REPOSITORY_FREEZE_REPORT.md). Final regression:
backend 2,510 passed, Flutter 991 passed, analyzer clean, dependency scans
clean, single migration head, 222 documentation links valid.

## P8.3 evidence (2026-12-22)

Verified read-only: Supabase revision `a1b2c3d4e5f6` equals the local head (no
migration needed); 30/30 public tables have RLS with 58 policies and 0 invalid
indexes; `max_connections=60` with 16 in use; WAL archiving healthy. Open
conditions: database URL lacks `sslmode` (connection unencrypted), Render
hostname mismatch (`farmmate-backend` service vs `farmate-ai-api.onrender.com`
pin), Firebase Admin/Android config and Maps key missing, backup/PITR
retention unverified, release signing still debug-only. No backup of real data
was exported. See [P8.3 production configuration](P8.3_PRODUCTION_CONFIGURATION_REPORT.md).

## P8.3.1 evidence (2026-12-22)

Canonical host verified as `https://farmate-ai-api.onrender.com` (root 200
healthy; the alternate `farmmate-backend.onrender.com` is 404; the live
revision still 404s on `/health`). Database TLS is supported and `require`
connects, but the URL must add `sslmode`. PII in two reports is redacted in the
working tree and a verified pre-redaction bundle is stored privately. The
credential exposure (4 local files, none in Git) is documented with a rotation
procedure awaiting approval. Pool recommendation: 5 + 5, recycle 1800. See
[blocker report](P8.3.1_DEPLOYMENT_BLOCKER_RESOLUTION_REPORT.md) and
[owner guide](P8.3.1_OWNER_CONFIGURATION_GUIDE.md).

## P8.3.2 evidence (2026-12-22)

Credential rotation completed by the owner (Supabase password reset, Render
`DATABASE_URL` update). Verified: new credential with `sslmode=require`
connects; client-to-pooler TLS is TLSv1.3/AES-256-GCM; revision
`a1b2c3d4e5f6`; all row counts match the baseline; the old credential is
rejected; `JWT_SECRET_KEY` unchanged; 94 security/DB configuration tests pass;
regular LAN backend `/health` and `/health/ready` 200. Exposed shell outputs,
the harness log entry and the obsolete `.env` backup were cleaned. Blocked:
Render deployed-revision confirmation (dashboard), device APK smoke test
(RMX3031 offline). See [P8.3.2 report](P8.3.2_DATABASE_CREDENTIAL_SECURITY_REPORT.md).

## P8 FINAL evidence (2026-12-22)

Verified: backend **2,514 passed** (disposable PostgreSQL), Flutter **991
passed**, analyzer clean, 94 security/DB configuration tests. Production
artifacts `1.0.1+2` (universal 71,152,990 bytes SHA-256 `cd837d5a…8e88`; ARM64
24,974,412 bytes `78c61e21…65b9`; AAB validation only) are debug-signed with the
original certificate, cleartext disabled, production URL embedded and no
backend secret embedded. The universal APK installed over the existing app
(versionCode 2, `ceDataInode=155615` preserved, cold start 774 ms). Supabase
revision `a1b2c3d4e5f6`, RLS 30/30, data unchanged. Blocked: the deployed Render
revision 404s on `/health`, so the production app waits on the reconnect screen;
live device journeys need that deployment and test credentials. Owner gates:
history cleanup + commit, push + deploy, credentials, release publication.
See [final report](P8_FINAL_PRODUCTION_DEPLOYMENT_REPORT.md).

**Deployment update (2026-12-22):** commit `a421f11` was pushed and the existing
Render service deployed it successfully (verified from the Render log; Python
3.14.11). `/health` 200, `/health/ready` 200 `{"status":"ready","database":"connected"}`,
`/admin` 404, scheduler disabled, Supabase revision `a1b2c3d4e5f6` and farmer
rows unchanged. The v1.0.1 APK is installed on the RMX3031 with app data
preserved and reached the live backend; the owner signed in and the dashboard,
live weather, Ask AI and Telugu localization were observed. Remaining gates:
deploy the advisor context-state backend change (approval), exercise the
crop/task journeys with approved disposable records, Firebase/Maps credentials,
final APK install, and the `v1.0.1-pilot` release approval.

## A. Repository freeze and release candidate

- [ ] Working tree reviewed; approved revision recorded (current tree: 528 changed/untracked entries).
- [ ] Commit made by the owner (no commit has been made by the agent).
- [ ] Formatting/lint baseline approved; analyzer clean; known style debt dispositioned.
- [ ] No `.env`, keystore, service account, APK/AAB, database dump or QA/recovery file in the revision.
- [ ] `flutter test` (991 passed) and `pytest` (2,510 passed) repeated on the approved revision.
- [ ] Clean-checkout build reproduces the candidate.
- **Gate:** owner approves the release revision.

## B. Configuration and secrets (owner supplies through secure channels)

- [ ] `DATABASE_URL` with TLS (`sslmode=require` or stronger), Supabase pooler vs direct decided.
- [ ] `JWT_SECRET_KEY` high entropy; reset/verification secrets distinct.
- [ ] `ALLOWED_ORIGINS`, `TRUSTED_HOSTS`, `NOMINATIM_USER_AGENT` production values.
- [ ] `WEATHERAPI_API_KEY`.
- [ ] AI `AI_API_URL`, `AI_API_KEY`, `AI_MODEL` and explicit authorization for a controlled real call.
- [ ] Email provider (`brevo` or `smtp`) with a verified sender.
- [ ] Firebase Admin service-account file mounted privately; `google-services.json` added for Android (never committed).
- [ ] Google Maps Android API key configured and restricted.
- [ ] `DB_POOL_SIZE` / `DB_MAX_OVERFLOW` sized to the Supabase connection budget; `DB_POOL_RECYCLE` reviewed for the pooler.
- [ ] `SCHEDULER_ENABLED` decision made (default: false until always-on hosting is approved).
- [ ] Admin decision made (`ADMIN_ENABLED`, session secret, MFA policy) - default: disabled.
- **Gate:** owner confirms each secret exists in managed storage; none is printed or committed.

## C. Database

- [ ] Actual Render/Supabase target identity confirmed read-only.
- [ ] Current server revision compared with local head `a1b2c3d4e5f6`.
- [ ] Independently restorable backup/PITR point recorded (operator, time, point, retention).
- [ ] Restore drill into a new isolated target completed with RTO/RPO.
- [ ] Migration needed? If no: skip. If yes: separate authorization, maintenance window, `lock_timeout`, exact `MIGRATION_CONFIRM_TARGET`, reviewed rollback.
- [ ] Row counts, RLS and grants checked after any change.
- **Gate:** database owner authorizes deployment; a migration is a separate authorization.

## D. Backend service

- [ ] Render Blueprint validated against `backend/render.yaml` (`rootDir: backend`, no migration on start).
- [ ] Build/start commands use frozen runtime dependencies only.
- [ ] `APP_ENV=production`, docs closed, host/origin allowlists verified.
- [ ] `/health` and `/health/ready` verified on the deployed instance.
- [ ] Sanitized logs confirmed (no GPS, tokens or connection strings).
- [ ] Rate limits, JWT policy and admin exposure reviewed.
- [ ] Rollback revision identified.
- **Gate:** owner gives explicit Render deployment authorization.

## E. Scheduled work and notifications

- [ ] Always-on compute approved if reminders are required.
- [ ] Single dispatcher policy confirmed.
- [ ] Job and outbox lease/retry behavior verified with fakes.
- [ ] Real FCM delivery tested with owner approval.
- [ ] Quiet hours, reminder times and deep links verified on a device.
- **Gate:** separate approval for real push and paid/scheduled provider work.

## F. Mobile release

- [ ] Upload keystore created and held by the owner; `key.properties` never committed.
- [ ] `signingConfigs.release` configured and verified with `apksigner`.
- [ ] Application ID, version name/code and store identity approved (current: `com.example.mobile` 1.0.0+1).
- [ ] ARM64 APK and AAB built per `P8.1_RELEASE_READINESS_REPORT.md` section 6.
- [ ] Physical-device acceptance of the signed candidate (RMX3031 or approved matrix).
- [ ] Real Firebase config associated with package and signing certificate.
- [ ] Store listing, privacy policy and data-safety declaration approved.
- **Gate:** mobile release owner approves signing and store submission.

## G. Security and operations

- [ ] Independent DAST/pen test completed; critical/high findings remediated and retested.
- [ ] MFA policy decided; admin security reviewed.
- [ ] Monitoring, alerting, on-call and retention agreed.
- [ ] Incident/rollback runbook rehearsed.
- [ ] Dependency scans repeated on the approved revision.
- **Gate:** security owner signs off.

## H. Final Go/No-Go

- [ ] Phase 7 sign-off recorded.
- [ ] All gates above approved with evidence links.
- [ ] Deployment window, operators and rollback decision maker named.
- [ ] Post-deploy smoke: health, readiness, login, farm ownership, one crop/task read, no duplicate scheduling.
- [ ] Rollback executed if any smoke check fails.
- **Gate:** written owner GO for deployment and release.
