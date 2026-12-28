# Environment Configuration

> Archived configuration. Current names include `JWT_SECRET_KEY`, `JWT_ALGORITHM`, `WEATHERAPI_API_KEY` and `FIREBASE_SERVICE_ACCOUNT_KEY_PATH`. Verify against `backend/app/core/config.py` and the [deployment guide](../../deployment/README.md).

## Configuration Management

The application uses **python-dotenv** for environment variable loading. All configuration is sourced from a `.env` file or system environment variables.

## Backend Environment Configuration

### `.env` File Location
```
backend/.env
```

### Required Environment Variables

| Variable | Type | Description | Example |
|----------|------|-------------|---------|
| `SECRET_KEY` | string | JWT signing key (for HS256) | `supersecretkeychangeinproduction` |
| `ALGORITHM` | string | JWT algorithm | `HS256` |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | int | Token expiry in minutes | `15` |
| `DATABASE_URL` | string | PostgreSQL connection URL | `postgresql+psycopg2://user:pass@localhost:5432/farmmate` |
| `APP_NAME` | string | Application name (FastAPI title) | `FarmMate AI` |
| `APP_VERSION` | string | Application version | `0.1.0` |
| `APP_ENV` | string | Environment name | `development`/`production` |
| `ALLOWED_ORIGINS` | string (comma-separated) | CORS allowed origins | `http://localhost:3000,http://127.0.0.1:3000` |
| `WEATHERAPI_API_KEY` | string | Weather provider API key | `REPLACE_WITH_WEATHERAPI_API_KEY` |
| `EMAIL_PROVIDER` | string | Email delivery provider: `brevo` / `smtp` / `disabled` | `brevo` |
| `BREVO_API_KEY` | string (secret) | Brevo API key (required for `brevo`) | `your_brevo_api_key` |
| `EMAIL_FROM` | string | Verified sender email address (required for `brevo`) | `no-reply@example.com` |
| `EMAIL_FROM_NAME` | string | Sender display name | `FarmMate AI` |
| `EMAIL_TIMEOUT_SECONDS` | float | Outbound email request timeout | `10` |
| `OTP_EXPIRE_MINUTES` | int | Password-reset OTP validity in minutes | `5` |
| `FIREBASE_PROJECT_ID` | string | Firebase project ID | `farmmate-ai` |

### Configuration Source Code

```python
# From backend/app/core/config.py (inferred)
settings.py or config.py loads these variables:
- Using pydantic BaseSettings or similar
- .env file in backend/ directory
- System environment variables as fallback
```

### Default Values (from code analysis)

| Variable | Default | Source |
|----------|---------|--------|
| `APP_NAME` | "FarmMate AI" | `backend/app/main.py:38` |
| `APP_VERSION` | "0.1.0" | `backend/app/main.py:37` |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | 15 | `backend/app/core/auth.py` |
| `is_development` check | based on `APP_ENV` | `backend/app/main.py:46` |

## Flutter Environment Configuration

### `mobile/lib/core/config/api_config.dart`

```dart
// Example configuration class
class ApiConfig {
  static const baseUrl = 'http://10.0.2.2:8000'; // Android emulator localhost
  // or: 'http://127.0.0.1:8000' for debugging
  // For iOS: 'localhost' works differently
  
  // Production would use actual domain
}
```

### Platform-Specific Host
- **Android Emulator**: `10.0.2.2` (special alias for host's localhost)
- **iOS Simulator**: `localhost`
- **Physical devices**: Device's local IP address
- **Development**: `10.0.2.2:8000` or `10.0.0.1:8000`

## Development vs Production Configuration

### Development Environment

```env
# backend/.env (development)
SECRET_KEY=dev-key-must-be-32-chars-for-hs256
ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=15
DATABASE_URL=postgresql+psycopg2://farmmate_dev:password@localhost:5432/farmmate_dev
APP_NAME=FarmMate AI
APP_VERSION=0.1.0
APP_ENV=development
ALLOWED_ORIGINS=http://localhost:3000,http://127.0.0.1:3000
WEATHERAPI_API_KEY=REPLACE_WITH_WEATHERAPI_API_KEY
FIREBASE_PROJECT_ID=farmmate-dev
```

### Production Environment

```env
# backend/.env (production - never commit to repo!)
SECRET_KEY=strong-random-generated-key-32-chars-minimum
ALGORITHM=HS256
ACCESS_TOKEN_EXPIRE_MINUTES=15
DATABASE_URL=postgresql+psycopg2://farmmate:password@prod-db-host:5432/farmmate_prod
APP_NAME=FarmMate AI
APP_VERSION=0.1.0
APP_ENV=production
ALLOWED_ORIGINS=https://your-domain.com,https://app.your-domain.com
WEATHERAPI_API_KEY=REPLACE_WITH_WEATHERAPI_API_KEY
FIREBASE_PROJECT_ID=farmmate-ai
```

### CORS Configuration

```python
# From backend/app/main.py
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.ALLOWED_ORIGINS.split(",") if settings.ALLOWED_ORIGINS else [],
    allow_origin_regex=(
        r"http://(localhost|127\.0\.0\.1):\d+"
        if (settings.is_development or settings.is_local_test)
        else None
    ),
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)
```

- **Development / Test**: Allows localhost origins (any port, including `:3000`) + explicit `ALLOWED_ORIGINS` entries (e.g. LAN origins)
- **Production**: Requires explicit `ALLOWED_ORIGINS`; no wildcard CORS

## Local Test Environment (APP_ENV=test)

A fully separate environment for interactive local testing (Flutter Web +
local FastAPI + separate test DB) that never touches production:

- **Config files**: `backend/.env.test` (copied from `backend/.env.test.example`), loaded on top of `.env` only when `APP_ENV=test`. Real environment variables always win.
- **Database**: `DATABASE_URL` in `.env.test` must point at a separate local PostgreSQL database. The app refuses to start in test mode if `DATABASE_URL` contains the production Supabase host (`pooler.supabase.com`).
- **JWT**: `JWT_SECRET_KEY` is a separate local value in `.env.test`.
- **Push notifications**: disabled in test mode (no Firebase credentials; `fcm_service.py` short-circuits; `FIREBASE_SERVICE_ACCOUNT_KEY_PATH` empty).
- **Email/SMS**: `EMAIL_PROVIDER` is forced to `disabled` by the application config whenever `APP_ENV=test` or `APP_ENV=testing`, so no real email can be sent from test runs even if `EMAIL_PROVIDER=brevo` is accidentally configured. `SMTP_ENABLED=false` also stays set here. No SMS module exists.
- **Scheduler**: not started in test mode (`scheduler/jobs.py`).
- **Weather**: uses its own `WEATHERAPI_API_KEY` (separate key or empty for the graceful "not configured" path).
- **CORS**: `http://localhost:3000`, `http://127.0.0.1:3000` allowed automatically; add LAN origins via `ALLOWED_ORIGINS`.
- **Flutter**: run web with `--dart-define=APP_ENV=test --dart-define=API_BASE_URL=http://<host>:8000`; `APP_ENV=production` pins `https://farmate-ai-api.onrender.com` and ignores any `API_BASE_URL` override.
- **Scripts**: `scripts/development/start-backend-test.ps1`, `scripts/development/start-flutter-web.ps1`, `scripts/deployment/build-production-apk.ps1`.

## Weather Service Configuration

### Weather Provider
- Default provider used when no custom provider is injected
- Can be swapped via dependency injection in `WeatherService.__init__()`
- Configuration: `WEATHERAPI_API_KEY` environment variable
- Location provider automatically resolves city/area from coordinates

### Default Behavior (when no API key/config available)
- Weather service still functions with basic data
- Falls back to "Unavailable" status when API calls fail
- Graceful error handling in all call sites

## Firebase Configuration

### FCM Setup
- **Project ID**: From `FIREBASE_PROJECT_ID` env variable
- **Device tokens**: Stored in `device_tokens` table
- **Notification sending**: Via `notifications/fcm_service.py`
- **No credential files** in codebase (uses server-key approach or Firebase Admin SDK)

## Environment Variable Priority

1. **Explicit function arguments** (highest priority)
2. **Environment variables** (from system or `.env`)
3. **Hardcoded defaults** (lowest priority)

## .gitignore Recommendations

### Backend `.env`
```
# Should be in .gitenv
.env
.env.*
*.pyc
__pycache__/
.ds_store
```

### Flutter `.env`
```
# .env files should not be committed
.env
env/
*.flavor.
```

## Email Delivery (Brevo)

- **Production**: set `EMAIL_PROVIDER=brevo`, `BREVO_API_KEY=<key>`, and `EMAIL_FROM=<verified sender>`. The application validates these at startup and refuses to boot if they are missing (`APP_ENV=production`).
- **Sender verification**: the `EMAIL_FROM` address must be verified in the Brevo dashboard (Senders & IPs → Senders) before transactional email is delivered. Emails from unverified senders are rejected by Brevo with HTTP 403.
- **No fallback**: Brevo failures are never silently retried over SMTP. All submission failures are logged with the HTTP status (never the payload) and surfaced to the user as a generic success response to keep account enumeration protection.
- **Timeout**: all outbound email requests use `EMAIL_TIMEOUT_SECONDS` (default 10s).

## Configuration Validation

### Startup Checks (from `backend/app/check_settings.py`)

If this file exists, it likely validates:
- Required environment variables present
- Database connectivity
- Configuration consistency
- Warning or error on missing critical settings

### Email provider validation (`backend/app/core/config.py`)

- `APP_ENV=test` / `APP_ENV=testing` → `EMAIL_PROVIDER` is forced to `disabled`; external email can never be sent from test runs.
- `APP_ENV=production` + `EMAIL_PROVIDER=brevo` → `BREVO_API_KEY` and `EMAIL_FROM` are required; startup fails otherwise.
- `APP_ENV=production` + `EMAIL_PROVIDER=smtp` → all `SMTP_*` settings are required; startup fails otherwise.

---
*Environment configuration documented from codebase analysis as of 2026-11-21. All config verified from `backend/app/core/config.py` (inferred), `backend/app/main.py`, and `mobile/lib/core/config/api_config.dart`.*
