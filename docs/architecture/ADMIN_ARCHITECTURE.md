# Administration Portal Architecture

ADM.1 · FarmMate AI · Version 1

---

## 1. Overview

The administration portal is a server-rendered web application served by the
existing FastAPI backend at:

| Environment | URL |
|---|---|
| Local | `http://localhost:8000/admin` |
| Production (Render) | `https://farmate-ai-api.onrender.com/admin` |

It adds no second service, port, database or frontend build pipeline. The same
FastAPI process that serves the farmer API serves the admin HTML pages, admin
static assets and the farmer API.

The portal is **disabled by default** (`ADMIN_ENABLED=false`). When disabled,
`mount_admin()` registers no routes, no static mount and no templates are
rendered.

---

## 2. Technology decision

| Concern | Implementation |
|---|---|
| Web framework | FastAPI (existing) |
| Templates | Jinja2 (`starlette.templating.Jinja2Templates`) |
| Database access | Existing SQLAlchemy engine/session (`app.database.session`) |
| Database | PostgreSQL in production; SQLite for isolated unit tests |
| CSS/JS | Locally served static files (`admin.css`, `admin.js`), no CDN |
| Charts | Inline SVG generated from database aggregates |

**SQLAdmin:** SQLAdmin was evaluated and installs cleanly against the current
FastAPI/Starlette/Python versions, but its default authentication and CRUD
views are deliberately **not mounted**. The requirements explicitly forbid
relying on SQLAdmin's default security and forbid exposing unrestricted model
editing or deletion. Every administrative write must pass through the custom
service layer (RBAC check, lifecycle validation, audit record in the same
transaction). Mounting SQLAdmin next to that would create a second,
less-controlled admin surface. The portal therefore follows SQLAdmin's
server-rendered admin pattern with a fully custom, permission-aware UI.

---

## 3. Package layout

```text
backend/
  app/
    admin/
      __init__.py
      models.py            Admin identity, RBAC, sessions, audit, login attempts
      permissions.py       Permission catalog + idempotent RBAC seeding
      security.py          Token hashing, CSRF derivation, password policy,
                           open-redirect and CSV hardening
      schemas.py           Form/query validation and display helpers
      timeutils.py         UTC storage + reporting-timezone conversions
      repositories.py      Admin repositories + farmer user query repository
      services.py          Authentication and user-administration services
      auth.py              Session dependencies, CSRF dependencies, cookies
      audit.py             Append-only audit helper and action catalog
      dashboard.py         Aggregate dashboard queries
      routes.py            Login, logout, dashboard
      users.py             User list/detail/create/edit/suspend/enable/
                           recovery/verification/revocation/export/delete
      audit_views.py       Read-only audit log page
      setup.py             Mounting, exception handlers, security headers
      exceptions.py        AdminNotFound
      templates/           base, login, dashboard, users/*, audit/*, error
      static/css/admin.css Design system
      static/js/admin.js   Progressive enhancement only
  scripts/
    create_super_admin.py  Interactive Super Admin bootstrap
  alembic/versions/
    d1a2b3c4d5e6_admin_portal_schema.py
    e2b3c4d5f6a7_deletion_coordination_guard.py
  core/
    db_locks.py            Claim/deletion advisory-lock coordination
```

The admin package is isolated from farmer-facing modules. It imports farmer
models and identity services (for verification/password-recovery reuse) but
the farmer API never imports the admin package.

---

## 4. Administrator identities (Option B)

Administrators are **separate database rows** in `admin_users`. They are not
`users` rows, carry no farmer profile and cannot use the farmer API. The farmer
JWT dependency (`get_current_user`) knows nothing about admin sessions, and the
admin session dependency knows nothing about farmer JWTs.

```
Farmer identity:  users  ── farmers ── farms ── …
Admin identity:   admin_users ── admin_sessions
                        │
                  admin_user_roles ── admin_roles ── admin_role_permissions ── admin_permissions
```

An administrator can hold several roles; a role can hold several permissions.
Version 1 provisions a single system role, **Super Admin**, which receives every
permission in the catalog. The schema supports additional roles and
administrators without changes.

---

## 5. Request lifecycle

```
Browser
  │  GET /admin/users?q=…
  ▼
AdminSecurityHeadersMiddleware        (CSP, no-store, frame deny, …)
  ▼
RequestLoggingMiddleware              (sanitized access log + request id)
  ▼
get_admin_context dependency
  │  cookie → keyed token hash → admin_sessions row
  │  checks: revoked, absolute expiry, idle timeout,
  │          administrator active, password-changed cutoff
  │  loads effective permissions from roles
  ▼
require_permission("users.view")     (server-side authorization)
  ▼
Route handler → repository/service → SQLAlchemy session
  ▼
Jinja2 template (autoescaped)
```

State-changing requests additionally pass `verify_csrf`, which validates a
per-session CSRF token embedded in the rendered form.

---

## 6. Admin lifecycle semantics

The portal distinguishes three independent states that the original `users`
table conflated:

| State | Column | Meaning |
|---|---|---|
| Lifecycle active | `users.is_active` | Existing flag: unverified accounts are created inactive by design. |
| Email verified | `users.is_email_verified` | `true`, `false` or `NULL` (legacy unknown, treated as verified by login for backward compatibility). |
| Administratively suspended | `users.is_suspended` (new) | Explicit admin suspension. Independent of `is_active`. |
| Tokens revoked | `users.auth_revoked_at` (new) | JWTs issued before this UTC instant are rejected. |
| Deletion in progress | `users.deletion_pending_at` (new) | Committed before permanent deletion; background claims exclude the account. |

`password_changed_at` keeps its original meaning (password reset invalidation).
`auth_revoked_at` is used for "revoke sessions" and suspension so the two
causes stay distinguishable.

Dashboard definitions are documented in
[ADMIN_SETUP_GUIDE.md](../development/ADMIN_SETUP_GUIDE.md#dashboard-statistics) and in
`app/admin/dashboard.py`.

### Administrator-provisioned accounts

The create form accepts name, email and mobile only. The administrator never
chooses, sees or retrieves a password:

1. The account is created inactive/unverified with a random, immediately
   discarded password hash.
2. A single-use, expiring password-reset challenge is created in the same
   transaction and its code is emailed through the existing reset template.
3. The user sets a password via the app's existing "Forgot password" flow.
4. Sign-in then reports "verification required"; the user verifies the email
   through the existing verification screen.

The setup code is never rendered, logged or audited. If the setup email cannot
be delivered, the user can still verify the email first and then use "Forgot
password" once the account is active.

---

## 7. Authentication design

- **Session tokens**: `secrets.token_urlsafe(48)` (384 bits).
- **Storage**: only `HMAC-SHA256(ADMIN_SESSION_SECRET, token)` in
  `admin_sessions.token_hash`. A database leak does not expose usable tokens.
- **Cookie**: `farmmate_admin_session`, `HttpOnly`, `SameSite=Strict`,
  `Path=<ADMIN_BASE_PATH>`, `Secure` in production (or explicit override).
- **Rotation**: a fresh token is generated on every successful login.
- **Expiry**: absolute TTL (`ADMIN_SESSION_TTL_MINUTES`, default 480) and idle
  timeout (`ADMIN_SESSION_IDLE_MINUTES`, default 30), both checked per request.
- **Revocation**: logout, suspension/deactivation of the administrator,
  password change and "revoke all sessions" all take effect on the next request.
- **Rate limiting**: failed attempts are counted per hashed email and hashed
  IP inside `ADMIN_LOGIN_WINDOW_SECONDS`; exceeding
  `ADMIN_LOGIN_MAX_ATTEMPTS` returns HTTP 429.
- **Generic errors**: unknown email, wrong password and inactive account all
  return the same message; a dummy bcrypt comparison keeps timing comparable.
- **CSRF**: login uses a double-submit cookie rendered into the form; all
  authenticated POSTs use an HMAC token derived from the session token.
- **Open redirects**: `next` is only accepted when it is a relative path under
  the admin base path.
- **Logout**: POST only.
- **MFA**: not implemented in Version 1. See ADMIN_SECURITY.md.

---

## 8. Audit architecture

`admin_audit_logs` is append-only and has **no foreign keys** to its targets, so
records survive user or administrator deletion. Each row stores the acting
administrator id and email snapshot, action code, target type/id, outcome,
reason, request correlation id and safe field-name metadata.

Mutating services call `record_audit()` inside the same transaction as the
mutation and commit once, so a mutation cannot commit without its audit record
(or vice versa). Login success/failure and denied actions are audited in their
own short transactions.

Identity actions that delegate to services which commit independently
(password recovery, verification resend) write explicit phases instead:
`requested` is committed before the call, then `completed` or `failed` after
it. Delivery metadata is recorded as `queued`/provider status with
`delivery_confirmed: false` - the portal never claims inbox delivery or
same-transaction atomicity it does not have.

No passwords, hashes, OTPs, session tokens or authorization headers are ever
written to audit metadata.

---

## 9. Dependency and data ownership

Farmer account deletion walks the real schema:

```
users
 └─ farmers                      CASCADE
     ├─ farms                    CASCADE
     │   ├─ crop_seasons         CASCADE
     │   │   ├─ crop_stages      CASCADE
     │   │   └─ activities       CASCADE
     │   ├─ scheduled_jobs       CASCADE
     │   │   └─ scheduled_job_executions CASCADE
     │   └─ notification_outbox  CASCADE / SET NULL
     ├─ notifications            CASCADE
     │   └─ notification_outbox  CASCADE
     ├─ device_tokens            CASCADE
     └─ ask_fm_sessions          CASCADE
         └─ ask_fm_messages      CASCADE
 ├─ email_verification_challenges CASCADE
 └─ password_reset_challenges     (string user_id, NO FK → explicit delete)
```

Shared LGD/PIN reference data and administrator audit history are never deleted.

### Deletion coordination protocol

1. The administrator re-authenticates, types the account email and supplies a
   reason; blockers (RUNNING scheduler execution, active notification lease)
   are reported.
2. `users.deletion_pending_at` is committed. Scheduler generation and claim
   queries, and outbox claim queries, exclude the account from that instant.
3. The deletion takes the **exclusive** transaction-scoped PostgreSQL advisory
   lock (`app/core/db_locks.py`). Claim workers hold its **shared** form while
   claiming, so deletion waits for in-flight claims and no new claim starts
   until it finishes.
4. Blockers are re-checked under the lock, then owned rows and the user are
   deleted and the audit row is written in one transaction.
5. On any failure the transaction rolls back and the marker is cleared.

Global maintenance jobs (`farm_id IS NULL`) are never excluded, and other
users' work is unaffected apart from a brief wait on the coordination lock.
Device tokens are removed on suspension and queued outbox records are
cancelled. A worker that already finished its external send before deletion
cannot have its side effect undone; deletion refuses to start while such a
worker is still RUNNING or holds an active delivery lease.

---

## 10. Configuration

See `backend/.env.example`. All admin settings are validated at startup. When
`ADMIN_ENABLED=true` the application refuses to start without a 32+ character
`ADMIN_SESSION_SECRET` that differs from `JWT_SECRET_KEY`. In production it
also refuses a non-Secure cookie override.
