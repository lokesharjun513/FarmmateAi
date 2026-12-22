# AUTH-02 — Database Environment Report

**Date:** 2026-12-09
**Project:** FarmMate AI
**Status:** COMPLETE

---

## 1. Environment Configuration

### 1.1 Environment Files

| File | APP_ENV | DATABASE_URL | Tracked? | Purpose |
|---|---|---|---|---|
| `backend/.env` | `development` | Supabase (shared with Render) | No (gitignored) | Local development — shared application database |
| `backend/.env.test` | `test` | Local PostgreSQL `test_db` | No (gitignored) | Automated pytest — disposable test database |
| `backend/.env.example` | `development` | Placeholder | Yes | Template for new developers |

### 1.2 `.env` Changes

Changed `APP_ENV` from `test` to `development`. This fixes a security risk where `APP_ENV=test` with a production Supabase URL could cause local startup to connect to the production database.

### 1.3 `.env.example` Created

New file with placeholder values only. No real credentials.

---

## 2. Database Architecture

### 2.1 Shared Application Database

All backend modules use the same SQLAlchemy engine and `SessionLocal` created from `settings.DATABASE_URL` (`backend/app/database/session.py`).

**Modules sharing the database:**
- Authentication (`identity`)
- Farmer profiles
- Farms
- Crops
- Weather
- AI recommendations
- Activities
- Notifications
- Scheduler
- OTP / password recovery

No separate authentication database exists. No plans to create one.

### 2.2 Test Database Isolation

- `conftest.py` sets `APP_ENV=testing` and `DATABASE_URL=sqlite:///:memory:`
- Config's `_reject_production_db_in_test` validator rejects remote/non-loopback DBs in test/testing mode
- Config's `_enforce_email_isolation_and_production_validation` forces `EMAIL_PROVIDER=disabled` in test/testing
- Tests never touch the shared application database

---

## 3. Safety Guards (Local Development)

Since local development and Render share the same application database:

| Guard | Implementation | Status |
|---|---|---|
| Scheduler disabled | `SCHEDULER_ENABLED=False` default; `start_scheduler()` no-ops unless production + enabled | ✅ |
| FCM disabled | `send_push_notification()` returns `[]` in development/test | ✅ |
| No automatic migrations at startup | Alembic not called in `main.py` lifespan | ✅ |
| No seed data | No automatic seeding of users/farms | ✅ |
| No destructive operations | Tests use sqlite in-memory only | ✅ |
| Production CORS/auth preserved | Settings unchanged for `production` | ✅ |

---

## 4. Configuration Logic (`config.py`)

| APP_ENV | `.env.test` loaded? | `.env` loaded? | Email provider | Remote DB allowed? | Scheduler |
|---|---|---|---|---|---|
| `development` | No | Yes | As configured | Yes | Disabled unless `SCHEDULER_ENABLED=true` |
| `test` | Yes (first) | Yes | Forced `disabled` | No (fail-closed) | Disabled |
| `testing` | Yes (first) | Yes | Forced `disabled` | No (fail-closed) | Disabled |
| `production` | No | Yes | Brevo/SMTP validated | Yes | Enabled |

---

## 5. Local Backend Startup Command

### Normal local development (real email, shared DB, scheduler disabled):

```powershell
cd D:\Projects\Farmate_AI\backend
.venv\Scripts\python.exe -m uvicorn app.main:app --reload
```

This loads `backend/.env` (`APP_ENV=development`) and connects to the shared application database. Email delivery uses the configured provider (Brevo or SMTP). The scheduler does not run unless `SCHEDULER_ENABLED=true`.

### Automated testing:

```powershell
cd D:\Projects\Farmate_AI\backend
$env:APP_ENV="testing"
.venv\Scripts\python.exe -m pytest -m "not external"
```

Uses sqlite in-memory database, email disabled, no external services.

---

## 6. Required User Configuration

Before first local startup, the user must:

1. Copy `.env.example` to `.env` (if `.env` doesn't exist)
2. Fill in real values in `.env`:
   - `DATABASE_URL` — shared PostgreSQL database URL
   - `JWT_SECRET_KEY` — strong random secret
   - `BREVO_API_KEY` — Brevo API key (for real email delivery)
   - `EMAIL_FROM` — verified sender email
   - `AI_API_KEY` — AI provider API key

3. Never commit `.env` — it is gitignored and contains secrets.

---

## 7. Migration & Deployment

- Alembic head: `a7c3e9f1b2d4`
- Migrations are NOT applied at startup
- `alembic upgrade head` must be run manually against the target database
- Never run migrations against the shared application database without explicit user approval
- Render production uses its own environment variables (not `.env`)

---

## 8. Next Step

Proceed to **AUTH-03** — Registration and Email Verification (schema changes, backend service, OTP flow).
