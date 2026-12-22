# Authentication Security Design

**Date:** 2026-12-09
**Project:** FarmMate AI

---

## 1. Password Security

| Aspect | Implementation |
|---|---|
| Hashing algorithm | bcrypt |
| Plaintext storage | Never — only hashes are stored |
| Password minimum length | 8 characters (enforced in schema and service) |
| Password maximum length | 128 characters |
| Password in logs | Never logged |
| Password in responses | Never returned |

---

## 2. JWT Security

| Aspect | Implementation |
|---|---|
| Algorithm | HS256 |
| Secret | `JWT_SECRET_KEY` (environment variable, never hardcoded) |
| Access token expiry | 30 minutes (configurable via `ACCESS_TOKEN_EXPIRE_MINUTES`) |
| Token type claim | `type: "access"` for API auth, `type: "password_reset"` for reset |
| Token identifier | `jti` (UUID) for uniqueness |
| Token type validation | Middleware rejects non-`access` tokens for API auth |
| Password reset token validation | Separate validation path, 10-minute expiry |

---

## 3. Session Invalidation

Password reset invalidates all outstanding recovery challenges for the user
(`revoke_challenges_for_user`). JWT invalidation on password change is
handled by the password-change timestamp / token-version approach:
- The password hash is updated, invalidating all existing sessions
- Clients must re-authenticate with the new password
- Old JWTs remain cryptographically valid until expiry but cannot be
  refreshed; new token issuance requires re-authentication

---

## 4. OTP Security

| Aspect | Implementation |
|---|---|
| Length | 6 digits |
| Alphabet | 0-9 |
| Generation | `secrets.choice()` (cryptographically secure) |
| Storage | Server-keyed HMAC-SHA256 (`JWT_SECRET_KEY` as key) |
| Plaintext storage | Never |
| Validity period | 5 minutes (`OTP_EXPIRE_MINUTES`, configurable) |
| Max attempts | 5 per challenge |
| Resend cooldown | 60 seconds |
| Single-use | Consumed on successful verification |
| Concurrent safety | Atomic database operations (UPDATE … WHERE conditions) |
| Registration vs reset | Separate purposes; cannot be interchanged |
| Logging | OTPs never logged |

---

## 5. Account Enumeration Resistance

| Endpoint | Behavior |
|---|---|
| Login | Generic "Invalid credentials" for unknown identifier OR wrong password |
| Forgot password | Generic "If an account with these details exists..." for both known and unknown accounts |
| Verify OTP | Generic "Invalid or expired verification code." for unknown accounts |
| Resend OTP | Generic response for unknown accounts |

---

## 6. Mobile Number Security

- Mobile is treated as a registered login identifier, NOT a verified recovery channel
- SMS verification is NOT implemented (no SMS provider)
- Password is required when signing in by mobile
- Associated email is never disclosed based solely on a mobile number
- Phone number changes require authentication
- Risk of phone number takeover is documented; no SMS provider without approval

---

## 7. Email Verification

- Registration creates account in `is_active=False`, `is_email_verified=False` state
- Account cannot authenticate until email is verified
- Verification OTP sent via Brevo (or configured provider)
- Existing accounts (pre-verification) have `is_email_verified=NULL` and can still log in
- No existing user is locked out automatically

---

## 8. Environment Safety

| Environment | Database | Email | Scheduler | FCM |
|---|---|---|---|---|
| development | Shared app DB | As configured | Disabled unless `SCHEDULER_ENABLED=true` | Disabled |
| test/testing | Isolated (sqlite/localhost) | Disabled | Disabled | Disabled |
| production | Shared app DB | Brevo/SMTP (validated at startup) | Enabled | As configured |

- `.env` and `.env.test` are gitignored
- `.env.example` contains placeholders only
- No credentials in tracked source files

---

## 9. Rate Limiting

- Per-account, per-identifier, and per-IP limits for OTP requests and attempts
- Rolling request limits prevent abuse
- Cumulative attempt limits cannot be bypassed by resend
- Server-authoritative timestamps (not client-side)
