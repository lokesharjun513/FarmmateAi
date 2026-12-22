# Administration Portal Setup Guide

Local and production setup for the FarmMate AI administration portal.

---

## 1. URLs

| Environment | Portal |
|---|---|
| Local | `http://localhost:8000/admin` |
| Local sign-in | `http://localhost:8000/admin/login` |
| Production | `https://farmate-ai-api.onrender.com/admin` |

The portal is served by the existing FastAPI service - do not start a second
server.

---

## 2. Environment configuration (Windows PowerShell)

Add these values to `backend/.env` (never commit real values):

```powershell
cd D:\Projects\Farmate_AI\backend

# Generate a dedicated secret (do NOT reuse JWT_SECRET_KEY)
$adminSecret = python -c "import secrets; print(secrets.token_urlsafe(48))"

# Append to .env (edit manually; commands below are a template)
# ADMIN_ENABLED=true
# ADMIN_BASE_PATH=/admin
# ADMIN_SESSION_SECRET=$adminSecret
# ADMIN_SESSION_TTL_MINUTES=480
# ADMIN_SESSION_IDLE_MINUTES=30
# ADMIN_REPORTING_TIMEZONE=Asia/Kolkata
# ADMIN_LOGIN_MAX_ATTEMPTS=5
# ADMIN_LOGIN_WINDOW_SECONDS=900
```

Optional:

| Variable | Default | Purpose |
|---|---|---|
| `ADMIN_COOKIE_SECURE` | automatic | Unset → `true` in production, `false` locally. Never `false` in production. |
| `ADMIN_TRUST_PROXY_HEADERS` | `false` | Only enable when a trusted proxy strips client-supplied `X-Forwarded-For`. |

Startup fails safely if the portal is enabled without a valid secret.

---

## 3. Install dependencies

```powershell
cd D:\Projects\Farmate_AI\backend
uv sync
```

`jinja2` was added to the project dependencies for server-rendered templates.

---

## 4. Apply database migrations

The admin schema adds the `admin_*` tables and five columns to `users`
(`is_suspended`, `suspended_at`, `suspension_reason`, `auth_revoked_at`,
`deletion_pending_at`). It is two revisions:

- `d1a2b3c4d5e6` - administration portal schema
- `e2b3c4d5f6a7` - deletion coordination guard (current head)

**Before running against any environment, verify the target:**

```powershell
cd D:\Projects\Farmate_AI\backend
# Show the configured target host/database (never prints the password)
python -c "from app.core.config import settings; from urllib.parse import urlparse; u=urlparse(settings.DATABASE_URL); print(u.hostname, (u.path or '').lstrip('/'))"
```

Then:

```powershell
# Disposable / local development database
alembic upgrade head

# Check current revision
alembic current

# Downgrade ONE revision (destructive: drops admin accounts,
# sessions and audit history; farmer data is preserved)
alembic downgrade -1
```

Do **not** run migrations against a production database without a backup and
explicit approval. The application never migrates automatically at startup.

---

## 5. Create the first Super Admin

```powershell
cd D:\Projects\Farmate_AI\backend
python scripts/create_super_admin.py
```

The script:

1. Prints the target host/database and asks for confirmation.
2. Verifies the live connection (`current_database`, `current_user`).
3. Prompts for full name and email (hidden password input, confirmed).
4. Enforces a 12+ character policy (upper, lower, digit, symbol).
5. Assigns the **Super Admin** role and commits atomically.
6. Never prints the password or hash and never accepts a password on the
   command line.

On Render (see ADMIN_RENDER_DEPLOYMENT.md):

```bash
python scripts/create_super_admin.py --production
```

There are no default credentials, and no administrator is created at startup.

---

## 6. Run and sign in

```powershell
cd D:\Projects\Farmate_AI\backend
uv run uvicorn app.main:app --reload
```

Open `http://localhost:8000/admin` and sign in with the account created above.
Farmer credentials are rejected: the portal uses its own administrator
accounts.

---

## 7. Administrator roles and permissions

The permission catalog (`app/admin/permissions.py`):

| Permission | Grants |
|---|---|
| `dashboard.view` | Dashboard statistics |
| `users.view` | User list and details |
| `users.create` | Create users |
| `users.update` | Edit name/email/mobile |
| `users.disable` | Suspend accounts |
| `users.enable` | Lift suspension |
| `users.delete` | Permanently delete accounts |
| `users.export` | CSV export |
| `users.reset_password` | Initiate password recovery |
| `users.resend_verification` | Resend verification email |
| `users.revoke_sessions` | Invalidate existing farmer JWTs |
| `audit.view` | Read the audit log |
| `admins.manage` | Future administrator management |

Version 1 ships one system role, **Super Admin**, holding all permissions.
Additional roles can be inserted directly with SQL or a future script; the
portal enforces whatever the database says on every request.

---

## 8. Dashboard statistics

All values are real database aggregates and are computed in three queries
(one aggregate, one trend aggregate, one recent list).

| Statistic | Definition |
|---|---|
| Registered users | Count of `users` rows |
| Verified emails | `is_email_verified IS TRUE` |
| Unverified emails | `is_email_verified IS FALSE` |
| Legacy unknown | `is_email_verified IS NULL` (pre-verification accounts; login treats them as verified) |
| Enabled accounts | `is_active IS TRUE AND is_suspended IS FALSE` |
| Administratively disabled | `is_suspended IS TRUE` |
| Inactive (lifecycle) | `is_active IS FALSE AND is_suspended IS FALSE` (typically awaiting email verification) |
| New today / 7 / 30 days | `created_at` inside local-day boundaries of the reporting timezone, converted to UTC |
| Onboarding completed | Farmer profile with `onboarding_completed IS TRUE` |
| Onboarding pending | Farmer profile exists with `onboarding_completed IS FALSE` |
| No farmer profile | No `farmers` row for the user |
| Registration trend | One aggregate query over the last 30 local days |

`last login` for farmer users is **not tracked** in the schema and is therefore
not displayed or fabricated. Administrator `last_login_at` is tracked.

The reporting timezone defaults to `Asia/Kolkata` and is configurable with
`ADMIN_REPORTING_TIMEZONE`.

---

## 9. Operations quick reference

| Task | Where |
|---|---|
| Suspend an account | User details → Suspend account (reason required) |
| Lift a suspension | User details → Lift suspension |
| Force re-login | User details → Revoke sessions |
| Trigger password recovery | User details → Initiate password recovery |
| Resend verification | User details → Resend verification |
| Export filtered users | Users page → Export CSV |
| Delete an account | User details → Delete (typed email + admin password + reason) |
| Review actions | Audit Logs |

---

## 10. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `/admin` returns 404 | `ADMIN_ENABLED` is false, or the setting was not loaded. Restart the server after editing `.env`. |
| Startup error mentioning `ADMIN_SESSION_SECRET` | Generate a 32+ character secret and ensure it differs from `JWT_SECRET_KEY`. |
| "Database error" from `create_super_admin.py` | Migrations not applied (`alembic upgrade head`). |
| Login always fails | Check the email case-insensitively; verify the administrator is active and the password. Rate limiting returns HTTP 429. |
| Everything redirects to login | Session expired (idle timeout), administrator disabled, or password changed. Sign in again. |
| Cookies not sent in production | `ADMIN_COOKIE_SECURE` must not be false behind HTTPS. |
