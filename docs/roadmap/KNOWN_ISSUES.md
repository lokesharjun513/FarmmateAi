# Known Issues and Unresolved Limitations

**Verified against frozen release 1.0.8+27 (2026-12-29).** Older phase reports were
consolidated into this file, [SECURITY.md](../../SECURITY.md),
[CHANGELOG.md](../../CHANGELOG.md) and the authoritative
[final release verification](../reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md).

## Active release gates

| Issue | Severity | Status | Impact / required action |
|---|---|---|---|
| Render `ADMIN_MFA_REQUIRED=true` effective value after restart | High | **Unverified** | Owner reported enabled; independent Render Dashboard confirmation required. Successful startup logs alone are not proof. |
| Deployed backend Git commit and Render Auto-Deploy disabled | High | **Unverified** | Confirm in Render Dashboard Deploys/Settings. |
| Production backup and restore readiness | High | **Unverified / not passed** | Owner-approved exception; Supabase plan/PITR and restorable backup not independently confirmed. |
| External AI providers | Medium | **Unapproved** | Provider `approved=false`, `0` discovered models; local-first chat verified, external Gateway inference unproven. |
| Admin knowledge-base management UI | Low | **Not implemented in V1** | Knowledge base exists in backend; no Admin Portal management UI. |

## Accepted test exceptions

- Two historical crop-overview golden failures in
  `mobile/test/goldens/liquid_sections_golden_test.dart`
  (`crop overview empty state`, `crop overview populated`) are accepted baseline
  failures. Full Flutter suite at 1.0.8+27: **1,212 passed, 2 failed**.
- Backend full regression (`APP_ENV=test`, `-m "not external"`):
  **2,645 passed, 121 skipped, 1 deselected**.
- Backend `ruff check app tests scripts` reports **1,489 pre-existing lint
  findings** (style, `B008` FastAPI `Depends` defaults, `UP017` datetime UTC
  aliases); not fixed during cleanup to avoid behavior risk.

## Distribution and device limitations

- **Debug-signed APK:** frozen `1.0.8+27` uses the existing Android Debug
  certificate to preserve signing compatibility for in-place upgrade. It is
  restricted to internal distribution; no upload keystore exists.
- **Multi-farm switching:** only one saved farm exists on RMX3031, so
  multi-farm switching was not physically verified. Dashboard/current-location
  weather carousel switching was verified.
- **Scheduler on Render free tier:** `SCHEDULER_ENABLED=false` intentionally;
  sleep/spin-down makes scheduled delivery unreliable if enabled without an
  always-on instance and explicit approval.

## Security history retained

- Production `public.refresh_tokens` and `public.alembic_version` privilege
  hardening (`f2a3b4c5d6e7`) is applied; see
  [privilege concern](../reports/FARMATE_AI_REFRESH_TOKENS_PRIVILEGE_CONCERN.md)
  and [schema drift audit](../reports/FARMATE_AI_PRODUCTION_SCHEMA_DRIFT_AUDIT.md).
- Historical authentication audit findings (email-verification grace period,
  no SMS verification for mobile login, abandoned-registration identifier
  reservation) were documented during P5 hardening; current auth enforces
  `is_email_verified` and rate limits. Owner decisions on legacy unverified
  accounts remain deployment policy, not an open code defect.
- Credentials, OTPs, session tokens, TOTP secrets and database URLs must never
  be shared or committed; local `.env` files remain Git-ignored.

## Migration and recovery notes

- Alembic head: `f2a3b4c5d6e7`; production migration history and rehearsal
  evidence are retained in
  [isolated migration rehearsal](../reports/FARMATE_AI_ISOLATED_MIGRATION_REHEARSAL.md)
  and [INT-02 migration/timezone report](../reports/integration/INT_02_MIGRATION_AND_TIMEZONE_REPORT.md).
- Backup/restore procedure:
  [P8.3 backup and restore guide](../reports/P8/P8.3_BACKUP_RESTORE_GUIDE.md).
  The logical dump/restore procedure was validated only on disposable
  synthetic data, not on a verified production backup.

---
*Consolidated 2026-12-29 from historical phase reports; last verified from the
frozen 1.0.8+27 baseline.*
