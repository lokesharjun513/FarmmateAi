# Administration Portal on Render

Deployment guidance for the existing `farmmate-backend` FastAPI web service.
No new service or port is required. **Do not deploy as part of ADM.1** - these
are the steps for a later, approved deployment.

---

## 1. Existing service

From `backend/render.yaml`:

```yaml
services:
  web:
    type: web
    name: farmmate-backend
    runtime: python
    buildCommand: "pip install uv && uv sync --frozen"
    startCommand: "uv run uvicorn app.main:app --host 0.0.0.0 --port $PORT"
    healthCheckPath: "/"
```

The admin portal is mounted inside this same process at `/admin`. Existing
`/`, `/health` and `/health/ready` endpoints are unchanged.

---

## 2. Environment variables (Render dashboard → Environment)

| Variable | Value | Notes |
|---|---|---|
| `ADMIN_ENABLED` | `true` | Leave `false` until configuration is ready. |
| `ADMIN_BASE_PATH` | `/admin` | |
| `ADMIN_SESSION_SECRET` | generated secret | Required. 32+ chars. **Different from `JWT_SECRET_KEY`.** Mark as secret. |
| `ADMIN_SESSION_TTL_MINUTES` | `480` | Optional. |
| `ADMIN_SESSION_IDLE_MINUTES` | `30` | Optional. |
| `ADMIN_REPORTING_TIMEZONE` | `Asia/Kolkata` | Optional. |
| `ADMIN_LOGIN_MAX_ATTEMPTS` | `5` | Optional. |
| `ADMIN_LOGIN_WINDOW_SECONDS` | `900` | Optional. |
| `ADMIN_COOKIE_SECURE` | unset | Secure cookies are automatic in production. Never set `false`. |
| `ADMIN_TRUST_PROXY_HEADERS` | unset/`false` | Only enable if the proxy is trusted to strip client headers. |

Generate the session secret locally (not on a shared machine):

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

`render.yaml` already declares `ADMIN_ENABLED` (default `false`),
`ADMIN_BASE_PATH`, `ADMIN_SESSION_SECRET` (`sync: false`) and
`ADMIN_REPORTING_TIMEZONE`.

**Startup safety:** if `ADMIN_ENABLED=true` and the secret is missing, too
short, or equal to `JWT_SECRET_KEY`, the service refuses to start.

---

## 3. Migrations

The application never migrates at startup. Apply the new revisions
(`d1a2b3c4d5e6` administration schema, then `e2b3c4d5f6a7` deletion guard;
current head `e2b3c4d5f6a7`) explicitly after approval:

```bash
cd backend
alembic upgrade head
```

Where to run it depends on your Render plan:

- **Plans with Shell access:** open a shell on the service (or use a one-off
  job if available) and run the command with the production environment
  loaded.
- **Plans without shell/one-off jobs:** run from a trusted machine with the
  production `DATABASE_URL` exported in the current shell only, after taking a
  database backup and getting explicit approval.

Before applying, verify the target:

```powershell
python -c "from app.core.config import settings; from urllib.parse import urlparse; u=urlparse(settings.DATABASE_URL); print(u.hostname, (u.path or '').lstrip('/'))"
```

Rollback (destructive to admin data):

```bash
alembic downgrade -1
```

---

## 4. Super Admin bootstrap

There are no default credentials and no startup auto-creation. Run:

```bash
cd backend
python scripts/create_super_admin.py --production
```

The script prints the target database and requires typing `PRODUCTION` plus
the live database name before any write. It reads the password with hidden
input, hashes it, assigns the Super Admin role and commits atomically.

If the Render plan has no shell, run the same script from a trusted machine
with the production `DATABASE_URL` set **for that command only** (never in a
committed file).

---

## 5. Deployment checklist

- [ ] Database backup taken and restore verified.
- [ ] `ADMIN_SESSION_SECRET` set in Render (unique, 48+ chars).
- [ ] Migration applied and `alembic current` shows `e2b3c4d5f6a7`.
- [ ] Super Admin created with the CLI script.
- [ ] `ADMIN_ENABLED=true` set.
- [ ] Deploy/restart the existing web service.
- [ ] `https://farmate-ai-api.onrender.com/health` returns healthy.
- [ ] `https://farmate-ai-api.onrender.com/admin` redirects to `/admin/login`.
- [ ] Sign in works; cookie is `Secure`, `HttpOnly`, `SameSite=Strict`.
- [ ] Farmer API smoke test still passes.
- [ ] Audit log records the first login.

---

## 6. Restart / persistence behaviour

- Admin sessions live in PostgreSQL (`admin_sessions`), so a Render restart
  does not sign administrators out (until expiry/idle timeout).
- No admin feature depends on the local filesystem. Templates and static files
  are packaged inside the Python wheel (`app/admin/templates`,
  `app/admin/static`) and are verified to be included by `uv build`.
- Static assets are served by the FastAPI process (`/admin/static`), so no
  separate CDN or bucket is needed.
