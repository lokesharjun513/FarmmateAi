# P5 - Consolidated Owner Approval / Configuration Request

**Date:** 2026-12-22
**Purpose:** the single list of what the owner must supply, decide or approve before
P5 can be completed. Nothing here has been deployed, migrated or rotated.

> **Never paste secrets into chat or commit them.** Supply credentials through the
> target platform (Render dashboard, Firebase console, a password manager or a local
> untracked file). No secret value is requested in plain text here.

---

## 1. Blocking items (must be resolved before a production release)

| ID | Ask | Type | Blocks | Where it goes |
|---|---|---|---|---|
| CFG-01 | `DATABASE_URL` for production **with `sslmode=require`** (Supabase external pooler URL) | SUPPLY | Backend startup (currently fails production validation) | Render env |
| CFG-02 | Supabase connection limit / plan, so `DB_POOL_SIZE`/`DB_MAX_OVERFLOW` can be sized; decide the values | SUPPLY + DECIDE | Stability under load | Render env |
| CFG-03 | Production `JWT_SECRET_KEY` (>= 32 random chars, unique - do not reuse the local one) | SUPPLY | Backend startup | Render env |
| CFG-04 | `AI_API_URL` (https), `AI_API_KEY`, `AI_MODEL` | SUPPLY | AI features | Render env |
| CFG-05 | Email decision: **Brevo** (`BREVO_API_KEY`, verified `EMAIL_FROM`) **or** SMTP (`SMTP_*` + `EMAIL_PROVIDER=smtp`) | DECIDE + SUPPLY | Backend startup; OTP delivery | Render env |
| CFG-06 | `WEATHERAPI_API_KEY` for production | SUPPLY | Weather feature | Render env |
| CFG-07 | Firebase Admin service-account JSON path + `google-services.json` for the final application ID + FCM enabled | SUPPLY | Real push delivery (P5.4.7) | Backend host + `mobile/android/app/` |
| CFG-08 | Google Maps API key (restricted to the app) | SUPPLY | Map/location screens | Manifest/Gradle |
| CFG-09 | Release keystore + passwords, final application ID, and next version number | SUPPLY + DECIDE | Play/store release (currently debug-signed) | Owner machine + `key.properties` |
| CFG-10 | `SCHEDULER_ENABLED=true` decision and an always-on Render instance (no spin-down) | DECIDE + APPROVE | Reminders/outbox in production | Render env + plan |
| CFG-11 | `ALLOWED_ORIGINS` and `TRUSTED_HOSTS` values | SUPPLY | Web/admin CORS, host validation | Render env |
| CFG-12 | Admin portal: enable in production? Provide `ADMIN_SESSION_SECRET` (>= 32, different from JWT) and approve Super Admin creation | DECIDE + SUPPLY | Admin availability | Render env + CLI |

## 2. Deployment and database approvals

| ID | Ask | Type | Notes |
|---|---|---|---|
| DEP-01 | Approve the Render deployment window and the exact commit | APPROVE | Nothing is deployed today |
| DB-01 | Confirm Supabase backup/PITR status and take a fresh verified backup before any change | APPROVE | Dashboard-only fact |
| DB-02 | Acknowledge the pre-migration backup at `f4a8b2c6d9e1` (SHA-256 verified locally) and record the operator/time of the apply that reached `a1b2c3d4e5f6` | SUPPLY INFO | P5.7 section 7 |
| DB-03 | Approve a production-size restore drill (copies real data into a disposable environment) | APPROVE | Not done |
| DB-04 | Approve any migration (only if `alembic current` is below head) with `MIGRATION_ALLOW_NONLOCAL=1` + `MIGRATION_CONFIRM_TARGET` | APPROVE | Two-person rule recommended |
| DB-05 | Point the day-to-day `backend/.env` at a local database (it currently targets Supabase) | APPROVE + ACTION | Tracker item 7 |
| DB-06 | Stop the unused test PostgreSQL cluster on port 55433 if no longer needed | APPROVE + ACTION | Tracker item 3 |

## 3. Live-test approvals (real external effects)

| ID | Ask | Type | Effect |
|---|---|---|---|
| LIVE-01 | Send real password-reset/verification emails to owner-controlled inboxes | APPROVE | Real email |
| LIVE-02 | Make a small number of paid AI calls (ask AI, crop plan) | APPROVE | Cost |
| LIVE-03 | Call the live weather provider | APPROVE | External call |
| LIVE-04 | Register a real FCM token and send labelled test pushes to the RMX3031 | APPROVE | Real push |
| LIVE-05 | Rebuild/install a release APK on the RMX3031 and run device acceptance | APPROVE | Device only |
| LIVE-06 | Create test accounts/data on production and clean them up afterwards | APPROVE | Production writes |
| LIVE-07 | Run DAST / penetration testing (external or scoped) | APPROVE | Security testing |

## 4. Policy decisions

| ID | Decision | Options |
|---|---|---|
| POL-01 | Mandatory admin MFA enrollment | `ADMIN_MFA_REQUIRED=true/false` |
| POL-02 | JWT access-token lifetime | `ACCESS_TOKEN_EXPIRE_MINUTES` (choose deliberately; long lifetimes increase stolen-token exposure) |
| POL-03 | Application ID / Play listing identity | e.g. `in.farmmate.app` vs `com.example.mobile` |
| POL-04 | Minify/shrink for release | on/off |
| POL-05 | Release version and tag | `v1.0.2+2` / `v1.1.0+2` / other |
| POL-06 | Keep the manual scheduler endpoints disabled in production | recommended `true` (disabled) |

## 5. Already satisfied locally (no action unless the owner disagrees)

- `JWT_SECRET_KEY` is >= 32 chars and not a placeholder **locally** (production still needs its own).
- `ADMIN_SESSION_SECRET` is set locally and `ADMIN_ENABLED=true` locally.
- Local notifications, deep links, offline cache/queue/conflict tests and the backend suite are green per the tracker.
- `.env`, `.env.test`, `google-services.json`, `key.properties`, `*.jks`/`*.keystore` are git-ignored.

## 6. What happens when each item is supplied

| Once | Then |
|---|---|
| CFG-01..06 | Production `Settings()` validation can pass; deploy can be attempted |
| CFG-07 | FCM token registration and the live push test become possible |
| CFG-09 | A signed APK/AAB can be built and uploaded |
| CFG-10 | Reminders/outbox actually run |
| DB-01/02 | Migration NO-GO can be lifted for a future change |
| LIVE-* | The P5.9 acceptance plan can be executed end to end |

## 7. Open security/quality items carried from earlier phases

1. DAST / penetration test not performed (SEC-09).
2. Admin MFA enforcement is an operational decision (POL-01).
3. Dev-only tooling advisories (`black`, `filelock`, `virtualenv`) - refresh.
4. Gradle dependency locking / CI scanning not configured; there is no CI pipeline at all.
5. 7 pre-existing Flutter info lints.
6. Documentation drift (P5.6 section 7) must be corrected before release.

---

**No secret was printed during this work, and no credential was fabricated,
rotated or committed.**
