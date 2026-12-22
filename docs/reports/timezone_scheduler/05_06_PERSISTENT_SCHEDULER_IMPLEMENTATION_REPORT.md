# Phase 05 & 06 — Persistent Scheduler & Farm-Local Scheduled Jobs: Implementation Report

**Status:** implemented against local PostgreSQL, verified (backend pytest 1728 passed; Flutter analyze 0 errors).
**Date:** 2026-12-07
**Scope:** replaces the legacy global 6 AM APScheduler cron with a UTC dispatcher backed by PostgreSQL. No Phase 07 (FCM) or Phase 08 (production hosting) work was performed.

---

## 1. Executive summary

Every farm now runs its daily jobs at farm-local wall-clock times (05:45 weather refresh, 05:50 crop-activity evaluation, 06:00 AI advisory) regardless of where the farm's owner is located, because the scheduler stores **UTC instants** computed from the farm's IANA timezone (`farms.timezone`).

The previous implementation used a single global 6 AM cron in `app/modules/scheduler/jobs.py` (APScheduler `MemoryJobStore`), which ran every job at the server's local hour. That is gone. The new system:

- Polls PostgreSQL every `SCHEDULER_INTERVAL_SECONDS` (default 60 s) — **PostgreSQL is the source of truth**, not an in-memory job store.
- Uses atomic row claiming (`SELECT … FOR UPDATE SKIP LOCKED`) so multiple uvicorn workers can run safely.
- Bounds retries (1 / 5 / 15 minutes) — a run fails permanently only after 4 attempts.
- Recovers stale RUNNING executions (worker crash / lost lease) on the next tick.
- Keeps notification behavior unchanged; the existing FCM delivery path is **not** modified (documented in §8).

---

## 2. Design overview

```
                        ┌────────────────────────────┐
  farm created / tz    │  reconcile_farm_schedules   │
  changed / deleted ──▶│  (scheduled_jobs rows)      │
                        └─────────────┬──────────────┘
                                      ▼
  ┌─────────────────────────────────────────────────────────────┐
  │ Dispatcher loop (asyncio, one per process)                  │
  │  every 60 s:                                                │
  │  1. ensure global maintenance job exists (UTC 06:00)        │
  │  2. recover stale RUNNING executions (leased expired)       │
  │  3. generate runs for due schedules (idempotent)            │
  │  4. claim batch (SKIP LOCKED) → mark RUNNING + lease        │
  │  5. execute each run with lease renewal + fencing token      │
  └─────────────────────────────────────────────────────────────┘
                                      │
                                      ▼
                    ┌──────────────────────────────┐
                    │ scheduled_job_executions      │
                    │ status/attempts/retry_at/     │
                    │ lease/worker/claim_token      │
                    └──────────────────────────────┘
```

**Key invariants**

| Property | Mechanism |
|---|---|
| No duplicate runs | unique `idempotency_key` (`{job_type.lower()}:{farm_id or 'global'}:{farm_local_date}`); `IntegrityError` races are swallowed |
| No lost jobs after restart | state lives in PostgreSQL; the dispatcher rebuilds its view every tick |
| No double execution | `FOR UPDATE SKIP LOCKED` claim; fencing token gates finalization |
| No infinite retries | `MAX_ATTEMPTS = 4`, backoff 1/5/15 min |
| Farmer-visible idempotency | one notification per farmer per type per farm-local day (see §6) |

---

## 3. Data model (migration `f0b9c2d4e6a8`)

### `scheduled_jobs` — schedule definitions

| column | notes |
|---|---|
| `id` | UUID PK |
| `farm_id` | nullable; FK → `farms.id` ON DELETE CASCADE (null = global job) |
| `job_type` | `WEATHER_REFRESH` / `CROP_ACTIVITY_EVALUATION` / `DAILY_AI_ADVISORY` / `GLOBAL_EXPIRED_SESSION_CLEANUP` |
| `status` | `ACTIVE` / `PAUSED` / `DISABLED` |
| `timezone_id` | IANA tz (nullable — global job uses UTC) |
| `local_hour`, `local_minute` | farm-local time of day |
| `next_run_at` | **UTC** instant of the next occurrence |
| `recurrence` | `DAILY` (only recurrence implemented) |

Unique `(farm_id, job_type)`; indexes on `next_run_at`, `farm_id`.

### `scheduled_job_executions` — run records

| column | notes |
|---|---|
| `job_id` | FK → `scheduled_jobs.id` ON DELETE CASCADE |
| `job_type`, `farm_id` | denormalized so the dispatcher needs no joins |
| `scheduled_for` | the UTC instant this run was scheduled for |
| `idempotency_key` | unique; `{job_type}:{farm_id|global}:{farm_local_date}` |
| `status` | `PENDING` → `RUNNING` → `SUCCEEDED` / `SKIPPED` / `RETRY_PENDING` / `FAILED` |
| `attempts`, `max_attempts` | `max_attempts = 4` |
| `claimed_at`, `lease_expires_at`, `worker_id`, `claim_token` | lease + fencing |
| `started_at`, `finished_at`, `error_message`, `retry_at` | diagnostics / retry scheduling |

Index on `(status, retry_at)` (claim eligibility), `(job_id, scheduled_for)`.

The migration is authored for PostgreSQL (UUID columns, `now()` defaults, check constraints). It was applied to the **local test database only** — never to production (see §9).

---

## 4. Generation: due schedules → executions

`dispatcher_tick()` runs `get_due_schedules(db, now, limit=SCHEDULER_MAX_GENERATE_PER_TICK)` and decides per schedule:

```
local_date = to_local_date(schedule.next_run_at, schedule.timezone_id or "UTC")
today      = local_today(schedule.timezone_id or "UTC")

if local_date < today:                       → missed → skip + advance (never replay stale days)
elif execution_exists(key):                  → duplicate → advance only
else:                                        → create execution (PENDING) + advance
```

- **Missed-run policy (explicit catch-up decision):** a run whose local date is *before* today is skipped and the schedule advances to the next occurrence. Stale agricultural days (weather/advisory for a past day) are never replayed. A run that is simply *late* on the same day still executes.
- **Determinism:** all `next_local_occurrence()` calls for a schedule use the same injected `now`, so racing workers compute identical next runs.
- **Duplicate race:** the unique key makes `INSERT` fail on collision; the loser advances the schedule and moves on.

---

## 5. Claiming, leases, fencing, retries

### Claim

```sql
UPDATE scheduled_job_executions
SET status='RUNNING', claimed_at=:now, lease_expires_at=:now+:lease,
    worker_id=:worker, claim_token=gen_random_uuid(), started_at=:now,
    attempts=attempts+1
WHERE id IN (
  SELECT id FROM scheduled_job_executions
  WHERE status IN ('PENDING','RETRY_PENDING')
    AND (retry_at IS NULL OR retry_at <= :now)
  ORDER BY scheduled_for
  LIMIT :batch
  FOR UPDATE SKIP LOCKED
)
RETURNING *;
```

- `SKIP LOCKED` guarantees disjoint claims across workers; `LIMIT :batch` (default 10) bounds each tick's work.
- A `RETRY_PENDING` execution is only claimable once `retry_at <= now`.

### Lease & fencing

- `lease_expires_at = now + SCHEDULER_LEASE_SECONDS` (default 300 s).
- While a handler runs, a background task renews the lease every `SCHEDULER_LEASE_RENEW_SECONDS` (default 60 s).
- `finalize_execution(claim_token=…)` requires the token assigned at claim time. A stale worker (fence rejected) gets `None` back, its result is dropped, and the execution remains RUNNING until the lease expires and `recover_stale_running` requeues it as `RETRY_PENDING`.

### Retries

| failure # | action |
|---|---|
| 1 | `RETRY_PENDING`, `retry_at = finish + 1 min` |
| 2 | `RETRY_PENDING`, `retry_at = finish + 5 min` |
| 3 | `RETRY_PENDING`, `retry_at = finish + 15 min` |
| 4 | `FAILED` (with `error_message`) |

### Recovery

`recover_stale_running()` marks `RUNNING` executions whose lease expired (or whose worker died) as `RETRY_PENDING` with `retry_at = now + STALE_RECOVERY_RETRY_MINUTES (1 min)` — bumping `attempts` again so a permanently wedged job eventually fails rather than looping forever.

---

## 6. Job handlers & idempotency

| job | farm-local time | behavior | skip conditions |
|---|---|---|---|
| `WEATHER_REFRESH` | 05:45 | fetch weather via `WeatherService.get_current_weather` (cached, bounded retries) | farm missing / no coordinates |
| `CROP_ACTIVITY_EVALUATION` | 05:50 | if the farm has an active crop with activities today, create one SYSTEM notification ("Today's Crop Activities") | no active crop / no activities |
| `DAILY_AI_ADVISORY` | 06:00 | build per-farm `AIContext` (farm location, weather, crop age, today's activities) → `AdvisorPlanner.generate_daily_advice` → one AI_ADVISOR notification | no active crop / no coordinates |
| `GLOBAL_EXPIRED_SESSION_CLEANUP` | UTC 06:00 | `delete_expired_sessions` | — |

**Notification idempotency:** each handler first checks `NotificationRepository.get_by_farmer_and_type_since(farmer_id, type, since=farm_local_midnight)`; if a notification of that type already exists for this farmer today, the handler records the run as `SUCCEEDED` without creating a second notification. This makes lease-fence re-runs safe at the side-effect level.

**Documented divergence from legacy behavior:** the legacy manual `POST /scheduler/run` path (kept intact) selects the farmer's *primary farm* for advisories, because it is farmer-centric. The persistent per-farm schedule produces advisories for *each* farm, keyed by that farm's local day — this is intentional and was chosen because per-farm schedules otherwise produce wrong advice for multi-farm farmers.

---

## 7. Lifecycle reconciliation

`reconcile_farm_schedules(db, farm, previous_timezone=None)` is called from `app/modules/farm/service.py`:

| event | behavior |
|---|---|
| farm created (with tz) | create the 3 ACTIVE schedules |
| farm created (no tz) | no schedules |
| timezone changed | recompute `next_run_at` for all schedules |
| timezone removed | pause schedules (`PAUSED`) |
| farm deleted | `ON DELETE CASCADE` removes schedules + executions |
| idempotent re-run | no-op (already-existing schedules are preserved) |

---

## 8. Startup / lifecycle / safety

- `app/main.py` lifespan starts `start_scheduler()` and stops with `stop_scheduler()`.
- `jobs.start_scheduler()` builds a `Dispatcher` (asyncio loop; catches per-tick exceptions; idempotent; safe to call twice).
- **Hard safety guard:** the dispatcher never starts when `settings.is_local_test` or `APP_ENV == "testing"` — local dev/test environments never run background jobs against their DB.

### Settings (in `app/core/config.py`)

| setting | default |
|---|---|
| `SCHEDULER_INTERVAL_SECONDS` | 60 |
| `SCHEDULER_MAX_GENERATE_PER_TICK` | 200 |
| `SCHEDULER_BATCH_SIZE` | 10 |
| `SCHEDULER_MAX_CONCURRENCY` | 4 |
| `SCHEDULER_LEASE_SECONDS` | 300 |
| `SCHEDULER_LEASE_RENEW_SECONDS` | 60 |

### Observability

`GET /scheduler/diagnostics` (auth required) returns:

```json
{
  "dispatcher_running": true,
  "last_tick_at": "2026-12-07T09:30:00Z",
  "worker_id": "scheduler-<host>-<pid>",
  "executions": { "PENDING": …, "RUNNING": …, "SUCCEEDED": …, "RETRY_PENDING": …, "FAILED": …, "SKIPPED": … },
  "schedules": { "ACTIVE": …, "PAUSED": …, "DISABLED": … },
  "stale_running": 0,
  "retry_delays_minutes": [1, 5, 15],
  "max_attempts": 4
}
```

Aggregate counts only — no per-farm data exposed.

---

## 9. Testing

New PostgreSQL regression suite: `backend/app/modules/scheduler/tests/test_persistent_scheduler.py` — 37 tests against a real local PostgreSQL (schema `scheduler_test`, dropped/recreated per test):

- **Scheduling/generation:** UTC instant ↔ farm-local time; cross-timezone (Kolkata vs New York) instants; execution creation with key; idempotency; schedule advance; same-day-late vs prior-day-missed; global UTC job; paused schedules skipped.
- **Claiming/concurrency/lease/fencing:** identity+attempts on claim; no re-claim; disjoint concurrent claims (threaded, 20 rows, 2 workers); retry eligibility by `retry_at`; stale-run recovery; lease renewal; wrong-token finalize rejected.
- **Retries:** backoff schedule (1/5/15); first-failure → RETRY_PENDING; exhaustion → FAILED; success → SUCCEEDED; skip outcome → SKIPPED.
- **Business ops:** weather uses farm coords; skips without coords; advisory notification created; advisory skipped without active crop; activity notification created; activity skipped without active crop; session cleanup; advisory notification idempotent same day.
- **Lifecycle:** create → 3 schedules; timezone change recomputes; no timezone → none; timezone removed → paused; delete cascades; reconcile idempotent.

Also updated: `test_scheduler_jobs.py` (start/stop/idempotence/no-op-in-testing) and `test_scheduler_router.py` (+ diagnostics endpoint tests).

**Verify/run:** `export APP_ENV=test && .venv/Scripts/python -m pytest app` (full backend suite; 1728 passed — 1 pre-existing unrelated FCM test failure, see below) — `flutter analyze`/`flutter test` for mobile (0 analyze errors).

**Pre-existing unrelated failure:** `app/modules/notifications/tests/test_fcm_service.py::test_delivery_returns_invalid_fids` fails at HEAD before this phase (the `settings.is_local_test` early-return added by the fail-closed env-isolation commit bypasses the mocked delivery). `fcm_service.py` is unmodified by this phase; FCM delivery behavior is preserved.

---

## 10. Environment / run notes

- Local test DB: `postgresql+psycopg://test:<redacted>@localhost:5432/test_db` (from `backend/.env.test`).
- `APP_ENV=test` must be exported when running alembic/python from a shell; config then loads `.env.test` first (local DB wins over `.env`).
- Alembic: `current` = `f0b9c2d4e6a8 (head)` on the local test DB; migration was **not** run anywhere else.

---

## 11. Out of scope / not done (per instruction)

- Phase 07 FCM push delivery: not implemented; existing behavior preserved (see §8 of this report).
- Phase 08 production hosting: not started.
- No production Supabase access, no production migrations, no commits/pushes/deploys.
- All pre-existing uncommitted working-tree changes are preserved.
