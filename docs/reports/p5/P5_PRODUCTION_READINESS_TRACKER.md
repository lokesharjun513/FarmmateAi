# P5 Production Readiness Tracker

> **Phase 8 handoff (P8.2) — HOLD.** [P8.2 freeze](../P8/P8.2_REPOSITORY_FREEZE_REPORT.md): release candidate prepared and awaiting owner approval. Backend 2,510 and Flutter 991 passed, analyzer clean, dependency scans clean, no secret found in content or history, single head `a1b2c3d4e5f6`. No commit. Signing remains debug-only until the owner supplies a keystore; device sign-in remains blocked.

> **Phase 8 handoff (P8.1) — HOLD.** [P8.1 release readiness](../P8/P8.1_RELEASE_READINESS_REPORT.md) is complete: regular LAN backend healthy, repository/packaging/secret surface audited, single migration head `a1b2c3d4e5f6`, pool defaults 5+10, Render config reviewed, release signing still debug-only. No deployment. Outstanding: device sign-in verification, owner commit of an approved revision, secrets, backup/PITR, DAST, Firebase/real provider acceptance and written deploy authorization.

> **Phase 7 handoff — HOLD.** [Current evidence](../P7/P7_COMPLETE_TESTING_AND_READINESS_REPORT.md) supersedes readiness decisions below, not the historical test results. Development dependency advisories were rechecked after lock updates. P5.5.7, live Firebase, independent security assessment, production restore provenance, alerting and release signing remain open. See [device prerequisites](../P7/DEVICE_ACCEPTANCE.md) and [recovery](../../operations/P7_RECOVERY.md).

Project: FarmMate AI
Updated: 2026-12-22 (P5.5.6)
Status legend: READY | READY WITH CONDITIONS | BLOCKED | NOT STARTED

## Readiness by area

| Area | Status | Evidence / condition |
|------|--------|----------------------|
| Backend test suite | READY | 2344 passed, 111 skipped, 0 failed. PostgreSQL integration suites were run separately against a disposable PostgreSQL 18 cluster: scheduler 40, identity 156, crop/farm/farmer 21, admin 10, backfill CLI 5. |
| Flutter test suite | READY | 964 passed, 0 failed in full `flutter test --no-pub` run including goldens (931 baseline + 33 P5.5.6 tests) |
| Flutter static analysis | READY | `flutter analyze --no-pub lib test`: no issues |
| Flutter performance (P5.3.2) | READY WITH CONDITIONS | RMX3031: 3 paired profile runs after one measured iteration. 16.7 ms work budget unchanged (3.90% → 3.92%), PSS −2.9% median, no reproducible frame win. Bottom-nav and weather-condition strings now localized (en/te/hi); startup guards added. Authenticated acceptance completed separately in P5.3.3. See [P5.3.2 report](P5.3.2_FINAL_MOBILE_ACCEPTANCE_REPORT.md). |
| Authenticated mobile acceptance (P5.3.3) | READY | Installed ARM64 release APK reused (SHA-256 `2768e267…`). Manual owner sign-in against a temporary read-only LAN backend: Home, real farmer/farm data, farm + current-location weather carousel, Farms/Crops/Tasks, notification centre, profile/settings, Light/Dark/System, English/Telugu/Hindi, background/foreground and cached offline content verified; 0 crashes. No DB write, migration, email, push or AI call. See [P5.3.3 report](P5.3.3_AUTHENTICATED_ACCEPTANCE_REPORT.md). |
| JWT / authentication dependencies | READY | PyJWT 2.15.1 only; python-jose/ecdsa/rsa/six removed; legacy HS256 tokens still validate |
| Dependency vulnerabilities - Python runtime | READY | pip-audit and OSV: 0 advisories across 78 packages |
| Dependency vulnerabilities - Flutter | READY | OSV-Scanner 2.8.0: 131 packages, no issues |
| Dependency vulnerabilities - Android | READY | Resolved Gradle release graph: 120 Maven coordinates, OSV: no issues |
| Dependency vulnerabilities - dev tooling | READY WITH CONDITIONS | `black`, `filelock`, `virtualenv` advisories in the non-deployed venv |
| Database migrations (disposable) | READY | 39 migration files, single head `a1b2c3d4e5f6`, clean upgrade and index downgrade/upgrade on disposable PG 18 |
| RLS / grants | READY | 14/14 protected tables RLS; 42/42 API-role privilege checks revoked on the disposable DB (re-verified after `a1b2c3d4e5f6`) |
| Backend performance (local P5.2) | READY WITH CONDITIONS | Dashboard SQL constant 8 queries for 1/5/20 farms (was 14/30/90); warm latency -37%/-75%/-82%; local synthetic benchmark only, production capacity unverified. See `P5.2_BACKEND_PERFORMANCE_REPORT.md` |
| Admin MFA | READY | Schema 11/11; behavior verified (enrollment, expiry, replay, bypass, recovery codes, rate limit) |
| Authentication / session revocation | READY | JWT pinning, type check, password-changed/revoked timestamps |
| Secrets hygiene | READY | No hardcoded secrets in tracked files; `.env.example` only |
| Log privacy (GPS / credentials) | READY | App, exception and Uvicorn access logs filtered at record creation; coordinates, `lon`, location labels, tokens and DB URLs redacted while method/path/status/correlation remain. Verified end-to-end against a live temporary Uvicorn process (404 request with coordinates/location/token logged redacted). |
| Scheduler / notification reliability (P5.4) | READY WITH CONDITIONS | Persistent scheduler, outbox, reminders, Firebase/local notifications and weather/AI alerts audited and hardened; 13 defects fixed in P5.4.1–P5.4.6 plus 4 device-only defects in P5.4.7. Local notifications PASSED on the RMX3031; real-device push delivery is pending Firebase configuration. See [P5.4 report](P5.4_COMPLETE_RELIABILITY_REPORT.md) and [P5.4.7 report](P5.4.7_LIVE_NOTIFICATION_ACCEPTANCE_REPORT.md). |
| Live Firebase push acceptance (P5.4.7) | BLOCKED | Backend Firebase Admin credentials and Android `google-services.json` are not configured; no real token was registered and no push was sent. Local notification acceptance passed on the RMX3031. |
| Offline persistence (P5.5.2) | READY WITH CONDITIONS | Internal reliability only after the P5.5.5 online-first decision: shared versioned account-scoped cache; farmer profile, farms, dashboard, crop seasons/stages/activities, notification centre and per-location weather persisted. It is not a user-facing offline browsing mode. Provider restoration coverage is completed in P5.5.6. See [P5.5.2 report](P5.5.2_CACHE_PERSISTENCE_REPORT.md). |
| Mutation queue synchronization (P5.5.3) | READY | Dependency-cycle enforcement, missing-dependency safety, failed-predecessor isolation, auth pause, queue metadata/status, interrupted-sync recovery, jittered backoff and Retry-After implemented and tested. PostgreSQL verification passed PG-01..PG-10. Kept as an internal reliability mechanism. See [P5.5.3 report](P5.5.3_SYNCHRONIZATION_REPORT.md). |
| Conflict detection / resolution (P5.5.4) | READY WITH CONDITIONS | Typed, persisted conflict metadata; Reapply/Choose date create a new operation id with the latest revision; Keep server reconciles; Review later preserves. Revalidation covers lifecycle, deletion, permission, missing stages, repeated remote changes, account switch and offline review. Localized sheet explanations (en/te/hi). Physical-device UX verification remains P5.5.7. See [P5.5.4 report](P5.5.4_CONFLICT_RESOLUTION_REPORT.md). |
| Connectivity experience (P5.5.5) | READY WITH CONDITIONS | Online-first product decision. Centralized connectivity controller (no network / service unreachable / backend unavailable / ready / reconnecting) with deduped health probes, bounded timeouts and backoff; full-screen connection and service experiences; Android Network Settings with iOS-safe guidance; app-wide gate preserving route/forms/AI input/pending work; reconnect refresh and eligible queue resume. Auth/validation errors are never global internet failures. Physical-device connectivity and interrupted-request recovery remain P5.5.7. See [P5.5.5 report](P5.5.5_ONLINE_CONNECTIVITY_REPORT.md). |
| Connectivity failure recovery / data integrity (P5.5.6) | READY | Provider-level restoration regression with real repositories/providers and controlled HTTP/storage: Dashboard, Notification, Weather farm/current-location isolation, Farmer/Farm; failed refresh preserves cache, empty success replaces it, account switching, late responses after logout, concurrent dedupe, confirmed 401 not masked, pending mutation survives cache cleanup, lost-response replay confirmation. 33 new tests; full Flutter suite 964 passed / 0 failed; analyzer no issues. No backend change, so PG-01..PG-10 evidence is reused. Physical-device interrupted-request recovery remains P5.5.7. See [P5.5.6 report](P5.5.6_FAILURE_RECOVERY_REPORT.md). |
| Notification deep-link navigation (P5.4.8) | READY | Validated payload destinations, auth/router-ready queue, account-change cancellation, duplicate suppression and cold-start launch payload. Foreground, background and true cold-start taps opened the exact activity details on the RMX3031. See [P5.4.8 report](P5.4.8_NOTIFICATION_NAVIGATION_REPORT.md). |
| Database environment selection | READY | `app/core/migration_safety.py` guard enforced by `alembic/env.py`: env/target policy, explicit production authorization + exact target confirmation, runtime identity verification, sanitized output; bypass attempts tested |
| Dynamic security testing (DAST/pen test) | NOT STARTED | No external penetration test performed |
| Persistent DB migration | READY WITH CONDITIONS | Read-only checks found the configured database already at head `a1b2c3d4e5f6` during P5.3.3 and again in P5.4 (PostgreSQL 17.12). P5.3.2 recorded `f4a8b2c6d9e1` with 3 pending. No migration was run by P5.3.3 or P5.4; earlier reports did not record a sanitized DB identity, so the intervening apply and its backup provenance remain unverified. |
| DB pool configuration | READY WITH CONDITIONS | `DB_POOL_SIZE`/`DB_MAX_OVERFLOW`/`DB_POOL_TIMEOUT`/`DB_POOL_RECYCLE`/`DB_POOL_PRE_PING` validated and env-configurable; production values must be sized to Render/Supabase connection limits |
| Admin MFA enforcement policy | READY WITH CONDITIONS | MFA available and verified; mandatory enrollment is an operational decision |
| Leftover test PostgreSQL (`D:\Farmate_AI_test_pg`, port 55433) | READY WITH CONDITIONS | Not part of this work; owner should stop it if unused |

## Go/No-Go

- **Code and test readiness: GO** for the verified scope (backend and Flutter fully green).
- **Security sign-off: CONDITIONAL** - no open Critical/High/Medium finding remains, but the
  backup provenance of the now-applied persistent migration, DAST/pen test and real-environment
  acceptance are pending.
- **Performance (local scope): PASS** for P5.2 - N+1 query growth removed, deterministic tests and disposable-PG benchmarks green; production capacity and rollout remain conditional on pool sizing/monitoring and migration window.
- **Authenticated mobile acceptance: PASS** for P5.3.3 on the RMX3031 against a read-only LAN backend.
- **Scheduler/notification reliability (P5.4): PASS** for automated, PostgreSQL-integration and physical-device local-notification scope; live Firebase push acceptance is BLOCKED on configuration. Notification deep-link navigation (P5.4.8) is PASS on device.
- **Offline sync/data integrity (P5.5) automated scope: PASS** for persistent cache, mutation queue, conflict-resolution and connectivity-failure/data-integrity tests. After the P5.5.5 product decision the product is online-first: the connectivity experience is implemented and the internal reliability mechanisms are preserved. P5.5.6 provider restoration and recovery regression is complete (964 Flutter tests passed). Physical-device connectivity/interrupted-request acceptance (P5.5.7) remains.
- **Persistent migration: NO-GO for any further migration** until a verified backup and maintenance window are approved. The DB was observed at head `a1b2c3d4e5f6` during P5.3.3; P5.3.3 itself applied nothing.
- No commit, push, deploy or persistent-database mutation was performed.

## Open action items

1. Add Gradle dependency locking (or scan in CI) to keep Android coverage reproducible.
2. Refresh dev-only tooling (`black`, `filelock`, `virtualenv`).
3. Stop the unused test cluster on port 55433 after owner confirmation.
4. Schedule DAST / penetration testing.
5. Decide on mandatory admin MFA enrollment.
6. Verify the backup/provenance of the migration now found applied at `a1b2c3d4e5f6`; for any
   future migration use a verified backup, `lock_timeout` and a maintenance window (the
   privilege-revoke migration is effectively irreversible).
7. Point `backend/.env` at a local database for day-to-day development (the guard now refuses
   migrations against Supabase in development, but the running backend still uses it).
8. Perform real-environment acceptance (deployment, device, configured secrets), including real push delivery with owner approval and Firebase Admin/Android configuration.
9. Clean up remaining Flutter info-level lints (optional, non-security).
10. P5.2 rollout: the DB was observed at head during P5.3.3, so size `DB_POOL_*` for
    Render/Supabase connection limits and monitor pool/DB latency after deploy; local
    benchmarks are not production capacity evidence.
