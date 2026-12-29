# FarmMate AI — Disposable PostgreSQL Recovery and Isolated Migration Rehearsal

**Date:** 2026-12-29  
**Status:** three-state catalog reconciliation completed; additive security
migration `f2a3b4c5d6e7` applied and verified on the disposable cluster; auth and
privilege regression tests passed; isolated logical backup/restore validated;
disposable cluster stopped cleanly. Production backup state remains unverified.

## Scope and safety

- Only the disposable loopback cluster on `127.0.0.1:55433` was used for
  migration/security/backup tests.
- Persistent PostgreSQL on port `5432` (PID `6380`) was not connected to,
  stopped, or modified.
- Production metadata was inspected read-only earlier for catalog A; no
  production database writes, privilege changes, production migrations, push,
  Render deployment, Admin Portal activation, or APK build/install occurred.
- All inspection commands were bounded (PostgreSQL startup/status checks
  <=30s, database inspection <=60s, migration rehearsal/test commands
  <=175/180s) and non-interactive (`psql -w`, `TEST_PG_URL` / `APP_ENV=test`).

## Cluster diagnosis and recovery (prior phase, preserved)

### Temporary cluster directories found

- Active attempted rehearsal cluster:
  `C:\Users\ramso\AppData\Local\Temp\opencode\farmmate_schema_audit_pg18_20261229`
  (PostgreSQL 18.6; `postmaster.opts` shows `-p 55433 -h 127.0.0.1`).
- Older unused cluster:
  `C:\Users\ramso\AppData\Local\Temp\opencode\fm-pg-55433`
  (last server log entry 2026-12-23; stale PID file for PID 3808, not running).

### Initial state observed

- Port `55433`: not listening.
- `pg_isready -h 127.0.0.1 -p 55433 -t 5`: no response (exit code 2).
- Stale `postmaster.pid` contained PID `10372`, not running.
- Persistent `5432` listener remained PID `6380` and was left untouched.

### Startup log evidence and hang cause

The active cluster's `postgres.log` recorded server start at `2026-12-29
10:59:15`, crash recovery, `could not open file "./postgres.log": sharing
violation` (`Continuing to retry for 30 seconds`, hint about antivirus/backup
software), fsync recovery elapsed ~33s, then ready. The log was inside `PDATA`
and held open during crash-recovery fsync, so the invoking shell operation hung;
stopping the wrapper terminated the server. A second attempt with the log still
inside `PGDATA` (`postgres-rehearsal.log`) reproduced the same failure and
exceeded the 30-second startup timeout.

### Recovery action and verification

1. Backed up the disposable cluster's `pg_hba.conf` and temporarily allowed
   loopback trust for the rehearsal (local disposable cluster only; no
   interactive password prompt). Backup: `pg_hba.conf.rehearsal-backup`.
2. Moved the server log outside `PGDATA` to
   `C:\Users\ramso\AppData\Local\Temp\opencode\fm_55433_rehearsal.log`.
3. Started `pg_ctl` detached via `Win32_Process.Create`
   (`-D <cluster> -l <external log> -o "-p 55433 -h 127.0.0.1"`).
4. Healthy recovery: ready in under 1 second (`2026-12-29 11:10:46.339` start,
   `11:10:47.390` ready), no sharing violation on external log.
5. Verified listener `127.0.0.1:55433` owned by `postgres.exe` PID `24220`;
   persistent `5432` PID `6380` remained untouched.

## Phase 1 — Three-state schema reconciliation

Three catalogs were collected for the 90-entry ORM comparison (all metadata
only; full 90-row evidence is in `FARMATE_AI_PRODUCTION_SCHEMA_DRIFT_AUDIT.md`):

| State | Database | Revision | Result |
|---|---|---|---|
| A — production metadata | production Supabase PostgreSQL `17.12`, database `postgres` (read-only, metadata only) | `b3c4d5e6f7a8` | `farmmate_catalog_A_production.json`; 31 public tables |
| B — reconstructed baseline | `farmmate_audit_baseline` on disposable PG `18.6` (fresh guarded replay) | `b3c4d5e6f7a8` | `farmmate_catalog_B_baseline.json`; 31 public tables |
| C — expected head before security migration | `farmmate_audit_rehearsal` on disposable PG `18.6` | `f1e2d3c4b5a6` | `farmmate_catalog_C_head.json`; 42 public tables |

Comparison results:

- **A vs B:** zero differences across compared `public` tables, columns,
  constraints, indexes, policies, and triggers.
- **B vs C:** only additions for the 11 new tables (119 columns) and their
  constraints/indexes/policies; no changes to existing tables.
- **ORM diff B vs C:** 90 original entries; 81 at C (the same 60
  existing-schema entries plus 21 extra `modify_default` differences on new AI
  Gateway/knowledge tables, documented separately in the drift audit).
- All 60 existing-schema entries are A=B=C: **zero genuine production drift**.
  Classifications: 30 expected pending-migration additions (1–30), 18
  migration-history gaps, 35 ORM metadata mismatches, 2 comparator/semantic
  artifacts, 5 model/migration metadata mismatches (existing indexes/constraint
  ORM expects removed); 0 genuine production drift. Do not auto-sync production
  to ORM metadata.

Database inspection commands used `SET TRANSACTION READ ONLY` and were bounded
to <=60s. No production records/credentials/token values were retrieved.

## Prior replay to C (`b3c4d5e6f7a8 -> f1e2d3c4b5a6`)

Database: `farmmate_audit_rehearsal` on the disposable cluster.
Guard: `APP_ENV=test`, database name contains `audit`, loopback port `55433`
(not `5432`); guard was not bypassed.

Supabase-like roles `anon`, `authenticated` (NOLOGIN), `service_role` (NOLOGIN
BYPASSRLS) and default `ALL` privileges on tables/sequences/functions in
`public` were configured before replay.

| Step | Command target | Exit | Result |
|---|---|---:|---|
| Replay production revision | `alembic upgrade b3c4d5e6f7a8` | 0 | Reached baseline; 31 public tables |
| Apply the two pending feature migrations | `alembic upgrade f1e2d3c4b5a6` | 0 | `b3c4d5e6f7a8 -> e9f0a1b2c3d4 -> f1e2d3c4b5a6`; 42 public tables |

At C (`f1e2d3c4b5a6`): all 11 new tables and 19 pending indexes present;
invalid public indexes 0; AI Gateway tables RLS enabled with 2 policies each
and 0 API grants; Knowledge tables RLS enabled with 0 policies and 0 API grants;
admin tables present (9). `refresh_tokens` and `alembic_version` retained all
eight API-role grants, `rls=false` in migration-only replay (no Supabase managed
trigger), 0 policies. `farmmate_audit_rehearsal` was preserved at C and not
upgraded further.

## Phase 3/4 — Additive security migration and isolated tests

### New migration

`backend/alembic/versions/f2a3b4c5d6e7_harden_refresh_tokens_and_alembic_version_privileges.py`
(revision `f2a3b4c5d6e7`, revises `f1e2d3c4b5a6`, new local Alembic head).

It revokes all table privileges from `PUBLIC` and existing
`anon`/`authenticated`/`service_role` on `public.refresh_tokens` and
`public.alembic_version`, enables RLS, and creates deny-all policies for
`anon`/`authenticated`; it does not force RLS, does not alter global default
privileges, preserves owner/backend access and data, and has a no-op downgrade.
The SQL is guarded for missing tables/roles.

### Apply on clone `farmmate_audit_security`

`farmmate_audit_security` was created as `TEMPLATE farmmate_audit_rehearsal`
(C, `f1e2d3c4b5a6`), seeded with synthetic data (one synthetic user and two
synthetic refresh-token rows; hashes only), then upgraded with the bounded
guard runner:

```text
[db-guard] environment: test
[db-guard] target: postgresql+psycopg://127.0.0.1:55433/farmmate_audit_security
[db-guard] current revision: f1e2d3c4b5a6
[db-guard] intended revision: f2a3b4c5d6e7
alembic_exit=0
```

Verification script on `farmmate_audit_security`
(`SECURITY_MIGRATION_VERIFICATION=PASS`):

- revision `f2a3b4c5d6e7`; RLS true on both tables; exactly 2 deny-all policies
  per table (`anon`, `authenticated`; `USING (false) WITH CHECK (false)`).
- zero API/PUBLIC ACL entries on both tables and zero public tables with
  API-role grants; owner `postgres` retains SELECT/INSERT/UPDATE/DELETE/TRUNCATE.
- synthetic rows preserved (2 refresh tokens, 1 user); global default privileges
  unchanged.
- all 30 direct probes for `anon`/`authenticated`/`service_role` across both
  tables × SELECT/INSERT/UPDATE/DELETE/TRUNCATE denied with `42501`; all 10
  public-only probe-role probes denied with `42501`.
- defense in depth (temporary re-grants inside rolled-back transactions):
  `anon`/`authenticated` saw 0 rows, updated/deleted 0 rows, INSERT blocked by
  RLS on both tables; grants rolled back and verified absent.
- `service_role` `BYPASSRLS` residual demonstrated (2 rows visible only while a
  temporary SELECT grant existed in a rolled-back transaction); grants absent
  afterwards.

### Tests and regression evidence

| Suite | Command target / scope | Result |
|---|---|---:|
| New migration regression test | `tests/test_migration_harden_refresh_tokens_privileges.py` | **4 passed** in 20.94s |
| Identity refresh/token invalidation | `app/modules/identity/tests/test_refresh_tokens.py`, `test_refresh_tokens_postgres.py`, `test_token_invalidation.py` | **34 passed** in 39.47s |
| Admin + migration regression | `tests/admin/test_admin_auth.py`, `tests/admin/test_admin_migrations.py`, `tests/test_migration_revoke_service_role_pincode.py` | **33 passed** in 71.93s |
| Admin PostgreSQL integration | `tests/admin/test_admin_postgres_integration.py` | **10 passed** in 112.82s |

Test coverage included backend login, refresh rotation, replay-family
revocation, logout, session revocation, expired-token cleanup, admin auth,
PostgreSQL FK/unique constraints and concurrency/row locking, admin lifecycle/
session revocation/disabled admin, and no regressions in earlier privilege
migrations. No tests failed or were skipped in these runs. All test commands
were run with `TEST_PG_URL=postgresql://postgres@127.0.0.1:55433/postgres` (or
`DATABASE_URL` targeting disposable DBs) and bounded <=175s; the Alembic safety
guard remained enabled.

## Phase 5 — Isolated logical backup/restore validation

Validated only against the disposable synthetic database (no production data
or credentials):

| Step | Tool / target | Result |
|---|---|---|
| Logical dump | PostgreSQL 18.6 `pg_dump -Fc` from `farmmate_audit_security` | exit 0; dump size **174,772 bytes**; 456 TOC lines; synthetic-only content |
| Create restore target | `CREATE DATABASE farmmate_restore_audit TEMPLATE template0` | exit 0 |
| Restore | `pg_restore --exit-on-error --no-owner` into `farmmate_restore_audit` | exit 0; elapsed **2,309 ms** |
| Post-restore checks | `psql` + security verification script | revision `f2a3b4c5d6e7`; RLS true on both hardened tables; 2 policies each; zero API-role grants on both/public; owner `postgres`; synthetic rows 1 user / 2 refresh tokens; full security verification script `PASS` |
| Cleanup | temp dump directory `farmmate_backup_validation` removed | removed |

The restored schema retained explicit owner-only ACLs, RLS flags, deny
policies, and data. This validates the logical `pg_dump`/`pg_restore`
procedure on a disposable cluster, not production backup availability.

Production Supabase backup readiness remains **unverified** because no
authenticated Supabase/Render access is available locally (no `SUPABASE_*` or
`RENDER_API_KEY` environment variables or stored CLI session; no Supabase keys
in `backend/.env`; Supabase CLI 2.121.0 installed). Supabase documentation
states managed daily backups exist for Pro/Team/Enterprise plans (retention
7/14/30 days), PITR is a paid add-on (2-minute WAL intervals, restores replace
project state; dashboard/Management API access requires a personal access
token), and Free plan projects should export off-site using `supabase db dump`
or `pg_dump`. Actual project plan, backup list, retention, PITR state, and
restore target are unconfirmed. See the privilege concern report for details.

## Exact production migration sequence (not executed; owner approval required)

Current production revision is `b3c4d5e6f7a8`. Local head is
`f2a3b4c5d6e7`. Prerequisites:

1. Owner review/approval of the 90-entry reconciliation and additive security
   migration `f2a3b4c5d6e7`.
2. Authenticated Supabase/Render access confirms the exact production project
   and plan, confirms an available restorable backup/snapshot (or creates and
   validates a secured logical backup), and deploys are frozen.
3. Confirm exact target and use the existing guard without bypass. From
   `backend/`, with real values supplied out-of-band (never printed/logged):

```powershell
# Owner/operator only; do not run until gates above are cleared.
$env:APP_ENV = "production"
$env:MIGRATION_ALLOW_NONLOCAL = "1"
$env:MIGRATION_CONFIRM_TARGET = "<production-db-host>:<port>/<database>"
# DATABASE_URL is supplied securely for the production owner role.
python -m alembic current   # confirm b3c4d5e6f7a8 first
python -m alembic upgrade e9f0a1b2c3d4   # AI Gateway schema (6 tables + indexes)
python -m alembic upgrade f1e2d3c4b5a6   # Knowledge Base v1 (5 tables + indexes)
python -m alembic upgrade f2a3b4c5d6e7   # security hardening on refresh_tokens + alembic_version
python -m alembic current   # confirm f2a3b4c5d6e7
```

Equivalent single-step `python -m alembic upgrade head` applies the same three
revisions in order. Render `render.yaml` starts Uvicorn and does not run Alembic
automatically; deployment follows separately after post-migration verification.

Post-migration verification: revision `f2a3b4c5d6e7`; 42 public tables; all 11
pending tables and 19 pending indexes present; `refresh_tokens` and
`alembic_version` RLS enabled with 2 deny policies each and zero API-role
grants; no invalid public indexes; owner/backend login, refresh, rotation,
logout, session revocation, expired-token cleanup, and admin auth smoke checks;
monitor logs. If migration fails, stop and restore the verified backup;
`downgrade()` of `f2a3b4c5d6e7` is a no-op that does not re-grant privileges.

## Remaining caveats

- Rehearsal server is PostgreSQL `18.6`; production is `17.12`. The disposable
  cluster did not recreate Supabase-managed schemas/extensions (`auth`,
  `extensions`, `graphql`, `graphql_public`, `realtime`, `storage`, `vault`) or
  the managed `ensure_rls` event trigger; it focused on the FarmMate `public`
  migration schema and API-role grants.
- Production Supabase plan/backup/PITR state and Render target identity remain
  unverified without authenticated access. Backup readiness is **not passed**.
- Owner review of the 90-entry reconciliation, proposed migration
  `f2a3b4c5d6e7`, decision not to globally alter default privileges, and
  separate future cleanup items (migration-history/index/default/comment gaps)
  remains required.
- 21 extra C ORM `modify_default` differences on new AI Gateway/knowledge
  tables require a separate metadata decision; not part of the security
  migration.
- New migration and test files are local untracked working-tree files; no
  commit/push was performed.

## Disposable cluster cleanup status

After all migration/security/backup tests finished, the disposable cluster was
stopped cleanly:

- Before stop: listeners `127.0.0.1:55433` (PID `24220`) and `5432` (PID `6380`).
- Command: `pg_ctl -D <disposable-cluster> -m fast -w -t 30 stop` → exit `0`,
  `server stopped`.
- After stop: `pg_isready -h 127.0.0.1 -p 55433 -t 3` → no response (exit `2`);
  port `55433` has no listener; PID `24220` is gone.
- Persistent PostgreSQL on port `5432` (PID `6380`) remains listening and was
  not modified.
- Temporary backup dump directory was removed; metadata snapshots and rehearsal
  evidence remain in the approved temp directory outside the repository.
