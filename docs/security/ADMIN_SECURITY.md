# Administration Portal Security

Security model, enforced controls and honest limitations for ADM.1.

---

## 1. Trust boundaries

| Principal | Credential | Can access |
|---|---|---|
| Farmer app user | JWT Bearer (`users` row) | Farmer API only |
| Administrator | Opaque session cookie (`admin_users` row) | Admin HTML portal only |
| Anonymous | none | Login page, farmer public endpoints |

The two credential systems never cross. A farmer JWT sent to `/admin` is
ignored (the portal only reads its own cookie). An admin session cookie is
never accepted by `get_current_user`.

---

## 2. Enforced controls

### Authentication

- Bcrypt password hashing (existing `hash_password`/`verify_password`).
- Generic failure message for unknown email, wrong password and inactive
  account; dummy bcrypt comparison for unknown emails (timing).
- Login rate limiting: `ADMIN_LOGIN_MAX_ATTEMPTS` failures per hashed email or
  hashed IP within `ADMIN_LOGIN_WINDOW_SECONDS` → HTTP 429. Attempts survive
  restarts in `admin_login_attempts` (hashed identifiers only).
- No administrator is created at startup; no default credentials exist.

### Sessions

- 384-bit random tokens; only HMAC-SHA256 hashes stored.
- `HttpOnly`, `SameSite=Strict`, path-scoped to `/admin`, `Secure` in
  production.
- Absolute TTL and idle timeout; new token on every login (no fixation).
- Revocation on logout, administrator deactivation, password change and
  explicit session revocation.
- Administrator `is_active` is checked on every request (immediate revocation).

### Authorization

- Every route declares a permission dependency; templates only hide controls
  that the server would reject anyway.
- Missing permission → HTTP 403 page and a `DENIED` audit record.
- No SQLAdmin CRUD is mounted; no model is directly editable.

### CSRF

- Login: double-submit cookie (HttpOnly cookie + hidden form field).
- Authenticated POSTs: HMAC token derived from the session token; constant-time
  comparison. Logout is POST-only.
- The admin cookie is `SameSite=Strict` as defense in depth.

### Input handling

- ORM-parameterized queries everywhere; sort columns and page sizes are
  allow-listed; pagination is bounded (10/25/50/100, max page clamp).
- Mass assignment is impossible: forms are parsed into explicit Pydantic
  models and only named fields are written.
- Jinja autoescaping; no `|safe` on user data.
- CSV formula injection neutralized (`=`, `+`, `-`, `@`, tab, CR cells are
  prefixed with `'`).
- Open redirects rejected (`next` must stay under the admin base path).
- Reasons reject control characters and are length-bounded.

### Response hardening

Applied to every `/admin` response by `AdminSecurityHeadersMiddleware`:

```
Content-Security-Policy: default-src 'self'; img-src 'self' data:; style-src 'self';
  script-src 'self'; font-src 'self'; connect-src 'self'; object-src 'none';
  base-uri 'none'; form-action 'self'; frame-ancestors 'none'
X-Frame-Options: DENY
X-Content-Type-Options: nosniff
Referrer-Policy: no-referrer
Permissions-Policy: camera=(), microphone=(), geolocation=()
Cache-Control: no-store, no-cache, must-revalidate, max-age=0
Pragma: no-cache
Strict-Transport-Security (production, HTTPS only)
```

### Data minimization

- No password hashes, OTP hashes, session tokens, reset secrets or device
  tokens are rendered or exported.
- Exact GPS coordinates and AI conversation contents are never shown; only
  counts.
- Audit metadata stores field names and flags, not values.
- Login attempts, session IPs and audit actor identifiers are hashed or
  snapshot-only.
- Logs contain no passwords, OTPs or tokens (existing logging sanitization).

### Database

- New admin tables are protected in PostgreSQL with RLS enabled, deny-all
  policies for Supabase `anon`/`authenticated`, and revoked table privileges.
- Admin identities are separate from `users`, so a farmer token can never
  become an admin token.

### Deletion coordination

- `users.deletion_pending_at` is committed before deletion; scheduler
  generation, scheduler claims and outbox claims exclude the account.
- The exclusive transaction-scoped advisory lock in `app/core/db_locks.py`
  serializes deletion against in-flight claims (workers take its shared form).
- RUNNING executions and active notification delivery leases block deletion.
- Deletion and its audit record share one transaction; rollback clears the
  marker.
- Device tokens are removed and queued notifications cancelled on suspension.
- Residual risk: a worker that already performed an external send before the
  deletion began cannot be un-sent. The guard prevents new sends and refuses to
  start while a delivery is still in flight.

### Login rate limiting concurrency

On PostgreSQL, `pg_advisory_xact_lock` keyed by the normalized email makes the
count → verify → record sequence atomic, so concurrent requests cannot exceed
`ADMIN_LOGIN_MAX_ATTEMPTS`. SQLite unit tests exercise the sequential logic;
the concurrent limit is verified on PostgreSQL.

---

## 3. Administrative suspension guarantees

| Vector | Suspended farmer |
|---|---|
| Login (correct password) | Rejected (generic invalid credentials) |
| Existing JWT | Rejected by `get_current_user` |
| Password recovery email | Not sent (`forgot_password` short-circuits) |
| Reset OTP verification | Rejected |
| Reset authorization replay | Rejected (`is_suspended` condition in the atomic UPDATE) |
| Email verification | Rejected; cannot re-activate |
| Push notifications | Device tokens removed, queued outbox rows cancelled |
| Re-enable | Verification state preserved, revoked tokens stay revoked |

`is_suspended` is separate from `is_active`, so unverified inactive accounts
are never counted or treated as administratively disabled.

---

## 4. Verification performed

Automated coverage (`backend/tests/admin/`): unauthenticated access, farmer JWT
rejection, RBAC denial + audit, missing/foreign CSRF, expired/idle/revoked
sessions, disabled administrator, rate limiting, open redirects, SQL injection
payloads, stored and reflected XSS escaping, mass assignment, direct object
access without permission, unauthorized export, CSV injection, deletion
permission and rollback, suspension blocking JWT/login/recovery/verification,
password reset bypass, session fixation rotation, secret-free logs and
portal-disabled configuration.

Manual/schema verification: Alembic upgrade → downgrade → upgrade on a
disposable PostgreSQL cluster, and a full admin lifecycle test on PostgreSQL.

---

## 5. Known limitations (Version 1)

1. **MFA is NOT implemented.** TOTP/WebAuthn is a production hardening
   requirement; do not claim otherwise. The architecture leaves room for a
   second factor on `admin_users` and the login flow.
2. **Email delivery confirmation** is limited by the existing email service:
   responses say "queued"/"accepted by provider", never "delivered to the
   user's inbox". The admin UI never claims more than the provider reported.
3. **Rate limiting by email** allows an attacker to lock a known administrator
   email for the window duration (denial of service). The window is bounded and
   configured; monitoring the audit log is recommended.
4. **No administrator-management UI** in Version 1 (`admins.manage` is seeded
   for the future). Administrators are provisioned with the CLI script.
5. **Single-process in-memory protection is not used**; all limits are
   database-backed, but the audit log is the only long-term record.
6. **No password change UI for administrators.** The service function exists
   and revokes sessions; a future admin-management page can expose it.
7. **Production administrator bootstrap** requires shell/one-off access on the
   Render plan. If the plan does not offer shell access, run the script from a
   trusted machine against the production database after explicit approval.
8. **No MFA, no IP allow-listing, no SSO** - all recommended for a
   public-internet production deployment.

---

## 6. Incident response

1. Disable the affected administrator:
   ```sql
   UPDATE admin_users SET is_active = false WHERE email = '<address>';
   UPDATE admin_sessions SET revoked_at = now()
   WHERE admin_user_id = (SELECT id FROM admin_users WHERE email = '<address>')
     AND revoked_at IS NULL;
   ```
2. Rotate `ADMIN_SESSION_SECRET` (invalidates every session), then redeploy.
3. Review `admin_audit_logs` for the affected administrator and target users.
4. For a suspected farmer-account compromise, suspend the user in the portal
   (revokes JWTs) and ask the owner to reset the password.
5. Rotate `JWT_SECRET_KEY` only if farmer tokens are believed compromised
   (this signs out every farmer).
