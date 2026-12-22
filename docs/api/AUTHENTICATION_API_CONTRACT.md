# Authentication API Contract

**Date:** 2026-12-09
**Base URL:** `/api/v1/auth`
**Authentication:** JWT Bearer token (except public auth endpoints)

---

## 1. Endpoints

### 1.1 POST /auth/register — Register a new account

Registers a new user with mandatory email verification. The account is created
inactive and unverified. An email verification OTP is sent to the provided email.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| full_name | string | Yes | User's full name (3-100 chars) |
| mobile | string | Yes | Mobile number (canonical E.164 preferred, 10-digit IN accepted) |
| email | string (email) | Yes | Email address |
| password | string | Yes | Password (8-128 chars) |

**Response (200):**

```json
{
  "success": true,
  "message": "Account created. Please verify your email to activate your account.",
  "data": {
    "id": "uuid",
    "full_name": "string",
    "mobile": "string",
    "email": "string",
    "is_active": false,
    "is_email_verified": false
  }
}
```

**Errors:**
- 409: Email already registered
- 409: Mobile already registered
- 422: Validation error

---

### 1.2 POST /auth/login — Authenticate with email or mobile

Authenticates a user using either their registered email or mobile number
plus password. If email verification is pending, no token is issued and
`verification_required` is true.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| identifier | string | Yes | Email or mobile number |
| password | string | Yes | Account password |

**Response (200) — Success:**

```json
{
  "success": true,
  "message": "Login successful.",
  "data": {
    "access_token": "jwt-token",
    "token_type": "bearer",
    "verification_required": false
  }
}
```

**Response (200) — Verification required:**

```json
{
  "success": true,
  "message": "Please verify your email before signing in.",
  "data": {
    "access_token": "",
    "token_type": "bearer",
    "verification_required": true
  }
}
```

**Errors:**
- 401: Invalid credentials (generic — does not reveal whether identifier exists)
- 401: Account disabled
- 422: Validation error

---

### 1.3 POST /auth/forgot-password — Initiate password recovery

Accepts either a registered email or mobile number. Resolves to the account's
registered email internally and sends a password-reset OTP to that email.
Never reveals whether the account exists.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| identifier | string | Yes | Email or mobile number |

**Response (200):**

```json
{
  "success": true,
  "message": "If an account with these details exists, a reset code has been sent to its registered email address.",
  "data": {
    "status": "sent",
    "resend_cooldown_until": "ISO-8601 timestamp or null"
  }
}
```

If rate-limited:

```json
{
  "success": true,
  "message": "A reset code has already been sent. Please wait before requesting another.",
  "data": {
    "status": "cooldown",
    "resend_cooldown_until": "ISO-8601 timestamp"
  }
}
```

**Note:** The response is identical whether or not the account exists (account enumeration resistance).

---

### 1.4 POST /auth/verify-reset-otp — Verify password-reset OTP

Verifies a 6-digit password-reset OTP and issues a short-lived reset
authorization token on success.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| email | string (email) | Yes | Account email |
| otp | string (6 digits) | Yes | 6-digit verification code |

**Response (200):**

```json
{
  "success": true,
  "data": {
    "reset_authorization": "jwt-token",
    "expires_at": "ISO-8601 timestamp"
  }
}
```

**Errors:**
- 400: Invalid or expired verification code

---

### 1.5 POST /auth/resend-reset-otp — Resend password-reset OTP

Resends a password-reset OTP with server-enforced cooldown.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| identifier | string | Yes | Email or mobile number |

**Response (200):** Same as `/auth/forgot-password`.

---

### 1.6 POST /auth/reset-password — Reset password

Resets the account password using a valid reset authorization token.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| reset_token | string | Yes | Reset authorization from verify-reset-otp |
| new_password | string | Yes | New password (8-128 chars) |

**Response (200):**

```json
{
  "success": true,
  "message": "Password has been changed."
}
```

**Errors:**
- 400: Invalid or expired reset authorization
- 422: Password too short

---

### 1.7 POST /auth/verify-email-otp — Verify registration email OTP

Verifies a 6-digit email verification OTP and activates the account.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| email | string (email) | Yes | Registration email |
| otp | string (6 digits) | Yes | 6-digit verification code |

**Response (200):**

```json
{
  "success": true,
  "message": "Email verified successfully. You can now sign in.",
  "data": {
    "user_id": "uuid",
    "email": "string"
  }
}
```

**Errors:**
- 400: Invalid or expired verification code

---

### 1.8 POST /auth/resend-email-otp — Resend registration email OTP

Resends an email verification OTP with server-enforced cooldown.

**Request:**

| Field | Type | Required | Description |
|---|---|---|---|
| identifier | string | Yes | Email or mobile number |

**Response (200):** Same as `/auth/forgot-password`.

---

### 1.9 GET /auth/me — Get current user

Returns the authenticated user's profile. Requires a valid JWT access token.

**Response (200):**

```json
{
  "success": true,
  "message": "User retrieved successfully.",
  "data": {
    "id": "uuid",
    "full_name": "string",
    "mobile": "string",
    "email": "string",
    "is_active": true,
    "is_email_verified": true
  }
}
```

**Errors:**
- 401: Missing or invalid token

---

## 2. Security Headers

All responses include standard security headers. Authentication endpoints
rate-limit per account, normalized identifier, and IP address.

---

## 3. Token Types

| Type | Purpose | Expiry |
|---|---|---|
| access | API authentication | 30 minutes |
| password_reset | Password reset authorization | 10 minutes |

Password-reset tokens contain `type: "password_reset"` and are rejected by
the authentication middleware (`get_current_user`), which only accepts
`type: "access"`.

---

## 4. Idempotency & Safety

- Registration OTPs and password-reset OTPs use separate purposes and cannot be
  substituted for each other.
- OTPs are single-use and atomically consumed on verification.
- Invalid OTP attempts increment a counter; after 5 attempts the challenge is
  consumed.
- Resend cooldown is 60 seconds, server-enforced.
- All challenge state transitions use atomic database operations.
- OTPs are stored as server-keyed HMAC-SHA256 digests, never plaintext.
