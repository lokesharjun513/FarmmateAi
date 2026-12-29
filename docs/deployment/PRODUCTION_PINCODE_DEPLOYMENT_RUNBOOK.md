# FarmMate AI — Production Deployment Runbook

> `3c4d5e6f7g8h` below is the historical dataset revision, not the application head. The Phase 7 head was `a1b2c3d4e5f6`. Recheck the approved revision and follow the guarded [Phase 8 database gate](../reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md) before any operation. Never downgrade a newer database to match the historical example.

## PIN Code Location Table Deployment

This runbook covers the production steps for deploying the `pincode_locations`
lookup table and LGD dataset on the Supabase-hosted PostgreSQL instance.

> **Prerequisites:** Supabase CLI or `psql` with the Supabase connection string.
> The production database must be reachable and `APP_ENV=production` must be set
> for all backend operations.

---

## 1. Pre-flight Safety Checklist

| # | Check | Command / Action |
|---|-------|------------------|
| 1 | Verify you are targeting production DB | Confirm connection string does NOT contain `localhost`, `test`, or `127.0.0.1` |
| 2 | Confirm current Alembic head | `alembic current` — must show `3c4d5e6f7g8h` after migrations |
| 3 | Confirm no uncommitted local changes | `git status` on main branch, up to date with remote |
| 4 | Backup exists | Supabase dashboard → Database → Backups; or `pg_dump` |
| 5 | Supabase project is not paused | Check Supabase dashboard status |

---

## 2. Database Backup

```powershell
# Option A — Supabase Dashboard
# Project Settings → Database → Backups → Create manual backup

# Option B — pg_dump (full DB)
$env:PGPASSWORD = "<SUPABASE_DB_PASSWORD>"
pg_dump -h <SUPABASE_HOST> -p 5432 -U postgres -d postgres `
    --format=custom `
    -f "farmmate_backup_$(Get-Date -Format 'yyyyMMdd_HHmmss').dump"
```

---

## 3. Run Alembic Migrations

Migrations are **controlled, one-time operations** — they are NOT wired into
the FastAPI lifespan or any startup hook. Run them manually before deploying
a new backend release.

```powershell
# From the backend/ directory:
cd "D:\Projects\Farmate_AI\backend"
$env:APP_ENV = "production"
$env:DATABASE_URL = "postgresql+psycopg://postgres:<redacted>@<HOST>:5432/postgres"

uv run alembic upgrade head
# Expected output: 3c4d5e6f7g8h (head, adds RLS on pincode_locations)
```

If the migration fails with a branch-point conflict:

```powershell
# Diagnose:
uv run alembic history | Select-Object -Last 10
```

Do **not** run `alembic downgrade -1` to "fix" a conflict — reverse
migrations in production are a data-loss risk (see Section 8 for the correct
rollback procedure).

### Migrations applied (in order)

| Revision | Description |
|----------|-------------|
| `52a1b3c4d6e7` | Creates `pincode_locations` table with indexes + initial check constraint |
| `edb03dd6ee2d` | Adds nullable `pin_code` to `farms` |
| `cf7b7e405fbe` | Adds activity priority/duration (unrelated, pre-existing) |
| `58f4ca2fd2a3` | Merge point (unifies pincode branches) |
| `d852620295ec` | **5-column unique key** (state, district, subdistrict, village, pin) + strict PIN check `^[1-9][0-9]{5}$` on both tables |
| `2b3e6e9199f2` | Adds `lgd_import_lock` advisory-lock table for the seed script |
| `3c4d5e6f7g8h` | Enables RLS + read-only policies on `pincode_locations` (PostgreSQL only; no-op on SQLite) |

> **Why 5 columns?** The LGD source maps 188 villages to two different PIN
> codes. The original 4-column unique key collapsed them to one row. The
> 5-column key preserves every alternative PIN mapping.

---

## 4. RLS on `pincode_locations`

RLS is now applied by migration `3c4d5e6f7g8h` — no manual SQL is required
after `alembic upgrade head`. The migration runs only on PostgreSQL and is a
no-op on SQLite.

For verification (Supabase SQL Editor):

```sql
-- Confirm RLS is enabled
SELECT relrowsecurity FROM pg_class WHERE relname = 'pincode_locations';
-- Expected: true

-- Confirm policies exist
SELECT policyname, cmd, roles FROM pg_policies WHERE tablename = 'pincode_locations';
-- Expected:
--   "Allow public read access on pincode_locations" | SELECT | {anon,authenticated}
--   "Deny all writes on pincode_locations from public" | ALL | {anon,authenticated}
```

**Security model:**

- **FastAPI** connects as the `postgres` role via
  `postgresql+psycopg://` and **bypasses RLS** — the application layer
  controls access through its own auth/validation.
- **PostgREST** (`anon`, `authenticated`) can READ the table but every write
  is blocked by the deny-all policy. Farmers cannot mutate PIN data through
  the Supabase client or REST API.
- The standalone script `scripts/pincode_locations_rls.sql` documents the same
  policies for environments where migrations are not used.

---

## 5. Verify Table and Indexes Exist

```sql
SELECT
  table_name,
  pg_size_pretty(pg_total_relation_size(quote_ident(table_name)::regclass)) AS total_size,
  pg_size_pretty(pg_relation_size(quote_ident(table_name)::regclass)) AS table_size,
  pg_size_pretty(pg_indexes_size(quote_ident(table_name)::regclass)) AS index_size
FROM information_schema.tables
WHERE table_schema = 'public' AND table_name = 'pincode_locations';
```

Expected: table ~69 MB, indexes ~79 MB, total ~148 MB (for ~582,000 rows).
If the table is empty (0 rows), proceed to step 6.

```sql
SELECT COUNT(*) FROM pincode_locations;
-- Expected: 0 before seeding, 582,321 after seeding
```

---

## 6. Seed LGD Data

The seed script uses a **staging-table atomic import**: validate the CSV,
bulk-load into a staging table, then swap into the live table in a single
transaction. There is **no TRUNCATE** of the live table.

```powershell
# IMPORTANT:
#   - APP_ENV must NOT be "test" (the script refuses to run)
#   - --production is REQUIRED for an actual import; without it the script
#     runs in dry-run mode
#   - DATABASE_URL must be set explicitly (localhost is rejected)

cd "D:\Projects\Farmate_AI\backend"

# Verify no test environment leakage:
Write-Host "APP_ENV=$env:APP_ENV"          # Must be: unset or "production"
Write-Host "DATABASE_URL host=$(($env:DATABASE_URL -split '@')[1])"

# CSV-only import (no DATA_GOV_API_KEY needed when the CSV is local):
uv run python scripts/seed_lgd_pincodes.py --production

# Expected output:
#   [validate] CSV OK: 582321 rows, 0 invalid, 0 duplicate 5-keys
#   [lock] acquired (pid=..., host=...)
#   [storage] headroom OK (estimated 195 MB, available ...)
#   [staging] created pincode_locations_staging
#   [staging] loaded 582321 rows in batches of 5000
#   [swap] swapped staging -> live (single transaction)
#   [lock] released
#   Total imported: 582321  |  Unique states: 35
```

If the CSV is not present locally, download it first (requires an API key):

```powershell
$env:DATA_GOV_API_KEY = "<YOUR_DATA_GOV_IN_API_KEY>"
uv run python scripts/download_lgd_dataset.py --all
```

### Safety properties of `seed_lgd_pincodes.py`

| Property | Detail |
|----------|--------|
| **DB selection** | `APP_ENV=test`/`testing` is rejected. `localhost` / `127.0.0.1` hosts are rejected. `--production` flag required. Interactive confirmation before swap |
| **Locking** | Advisory lock via `lgd_import_lock` table (pid + hostname + timestamp). Stale locks require `--force` |
| **Storage check** | Fails early if disk headroom is below the estimated import size |
| **Atomicity** | All rows load into `pincode_locations_staging`; the live table is replaced in a **single transaction** (DELETE + INSERT). A failure mid-import leaves the live table untouched |
| **Validation** | CSV rows are validated first (strict `^[1-9][0-9]{5}$`, required columns, integer codes). Invalid rows abort the import — the live table is never partially modified |
| **Idempotency** | Re-running swaps the full dataset; duplicates within the CSV are removed by the 5-key dedup (first-wins) |
| **Dedup** | 5-column key `(state_code, district_code, subdistrict_code, village_code, pin_code)` — same village with two PIN codes keeps BOTH rows |

### Dry-run mode

```powershell
uv run python scripts/seed_lgd_pincodes.py --dry-run
# Validates CSV + reports row counts WITHOUT touching the database.
```

### Verify seeding success

```sql
SELECT
  COUNT(*)                                     AS total_rows,
  COUNT(DISTINCT state)                        AS distinct_states,
  COUNT(DISTINCT district)                     AS distinct_districts,
  COUNT(DISTINCT pin_code)                     AS distinct_pincodes,
  MIN(imported_at)                             AS first_import,
  MAX(imported_at)                             AS last_import
FROM pincode_locations;
```

Expected:

| Column | Value |
|--------|-------|
| total_rows | 582,321 |
| distinct_states | 35 |
| distinct_districts | ~650 |
| distinct_pincodes | ~17,100+ |
| first_import / last_import | Within 1–2 minutes of run |

### Alternative-PIN verification (5-key constraint)

```sql
-- Fatehpur (Punjab) — must return BOTH 144102 and 144020
SELECT village, pin_code FROM pincode_locations
WHERE state_code = 3 AND district_code = 34
  AND subdistrict_code = 212 AND village_code = 30382;
-- Expected: 2 rows (144102, 144020)

-- Vasili (Andhra Pradesh) must still resolve
SELECT village, pin_code FROM pincode_locations WHERE pin_code = '524308';
-- Expected: Vasili / 524308
```

---

## 7. Smoke Test the Live API

```powershell
# Assuming Render is running the backend with APP_ENV=production
$BASE = "https://farmmate-backend.onrender.com/api/v1"

# Test single-village lookup
Invoke-RestMethod -Uri "$BASE/locations/pincode/524308" -Method GET

# Expected:
# {
#   "state": "Andhra Pradesh",
#   "district": "Nellore",
#   "mandal": "Atmakur",
#   "village": "Vasili",
#   "pin_code": "524308"
# }

# Test multi-village (16 villages, 4 mandals)
Invoke-RestMethod -Uri "$BASE/locations/pincode/524308/villages" -Method GET

# Test invalid PIN (must return 400)
Invoke-RestMethod -Uri "$BASE/locations/pincode/000000" -Method GET
# Expected: HTTP 400

# Test out-of-coverage PIN (Uttarakhand, not in dataset)
Invoke-RestMethod -Uri "$BASE/locations/pincode/244713" -Method GET
# Expected: HTTP 502 — Nominatim fallback (no LGD data)
```

---

## 8. Rollback Procedure

### Option A: Restore from Supabase backup (full restore — data loss)

1. Supabase Dashboard → Database → Backups
2. Select the backup created in Step 2
3. Click **Restore**
4. Confirm — this restores the ENTIRE database snapshot, including all
   changes made after the backup (farms, users, OTPs, etc.). **Any data
   written since the backup is lost.**

### Option B: Roll back the PIN migrations (app-level)

The PIN migrations are designed to be **backward-compatible additions**
(new table, new constraints, new lock table). Rollback should be done by
stopping at the old head — never by `alembic downgrade -1` on a live DB.

If the migrations were applied but you want the previous schema:

```powershell
cd "D:\Projects\Farmate_AI\backend"
$env:APP_ENV = "production"
$env:DATABASE_URL = "postgresql+psycopg://postgres:<redacted>@<HOST>:5432/postgres"

# Go back to the production head BEFORE the PIN migrations
uv run alembic downgrade 16ae5843f3ad
# Output: 16ae5843f3ad
```

> **WARNING:** The 5-key constraint migration (`d852620295ec`) drops the old
> 4-key unique constraint. Downgrading re-creates it — which will **fail** if
> the table contains the 188 alternative-PIN rows (they violate the 4-key
> uniqueness). If you must downgrade, first drop those rows or truncate the
> table (the dataset is re-importable from CSV).

### Option C: Keep table, empty it

```sql
-- Empty the table without dropping the constraint structure
TRUNCATE TABLE pincode_locations;
```

Then re-seed with the staging importer:

```powershell
uv run python scripts/seed_lgd_pincodes.py --production
```

---

## 9. Render Deployment Configuration Review

### Current `render.yaml` settings (verified)

| Setting | Value | Safety |
|---------|-------|--------|
| `APP_ENV` | `production` | ✅ |
| `DATABASE_URL` | `sync: false` (secret, prompted at deploy) | ✅ |
| `JWT_SECRET_KEY` | `sync: false` | ✅ |
| `AI_API_KEY` | `sync: false` | ✅ |
| `SMTP_*` | `sync: false` | ✅ |
| `WEATHERAPI_API_KEY` | `sync: false` | ✅ |
| `FIREBASE_SERVICE_ACCOUNT_KEY_PATH` | `sync: false` | ✅ |
| `startCommand` | `uv run uvicorn app.main:app --host 0.0.0.0 --port $PORT` | ✅ |
| `healthCheckPath` | `/` | ✅ |

### Migrations run MANUALLY — NOT on startup

The FastAPI app does **not** run Alembic on startup. This is deliberate:

- Migrations are one-time, controlled operations. Auto-running them on boot
  makes a bad migration take down every render instance, and makes the order
  of seed vs migrate non-deterministic.
- Render **auto-deploys on push** to the connected branch. Therefore the
  correct order is:

1. Run `uv run alembic upgrade head` against production **first** (Section 3)
2. Run the seed script (Section 6)
3. Smoke-test (Section 7)
4. Then push the backend code to the Render branch.

This way, when Render auto-deploys the new code, the database is already
migrated and seeded.

### Pre-Deployment Render Steps

1. **Manual DB backup** (Step 2) before the first migration
2. Run migrations + seed against production (Sections 3, 6)
3. Smoke-test the live API (Section 7)
4. Push the code; Render auto-builds and deploys
5. Monitor Render logs for clean startup — no Alembic output expected (by design)

---

## 10. Missing States / Data Gaps (verified)

The LGD state master list has 38 codes. The imported dataset contains
**35** of them (582,321 rows). Three regions return **0 records** from the
LGD API itself — confirmed by direct API probing and by CSV inspection
(2026-12-05):

| Code | Area | Why missing |
|------|------|-------------|
| `4` | **Uttarakhand** | LGD dataset (Jan 2024 resource) contains no villages for Uttarakhand; its villages are listed under Uttar Pradesh (code 9) in this resource |
| `25` | **Dadra & Nagar Haveli** | The two UTs merged in Jan 2020; LGD assigns no villages under this code |
| `26` | **Daman & Diu** | Same merge — no villages under this code |
| `38` | **Ladakh** | ✅ Present (101 records) — split from Jammu & Kashmir in 2019, correctly in the dataset |

**Publication vs update date:** the data.gov.in page labels the resource
"Jan 2024"; the API's metadata reflects a later refresh. The zero-record
state codes are identical in the published CSV download and the live API, so
the omission is a property of the source, not a stale local file.

Villages in these areas fall back to Nominatim for coordinate resolution.
If national coverage of those three regions is required, that is a product
decision (add a supplemental source), not a code fix. See
`LGD_REGION_VERIFICATION.md` for the full verification record.

---

## 11. Dataset Monthly Update Procedure

```powershell
# 1. Re-download the latest dataset from data.gov.in:
$env:DATA_GOV_API_KEY = "<YOUR_DATA_GOV_IN_API_KEY>"
cd "D:\Projects\Farmate_AI\backend"
uv run python scripts/download_lgd_dataset.py --all

# 2. Re-run seeding (staging-table atomic swap — no TRUNCATE):
uv run python scripts/seed_lgd_pincodes.py --production

# 3. Verify row count matches expected range (~580,000–590,000):
#    SELECT COUNT(*) FROM pincode_locations;

# 4. Smoke test: curl /pincode/524308
```

The seed script is safe to re-run at any time — the staging-table swap is
atomic and the live table is never left partially updated. Downstream
farmer/farm data is never affected.

---

## 12. Local Test Import Mode

For local real-device acceptance testing on a disposable PostgreSQL cluster
(port 55433), use `--local` mode instead of `--production`. Local mode
targets `127.0.0.1:55433/farmate_test_db` as role `farmate_app` and
enforces strict connection-parameter validation before any writes.

### 12.1 Prerequisites

- Alembic migrations applied to `farmate_test_db` (head: `b2c3d4e5f6a7`)
- `pincode_locations` and `lgd_import_lock` tables exist
- `farmate_app` role owns the database and tables
- CSV file present at `backend/app/data/lgd_villages_pincodes.csv`

### 12.2 Configure Environment (PowerShell)

```powershell
# Set for this PowerShell session only — do NOT modify backend/.env
$env:APP_ENV = "development"
$env:DATABASE_URL = "postgresql+psycopg://farmate_app:<redacted>@127.0.0.1:55433/farmate_test_db"
```

Replace `<PASSWORD>` with the `farmate_app` role password. Never print or
persist it in project files.

### 12.3 Run the Local Import

```powershell
cd "D:\Projects\Farmate_AI\backend"
uv run python scripts/seed_lgd_pincodes.py --local
```

The script will:
1. Validate `APP_ENV=development`
2. Validate the connection URL (host, port, database, username)
3. Prompt for interactive confirmation (type `yes`)
4. Connect and verify server identity (`current_database()`, `current_user`,
   `inet_server_addr()`, `inet_server_port()`)
5. Verify Alembic revision and required tables
6. Validate and deduplicate the CSV
7. Acquire the import lock
8. Check storage headroom
9. Create and lock down the staging table
10. Bulk-insert rows into staging
11. Atomically swap staging into the live table
12. Recreate indexes and verify row counts
13. Drop the staging table and release the lock

For a dry-run (no database writes):

```powershell
uv run python scripts/seed_lgd_pincodes.py --local --dry-run
```

The script will:
1. Validate `APP_ENV=development`
2. Validate the connection URL (host, port, database, username) — query
   parameters like `hostaddr`, `host`, `port`, `dbname`, `user`,
   `password`, `options` are rejected to prevent connection target
   override
3. Prompt for interactive confirmation (type `yes`) — skipped in
   `--dry-run` mode
4. Connect and verify server identity (`current_database()`, `current_user`,
   `inet_server_addr()`, `inet_server_port()`)
5. Verify Alembic revision and required tables
6. Validate and deduplicate the CSV
7. Check storage headroom — for local mode, also measures actual host
   disk capacity via `shutil.disk_usage()` on the PostgreSQL data
   directory (not just PostgreSQL-level relation sizes)
8. Acquire the import lock
9. Create and lock down the staging table
10. Bulk-insert rows into staging
11. Atomically swap staging into the live table (rolled back in dry-run)
12. Recreate indexes and verify row counts
13. Drop the staging table and release the lock

For a dry-run (no database writes):

```powershell
uv run python scripts/seed_lgd_pincodes.py --local --dry-run
```

### 12.4 Local Mode Safety Properties

| Property | Enforcement |
|----------|-------------|
| Mutual exclusion | `--local` and `--production` cannot be used together |
| Connection parameters | Host must be `127.0.0.1`, port `55433`, database `farmate_test_db`, username `farmate_app` |
| Query parameters | `hostaddr`, `host`, `port`, `dbname`, `database`, `user`, `username`, `password`, `options` are rejected |
| Environment | `APP_ENV=development` required |
| Server identity | Verified after connect via `current_database()`, `current_user`, `inet_server_addr()`, `inet_server_port()` |
| Alembic revision | Must be `b2c3d4e5f6a7` |
| Required tables | `pincode_locations` and `lgd_import_lock` must exist |
| Disk capacity | Actual host free space measured via `shutil.disk_usage()` on the PostgreSQL data directory; insufficient space aborts |
| Credentials | Never printed or logged; redacted in confirmation display |
| Interactive confirmation | Required before any writes (skipped in `--dry-run`) |
| --download | Rejected in local mode |
| Stale lock | Protected (requires `--force` to override) |
| Dry-run | Exits before any database connection; no lock acquisition, staging creation, or batch insertion |
| Non-superuser owner | All pipeline operations use standard DDL/DML that table owner `farmate_app` can perform; no superuser privileges required |


### 12.5 Post-Import SQL Verification

```sql
-- Total row count (expected: ~582,321)
SELECT COUNT(*) AS total_rows FROM pincode_locations;

-- Distinct states (expected: 35)
SELECT COUNT(DISTINCT state) AS distinct_states FROM pincode_locations;

-- Distinct pincodes (expected: ~17,100+)
SELECT COUNT(DISTINCT pin_code) AS distinct_pincodes FROM pincode_locations;

-- Alternative-PIN verification (Fatehpur, Punjab — must return BOTH PINs)
SELECT village, pin_code FROM pincode_locations
WHERE state_code = 3 AND district_code = 34
  AND subdistrict_code = 212 AND village_code = 30382;

-- Vasili (Andhra Pradesh) must still resolve
SELECT village, pin_code FROM pincode_locations WHERE pin_code = '524308';

-- Confirm RLS is enabled on the live table
SELECT relrowsecurity FROM pg_class WHERE relname = 'pincode_locations';

-- Confirm staging table was cleaned up
SELECT to_regclass('public.pincode_locations_staging') IS NOT NULL AS staging_exists;
-- Expected: false (staging dropped after successful import)
```
