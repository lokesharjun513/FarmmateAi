# Authentication Migration Plan

**Date:** 2026-12-09
**Project:** FarmMate AI
**Current Alembic Head:** `b3d4e5f6a7b8`

---

## 1. Schema Changes

### New Alembic Revision: `b3d4e5f6a7b8`

**Revision ID:** `b3d4e5f6a7b8`
**Parent:** `a7c3e9f1b2d4`
**Description:** Add email verification fields and challenges table

#### Changes:

1. **`users` table — Add columns:**

   | Column | Type | Nullable | Default | Description |
   |---|---|---|---|---|
   | `is_email_verified` | Boolean | Yes | NULL | Email verification status (NULL = legacy account) |
   | `email_verified_at` | DateTime(timezone) | Yes | NULL | Timestamp when email was verified |

2. **`email_verification_challenges` table — New table:**

   | Column | Type | Nullable | Description |
   |---|---|---|---|
   | `id` | String(36) | No | Primary key (UUID) |
   | `user_id` | String(36) | No | FK to users (unique constraint) |
   | `otp_hash` | String(64) | No | HMAC-SHA256 hash of OTP |
   | `created_at` | DateTime(timezone) | No | Creation timestamp |
   | `expires_at` | DateTime(timezone) | No | Expiration (5 min default) |
   | `verification_attempts` | Integer | No | Failed attempt count (default 0) |
   | `max_attempts` | Integer | No | Max attempts (default 5) |
   | `resend_cooldown_until` | DateTime(timezone) | Yes | Resend cooldown expiry |
   | `is_consumed` | Integer | No | Consumed flag (0/1, default 0) |
   | `is_revoked` | Integer | No | Revoked flag (0/1, default 0) |

   **Constraints:**
   - Unique constraint on `user_id` (`uq_email_verification_challenges_user_id`)
   - Check constraint: `verification_attempts >= 0`
   - Index on `user_id`

---

## 2. Migration Safety

### Backward Compatibility

- All changes are **additive** — no columns or tables are removed
- Existing user IDs, foreign keys, and relationships are preserved
- `is_email_verified` defaults to NULL for legacy accounts (unknown status)
- Legacy accounts can still log in (treated as verified for backward compatibility)
- No data migration required for existing users

### Downgrade Support

The migration includes a `downgrade()` function that:
1. Drops the `email_verification_challenges` table and its indexes
2. Removes `email_verified_at` and `is_email_verified` columns from `users`

Downgrade is safe as long as no application code depends on the new columns.

---

## 3. Migration Verification

### Performed on Disposable PostgreSQL Database

| Operation | Result |
|---|---|
| `alembic downgrade base` | PASS — all migrations rolled back |
| ENUM type cleanup | PASS — 8 enum types dropped |
| `alembic upgrade head` | PASS — all 25 migrations applied |
| Current head | `b3d4e5f6a7b8` |
| Scheduler tables | Present (`scheduled_jobs`, `scheduled_job_executions`) |
| Outbox table | Present (`notification_outbox`) |
| Email verification tables | Present (`users` with new columns, `email_verification_challenges`) |

### Never Performed Against

- User's development database
- Production database

---

## 4. Deployment Sequence

1. Deploy backend code with new authentication modules
2. Run `alembic upgrade head` against the target database
3. Verify `alembic current` shows `b3d4e5f6a7b8`
4. Verify application starts and authentication endpoints respond
5. Configure `EMAIL_PROVIDER=brevo` and Brevo credentials in production
6. Manual end-to-end verification of registration + email verification flow

---

## 5. Rollback Strategy

1. Deploy previous backend code version
2. Run `alembic downgrade a7c3e9f1b2d4`
3. Verify application starts with previous authentication behavior
4. Existing user data is preserved (no data migration was performed)

---

## 6. Warnings

- **Never** apply migrations to the shared application database without explicit user approval
- **Never** run pytest against the shared application database
- **Never** truncate or reset application tables
- Existing accounts with `is_email_verified = NULL` can still log in — no automatic lockout
