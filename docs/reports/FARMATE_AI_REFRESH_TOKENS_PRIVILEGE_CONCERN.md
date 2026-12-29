# FarmMate AI — `public.refresh_tokens` and `public.alembic_version` Privilege Concern

**Status: confirmed security defect; additive hardening migration prepared and
isolated-tested; production privileges NOT modified.**
**NO-GO for production execution until owner review/approval and backup/restore
confirmation.** No production writes, privilege changes, or destructive probes
were performed.

## Scope and evidence

- Production catalog snapshot A (read-only, metadata only):
  `C:\Users\ramso\AppData\Local\Temp\opencode\farmmate_catalog_A_production.json`
- Replayed baseline catalog B (`b3c4d5e6f7a8`) and pre-security head catalog C
  (`f1e2d3c4b5a6`) on the disposable PostgreSQL 18.6 cluster (`127.0.0.1:55433`):
  `farmmate_catalog_B_baseline.json`, `farmmate_catalog_C_head.json`.
- Observed production server: PostgreSQL `17.12`, database `postgres`, schema
  `public`, current/role `postgres`, Alembic revision `b3c4d5e6f7a8`.
- Production tables: `31` public base tables; all have RLS enabled, none use
  `FORCE ROW LEVEL SECURITY`.
- Migration that created `refresh_tokens`:
  `backend/alembic/versions/b3c4d5e6f7a8_add_refresh_tokens.py`.
- Earlier API-role hardening sweep:
  `backend/alembic/versions/e5f6a7b8c9d0_revoke_supabase_role_grants.py`.
- Backend authentication operations:
  `backend/app/modules/identity/refresh_service.py`,
  `refresh_models.py`; configured database connection uses `DATABASE_URL`
  through SQLAlchemy and the production metadata session authenticated as
  table owner `postgres`.
- New additive migration:
  `backend/alembic/versions/f2a3b4c5d6e7_harden_refresh_tokens_and_alembic_version_privileges.py`
  (revises `f1e2d3c4b5a6`; new local head).
- New regression test:
  `backend/tests/test_migration_harden_refresh_tokens_privileges.py`.
- No production credentials, `.env` values, or token values were printed or
  retrieved; production inspection was metadata-only.

## Affected objects

Both `public.refresh_tokens` and `public.alembic_version` are FarmMate-owned
tables in the `public` schema, owned by `postgres`. `public.refresh_tokens` is
distinct from any Supabase-managed `auth.refresh_tokens` table. The application
table stores SHA-256 token hashes, not raw refresh tokens.

Production catalog facts for `public.refresh_tokens`:

- RLS enabled: **true**; `FORCE ROW LEVEL SECURITY`: **false**; policies: **0**.
- Indexes/constraints: primary key, unique `ix_refresh_tokens_token_hash`,
  `ix_refresh_tokens_user_id`, `ix_refresh_tokens_family_id`,
  `refresh_tokens_user_id_fkey` (FK to `users`), and NOT NULL checks.
- Columns include `user_id`, `token_hash`, `family_id`, `expires_at`,
  `revoked_at`, `replaced_by_id`, `created_at`, `updated_at`.

Production catalog facts for `public.alembic_version`:

- RLS enabled: **true**; `FORCE ROW LEVEL SECURITY`: **false**; policies: **0**.
- Owned by `postgres`; stores Alembic migration revision metadata only.

## Complete Phase 2 privilege and exposure audit

### Direct and inherited grants (production catalog A)

- The only `public` tables with non-owner API-role grants are
  `public.refresh_tokens` and `public.alembic_version`.
- On **both** tables, each of `anon`, `authenticated`, and `service_role` has
  **all eight** table privileges with `grantable = NO`:
  `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `TRUNCATE`, `REFERENCES`, `TRIGGER`,
  and `MAINTAIN` (the earlier draft report listed seven; the production PG
  `17.12` catalog confirms eight, including `MAINTAIN`).
- `PUBLIC` has no direct table privilege on either table; column-level grants
  are zero. Owner `postgres` retains normal owner privileges.
- `public` schema owner: `pg_database_owner`. All three API roles have schema
  `USAGE`; schema ownership alone does not grant table access.
- No other public table has direct or PUBLIC API-role grants.

### Role attributes and memberships (production catalog A)

- `anon`: `NOLOGIN`, `INHERIT`, not superuser, not `BYPASSRLS`.
- `authenticated`: `NOLOGIN`, `INHERIT`, not superuser, not `BYPASSRLS`.
- `service_role`: `NOLOGIN`, `INHERIT`, not superuser, **`BYPASSRLS = true`**.
- `authenticator`: `LOGIN`, `NOINHERIT`, not superuser/`BYPASSRLS`; member of
  `anon`, `authenticated`, and `service_role` (PostgREST role switcher).
- `postgres`: `LOGIN`, `BYPASSRLS`, `CREATEDB`, `CREATEROLE`, non-superuser;
  has membership rows in `anon`, `authenticated`, `service_role`, and
  `authenticator` with `admin_option = true`; the backend uses this owner role.
- `supabase_admin`: superuser with `BYPASSRLS`. Membership rows also involve
  `supabase_realtime_admin`; these platform memberships were not modified.

### RLS and default privilege root cause

- Production has RLS enabled on both affected tables with **0 policies** and no
  `FORCE RLS`. For `anon`/`authenticated`, default-deny RLS limits DML rows,
  but does **not** constrain `TRUNCATE`; `REFERENCES`, `TRIGGER`, `MAINTAIN`
  remain unnecessary grants. `service_role` bypasses RLS entirely, so its
  grants are directly effective.
- In migration-only replay (B at `b3c4d5e6f7a8` and C at `f1e2d3c4b5a6`), both
  tables have `rls=false`, 0 policies, and all API-role grants. Production RLS
  comes from the Supabase-managed `ensure_rls` / `public.rls_auto_enable`
  mechanism, not from Alembic history. Relying on that managed trigger is not a
  substitute for migration-level revocation.
- Default privileges in `public` for both `postgres` and `supabase_admin` grant:
  tables all eight privileges (incl. `MAINTAIN`), sequences
  `SELECT/UPDATE/USAGE`, and functions `EXECUTE` to `anon`, `authenticated`,
  and `service_role`. Any newly created public table can therefore silently
  inherit full API-role grants if a migration does not explicitly revoke them.
- Per instruction and least-change design, **global default privileges were not
  altered**. That leaves a future-table process risk requiring per-migration
  hardening/CI checks; it is not fixed by this migration.

### Supabase API exposure and backend usage

- Supabase PostgREST uses `authenticator` to switch into `anon`,
  `authenticated`, or `service_role`. Both affected tables are in `public` and
  therefore reachable through the Supabase API/role model wherever those roles
  have usable credentials. No client-side Supabase configuration or direct
  `service_role`/`anon`/`authenticated` usage was found in backend or mobile
  source for refresh tokens.
- The FastAPI backend reaches PostgreSQL through SQLAlchemy using the
  configured `DATABASE_URL` and table owner role `postgres`; it does not use
  Supabase PostgREST or API-role tokens. The production audit connection was
  observed as role `postgres`.
- `refresh_service.py` operations and required database privileges:
  - issue: `INSERT` into `refresh_tokens`;
  - rotate: `SELECT ... FOR UPDATE` + update old row (`revoked_at`,
    `replaced_by_id`) + insert new row in the same family;
  - replay/family revocation: `UPDATE` family rows on reuse detection;
  - revoke/logout/session revocation: `SELECT` + `UPDATE`;
  - active/session count: `SELECT`;
  - expired-token cleanup: `DELETE` rows expired beyond the grace window.
- No backend operation uses `TRUNCATE`, `REFERENCES`, `TRIGGER`, or `MAINTAIN`,
  and no operation requires `anon`, `authenticated`, or `service_role`.
  Owner `postgres` already has all needed privileges; because `FORCE RLS` is
  not enabled, the owner is not blocked by RLS.
- **Conclusion:** none of `anon`, `authenticated`, or `service_role` needs any
  direct access to `refresh_tokens` or `alembic_version`. `service_role`
  requires no verified needed operation on these tables.

## Potential exposure (latent authorization risk)

No row contents were read and no evidence of actual misuse was established from
catalog metadata. The risk is effective authorization exposure if a role
credential or SQL path is obtained:

- **`service_role` / `BYPASSRLS`:** effective full read/write/truncate access
  to refresh-token metadata: `user_id`, `token_hash`, `family_id`, `expires_at`,
  `revoked_at`, `replaced_by_id`, timestamps. Raw tokens are not stored, but an
  attacker could enumerate users/families, tamper with or revoke sessions,
  insert/delete token records, or truncate the table. This is relevant if a
  `service_role` key is exposed client-side or through server-side injection/
  SSRF.
- **`anon` / `authenticated`:** row DML is currently default-denied by RLS with
  no policies, but `TRUNCATE` is not constrained by RLS and the grant could wipe
  all refresh tokens (mass session invalidation / denial of service).
  `REFERENCES`, `TRIGGER`, and `MAINTAIN` are unnecessary for client roles.
- **`alembic_version`:** same eight API-role grants and 0 policies; contains
  only migration version metadata, but `service_role` could alter migration
  state and `TRUNCATE` remains effective for the granted roles. No application
  role needs access to it.

## Proposed additive migration (created locally, isolated-tested, not applied to production)

File:
`backend/alembic/versions/f2a3b4c5d6e7_harden_refresh_tokens_and_alembic_version_privileges.py`

`revision = f2a3b4c5d6e7`, `down_revision = f1e2d3c4b5a6` (new local head).

Behavior in `upgrade()` (PostgreSQL only; non-PostgreSQL returns):

1. For `public.refresh_tokens` and `public.alembic_version`, in guarded `DO`
   blocks that skip a missing table:
   - `REVOKE ALL ON TABLE public.<table> FROM PUBLIC`;
   - conditionally `REVOKE ALL ... FROM anon`, `authenticated`, `service_role`
     only when the role exists (`pg_roles` check), so non-Supabase/Render
     PostgreSQL targets without those roles still migrate cleanly;
   - `ALTER TABLE public.<table> ENABLE ROW LEVEL SECURITY`.
2. For both tables, conditionally drop/create deny-all policies for `anon` and
   `authenticated`:
   `CREATE POLICY "Deny all access on <table> from <role>" ON public.<table>
   FOR ALL TO <role> USING (false) WITH CHECK (false)`.
   Matches the pattern used by `e5f6a7b8c9d0` / AI Gateway hardening.
3. Leaves owner/backend access intact; does **not** `FORCE ROW LEVEL SECURITY`;
   does not modify global `ALTER DEFAULT PRIVILEGES`; does not edit applied
   migrations; does not touch data, indexes, constraints, sequences, or other
   tables.
4. `service_role` has `BYPASSRLS`, so revoking its grants is the effective
   control; deny policies cannot constrain it if a grant were ever reintroduced.
   `downgrade()` is intentionally a safe no-op and never re-grants privileges.

## Isolated verification and regression evidence

All tests ran on the disposable loopback PostgreSQL 18.6 cluster on port 55433
with Supabase-like roles (`anon`/`authenticated` NOLOGIN, `service_role` NOLOGIN
BYPASSRLS) and default privileges enabled; production was never contacted for
writes/probes.

### Migration apply on `farmmate_audit_security` (clone of C)

Guard output: `APP_ENV=test`, target `127.0.0.1:55433/farmmate_audit_security`,
current `f1e2d3c4b5a6`, intended `f2a3b4c5d6e7`; migration exited `0`.
Post-migration verification script result (`SECURITY_MIGRATION_VERIFICATION=PASS`):

| Check | Result |
|---|---|
| Revision | `f2a3b4c5d6e7` |
| RLS on `refresh_tokens`, `alembic_version` | `true`, `true` |
| Policies | exactly 2 each: `anon` and `authenticated`, command `ALL`, `USING (false)`, `WITH CHECK (false)` |
| API/PUBLIC ACL entries on both tables | none (`0`); all public tables with API-role grants: none |
| Owner `postgres` effective privileges | SELECT/INSERT/UPDATE/DELETE/TRUNCATE all true on both tables |
| Synthetic data preserved | `refresh_tokens` rows `2`; `users` rows `1`; `alembic_version` rows `1` |
| Direct unauthorized probes: `anon`/`authenticated`/`service_role` × both tables × SELECT/INSERT/UPDATE/DELETE/TRUNCATE | all **30 denied** with SQLSTATE `42501` |
| Public-only probe role (schema USAGE, no API membership/table grant) × both tables × five ops | all **10 denied** with SQLSTATE `42501` |
| Defense in depth: temporarily re-grant SELECT/INSERT/UPDATE/DELETE to `anon`/`authenticated` in rolled-back transaction | 0 visible rows, 0 UPDATE rows, 0 DELETE rows, INSERT blocked by RLS; API grants absent again after rollback for all 4 role/table pairs |
| `service_role` `BYPASSRLS` residual (temporary SELECT grant in rolled-back transaction) | 2 rows visible while re-granted; 0 grants after rollback — confirms revocation is required control |
| Global default privileges | unchanged snapshot (table/sequence/function grants still present; migration did not alter them) |

### Permanent regression tests and auth suites

| Suite | Result | Coverage |
|---|---:|---|
| `tests/test_migration_harden_refresh_tokens_privileges.py` | **4 passed** in 20.94s | gap reproduced at `f1e2` (all 3 roles × all 8 privs on both tables, RLS off, 0 policies); head revokes + RLS + deny policies + owner access/indexes/constraints/rows preserved + global default privileges unchanged; idempotent rerun; downgrade no-op never restores grants |
| identity refresh/token invalidation suites (SQLite + PostgreSQL: `test_refresh_tokens.py`, `test_refresh_tokens_postgres.py`, `test_token_invalidation.py`) | **34 passed** in 39.47s | login/issue, refresh rotation, single-use/replay family revocation, logout, expiry, expired-token cleanup, PostgreSQL FK/unique/concurrency/row-lock behavior, password-change/disabled/suspended/deletion session revocation |
| admin + migration regression (`tests/admin/test_admin_auth.py`, `tests/admin/test_admin_migrations.py`, `tests/test_migration_revoke_service_role_pincode.py`) | **33 passed** in 71.93s | admin login/logout/cookies/auth, migration chain, prior pincode privilege hardening no regression |
| admin PostgreSQL integration (`tests/admin/test_admin_postgres_integration.py`) | **10 passed** in 112.82s | admin lifecycle, RBAC constraints, session revocation/disabled admin, deletion controls/locks/rollback, rate limits |
| Logical backup/restore validation (isolated synthetic) | **PASS** | `pg_dump -Fc` 174,772 bytes; `pg_restore --exit-on-error` exit 0, 2.309s, 456 TOC lines into `farmmate_restore_audit`; restored revision `f2a3b4c5d6e7`, RLS true, 2 policies each, 0 API grants, synthetic rows preserved, full security verification script passed; temp dump removed |

No tests failed or were skipped in these runs. All commands were bounded
(<=175s test/migration runs; inspection <=60s).

## Residual risks and owner actions

- Production privileges/RLS remain unchanged until the migration is explicitly
  approved and executed with the guarded sequence:
  `b3c4d5e6f7a8 -> e9f0a1b2c3d4 -> f1e2d3c4b5a6 -> f2a3b4c5d6e7`.
- Global default privileges in Supabase still grant ALL on new public tables to
  the API roles; future migrations must keep revoking per table or add a
  reviewed CI check. Do not globally change default privileges as part of this
  migration without a separate owner decision.
- Production backup/recovery state is **unverified** without authenticated
  Supabase/Render access. Supabase documents automated daily backups for
  Pro/Team/Enterprise plans (7/14/30-day retention) and PITR as a paid add-on;
  Free plan requires manual off-site logical dumps. The actual plan, backup
  list, PITR setting, and restoration procedure for this project are unconfirmed.
  Obtain an authenticated backup/snapshot and validate restore before applying
  the migration.
- `service_role` `BYPASSRLS` means the role's grants must remain revoked; deny
  policies are not effective against it.
- No evidence of actual misuse was established from metadata. Monitor Supabase
  API logs/audit if access becomes available.

## Disposal status

The disposable PostgreSQL cluster was stopped cleanly (`pg_ctl -m fast -w -t 30
stop`, exit 0); port `55433` no longer listens (`pg_isready` exit 2); PID `24220`
is gone. Persistent PostgreSQL on port `5432` (PID `6380`) remains listening and
untouched. No production database writes, privilege changes, migrations, push,
deployment, Admin Portal activation, or APK operations occurred.
