# FarmMate AI — Location-Based Timezone and Scheduler Audit Report

**Date:** 2026-12-07 (refreshed against current codebase)
**Prepared by:** Claude Code audit
**Scope:** Backend (Python/FastAPI/PostgreSQL) + Flutter (mobile)
**Status:** AUDIT AND PLANNING ONLY — No production changes made. Working-tree changes (Phase 01/02 timezone foundation, uncommitted) are inventoried but not applied to production.

> **How to read this report.** Each finding is classified **Critical / High / Medium / Low** and tagged **[VERIFIED]** (defect confirmed against current code with file:line evidence) or **[RISK]** (threat plausible, behavior dependent on runtime/deployment conditions not observed). Sections 1–8 are evidence; Section 9 is regression scenarios; Section 10 the implementation plan. Phase 01/02 of the plan are already implemented in the working tree — they are marked **DONE (working tree)** and were NOT migrated or deployed.

---

## Executive Summary

FarmMate AI must treat a farm's geographical timezone as authoritative: a farmer who farms in Andhra Pradesh must see weather, crop activities, and daily advisories in Asia/Kolkata wall-clock regardless of device or server timezone. This audit verifies the current state of that requirement end to end.

### What is now in place (Phase 01/02 — working tree, uncommitted)

1. **`farms.timezone` column added** — nullable `VARCHAR(64)`, IANA identifier. Schema migration `2caccd8121c9` at head; verified via `alembic heads`/`current`.
2. **Coordinate-based resolver** — `app/modules/locations/timezone_resolver.py` (offline `timezonefinder` 9.2.0, in-memory singleton). Known locations verified (Kavali → Asia/Kolkata, NYC → America/New_York, Tokyo → Asia/Tokyo, London → Europe/London); open ocean → `Etc/GMT*` (never `None` for in-range coords); out-of-range coords → `None`.
3. **Centralized timezone utility** — `app/core/timezone_utils.py`: `utc_now/local_now/farm_now/farm_today`, DST-safe `local_to_utc` (fold policy, gap-shift), `next_local_occurrence`, `is_valid_timezone`/`require_timezone`, explicit missing-timezone policy (never silent fallback). 48 unit tests pass, including fixed-instant regressions (2026-12-06T20:00Z → Kolkata Dec 7 01:30 IST vs NYC Dec 6 15:00 EST).
4. **Farm service wired** — `create_farm` resolves tz from coordinates; `update_farm` recomputes on coordinate change, clears when coords removed, preserves when unchanged. Client **cannot** supply `timezone` (absent from both create/update schemas). Schema/response tests updated.
5. **Backfill script** — `backend/scripts/backfill_farm_timezones.py`, dry-run default, `--execute` gate, env-verified (rejects Supabase hosts). Dry-run resolves 5/6 farms on local test DB (1 skipped: no coords).
6. **Mobile model** — `farm_model.dart` carries `timezone` (fromJson/copyWith); **not** part of create/update input.

### Remaining Critical/High findings

| # | Severity | Finding | Status |
|---|----------|---------|--------|
| 1 | **CRITICAL** | Global 6:00 cron, server-local timezone; no per-farm scheduling | **[VERIFIED]** `scheduler/jobs.py:85-92` |
| 2 | **CRITICAL** | Agricultural calendar uses server-local `date.today()` / `datetime.now(UTC).date()` in ~30 non-test locations | **[VERIFIED]** grep across activity/advisor/crop_season/crop_stage/AI-context/dashboard |
| 3 | **HIGH** | Scheduled AI-advisor notifications are persisted but **never pushed** via FCM (scheduler bypasses `create_notification` service → no `send_push_notification`) | **[VERIFIED]** `scheduler/service.py:138-149` vs `notifications/service.py:36-77` |
| 4 | **HIGH** | Render free tier: single uvicorn worker, in-process `MemoryJobStore`; scheduler not durable or restart-recoverable | **[VERIFIED]** `render.yaml` |
| 5 | **MEDIUM** | Flutter dashboard date uses device local time (`DateTime.now()`), not farm timezone | **[VERIFIED]** `home_tab.dart:222` |
| 6 | **MEDIUM** | Notification model has no `scheduled_at`; timestamps are UTC via `TimestampMixin`; no wall-clock/"IST" display | **[RISK]** |
| 7 | **LOW/RISK** | Weather Flutter parsing relies on offset-bearing ISO strings surviving round-trip; contract undocumented | **[RISK]** |

---

## 1. Scheduler Implementation & Job Inventory

### Verified job inventory

| Job ID | Source | Trigger | Time | Config | Notes |
|--------|--------|---------|------|--------|-------|
| `farmmate_scheduler` | `backend/app/modules/scheduler/jobs.py:85-92` | cron | 6:00 | **No `timezone` arg** → server-local (Render = UTC) | Only scheduled job |

`start_scheduler()` (`jobs.py:55-96`): returns if already running; **skips entirely in `is_local_test`** (`jobs.py:66-68`); adds the cron job with `replace_existing=True`; starts the `AsyncIOScheduler` with default `MemoryJobStore`. No `misfire_grace_time`, no `coalesce` configured.

Wiring: `app/main.py:21-32` — `lifespan` calls `start_scheduler()` on startup, `scheduler.shutdown(wait=False)` on shutdown.

### Service flow (`scheduler/service.py:50-205`)

`SchedulerService.run()` iterates **all** farms (`get_all()`); per farm with an active crop season:
1. Updates weather (only if lat/long non-null) — `service.py:83-103`
2. Fetches farmer; creates **AI_ADVISOR notification** directly via `NotificationRepository.create` — `service.py:126-156`
3. Cleans up expired ASK FM sessions with `datetime.now(timezone.utc)` — `service.py:171-175` (UTC — **correct**)

### Verified defects

- **Global 6:00 UTC equivalent.** Cron at `hour=6, minute=0` with no timezone ⇒ APScheduler uses server local, which on Render is UTC. Every farm — India, New York, Tokyo — gets its advisory notification around the same UTC instant. There is no per-farm wall-clock. **[VERIFIED]**
- **Not farm-local-date-safe.** Any logic inside `run()` that needs "today" would implicitly be the server date; today the job is date-free apart from notification creation, but the dependent advisor/crop code below (Finding 2) is not. **[VERIFIED]**

---

## 2. Database Models & Timestamp Columns

### Schema evolution

Alembic at `backend/alembic/` (22 migrations). Tests use `Base.metadata.create_all` (`backend/app/conftest.py:65-66`), so migrations are only exercised against real DBs.

### Farm model — NOW HAS A TIMEZONE COLUMN (working tree)

```python
# backend/app/modules/farm/models.py
timezone: Mapped[str | None] = mapped_column(String(64), nullable=True)
```

- Migration: `backend/alembic/versions/2caccd8121c9_add_timezone_to_farms.py` (adds/drops `farms.timezone` only). At head, verified.
- **Not applied to production.** Working-tree only.

### Timestamp convention (`backend/app/shared/mixins.py:7-24`)

```python
created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), nullable=False)
updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), ...)
```

`timestamptz` with `func.now()` — **UTC instants** in PostgreSQL. This is the correct storage convention; downstream display must convert to farm-local wall-clock (not yet done — Finding 5 is one instance).

### Notification model — no scheduling fields

`backend/app/modules/notifications/models.py` — `id, farmer_id, title, message, type, priority, is_read` + `TimestampMixin`. **No `scheduled_at`, no wall-clock, no tz abbreviation.** A future "remind me at 6 AM" requires storing the farm-local wall-clock and converting to a UTC instant at delivery. **[RISK]**

### Other models — date-only agricultural calendar

`activities.scheduled_date/completed_date`, `crop_seasons.sowing_date/expected_harvest_date/harvested_date`, `crop_stages.started_at/completed_at` are **`Date` columns with no timezone context** — fine as long as the *meaning* of those dates is pinned to the farm's local timezone in every read/write. Today they are written from `date.today()` (server-local) — Finding 2.

---

## 3. Weather Timezone Handling

### Backend (Clean) — **[VERIFIED]**

`backend/app/modules/weather/provider.py` uses the API's `location.tz_id`:
- `_parse_astro_time` builds aware datetimes via `ZoneInfo(tz_id)` for `sunrise`/`sunset`.
- `_parse_last_updated` same for `last_updated`.
- `WeatherResult` carries a `stale` flag; in-process TTL cache; bounded Open-Meteo retries (no Redis — documented in memory).

Weather responses are therefore already **farm/GPS-location across timezones** — the wall clock of the *location queried*, independent of server. No double conversion detected.

### Flutter (Risk) — **[RISK]**

`mobile/lib/features/weather/data/models/weather_model.dart` parses with `DateTime.tryParse`. Offset-bearing ISO strings (e.g. `...T06:24:00+05:30`) become a UTC instant in Dart; the wall-clock reconstructors `_formatTime`/`_wallClock` (`home_tab.dart:2760-2772`, `weather_detail_screen.dart:810-835`) use `timeZoneOffset`, so present payloads display correctly. **But** the contract is undocumented and no tz abbreviation ("IST"/"EST") is shown anywhere. Not a current screen defect; fragile.

---

## 4. Crop Calendar & Backend Date Usage (Finding 2 — server-local defect) **[VERIFIED]**

Non-test `date.today()` / `datetime.now(UTC).date()` locations (re-grepped this session):

| File | Functions (lines) | What it means today |
|------|-------------------|---------------------|
| `activity/service.py` | `date.today()` at 689, 705, 721, 737, 753, 769, 785 (today-queries); 1145, 1200 (completion); 1388, 1404, 1420, 1436, 1452 | "Today's" activities and completion dates = server-local, not farm-local |
| `advisor/service.py` | `date.today()` 72 (crop age days), 78 (today's advice) | Advice context uses server date |
| `crop_season/service.py` | 641 (default harvest date), 778 (stage completion) | Server-local defaults |
| `crop_stage/service.py` | 279, 756 (stage started), 852, 951 (stage completed) | Server-local completion/start |
| `dashboard/service.py` | 612 (default date filter) | Server-local dashboard ranges (greeting at 85 uses `datetime.now().hour` — server hour, `[RISK]`) |
| `ai_engine/context_builder.py` | 83, 196 `datetime.now(UTC).date()` | Crop-age context for advisories/recommendations |
| `ai_engine/recommendation_context_builder.py` | 77 (`date.today()`), 103 (month) | Recommendation context + season month |
| `crop_recommendation/parser.py` | 28 `date.today()` default | Sowing-window validation |

**Correctly UTC:** identity/JWT (`identity/jwt.py:23`), password-reset (all), chat session cleanup (`chat/session_service.py:23`, `chat/cleanup.py:21`), scheduler session cleanup (`scheduler/service.py:173`), weather freshness diff (`weather/provider.py:431`, `provider_openmeteo.py:251`), `locations/models.py:123` uses `datetime.utcnow` (naive UTC — benign but should become `datetime.now(UTC)`).

**Impact:** a farm in Asia/Kolkata is read as "today" using the server date. Around UTC midnight the farm's calendar date differs from the server's, so "today's activities", advice, and crop age (a day off) are wrong for UTC-negative and UTC-positive frontiers simultaneously on different farms. This is the core agricultural-calendar violation and is independent of the scheduler trigger.

**Note:** `season` month mapping (`app/modules/master/seasons.py` if present) is India-centric — Afghanistan/Australia/Japan farms fall outside the Kharif/Rabi/Zaid model; confirm before Phase 06 touches it. **[RISK]**

---

## 5. Database & API Design — Timezone Surface

- **API contract (current):** `FarmResponse.timezone: str | None`. **No** endpoint accepts a client timezone (create/update schemas exclude it — enforced by tests). Server-side resolution is the only writer. This is the correct backend-authoritative posture.
- **Not yet exposed:** no endpoint returns farm-local "today"/wall-clock; scheduler config is not per-farm; notifications carry no timezone info.
- **Serialization:** Pydantic v2 emits aware datetimes as ISO-8601 with offset (e.g. `+05:30`) — correct and authoritative; the measurement is that Flutter reconstructs wall-clock from offset (Finding 3-weather RISK).

---

## 6. Notification Implementation — push evidence

**[VERIFIED]** Verified this session by tracing every `send_push_notification` call site.

- FCM backend: `app/modules/notifications/fcm_service.py` — lazy Firebase Admin init, multicast `send_each_for_multicast` in batches of 500, returns stale FIDs (`UnregisteredError`/`SenderIdMismatchError`) for deletion, `settings.is_local_test` guard returns `[]`.
- **Only one caller:** `notifications/service.py:36-77` `create_notification()` — persists the row, then fetches device FIDs and calls `send_push_notification` (`service.py:63`), cleans stale FIDs. Invoked only from the HTTP endpoint `POST /notifications` (`notifications/router.py:177`).
- **Scheduler path does NOT push:** `scheduler/service.py:138-149` builds the AI_ADVISOR notification and calls `notification_repository.create(...)` directly — **bypassing `create_notification`**. So the scheduled "Today's AI Advice" notification lands **in-app only**; no FCM push is dispatched. If in-app-only was intended, this is fine; if push was intended, it's a one-line wiring gap (call `create_notification` and ignore its return instead of `repository.create`). **[VERIFIED]** — flag for product confirmation.
- Delivery metadata: no `scheduled_at`, no local-time display on the notification **row**; `created_at` is UTC.
- Stale-FID cleanup + test isolation covered by `test_fcm_service.py`, `test_notifications_service.py`.

---

## 7. Flutter Timezone & Date Usage

**[VERIFIED]** (grep this session)

| Screen | Location | Finding |
|--------|----------|---------|
| `home_tab.dart` | 222 `_formatDate(DateTime.now())` | Dashboard header date = **device** local, not farm timezone (**Finding 5**) |
| `home_tab.dart` | 2760-2772 `_UpdatedLabel._formatTime` | Offset-aware wall-clock reconstruction — correct display path |
| `weather_detail_screen.dart` | 810-835 `_formatTime`/`_wallClock` | Offset-aware — correct display path |
| `add_crop_screen.dart` | 898 `_today()` → `_dateOnly(DateTime.now())` | Sowing defaults from device date |
| `crop_create_screen.dart` | 70 `dateOnly(DateTime.now())` | Same |
| `crop_detail_screen.dart` | 214, 237 `DateTime.now()` | Harvest/date computation |

**No `timezone` Dart package** in `pubspec.yaml`; no manual tz handling. The app currently has no notion of "farm timezone" on the client at all (`farm_model.timezone` exists but is unused for display). When the backend exposes farm-local today/wall-clock, the client should prefer it over `DateTime.now()`.

---

## 8. Render Hosting Reliability (Finding 4) **[VERIFIED]**

`render.yaml`:
- **One** `web` service; `uv run uvicorn app.main:app` single process; `healthCheckPath: "/"`; secrets as `sync: false` env vars.
- **No background worker / cron service / worker dyno.**

Analysis:
- Free/Starter tier: container can sleep; **`AsyncIOScheduler` in-process with `MemoryJobStore` dies with the process** → missed 6:00 runs, no catch-up (no `misfire_grace_time`) and zero persistence across restarts.
- Deleting or redeploying the service loses the job schedule entirely (it re-adds in-memory at boot).
- Multiple uvicorn workers (if ever enabled) would each run their own scheduler → duplicate notifications; there is no distributed lock / `coalesce` guard.

Threats are runtime/deployment-conditional → **[VERIFIED]** as configuration, **[RISK]** as behavior.

---

## 9. Regression Test Scenarios (verify post-implementation)

| # | Scenario | Expected |
|---|----------|----------|
| 1 | India farm, farmer anywhere | Activities/advice at 6:00 Asia/Kolkata |
| 2 | USA farm, farmer in India | 6:00 America/New_York, not IST |
| 3 | UTC-midnight crossing | Each farm's "today" is its own calendar date (backend + Flutter) |
| 4 | Multi-farm different tz | Independent per-farm firing |
| 5 | Farm local midnight | Dashboard date = farm-local date |
| 6 | Sunrise/sunset | Correct farm-local wall clock (offset-bearing payloads) |
| 7 | No double conversion | Weather times never shifted twice |
| 8 | Farm-local crop age | Age computed from farm-local date |
| 9 | DST fall-back (ambiguous 01:30) | Deterministic single UTC instant (covered in `timezone_utils` tests) |
| 10 | DST spring-forward (02:30 gap) | Never emitted; post-gap shift (covered in tests) |
| 11 | Scheduler restart / Render sleep | No permanently orphaned farms; catch-up policy explicit |
| 12 | Duplicate-worker prevention | No duplicate notifications under >1 worker |
| 13 | Notification scheduling | Farm-local wall-clock → correct UTC instant delivered |
| 14 | FCM push for scheduled advice | Scheduler-created notification reaches devices (currently does NOT) |
| 15 | Farm coordinate/timezone change | Recomputed + persisted; next run uses new tz |
| 16 | Farm deletion | Stops notifications/advisories for that farm |
| 17 | Completed crop season | No dangling jobs |
| 18 | Invalid/missing tz / no coords | Never silent fallback; documented skip + backfill target |

---

## 10. Implementation Plan (pending approval)

> Phase 01/02 **DONE** in working tree (verified: 48 tz-utils tests, resolver tests, farm service/schema tests, migration at head, backfill dry-run 5/6). **Not** migrated/deployed. No APK built.

| Phase | Scope | Status |
|-------|-------|--------|
| 01 | Timezone column + resolver + farm wiring + backfill + Flutter model | ✅ **DONE (working tree)** — awaiting your approval to migrate/commit |
| 02 | `app/core/timezone_utils.py` + tests (DST-safe conversions, freeze-clock) | ✅ **DONE (working tree)** |
| 03 | Farm-local date plumbing: replace `date.today()`/`datetime.now(UTC).date()` across activity/advisor/crop_season/crop_stage/dashboard/AI-context with `farm_today()`-style accessors | Pending |
| 04 | Per-farm scheduling: single UTC dispatcher (or tz-aware cron jobs) firing each farm at its local 6:00 (`next_local_occurrence`) | Pending |
| 05 | Scheduler durability: `SQLAlchemyJobStore` + `misfire_grace_time`/`coalesce`, or external cron/worker on Render | Pending |
| 06 | Season handling beyond India (validate `seasons.py` mapping vs non-India farms) | Pending |
| 07 | Notification scheduling: `scheduled_at` + UTC-instant delivery + tz display; wire scheduler advice through push (`create_notification`) if push intended | Pending |
| 08 | Flutter: prefer farm-local "today"/wall-clock over `DateTime.now()`; show tz abbreviation | Pending |
| 09 | Regression suite for scenarios 1–18 | Pending |
| 10 | Migrate + backfill production (separate runbook, Supabase) | Pending — **explicitly deferred** |

**Recommended dispatch architecture (Phase 04).** Prefer a **single UTC-dispatcher cron** (Compute "7:00" style UTC tick; per farm compute `next_local_occurrence(tz, hour=6)` in UTC and skip farms not yet due, or schedule tz-aware one-off jobs) over N cron jobs — simplest to keep idempotent with one process and one `job_id`, and needs no per-farm job store.

---

## Affected files (exact references)

**Backend**
- `app/modules/scheduler/jobs.py:85-92` — global 6:00 cron, no tz arg; `app/main.py:21-32` wiring
- `app/modules/scheduler/service.py:138-149` — scheduler bypasses push path; `:171-175` UTC cleanup (OK)
- `app/modules/notifications/service.py:36-77` — only push path; `:63` `send_push_notification`
- `app/modules/notifications/fcm_service.py` — multicast + stale-FID cleanup, `is_local_test` guard
- `app/modules/notifications/models.py` — no `scheduled_at`
- `app/modules/activity/service.py` (689-785, 1145, 1200, 1388-1452) — server-local `date.today()`
- `app/modules/advisor/service.py:72,78`; `app/modules/crop_season/service.py:641,778`; `app/modules/crop_stage/service.py:279,756,852,951`
- `app/modules/dashboard/service.py:85,612`; `app/modules/ai_engine/context_builder.py:83,196`; `app/modules/ai_engine/recommendation_context_builder.py:77,103`; `app/modules/crop_recommendation/parser.py:28`
- **DONE (working tree):** `app/modules/farm/models.py` (timezone col), `app/modules/locations/timezone_resolver.py`, `app/core/timezone_utils.py`, `app/modules/farm/service.py` (resolve on create/update), `app/modules/farm/schemas.py`, migration `2caccd8121c9`, `scripts/backfill_farm_timezones.py`
- **Correct as-is:** `identity/jwt.py:23`, password_reset/*, chat/*, weather/provider*.py:431/:251, `scheduler/service.py:173`

**Flutter**
- `home_tab.dart:222` (device-local dashboard date), `home_tab.dart:2760-2772` + `weather_detail_screen.dart:810-835` (offset-aware — OK)
- `add_crop_screen.dart:898`, `crop_create_screen.dart:70`, `crop_detail_screen.dart:214,237` (device date defaults)
- `weather/data/models/weather_model.dart` (parsing contract risk)
- `farm/data/models/farm_model.dart` — `timezone` field present (Phase 01), unused for display yet

**Config**
- `render.yaml` — single web service, in-process scheduler, no worker/durability
- `backend/pyproject.toml` — `timezonefinder>=7.0.0` added (Phase 01)

---

## Conclusion

The farm-local timezone foundation **(Phase 01/02)** is implemented and tested in the working tree and **has not been migrated, committed, deployed, or built into an APK**. It deliberately ships strict, explicit policies (no silent fallback, backend-authoritative tz, DST-safe conversions) so the remaining work is safe to route through it.

Still outstanding — **two Critical** behavioral defects (global 6:00 UTC scheduler; server-local agricultural calendar), **one High** push-delivery wiring gap (scheduled advice never reaches FCM), **one High** durability risk (in-process scheduler on single Render web service), and **two Medium** client-side issues (device-local dashboard date, no notification scheduling/display). These are adoptable in Phases 03–08 on approval.

**STOP.** Awaiting approval before: migrating `farms.timezone`, committing/pushing, running production backfill, building the APK, or implementing Phases 03–08.
