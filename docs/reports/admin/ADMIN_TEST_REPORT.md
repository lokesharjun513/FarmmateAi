# Administration Portal Test Report

ADM.1 verification · FarmMate AI

Environment: Windows, Python 3.14.6, PostgreSQL 18 (disposable local cluster),
Flutter 3.44.8, FastAPI 0.141.1, SQLAlchemy 2.0.51.

---

## 1. Summary

| Suite | Command | Result |
|---|---|---|
| Admin portal (SQLite, isolated) | `pytest tests/admin -q` | **104 passed, 12 skipped** |
| PostgreSQL integration (disposable cluster) | `TEST_PG_URL=… pytest <all PG suites> -q` | **93 passed** |
| Full backend regression | `pytest -q -m "not external"` | **1999 passed, 90 skipped, 1 deselected, 0 failed, 0 errors** |
| Flutter regression | `flutter test` | **594 passed** |
| Flutter analyzer | `flutter analyze` | **0 errors, 0 warnings, 10 pre-existing info lints** |
| Whitespace check | `git diff --check` | **clean** |

The external AI-provider test (`test_ai_provider_call`, marker `external`) was
deselected: it calls a live paid provider and previously failed upstream with
HTTP 402. It is not an implementation regression.

The 12 SQLite skips are PostgreSQL-only modules. The 90 skips in the full run
are PostgreSQL suites with no `TEST_PG_URL` in that run plus pre-existing
environment-dependent skips; the PG suites were executed separately (93 passed).

---

## 2. PostgreSQL harness root cause and resolution

The previous run reported 65 errors. Investigation found two distinct causes:

1. **Dangerous default in the scheduler suite** -
   `app/modules/scheduler/tests/test_persistent_scheduler.py` defaulted
   `POSTGRES_TEST_URL` to `postgresql+psycopg://localhost:5432/test_db` (the
   persistent local acceptance database) and drops/creates schemas in it. It
   now requires an explicit `TEST_PG_URL`/`SCHEDULER_POSTGRES_TEST_URL`, skips
   when absent, and refuses `farmate_test_db`/`test_db`.
2. **Errors instead of skips** - several suites called `admin_test_url()`
   which raised when `TEST_PG_URL` was unset. It now calls `pytest.skip`, so no
   run errors out or silently targets a persistent database.

A third issue surfaced only when a password-protected cluster was used:
`alembic/env.py` passed a percent-encoded password to
`config.set_main_option`, which performs `%`-interpolation. The URL is now
escaped (`%` → `%%`), which also protects real deployments whose
`DATABASE_URL` password contains reserved characters.

Verification used a throwaway PostgreSQL 18 cluster initialized in the OS temp
directory with SCRAM authentication, plus uniquely named disposable databases
created from `template0` and migrated with Alembic. It was stopped and deleted
afterwards. The persistent acceptance database and production Supabase were
never accessed.

The identity PostgreSQL suite specifically requires port 55433. Its exact
secure environment commands are:

```powershell
# In your own terminal - never paste the password into chat.
$secure = Read-Host -AsSecureString "Password for the TEST_PG_URL role"
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
$env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
# URL intentionally omits the password; libpq reads PGPASSWORD.
$env:TEST_PG_URL = "postgresql://<role>@127.0.0.1:55433/postgres"
cd D:\Projects\Farmate_AI\backend
.venv\Scripts\python.exe -m pytest app/modules/identity/tests -q
Remove-Item Env:PGPASSWORD, Env:TEST_PG_URL
```

---

## 3. PostgreSQL coverage (93 passed)

Suites executed against the disposable cluster:

- `tests/test_backfill_farm_timezones.py`
- `tests/test_backfill_cli_regression.py`
- `tests/test_migration_revoke_service_role_pincode.py`
- `tests/test_seed_lgd_pincodes_integration.py`
- `app/modules/scheduler/tests/test_persistent_scheduler.py` (37)
- `tests/admin/test_admin_migrations.py` (2)
- `tests/admin/test_admin_postgres_integration.py` (9)

Administration-specific PostgreSQL verification:

- Alembic upgrade → downgrade to `b2c3d4e5f6a7` → re-upgrade; existing farmer
  rows preserved.
- RLS enabled on all eight admin tables; deny-all policies for `anon` and
  `authenticated`; no table privileges for those roles; owner access retained.
- Unique constraints on admin email, role name and permission code; composite
  association primary keys; role deletion cascades assignments.
- Concurrent duplicate administrator creation: exactly one succeeds.
- Concurrent conflicting email updates: exactly one succeeds, no duplicates.
- Session revocation and immediate disabled-administrator lockout.
- Suspended farmer: JWT rejected, correct-password login rejected, password
  recovery and email verification blocked, reset authorization rejected.
- Enable preserves verification state and keeps `auth_revoked_at`.
- Account deletion removes owned records, preserves another user's records,
  shared PIN data and audit history.
- Injected deletion failure rolls back and clears `deletion_pending_at`.
- Deletion waits for an in-flight claim lock (advisory lock coordination).
- Concurrent login attempts: with a limit of 3, exactly 3 fail normally and
  exactly 3 are rate-limited across 6 threads.

---

## 4. Admin SQLite suite (104 passed, 12 skipped)

Modules: `test_admin_auth`, `test_admin_permissions`, `test_admin_users`,
`test_admin_dashboard`, `test_admin_security_audit`, `test_create_super_admin`,
`test_deletion_coordination` (plus the two PostgreSQL modules, skipped).

Coverage includes every registered admin route requiring a permission, every
mutation requiring CSRF, cache/hardening headers, cookie flags, production
cookie validation, open redirects, session fixation/expiry/idle/revocation,
rate limiting, reflected/stored XSS, SQL injection payloads, mass assignment,
CSV injection, suspension enforcement, same-second revocation precision,
legacy JWT compatibility, deletion rollback and portal-disabled registration.

---

## 5. Full backend regression

```powershell
cd backend
pytest -q -m "not external"
```

**1999 passed, 90 skipped, 1 deselected, 0 failed, 0 errors** (204 s).

---

## 6. Flutter regression and analyzer

Flutter code was not modified except for an injectable clock seam in
`SetNewPasswordScreen` (default `DateTime.now`, no behavior change).

- `flutter test`: **594 passed** (previously one timing-sensitive countdown
  test flaked under load; the test now uses a deterministic fake clock).
- `flutter analyze`: **0 errors, 0 warnings**, 10 `info` lints
  (`non_constant_identifier_names` on existing `*_impl` variables) - the
  known baseline.

---

## 7. Not run / limitations

- External AI provider test (live paid endpoint, previously HTTP 402).
- Identity PostgreSQL suite requiring the persistent 55433 cluster
  credentials (secure setup commands above).
- MFA does not exist and is a documented production blocker.
