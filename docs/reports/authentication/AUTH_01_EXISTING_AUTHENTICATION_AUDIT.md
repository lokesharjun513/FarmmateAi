# AUTH-01 — Existing Authentication Audit Report

**Date:** 2026-12-09
**Project:** FarmMate AI
**Git:** `main` @ `91a01cf`
**Status:** COMPLETE

---

## 1. Executive Summary

The backend already has a substantial authentication infrastructure implemented: user registration, login (email or mobile), JWT issuance, password reset with OTP challenges, Brevo/SMTP/disabled email providers, and Flutter auth screens. However, **mandatory email verification before account activation is NOT implemented** — registration creates an active, login-capable account immediately without verifying email ownership. Several gaps must be closed to meet the approved product requirements.

---

## 2. Existing Architecture

### 2.1 Backend Stack

| Layer | Technology |
|---|---|
| Framework | FastAPI |
| ORM | SQLAlchemy 2.0 |
| Database | PostgreSQL (local + Render/Supabase) |
| Migrations | Alembic |
| Password hashing | bcrypt |
| JWT | python-jose (HS256) |
| Email | Brevo HTTPS API, SMTP fallback, disabled for tests |
| Tests | pytest + sqlite in-memory |

### 2.2 Flutter Stack

| Layer | Technology |
|---|---|
| Framework | Flutter 3.44.8, Dart 3.12.2 |
| State management | Provider |
| HTTP client | Dio |
| Routing | go_router |
| Token storage | `TokenStorage` (secure storage) |

---

## 3. Existing Backend Components

### 3.1 Database Tables Relevant to Auth

| Table | Key Fields | Notes |
|---|---|---|
| `users` | `id` (UUID PK), `full_name`, `mobile` (unique), `email` (unique), `password_hash`, `is_active`, `created_at`, `updated_at` | **Missing:** `is_email_verified`, `email_verified_at` |
| `password_reset_challenges` | `id`, `user_id` (unique), `otp_hash` (HMAC-SHA256), `expires_at`, `verification_attempts`, `max_attempts`, `resend_cooldown_until`, `is_consumed`, `is_revoked` | For password reset only; no registration OTP table exists |

### 3.2 API Endpoints (`/api/v1/auth`)

| Endpoint | Method | Purpose | Status |
|---|---|---|---|
| `/register` | POST | Create user account (active immediately) | ✅ Implemented |
| `/login` | POST | Authenticate with identifier (email or mobile) + password | ✅ Implemented |
| `/forgot-password` | POST | Initiate password reset (email only) | ✅ Implemented (email only) |
| `/verify-reset-otp` | POST | Verify reset OTP, issue reset authorization | ✅ Implemented |
| `/resend-reset-otp` | POST | Resend reset OTP | ✅ Implemented |
| `/reset-password` | POST | Set new password via reset authorization | ✅ Implemented |
| `/me` | GET | Get current authenticated user | ✅ Implemented |

**Missing endpoints:**
- `/verify-email-otp` — verify registration email OTP
- `/resend-email-otp` — resend registration email OTP

### 3.3 Backend Modules

| Module | Files | Purpose |
|---|---|---|
| `identity` | `models.py`, `schemas.py`, `service.py`, `security.py`, `jwt.py`, `repository.py`, `router.py` | User model, registration, login, JWT, auth dependency |
| `password_reset` | `models.py`, `service.py`, `repository.py` | OTP challenge management, email sending |
| `core` | `config.py`, `auth.py`, `email.py`, `database/session.py` | Settings, auth dependency, email service, DB session |

### 3.4 Security Controls Already in Place

- Password hashing with bcrypt (never plaintext)
- OTPs stored as server-keyed HMAC-SHA256 (never plaintext)
- Generic invalid-credentials responses (no account enumeration)
- `is_active` check on every authenticated request via `get_current_user()`
- JWT `type` field distinguishes access tokens from password-reset tokens
- Email delivery forced to `disabled` in test/testing environments
- Fail-closed: remote DB rejected in test/testing mode
- Atomic DB operations for OTP challenge state transitions

---

## 4. Existing Flutter Components

### 4.1 Auth Screens

| Screen | File | Purpose |
|---|---|---|
| Login | `mobile/lib/features/auth/presentation/screens/login_screen.dart` | Identifier (email or mobile) + password |
| Register | `mobile/lib/features/auth/presentation/screens/register_screen.dart` | Full name, mobile, email, password, confirm password |
| Forgot Password | `mobile/lib/features/auth/presentation/screens/forgot_password_screen.dart` | Email input, send OTP |
| Verify OTP | `mobile/lib/features/auth/presentation/screens/verify_otp_screen.dart` | 6-digit OTP input, resend |
| Set New Password | `mobile/lib/features/auth/presentation/screens/set_new_password_screen.dart` | New password + confirm |
| Password Changed | `mobile/lib/features/auth/presentation/screens/password_changed_screen.dart` | Success confirmation |

### 4.2 Auth Provider & Repository

| Component | File | Purpose |
|---|---|---|
| `AuthProvider` | `mobile/lib/features/auth/providers/auth_provider.dart` | Auth state, login, register, forgot password, verify OTP, reset password, resend OTP, token storage |
| `AuthRepository` | `mobile/lib/features/auth/data/auth_repository.dart` | Dio HTTP client wrapper for auth endpoints |
| `TokenStorage` | `mobile/lib/core/storage/token_storage.dart` | JWT secure storage |

### 4.3 Router

| File | Key Behavior |
|---|---|
| `mobile/lib/app/router/app_router.dart` | Redirects unauthenticated users to `/login`; recovery routes (`/forgot-password`, `/verify-otp`, `/set-new-password`, `/password-changed`) are accessible while logged out |

---

## 5. Database Environment Behavior

### 5.1 Environment Files

| File | APP_ENV | DATABASE_URL | Status |
|---|---|---|---|
| `backend/.env` | `test` | Supabase production (pooler.supabase.com) | ⚠️ **SECURITY RISK** — `APP_ENV=test` with production DB URL means local startup could connect to production |
| `backend/.env.test` | `test` | Local PostgreSQL `test:<redacted>@localhost:5432/test_db` | Used only when `APP_ENV=test` is explicitly set |
| `backend/.env.example` | — | — | ❌ **Does not exist** |

### 5.2 Config Logic (`config.py`)

- `APP_ENV=test` or `testing` → `EMAIL_PROVIDER` forced to `disabled`
- `APP_ENV=test` or `testing` → remote DB URLs rejected (fail-closed); only loopback/SQLite/unix socket allowed
- `APP_ENV=production` → Brevo/SMTP credentials validated at startup
- `APP_ENV=development` → normal operation, scheduler starts

### 5.3 Test Configuration (`conftest.py`)

- `APP_ENV` defaulted to `testing`
- `DATABASE_URL` defaulted to `sqlite:///:memory:`
- All models imported; `Base.metadata.create_all()` per test

### 5.4 Database Engine

- Single engine created from `settings.DATABASE_URL` (`session.py`)
- All modules share the same engine and `SessionLocal`
- **No separate auth database exists** ✅

---

## 6. Identified Gaps & Defects

| # | Area | Gap | Severity |
|---|---|---|---|
| 1 | **Email verification** | Registration creates `is_active=True` account immediately. No `is_email_verified` field. No email verification OTP flow. | Critical |
| 2 | **Forgot password** | Only accepts email. Requirements say email OR mobile. | High |
| 3 | **Unverified login** | Login succeeds for `is_active=True` accounts even if email never verified. | Critical |
| 4 | **Environment config** | `.env` has `APP_ENV=test` pointing to production Supabase DB. No `.env.example`. | Critical |
| 5 | **Pending registration** | No pending registration table for unverified accounts. Abandoned registrations permanently reserve email/mobile. | High |
| 6 | **Legacy accounts** | Existing accounts have no email verification status. No safe transition strategy. | High |
| 7 | **Mobile normalization** | Mobile stored as raw 10-digit string. No E.164 canonical format. No country-code handling. | Medium |
| 8 | **Registration OTP table** | No separate table for registration verification challenges. `password_reset_challenges` is purpose-specific. | High |

---

## 7. Missing Functionality (per Approved Requirements)

| Requirement | Status |
|---|---|
| Registration requires name, email, mobile, password | ✅ Partially (no confirm password in backend — Flutter handles it) |
| Email verification mandatory before activation | ❌ Missing |
| Login supports email OR mobile + password | ✅ Implemented |
| Forgot password supports email OR mobile | ❌ Email only |
| Password recovery OTP sent to registered email | ✅ Implemented |
| No SMS provider required | ✅ N/A |
| Privacy-safe registration guidance | ✅ Partially (generic forgot-password response) |
| Existing users/farms/crops preserved | ✅ N/A (no changes yet) |
| Brevo HTTPS API | ✅ Implemented |
| `.env.example` with placeholders | ❌ Missing |

---

## 8. Security Risks

| Risk | Description | Mitigation Required |
|---|---|---|
| Production DB in `.env` | `APP_ENV=test` + Supabase URL = local startup may hit production | Fix `.env`, create `.env.example` |
| Credentials in tracked files | `.env` contains SMTP password, Brevo API key, JWT secret | Already in `.gitignore`; must never be committed |
| Unverified account access | New registrations can log in without email verification | Add `is_email_verified` gate |
| Mobile number takeover | No SMS verification; mobile treated as login only | Document risk; enforce password for mobile login |
| Account enumeration | Login/forgot-password must not reveal existence | Already generic responses; extend to mobile |
| Abandoned registrations | No expiry on unverified accounts reserves identifiers | Pending registration with expiry + cleanup |

---

## 9. Proposed Changes

### 9.1 Database Schema (new Alembic revision)

1. **`users` table:** Add `is_email_verified` (Boolean, default False), `email_verified_at` (DateTime, nullable)
2. **`email_verification_challenges` table:** New table mirroring `password_reset_challenges` but for registration verification, keyed by normalized email/mobile (not user_id, since user doesn't exist yet)
3. **Pending registration:** Store pending registration data in `email_verification_challenges` or a `pending_registrations` table until email verified

### 9.2 Backend Changes

1. **`identity/models.py`**: Add `is_email_verified`, `email_verified_at` to `User`
2. **`identity/service.py`**: `register_user` creates `is_active=False`, `is_email_verified=False`; generates email verification OTP; sends via Brevo
3. **`identity/router.py`**: Add `/verify-email-otp`, `/resend-email-otp` endpoints
4. **`identity/schemas.py`**: Add `VerifyEmailOtpRequest`, `ResendEmailOtpRequest`, `RegisterResponse` (include `email_verified` flag)
5. **`password_reset/service.py`**: Extend `forgot_password` to accept mobile; resolve to registered email internally
6. **`auth.py`**: `get_current_user` checks `is_email_verified` (or registration flow bypasses this since unverified users can't get JWT)

### 9.3 Flutter Changes

1. **`register_screen.dart`**: After registration, navigate to email verification screen instead of login
2. **New `verify_email_otp_screen.dart`**: 6-digit OTP input, resend, change email
3. **`forgot_password_screen.dart`**: Accept email OR mobile; privacy-safe messaging
4. **`auth_provider.dart`**: Add verify email OTP, resend email OTP methods

### 9.4 Environment Changes

1. **`backend/.env.example`**: Create with placeholder values
2. **`backend/.env`**: Change `APP_ENV` from `test` to `development`; keep production DB URL but with development guard

---

## 10. Migration Requirements

| Migration | Purpose | Risk |
|---|---|---|
| Add `is_email_verified` + `email_verified_at` to `users` | Track email verification | Low — additive |
| Create `email_verification_challenges` table | Store registration OTPs | Low — new table |
| Existing account transition | Existing users: `is_email_verified = NULL` (unknown) or `False` | Requires user decision on legacy account handling |

**No destructive migrations.** All changes are additive. Existing user IDs, farm relationships, and data preserved.

---

## 11. Existing Account Compatibility Strategy

- Existing users who registered before email verification: `is_email_verified = NULL` (unknown status)
- They can still log in (backward compatible)
- On next login or profile access, prompt them to verify email
- No existing user is locked out automatically
- **User decision needed:** Should existing unverified users be forced to verify before next login? (Recommend: NO — allow grace period)

---

## 12. Implementation Plan

| Phase | Task |
|---|---|
| AUTH-01 | ✅ This audit |
| AUTH-02 | Shared database environment configuration (fix `.env`, create `.env.example`, document startup commands) |
| AUTH-03 | Registration + email verification (schema, backend, OTP flow) |
| AUTH-04 | Login with email or mobile (generic responses, unverified handling) |
| AUTH-05 | Forgot password with email or mobile (password reset OTP) |
| AUTH-06 | Brevo email integration verification |
| AUTH-07 | Flutter auth UI (registration verification screen, forgot password mobile support) |
| AUTH-08 | Database migrations (alembic revision, disposable DB verification) |
| AUTH-09 | Testing (backend + Flutter) |
| AUTH-10 | Documentation + final report |

---

## 13. Next Step

Proceed to **AUTH-02** — Shared Application Database Configuration. Fix `.env` (change `APP_ENV=test` to `development`), create `.env.example`, document local backend startup command.
