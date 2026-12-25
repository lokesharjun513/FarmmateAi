# P5 - Production Readiness Complete Report

**Project:** FarmMate AI
**Date:** 2026-12-22
**Product decision:** FarmMate AI is an **online-first** AI farming assistant.
Internet is required for normal use; internal caches and the durable mutation
queue remain reliability mechanisms, not a user-facing offline mode.

**Verdict: CONDITIONAL - engineering readiness is high, but production
acceptance is NOT granted.** Live Firebase push, deployment, production
configuration and physical-device acceptance remain blocked or unapproved.

## Executive summary

- Backend, Flutter, PostgreSQL idempotency and the online-first connectivity
  experience are implemented and regression-clean.
- Production configuration is audited but not complete: the current
  `DATABASE_URL` lacks `sslmode`, the scheduler is disabled, the release APK is
  debug-signed and Firebase/Maps are unconfigured.
- A real disposable-PostgreSQL backup/restore drill passed; the existing
  Supabase dump predates the applied migration and its provenance is partially
  unresolved.
- No deployment, persistent migration, credential rotation, real push, paid AI
  call or APK installation has been performed without approval.

## Acceptance matrix

| Area | Status | Evidence / condition |
|---|---|---|
| P5.1 Security hardening | READY | No open Critical/High/Medium finding; DAST/pen test not performed |
| P5.2 Backend performance | READY WITH CONDITIONS | Dashboard SQL constant; local benchmark only, production capacity unverified |
| P5.3 Mobile performance | READY WITH CONDITIONS | RMX3031 profile runs; no reproducible frame win; 16.7 ms budget unchanged |
| P5.4 Scheduler/notification reliability | READY WITH CONDITIONS | Leases/fencing/outbox hardened; live Firebase delivery BLOCKED |
| P5.4.7/8 local notifications + deep links | READY | Foreground/background/true cold-start taps verified on RMX3031 |
| P5.5.1-P5.5.4 offline/data-integrity internals | READY WITH CONDITIONS | Cache, queue, retry, conflict and PG-01..PG-10 verified |
| P5.5.5 online-first connectivity | PASS | Connectivity controller, gate, connection screens, route/form preservation, 931 Flutter tests |
| P5.5.6 network failure/data integrity | PASS | 964 Flutter tests, 0 failed; analyzer clean; no production code change needed |
| P5.5.7 physical-device connectivity acceptance | **PENDING** | Realme device not connected at last check; APK build/install requires approval |
| P5.6 Production configuration + Firebase | PREPARED, BLOCKED | Missing `sslmode`, email key/provider decision, scheduler enablement, release signing, Firebase/Maps |
| P5.7 Monitoring/backup/recovery | PREPARED | Health/log/monitoring and backup/restore drill verified on disposable PG; Supabase PITR/backup status needs owner confirmation |
| P5.8 Deployment preparation | PREPARED | Checklists and approval list ready; no deploy |
| P5.9 Final production acceptance | **NOT STARTED** | Requires live deployment, Firebase and device approval |

## Regression results

| Suite | Passed | Failed | Skipped | Deselected |
|---|---|---|---|---|
| Backend (`pytest -q`) | 2344 | 0 | 111 | 0 |
| Flutter (`flutter test --no-pub`) | 964 | 0 | 0 | 0 |
| PostgreSQL PG-01..PG-10 | 10 scenarios | 0 | 0 | - |
| Flutter analyze | 0 errors/warnings | 0 | 7 infos earlier; latest run clean | - |

The 111 skipped backend tests are PostgreSQL-dependent tests when
`TEST_PG_URL` is not set; the relevant suites were run separately against
disposable clusters.

## Security verification

- JWT algorithm/type/revocation checks, admin MFA, RLS/grants and credential
  redaction are implemented and tested (P5.1 reports).
- Access logs redact GPS, location, tokens and database URLs at record
  creation; verified against a live Uvicorn process.
- No external penetration test has been performed.

## Backend and mobile performance

- Backend: dashboard query growth removed; warm latency improved in local
  synthetic benchmarks. Production capacity and pool sizing remain
  unverified.
- Mobile: RMX3031 profiling showed no reproducible frame-time win; startup
  guards and localization were retained. No sustained-FPS or zero-jank claim
  is made.

## Notification and connectivity reliability

- Persistent scheduler with leases, fencing, idempotency keys and bounded
  retries; outbox with claim tokens, partial-FID retry and bounded failure.
- Local notifications and deep links opened the exact activity details in
  foreground, background and true cold-start states on the RMX3031.
- Online-first connectivity controller probes only the configured backend,
  distinguishes no network from service/backend unavailability, preserves the
  current route/form/AI/pending state under a gate, and reconnects without
  duplicating workers.
- Firebase push delivery is **BLOCKED**: `google-services.json` and Firebase
  Admin credentials are missing, FCM is unverified and no real token exists.

## Production configuration

Open blockers (details in `P5.6_PRODUCTION_CONFIGURATION_REPORT.md` and
`P5_OWNER_APPROVAL_REQUEST.md`):

- `DATABASE_URL` without `sslmode=require`; production `Settings()`
  validation fails.
- Email provider/key decision missing; scheduler disabled; no always-on
  instance guarantee.
- Release APK debug-signed; final application ID/version/keystore undecided.
- Firebase Android/Admin configuration and Google Maps key missing.
- `ALLOWED_ORIGINS`, `TRUSTED_HOSTS`, admin/session/MFA settings need
  production values.

## Backup and recovery

- Disposable PostgreSQL 18 drill: migrate to head `a1b2c3d4e5f6`, dump
  107,609 bytes (TOC 281), restore into a fresh database - exit 0, revision,
  marker row and 31 tables preserved; truncated archive rejected.
- The existing Supabase dump is SHA-256-verified and contains
  `alembic_version = f4a8b2c6d9e1`. The later apply to `a1b2c3d4e5f6`, its
  operator and a post-migration restore point remain undocumented.

## Deployment status

No commit, push, deploy, persistent migration, Supabase change, GitHub
release or production APK installation was performed. Deployment readiness
checklists are prepared; each step requiring owner authorization is listed in
`P5_OWNER_APPROVAL_REQUEST.md`.

## Physical-device verification

P5.5.7 is pending: the connected Realme RMX3031 was not available at the last
check. It requires approval to build/install an updated ARM64 LAN release
(`adb install -r`, preserving identity and data), an isolated backend and a
disposable PostgreSQL database. Secure-storage persistence/performance and
interrupted-request recovery are not claimed without that run.

## Known limitations

- No exactly-once network delivery; FCM and HTTP are at-least-once with
  idempotent server effects.
- No external DAST/pen test.
- Production capacity, Supabase backup/PITR and migration provenance are not
  fully verified.
- AI conversation persistence is unsupported (no persisted model/history
  API).
- Some provider restoration tests rely on controlled fakes rather than real
  secure storage.

## Production readiness verdict

**CONDITIONAL.** The application is engineering-ready for the verified local
and disposable-database scope. It is **not** production-accepted until the
owner supplies the production configuration/credentials, approves signing and
deployment, enables Firebase, and P5.5.7/P5.9 are executed on the real device
and live environment.
