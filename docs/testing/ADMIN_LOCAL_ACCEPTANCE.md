# Safe Local Acceptance Setup (Windows PowerShell)

This procedure targets **only** the local acceptance database:

| Setting | Required value |
|---|---|
| Host | `127.0.0.1` |
| Port | `55433` |
| Database | `farmate_test_db` |
| Application role | `farmate_app` |

It must never be run against port `5432`, `farmate_test_db` on another host, or
production Supabase. These commands are documentation: ADM.1 verification did
not execute them against the persistent database.

> Passwords are read with hidden input and are never echoed, logged or placed
> in a file. Do not paste passwords into chat or command history.

---

## 0. Shell safety

```powershell
$ErrorActionPreference = "Stop"
Set-Location D:\Projects\Farmate_AI\backend
```

## 1. Target the local acceptance database explicitly

Do not rely on `backend/.env` - it may point elsewhere.

```powershell
$env:PGHOST = "127.0.0.1"
$env:PGPORT = "55433"
$env:PGDATABASE = "farmate_test_db"
$env:PGUSER = "farmate_app"

# Hidden password input (never displayed)
$secure = Read-Host -AsSecureString "PostgreSQL password for farmate_app"
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
$plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)

$env:PGPASSWORD = $plain
$env:DATABASE_URL = "postgresql+psycopg://farmate_app:$([uri]::EscapeDataString($plain))@127.0.0.1:55433/farmate_test_db"
Remove-Variable plain, secure, bstr
```

## 2. Preflight verification (required before any migration)

```powershell
$pgBin = "C:\Program Files\PostgreSQL\18\bin"
$psql = Join-Path $pgBin "psql.exe"

# Must print: farmate_test_db | farmate_app | 55433
& $psql -h 127.0.0.1 -p 55433 -U farmate_app -d farmate_test_db `
  -c "SELECT current_database(), current_user, inet_server_port();"

# Current Alembic revision (expected before this task: b2c3d4e5f6a7)
& $psql -h 127.0.0.1 -p 55433 -U farmate_app -d farmate_test_db `
  -c "SELECT version_num FROM alembic_version;"

# Or through Alembic itself
alembic current
```

Stop immediately if any value differs. In particular `inet_server_port()` must
be `55433`, not `5432`.

## 3. Backup and verify before migrating

```powershell
$pgBin = "C:\Program Files\PostgreSQL\18\bin"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$backupDir = Join-Path $env:USERPROFILE "farmmate_backups"
New-Item -ItemType Directory -Force $backupDir | Out-Null
$backup = Join-Path $backupDir "farmate_test_db_$stamp.dump"

& (Join-Path $pgBin "pg_dump.exe") `
  -h 127.0.0.1 -p 55433 -U farmate_app -d farmate_test_db `
  --format=custom --file="$backup"

# Verify the archive is readable and non-empty
& (Join-Path $pgBin "pg_restore.exe") --list $backup | Select-Object -First 20
if ($LASTEXITCODE -ne 0) { throw "Backup verification failed - do not migrate." }
```

Optional restore drill (only if `farmate_app` has CREATEDB):

```powershell
$checkDb = "farmate_restore_check_$stamp"
& (Join-Path $pgBin "createdb.exe") -h 127.0.0.1 -p 55433 -U farmate_app $checkDb
& (Join-Path $pgBin "pg_restore.exe") -h 127.0.0.1 -p 55433 -U farmate_app -d $checkDb $backup
& $psql -h 127.0.0.1 -p 55433 -U farmate_app -d $checkDb `
  -c "SELECT count(*) FROM information_schema.tables WHERE table_schema='public';"
& (Join-Path $pgBin "dropdb.exe") -h 127.0.0.1 -p 55433 -U farmate_app $checkDb
```

## 4. Apply the approved administration migrations

```powershell
# Revision d1a2b3c4d5e6: admin schema + suspension columns
# Revision e2b3c4d5f6a7: deletion coordination marker (head)
alembic upgrade head
alembic current
```

Expected head: `e2b3c4d5f6a7`.

Rollback (only with the verified backup; destructive to admin data):

```powershell
alembic downgrade b2c3d4e5f6a7
```

## 5. Configure the portal for this shell only

```powershell
$env:ADMIN_ENABLED = "true"
$env:ADMIN_BASE_PATH = "/admin"
$env:ADMIN_REPORTING_TIMEZONE = "Asia/Kolkata"

# Generate without printing the secret
$env:ADMIN_SESSION_SECRET = (
  & .\.venv\Scripts\python.exe -c "import secrets; print(secrets.token_urlsafe(48))"
)
```

`ADMIN_SESSION_SECRET` must be 32+ characters and different from
`JWT_SECRET_KEY`. Do not write it into a tracked file.

## 6. Create the Super Admin (interactive, hidden password)

```powershell
& .\.venv\Scripts\python.exe .\scripts\create_super_admin.py
```

- Confirm the displayed target is `127.0.0.1:55433/farmate_test_db`.
- Type `yes`.
- Enter name, email, then the password twice (hidden).
- No password or hash is printed.

Production would use `--production` and an extra typed confirmation; never run
that from this procedure.

## 7. Start the backend and open the portal

If a backend is already running, do **not** restart it - open its `/admin` URL
after setting the environment and applying migrations.

```powershell
& .\.venv\Scripts\python.exe -m uvicorn app.main:app --reload --port 8000
```

In a second shell:

```powershell
Start-Process "http://localhost:8000/admin"
```

Sign in at `http://localhost:8000/admin/login` with the Super Admin created in
step 6.

## 8. Clean up the shell environment

```powershell
Remove-Item Env:PGPASSWORD, Env:DATABASE_URL, Env:ADMIN_SESSION_SECRET, `
  Env:ADMIN_ENABLED, Env:ADMIN_BASE_PATH, Env:ADMIN_REPORTING_TIMEZONE `
  -ErrorAction SilentlyContinue
```

## 9. Acceptance checklist

- [ ] Preflight printed `farmate_test_db | farmate_app | 55433`.
- [ ] Backup archive listed successfully.
- [ ] `alembic current` shows `e2b3c4d5f6a7` after upgrade.
- [ ] Super Admin created (no default credentials exist).
- [ ] `/admin` redirects to `/admin/login` when signed out.
- [ ] Farmer credentials are rejected at the admin login.
- [ ] Dashboard counts match direct SQL.
- [ ] Users search/filter/sort/pagination/export work.
- [ ] Suspend blocks an existing farmer JWT and the correct password.
- [ ] Enable preserves verification state and requires a fresh login.
- [ ] Delete requires typed email + administrator password + reason.
- [ ] Audit log shows every action and is read-only.
- [ ] Desktop and mobile layouts are usable.
- [ ] Environment variables removed from the shell afterwards.
