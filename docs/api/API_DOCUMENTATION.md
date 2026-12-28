# API Documentation

## Base URL

`http://localhost:8000/api/v1`

## Authentication

Most endpoints require authentication via **JWT Bearer token**.

### Auth Flow

1. **Register**: `POST /auth/register` returns account and email delivery details. Verify the email challenge to activate the account.
2. **Login**: `POST /auth/login` → Returns JWT access token
3. **Use token**: `Authorization: Bearer <token>` header on subsequent requests
4. **Token validation**: `get_current_user()` requires an unexpired access JWT and an active user. Access and password-reset JWTs must contain `exp`.

### Public Endpoints (no auth required)

- `POST /auth/register`
- `POST /auth/login`
- Email verification: `POST /auth/verify-email-otp`, `POST /auth/resend-email-otp`
- Password recovery: `POST /auth/forgot-password`, `POST /auth/verify-reset-otp`, `POST /auth/resend-reset-otp`, `POST /auth/reset-password`. The final step requires the reset authorization token.
- Outside `/api/v1`: `GET /health` checks process liveness. `GET /health/ready` returns 200 on database success or 503 on failure or a five-second timeout.

### Protected Endpoints

Protected farmer routes require a valid bearer JWT in the `Authorization` header.

## API Endpoints

### Authentication

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `POST` | `/auth/register` | Register new user | ❌ | `RegisterRequest` (full_name, mobile, email, password) | `RegisterResponse` |
| `POST` | `/auth/login` | User login | ❌ | `LoginRequest` (identifier, password) | `LoginResponse` (access_token) |
| `GET` | `/auth/me` | Get current user profile | ✅ | None | `RegisterResponse` (UserResponse) |

### Farmer

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `POST` | `/farmer/profile` | Create farmer profile | ✅ | `FarmerCreateRequest` | `ApiResponse[FarmerResponse]` |
| `GET` | `/farmer/profile` | Get farmer profile | ✅ | None | `ApiResponse[FarmerResponse]` |
| `PATCH` | `/farmer/profile` | Update farmer profile | ✅ | `FarmerUpdateRequest` | `ApiResponse[FarmerResponse]` |

`FarmerCreateRequest` / `FarmerUpdateRequest` fields:

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `preferred_language` | string (1-20) | create: no (default `English`); update: no | Farmer's preferred language. |
| `experience_years` | integer (0-80) or null | no | Farming experience; null is allowed. |
| `complete_onboarding` | boolean | no (default `false`) | When true, the backend persists `onboarding_completed = true` and `profile_completion = 100`. Idempotent. |

The backend owns `onboarding_completed`: clients cannot write the flag
directly (an unknown `onboarding_completed` field in the request body is
ignored). `FarmerResponse` always returns the persisted value.

### Farm

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `POST` | `/farms` | Create farm | ✅ | `FarmCreateRequest` | `ApiResponse[FarmResponse]` |
| `GET` | `/farms` | List all farms for user | ✅ | None | `ApiResponse[list[FarmResponse]]` |
| `GET` | `/farms/{farm_id}` | Get farm detail | ✅ | None | `ApiResponse[FarmResponse]` |
| `PATCH` | `/farms/{farm_id}` | Update farm (partial) | ✅ | `FarmUpdateRequest` | `ApiResponse[FarmResponse]` |
| `GET` | `/farms/{farm_id}/deletion-preview` | Counts of records removed with the farm | ✅ | None | `ApiResponse[FarmDeletionPreviewResponse]` |
| `DELETE` | `/farms/{farm_id}` | Delete farm | ✅ | None | `204 No Content` (or `409` while background work is active) |

`FarmCreateRequest` notes: `land_unit` must be `Acres` or `Hectares`;
`land_area` must be positive and finite; `pin_code` is an optional six-digit
Indian PIN; `client_request_id` (optional, max 64) is a client-generated
idempotency key - a retry after a lost response returns the already-created
farm instead of inserting a duplicate. `FarmUpdateRequest` is a partial
update: omitted fields are preserved and explicit `null` clears nullable
fields. Farm ownership is always derived from the JWT user, never from a
client-supplied farmer id.

### Crop Season

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `POST` | `/crop-seasons?farm_id=` | Create a planned crop season | ✅ | `CropSeasonCreateRequest` | `ApiResponse[CropSeasonResponse]` |
| `GET` | `/crop-seasons?farm_id=` | List a farm's crop seasons | ✅ | None | `ApiResponse[list[CropSeasonResponse]]` |
| `GET` | `/crop-seasons/{id}` | Get one crop season | ✅ | None | `ApiResponse[CropSeasonResponse]` |
| `PUT` | `/crop-seasons/{id}` | Edit a planned crop season | ✅ | `CropSeasonUpdateRequest` | `ApiResponse[CropSeasonResponse]` |
| `PATCH` | `/crop-seasons/{id}/start` | Activate the season and first stage | ✅ | None | `ApiResponse[CropSeasonResponse]` |
| `PATCH` | `/crop-seasons/{id}/complete` | Harvest (explicit) | ✅ | `CropSeasonHarvestRequest` | `ApiResponse[CropSeasonResponse]` |
| `PATCH` | `/crop-seasons/{id}/cancel` | Cancel | ✅ | `CropSeasonCancelRequest` | `ApiResponse[CropSeasonResponse]` |
| `DELETE` | `/crop-seasons/{id}` | Delete planned/cancelled | ✅ | None | `204 No Content` (or `409` while workers are active) |
| `POST` | `/crop-planner/{id}/generate` | Generate and persist the AI plan | ✅ | `CropPlanGenerateRequest` | `ApiResponse[CropPlanGenerateResponse]` |

Crop creation notes: `land_unit` must be `Acres` or `Hectares`; `land_area`
must be positive and finite; `client_request_id` (optional, max 64) makes
retries idempotent per farm; mixed farm/crop units are converted before the
farm-area and overlapping-season allocation checks. Harvest without a date
requires a resolved farm timezone.

### Dashboard

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `GET` | `/dashboard` | Full dashboard data | ✅ | None | `DashboardResponse` |

`DashboardResponse` includes the farmer card, primary farm card, portfolio
summary (`farm_count`, `land_totals` per unit, `active_crop_count`), active
crop, weather, advisor, multi-farm task statistics, today's activities with
their owning farm, and Ask FM session state. Optional `latitude`/`longitude`
query parameters resolve the greeting timezone from the device location only.

### Chat / Ask FM

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `POST` | `/ask-fm` | Send message to AI FarmMate | ✅ | `ChatRequest` (message, farm_id, optional language) | `ApiResponse[ChatResponse]` (answer) |

`language` accepts English, Hindi, or Telugu; unsupported selections return `422`.
An explicit language request in the latest message takes priority over the
selection, then the farmer's preferred language, then English. This applies
to the current response only and never updates the farmer profile.

`/ask-fm` errors: `404` when the farmer profile is missing or the farm is
not owned by the authenticated farmer; `429` when the AI provider rate
limits; `502` for provider unavailability, billing/credit restrictions,
authentication failures or timeouts (generic message only). The selected
farm drives the AI context.

### Weather

| Method | Path | Purpose | Auth | Request Body | Response |
|--------|------|---------|------|--------------|----------|
| `GET` | `/weather/current` | Current weather + forecast for coordinates | ✅ | lat, lon, optional location, bypass_cache | `ApiResponse[CurrentWeatherResponse]` |
| `GET` | `/weather/recommendation` | Simple weather-based farm recommendation | ✅ | lat, lon, optional location | `ApiResponse[WeatherRecommendationResponse]` |

Weather notes:

* Coordinates are required and finite/range-validated. They are the only
  provider weather lookup input; optional `location` is a display label only.
  Farm callers use the saved farm coordinates without rounding. Current
  conditions and forecast are returned from that same coordinate-based
  provider request.
* Cache and request-dedup keys preserve coordinate precision, so distinct
  farm points do not share weather data merely because they are nearby.
* `CurrentWeatherResponse` carries the provider's IANA timezone, current
  measurements, sunrise/sunset, `hourly_forecast` and `daily_forecast`
  (empty lists when the provider/plan does not return them).
* `current_hour_rain_probability` is the `chance_of_rain` for the current
  hour in the response timezone. `daily_rain_probability` is today's
  `daily_chance_of_rain`; legacy `rain_probability` remains an alias for
  that daily value. Missing hourly probability stays null, and zero is valid.
* Current, hourly, daily and astronomy metrics are mapped from the same
  WeatherAPI forecast response. Hourly and daily records retain their local
  timestamps; provider-resolved coordinates and place metadata are separate
  from the requested farm coordinates. The request asks for up to three
  forecast days, subject to the configured WeatherAPI plan.
* `bypass_cache=true` forces a fresh upstream request subject to a
  30-second per-coordinate throttle.
* Cached failures fall back to the last successful observation for up to
  six hours, flagged by the response message; a stale response never erases
  the last good data.
* Provider errors map to `503` (`WeatherServiceError`) with a generic
  message. API keys and upstream bodies are never returned or logged.

## Response Format

All API responses follow a standardized format:

```json
{
  "success": true,
  "message": "Operation completed successfully.",
  "data": { ... }
}
```

Where `data` contains the validated Pydantic model response.

Error responses follow FastAPI default format with `detail` field and appropriate HTTP status codes.

## Status Codes

| Code | Meaning |
|------|---------|
| `200` | OK - Successful request |
| `201` | Created - Resource created (e.g., farm creation) |
| `204` | No Content - Successful deletion (farm deletion) |
| `400` | Bad Request - Validation error |
| `401` | Unauthorized - Missing/invalid token |
| `403` | Forbidden - Insufficient permissions |
| `404` | Not Found - Resource doesn't exist |
| `422` | Validation Error - Pydantic validation failed |

## Example: Create Farm Request

```json
POST /api/v1/farms
Authorization: Bearer <token>

{
  "farm_name": "Sunrise Farm",
  "state": "Telangana",
  "district": "Hyderabad",
  "mandal": "Mandal Name",
  "village": "Village Name",
  "land_area": 5.5,
  "land_unit": "Acres",
  "soil_type": "Loamy",
  "water_source": "Borewell",
  "water_availability": "HIGH",
  "irrigation_method": "Drip",
  "is_primary": false
}
```

## Example: Login Response

```json
POST /api/v1/auth/login
```

```json
{
  "success": true,
  "message": "Login successful.",
  "data": {
    "access_token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
    "token_type": "bearer"
  }
}
```

## Example: Dashboard Response Structure

The `DashboardResponse` includes all aggregated data for the frontend dashboard:

```json
{
  "greeting": "Good Morning",
  "farmer": {
    "id": "uuid-string",
    "full_name": "John Doe",
    "preferred_language": "English"
  },
  "farm": {
    "id": "uuid-string",
    "farm_name": "Sunrise Farm",
    "village": "Village Name",
    "mandal": "Mandal Name",
    "district": "Hyderabad",
    "state": "Telangana",
    "soil_type": "Loamy",
    "water_source": "Borewell",
    "water_availability": "HIGH",
    "irrigation_method": "Drip",
    "land_area": 5.5,
    "land_unit": "Acres"
  },
  "active_crop": { ... CropCard ... },
  "weather": {
    "temperature": 32.5,
    "humidity": 65,
    "condition": "Clear Sky",
    "rain_probability": 0,
    "is_available": true
  },
  "advisor": {
    "summary": "Today's recommendation: ...",
    "priority": "MEDIUM",
    "available": true
  },
  "stats": {
    "total_tasks": 10,
    "pending_tasks": 4,
    "in_progress_tasks": 2,
    "completed_tasks": 3,
    "skipped_tasks": 1,
    "today_tasks": 3,
    "today_completed_tasks": 2,
    "today_pending_tasks": 1,
    "today_in_progress_tasks": 0
  },
  "activities": [ ... ActivityItem ... ],
  "ask_fm": {
    "active_session": true/false
  }
}
```

---
*API documentation generated from codebase analysis of `backend/app/api/v1/router.py` and all module routers. All endpoints verified from actual FastAPI route definitions and source code.*
---

## Administration Portal (HTML routes)

Server-rendered administration pages served by the same FastAPI app when
`ADMIN_ENABLED=true`. Authentication uses the administrator session cookie
(`farmmate_admin_session`), never the farmer JWT. Every route below is
documented in `docs/architecture/ADMIN_ARCHITECTURE.md`.

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/admin` | `dashboard.view` | Dashboard |
| GET | `/admin/dashboard` | `dashboard.view` | Dashboard |
| GET | `/admin/login` | public | Sign-in page |
| POST | `/admin/login` | public + login CSRF | Sign in (rate limited) |
| POST | `/admin/logout` | session + CSRF | Sign out and revoke session |
| GET | `/admin/users` | `users.view` | Search, filter, sort, paginate users |
| GET | `/admin/users/export.csv` | `users.export` | Filtered CSV export (audited) |
| GET | `/admin/users/new` | `users.create` | Create-user form |
| POST | `/admin/users/new` | `users.create` + CSRF | Create user |
| GET | `/admin/users/{user_id}` | `users.view` | User details |
| GET | `/admin/users/{user_id}/edit` | `users.update` | Edit form |
| POST | `/admin/users/{user_id}/edit` | `users.update` + CSRF | Update identity fields |
| GET | `/admin/users/{user_id}/suspend` | `users.disable` | Suspension confirmation |
| POST | `/admin/users/{user_id}/suspend` | `users.disable` + CSRF | Suspend account |
| GET | `/admin/users/{user_id}/enable` | `users.enable` | Reinstatement confirmation |
| POST | `/admin/users/{user_id}/enable` | `users.enable` + CSRF | Lift suspension |
| POST | `/admin/users/{user_id}/reset-password` | `users.reset_password` + CSRF | Initiate password recovery |
| POST | `/admin/users/{user_id}/resend-verification` | `users.resend_verification` + CSRF | Resend verification code |
| POST | `/admin/users/{user_id}/revoke-sessions` | `users.revoke_sessions` + CSRF | Invalidate existing farmer JWTs |
| GET | `/admin/users/{user_id}/delete` | `users.delete` | Deletion review (counts, blockers) |
| POST | `/admin/users/{user_id}/delete` | `users.delete` + CSRF | Permanent deletion (re-auth + typed confirmation) |
| GET | `/admin/audit` | `audit.view` | Read-only audit log |
