# Scheduler Operations Runbook (Phase 05/06)

Operational guide for the persistent, PostgreSQL-backed scheduler introduced in Phase 05/06. For implementation details see `05_06_PERSISTENT_SCHEDULER_IMPLEMENTATION_REPORT.md`.

---

## 1. What runs where

| job | cadence | timezone basis |
|---|---|---|
| weather refresh | daily 05:45 | farm-local (`farms.timezone`) |
| crop-activity evaluation | daily 05:50 | farm-local |
| daily AI advisory | daily 06:00 | farm-local |
| expired-session cleanup | daily 06:00 | UTC (global) |

Every uvicorn worker runs its own dispatcher loop. It is safe (and expected) to run multiple workers: claims are disjoint via `FOR UPDATE SKIP LOCKED`, finalization is fenced by claim tokens, and side effects (notifications) are idempotent per farmer per day.

---

## 2. Configuration

All in environment / `app/core/config.py` (defaults shown):

| variable | default | meaning |
|---|---|---|
| `SCHEDULER_INTERVAL_SECONDS` | 60 | dispatcher poll interval |
| `SCHEDULER_MAX_GENERATE_PER_TICK` | 200 | due schedules processed per tick |
| `SCHEDULER_BATCH_SIZE` | 10 | executions claimed per tick |
| `SCHEDULER_MAX_CONCURRENCY` | 4 | concurrent handler runs per worker |
| `SCHEDULER_LEASE_SECONDS` | 300 | execution lease duration |
| `SCHEDULER_LEASE_RENEW_SECONDS` | 60 | lease renewal heartbeat |

Sizing notes:
- More workers → more claimed executions per tick (workers don't compete destructively).
- For very large farm fleets, raise `MAX_GENERATE_PER_TICK` before lowering `INTERVAL_SECONDS`.
- Lower `MAX_CONCURRENCY` if handlers are I/O-bound against external APIs (weather/AI) and you want to rate-limit.

---

## 3. Safety behavior

- The dispatcher **never starts** when `APP_ENV` is `testing`/`test` (`settings.is_local_test` or `APP_ENV == "testing"`). In those environments `start_scheduler()` is a no-op.
- A misconfigured timezone pauses the farm's schedules (never crashes the dispatcher).
- A farm without coordinates is skipped by weather/advisory handlers (recorded `SKIPPED`).

---

## 4. Monitoring

### Built-in endpoint

`GET /scheduler/diagnostics` (authenticated) — aggregate counters only:

```json
{
  "dispatcher_running": true,
  "last_tick_at": "2026-12-07T09:30:00Z",
  "worker_id": "scheduler-<host>-<pid>",
  "executions": { "PENDING": 5, "RUNNING": 0, "SUCCEEDED": 1000,
                  "RETRY_PENDING": 2, "FAILED": 3, "SKIPPED": 40 },
  "schedules": { "ACTIVE": 500, "PAUSED": 4, "DISABLED": 0 },
  "stale_running": 0,
  "retry_delays_minutes": [1, 5, 15],
  "max_attempts": 4
}
```

### Health signals

| signal | healthy | investigate if |
|---|---|---|
| `dispatcher_running` | true (in prod env) | false — loop died; see §7 |
| `last_tick_at` | within `2 × INTERVAL_SECONDS` | stale — loop wedged |
| `stale_running` | ~0 | >0 frequently — handler running past lease |
| `RETRY_PENDING` | backoff only | growing — external API failures |
| `FAILED` | ~0 | >0 — check `error_message` |
| `PENDING` | 0 (steady state) | >0 — worker count insufficient vs rate |

### SQL you'll actually use

```sql
-- Recent trouble (limit 50):
SELECT error_message, status, attempts, worker_id, retry_at, finished_at
FROM scheduled_job_executions
WHERE status IN ('FAILED','RETRY_PENDING')
ORDER BY finished_at DESC NULLS LAST
LIMIT 50;

-- Wedged but still RUNNING (lease expired):
SELECT id, job_type, worker_id, claimed_at, lease_expires_at
FROM scheduled_job_executions
WHERE status = 'RUNNING' AND lease_expires_at < now();

-- Farm schedules:
SELECT f.id AS farm_id, f.farm_name, s.job_type, s.status,
       s.timezone_id, s.local_hour, s.local_minute, s.next_run_at
FROM scheduled_jobs s
JOIN farms f ON f.id = s.farm_id
ORDER BY s.next_run_at;
```

---

## 5. Understanding states

```
PENDING ──claim──▶ RUNNING ──ok─────────▶ SUCCEEDED
                    │  └──handler skip──▶ SKIPPED
                    │  └──error─────────▶ RETRY_PENDING ──(backoff, re-claim)──▶ RUNNING
                    │                        (attempts 1..3)
                    └──lease expired──▶ RETRY_PENDING (recovery requeue)
                    └──4th failure──▶ FAILED
```

- `RETRY_PENDING` is claimable only when `retry_at <= now()`.
- `SKIPPED` is a *successful* outcome — the job was correctly not applicable (e.g. no active crop).
- `CANCELLED` is reserved for manual administration (not produced by the dispatcher).

---

## 6. Notification behavior (unchanged)

- The scheduler creates notifications exactly as before: one SYSTEM notification for crop activities, one AI_ADVISOR notification for advisories.
- Idempotency: at most one of each type per farmer per farm-local day. If a second run for the same day is retried, it records `SUCCEEDED` without creating a duplicate notification.
- FCM push delivery is **unchanged and documented as out of scope** (Phase 07). Until that phase, notifications are created in the DB and delivered via the existing path.

---

## 7. Failure modes & recovery

| failure | symptom | action |
|---|---|---|
| Dispatcher loop dead | `last_tick_at` stale; `dispatcher_running` false | restart the app/worker. The next loop rebuilds all state from PostgreSQL — nothing is lost |
| Worker crash mid-run | execution stuck `RUNNING` with expired lease | automatic: next tick requeues it as `RETRY_PENDING` (≤1 min later). No manual action |
| Fence lost after lease expiry | duplicate side effect risk | prevented: stale worker's `finalize` returns false and its result is dropped |
| External API (weather/AI) outage | `RETRY_PENDING` grows | automatic backoff 1/5/15 min; after 4 attempts `FAILED`. Resolve upstream; the next day's run is unaffected |
| Farm timezone becomes invalid | schedules `PAUSED` | fix `farms.timezone` (or re-set coordinates); `update_farm` reconciles on the next write |
| Run was missed (app down overnight) | schedule shows `next_run_at` advanced | intentional: stale local-days are skipped, never replayed ($see report §4). Same-day-late runs still execute |
| Duplicate execution | — | impossible: unique `idempotency_key`; racing inserts are resolved by advancing the schedule |

### Manual interventions (acceptable, low risk)

- **Cancel a stuck execution:** `UPDATE scheduled_job_executions SET status='CANCELLED' WHERE id='…' AND status='RUNNING';`
- **Force a retry now:** `UPDATE scheduled_job_executions SET retry_at=now() WHERE id='…' AND status='RETRY_PENDING';`
- **Pause/unpause a farm's schedules:** `UPDATE scheduled_jobs SET status='PAUSED' WHERE farm_id='…';` (the normal lifecycle path does this automatically on timezone removal.)

---

## 8. Deployment checklist (when Phase 08 happens)

1. Run migration `f0b9c2d4e6a8` against the target DB **after** review — it adds two tables and indexes.
2. Ensure `APP_ENV` in the runtime is a *production* value (never `testing`/`test`).
3. Set `SCHEDULER_*` settings as appropriate; start with defaults.
4. Roll → watch `GET /scheduler/diagnostics` for `dispatcher_running: true` and ticking `last_tick_at`.
5. Check 24 h later that `SUCCEEDED` count ≈ farms × 3 (+ global cleanup) and `FAILED` ≈ 0.
6. Multi-worker: confirm `worker_id` values differ and `RUNNING` never exceeds concurrency per worker.
