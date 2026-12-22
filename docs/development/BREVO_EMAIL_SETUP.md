# Brevo Email Setup

**Date:** 2026-12-09
**Project:** FarmMate AI

---

## 1. Configuration

Brevo is the preferred email delivery provider. Configuration is via environment
variables (never hardcoded, never committed):

| Variable | Description | Required | Example |
|---|---|---|---|
| `EMAIL_PROVIDER` | `brevo`, `smtp`, or `disabled` | Yes | `brevo` |
| `BREVO_API_KEY` | Brevo API key | Yes (when provider=brevo) | `xkeysib-...` |
| `EMAIL_FROM` | Verified sender email address | Yes (when provider=brevo) | `noreply@farmate.ai` |
| `EMAIL_FROM_NAME` | Sender display name | No | `FarmMate AI` |
| `EMAIL_TIMEOUT_SECONDS` | HTTP timeout | No | `10` |

---

## 2. Environment Files

### `.env.example` (tracked, placeholders only)

```
EMAIL_PROVIDER=brevo
BREVO_API_KEY=change-me
EMAIL_FROM=change-me@example.com
EMAIL_FROM_NAME=FarmMate AI
```

### `.env` (gitignored, local values)

```
EMAIL_PROVIDER=brevo
BREVO_API_KEY=your-actual-brevo-api-key
EMAIL_FROM=your-verified-sender@your-domain.com
```

---

## 3. Brevo API Integration

The integration uses the Brevo HTTPS Transactional Email API:

- **Endpoint:** `https://api.brevo.com/v3/smtp/email`
- **Method:** POST
- **Authentication:** `api-key` header with Brevo API key
- **Timeout:** 10 seconds (configurable via `EMAIL_TIMEOUT_SECONDS`)
- **No fallback:** Brevo failures are not silently retried via SMTP

### Email Templates

#### Registration Email

- **Subject:** `FarmMate AI — Verify Your Email`
- **Content:** Six-digit verification code, expiration duration, instructions
- **Plain-text alternative:** Included

#### Password Recovery Email

- **Subject:** `FarmMate AI — Your Password Reset Code`
- **Content:** Six-digit reset code, expiration duration, security notice
- **Plain-text alternative:** Included

#### Password Change Confirmation

- **Subject:** `FarmMate AI — Your Password Has Been Changed`
- **Content:** Confirmation timestamp
- **Plain-text alternative:** Included

---

## 4. Delivery Verification

### Automated Tests

- All email delivery is mocked/disabled in test environments
- `EMAIL_PROVIDER` is forced to `disabled` in `APP_ENV=test/testing`
- `BrevoEmailService` is not instantiated during tests
- No real emails are sent during automated test runs

### Manual Delivery Checklist

Before enabling Brevo in production:

1. [ ] Verify Brevo API key is active and has email sending permissions
2. [ ] Verify sender email (`EMAIL_FROM`) is verified in Brevo
3. [ ] Send a test registration email to a manual recipient
4. [ ] Confirm email arrives in inbox (not spam)
5. [ ] Verify OTP code is correctly rendered in the email
6. [ ] Test password reset email delivery
7. [ ] Test email delivery failure handling (invalid API key, rate limit)
8. [ ] Confirm generic error responses do not reveal account existence

### Real Delivery Status

**Real inbox delivery has NOT been verified.** Manual verification is required
before enabling Brevo in production. Do not send live verification emails
without explicit user authorization and a designated recipient.

---

## 5. Error Handling

| Scenario | Behavior |
|---|---|
| Missing API key | `EmailError("BREVO_API_KEY is not configured")` |
| Missing sender email | `EmailError("EMAIL_FROM is not configured")` |
| API timeout | `EmailError("Brevo request timed out")` |
| API error (4xx/5xx) | `EmailError("Brevo rejected submission (HTTP N)")` |
| Network failure | `EmailError` raised, logged, generic response to user |
| Partial failure | No silent retry; failure is logged and generic response returned |

Provider acceptance (HTTP 2xx) does NOT guarantee inbox delivery. Brevo
acceptance means the email was queued for delivery, not that it reached the
recipient.

---

## 6. Production Checklist

- [ ] `EMAIL_PROVIDER=brevo` in production environment
- [ ] `BREVO_API_KEY` set in production environment (not in code)
- [ ] `EMAIL_FROM` set to a Brevo-verified sender
- [ ] Brevo sender domain verified (SPF/DKIM)
- [ ] Manual test email delivered successfully
- [ ] No real emails sent during automated tests
- [ ] `APP_ENV=production` (enforces Brevo API key validation at startup)
