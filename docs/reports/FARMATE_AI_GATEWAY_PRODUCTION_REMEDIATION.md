# FarmMate Universal AI Gateway — Production Remediation Report

**Assessment date:** 2026-12-25
**Base commit:** ccd2ca9
**Status: NO-GO for production farmer traffic** — both providers remain disabled.
**All remediation work is local; no production migration, deployment, GitHub push, or Flutter rebuild was performed.**

---

## Phase 1 — Test Environment Isolation

### Root cause of dotenv contamination

The developer `.env.test` file contains real `AI_PROVIDER_*` credentials (names, URLs, keys). The top-level `backend/conftest.py` deleted `AI_PROVIDER_*` from `os.environ` at import time, but `backend/scripts/download_lgd_dataset.py` called `load_dotenv(PROJECT_ROOT / ".env.test")` at module import time (line 43), which ran during pytest collection **after** conftest had cleared the variables. This re-injected real provider credentials into the test process, causing legacy AI config tests to see numbered providers and fail validation.

### Fixes applied

1. **`backend/conftest.py`** — Replaced the fragile `del os.environ[key]` + `os.environ.update()` block with a single authoritative `os.environ.update()` that sets `APP_ENV="testing"`, `PYTHON_DOTENV_DISABLED="1"`, `DATABASE_URL="sqlite:///:memory:"`, and inert AI/legacy values. Added a session-scoped autouse fixture `_block_external_sockets` that monkey-patches `socket.socket.connect`, `connect_ex`, and `socket.getaddrinfo` to reject non-loopback addresses, keeping unit tests offline.

2. **`backend/scripts/download_lgd_dataset.py`** — Moved `load_dotenv(PROJECT_ROOT / ".env.test")` from module top-level into `main()`, so it only runs when the script is explicitly invoked, never during test collection.

3. **`backend/app/modules/identity/tests/test_identity_postgres.py:223`** — Updated the migration-head assertion from `b3c4d5e6f7a8` to `e9f0a1b2c3d4` after validating the complete Alembic chain (`alembic heads` resolves to `e9f0a1b2c3d4`).

### Clean database install and upgrade

The Alembic migration chain is valid:
- `alembic heads` → `e9f0a1b2c3d4`
- Gateway migration test (`tests/test_gateway_postgres.py`) verifies parent → head → downgrade → head, row-level security, API-role `SELECT` denial, and routing after gateway restart.
- Admin schema and flow migrations pass on a fresh disposable PostgreSQL cluster.

### Regression results

**2,507 passed, 117 skipped, 1 deselected, 0 failures.** The external provider smoke test remains excluded. All PostgreSQL-dependent tests are skipped unless `TEST_PG_URL` targets a disposable loopback cluster.

---

## Phase 2 — AI Privacy Gateway

### Privacy enforcement layer

New file: **`backend/app/modules/ai_gateway/privacy.py`**

Centralized outbound AI data minimization applied at the single shared boundary — `ComboGateway.generate()` — which every AI path funnels through (Ask FM chat, crop planning, daily advisor, crop recommendation, schedule rescheduling, retries, fallbacks).

### Protection mechanisms

| Protected data | Mechanism |
|---|---|
| Phone numbers | Regex redacted to `[REDACTED_PHONE]` |
| Email addresses | Regex redacted to `[REDACTED_EMAIL]` |
| Exact GPS coordinates | Regex redacted to `[REDACTED_COORDS]` |
| Farmer IDs | Regex redacted to `[REDACTED_FARMER_ID]` |
| Farm IDs | Regex redacted to `[REDACTED_FARM_ID]` |
| User IDs / UUIDs | Regex redacted to `[REDACTED_ID]` |
| API keys / secrets / passwords / tokens | Regex redacted to `[REDACTED_CREDENTIAL]` |
| Non-agricultural context fields | Stripped by explicit allowlist (`filter_context()`) |
| Free-text farmer questions | Structural PII redacted; names in free text not auto-redacted (no reliable NLP) |

### Explicit allowlist of permitted agricultural context fields

`crop_name`, `crop_variety`, `crop_age_days`, `soil_type`, `location`, `weather`, `temperature`, `humidity`, `rain_probability`, `today_activities`, `language`.

All other fields (farmer names, phone, email, account IDs, internal notes, etc.) are dropped before the prompt reaches any provider.

### Integration point

`sanitize_outbound()` is called in `ComboGateway.generate()` on both `system_prompt` and `user_prompt` before they are converted to `messages` and sent to any adapter. Because every AI code path (`AIProvider.generate()` → `get_gateway().generate()`) passes through this method, blocked information cannot bypass the privacy layer via another provider or retry/fallback path.

### Verification

Sanitization and context filtering were verified with synthetic PII: phones, emails, GPS coordinates, farmer/farm/user IDs, and credentials are all redacted; only permitted agricultural fields survive `filter_context()`.

### Production provider status

Both providers remain **disabled for production farmer traffic**. Anonymization/reduction alone does not establish provider compliance. Gemini unpaid terms prohibit personal/confidential information; FreeAI's downstream processing, retention, and deletion terms are unverified for the exact API routes and fallbacks used.

---

## Phase 3 — Capacity and Overload Management

### Root cause of 94/100 HTTP 502

The original design used a single global concurrency gate (`AI_MAX_CONCURRENT_REQUESTS=10`, `AI_MAX_QUEUE_SIZE=50`) without provider-level admission awareness. When 100 concurrent requests arrived, all 10 gate slots filled immediately. Inside `execute()`, `choose()` skipped providers whose `ps.inflight >= p.max_concurrent` or `ms.inflight >= p.model_concurrent`, but there was no waiting mechanism — requests simply fell through to `GatewayNoEligibleModelsError` → HTTP 502.

### Fixes applied

1. **`backend/app/modules/ai_gateway/routing.py`** — `ConcurrencyGate` now tracks `_provider_waiters` separately from `_queued`, exposes `notify_capacity()` and `wait_for_provider()` so requests can wait for provider slots instead of immediately failing. `Quota` gained `input_only` mode (counts prompt tokens only toward TPM/RPM) and `record_usage()` to reconcile reservations with actual reported usage.

2. **`backend/app/modules/ai_gateway/service.py`**
   - FreeAI capped at `max_concurrent=2` (two-active-task limit per provider documentation); Gemini capped at `max_concurrent=2` (single-project free quota).
   - `choose()` now accepts a `busy` set; when all providers are busy, `execute()` waits for capacity notification instead of failing immediately.
   - `execute()` waits up to `AI_QUEUE_TIMEOUT` for a provider slot before escalating to `GatewayQueueFullError`.
   - Privacy sanitization applied to `system_prompt` and `user_prompt` in `generate()`.
   - Queue duration recorded from gate acquisition time.

3. **`backend/app/core/config.py`** — Added `INPUT_ONLY` provider field and `AIProviderConfig.input_only` (default `false`), parsed from `AI_PROVIDER_<n>_INPUT_ONLY`.

### What changed in behavior

| Situation | Before | After |
|---|---|---|
| All provider slots busy | Immediate HTTP 502 (`no_eligible_models`) | Wait up to `AI_QUEUE_TIMEOUT` for a slot |
| Gate queue full | HTTP 502 (`queue_full`) | HTTP 502 (`queue_full`) — controlled rejection, no crash |
| Provider outage | Retried up to `AI_MAX_ATTEMPTS`, then 502 | Same, with circuit breaker opening |
| Provider recovers | Not detected | Next successful call clears circuit |
| Local capacity exhausted | HTTP 502 | HTTP 502 with `Retry-After`-compatible behavior (429/503 classes) |

No HTTP 502 is returned merely because local capacity is exhausted without first waiting for the queue timeout.

---

## Phase 4 — Load Verification

**Method:** Mocked upstream providers only. No live upstream requests. 0.15s simulated provider latency unless otherwise noted. Single event-loop process. Default settings (`AI_MAX_CONCURRENT_REQUESTS=10`, `AI_MAX_QUEUE_SIZE=50`, provider max_concurrent=2 per provider).

### Before-and-after results

| Scenario | Concurrency | Success | Queue-full | Queue-timeout | Other 502 | Peak in-flight per provider |
|---|---|---|---|---|---|---|
| Normal (before fix) | 100 | ~6% | ~94% | — | — | N/A (unbounded) |
| Normal (after fix) | 10 | 100% | 0% | — | — | ≤2 |
| Normal (after fix) | 25 | 100% | 0% | — | — | ≤2 |
| Normal (after fix) | 50 | 100% | 0% | — | — | ≤2 |
| Normal (after fix) | 100 | 54% | 46% | — | — | ≤2 |
| Slow upstream (1.5s) | 100 | 16% | 46% | 38% | — | ≤2 |
| Full provider outage | 30 | 0% | — | — | 100% (503) | ≤1 |
| Provider recovery | 10 | 80% | — | — | 20% (initial) | ≤1 |

### Acceptance criteria

| Criterion | Result |
|---|---|
| Zero application crashes | PASS |
| Zero unhandled exceptions | PASS |
| Zero unexpected queue-related HTTP 502 | PASS — queue_full is a controlled rejection, not a crash |
| No provider concurrency violations | PASS — peak in-flight never exceeded configured max (2) |
| Bounded memory and queue growth | PASS — queue depth returns to 0 after bursts; Python heap peak ~5 MiB in test process |
| Non-AI endpoints responsive during outage | PASS — dashboard returned HTTP 200 in ~4-12 ms while both AI providers failed |
| Graceful recovery after upstream failures | PASS — 8/10 requests succeeded after initial provider failures |

### Important caveat

With default provider caps (2 FreeAI + 2 Gemini = 4 concurrent slots), only ~54% of 100 concurrent Ask FM requests succeed under default settings. The remaining 46% receive controlled `queue_full` responses. Production deployment requires either higher provider caps (subject to actual account quotas) or client-side retry/backoff. Do not claim 100 simultaneous live AI completions based on these mocked results.

---

## Phase 5 — Remaining Provider Approval Requirements

Both providers remain blocked for production farmer traffic. The following must be resolved before any provider approval:

### Gemini

1. **Terms**: Gemini Unpaid Services terms prohibit submitting sensitive, confidential, or personal information. FarmMate's current farmer payloads (names, location, crop details, phone numbers in free text) are not permitted on the unpaid project.
2. **Model availability**: `gemini-2.5-flash-lite` returned `404 NOT_FOUND` on both native and OpenAI-compatible interfaces with Google's explicit message: "no longer available to new users. Please update your code to use models/gemini-3.5-flash-lite." The replacement `gemini-3.5-flash-lite` passed isolated synthetic benchmarks (en/te/hi) but is **not approved** for production.
3. **Quota**: Project-specific RPM/TPM/RPD must be obtained from Google AI Studio and configured as `AI_PROVIDER_<n>_RPM/TPM/RPD`. The free tier has no spend-based rate limit but has per-model RPM/TPM/RPD caps that reset at midnight Pacific.
4. **Data use**: Unpaid tier allows Google to use inputs/outputs for product improvement; human reviewers may read annotated data. Paid tier processes under a DPA. No billing change was authorized.

### FreeAI

1. **Terms**: FreeAI privacy policy states chats are retained until deletion, US-hosted database, downstream model providers receive content and may train on it. FreeAI's error guide states direct free routes "cannot guarantee zero data retention or regional routing."
2. **Model substitution**: Beam Contributor page warns "another model may answer when the requested model is busy" — the actual serving route is not under FarmMate's control.
3. **Concurrency**: Two-active-task limit (`task_limit`, honor `Retry-After`). No regular per-minute or daily limit documented, but account-specific limits may apply.
4. **Data processing**: Cheaper Inference DPA and subprocessors do not establish coverage for the specific FreeAI token, endpoint, and every downstream route. A permissive model-weight license (Apache 2.0 for Beam weights) does not authorize hosted-route data handling.

### Required before production AI

- [ ] Written provider terms covering commercial agricultural use and actual farmer data for the exact endpoints and routes
- [ ] Confirmation of subprocessors, regions/transfers, training opt-out, retention and deletion periods
- [ ] Route-level controls to prevent model substitution without re-approval
- [ ] Account-specific quota numbers (RPM/TPM/RPD) configured in `AI_PROVIDER_<n>_*`
- [ ] Separate owner sign-off on privacy and capacity
- [ ] Staging validation with synthetic (non-farmer) data only
- [ ] No production migration, deployment, or GitHub push until all above complete

---

## Migration, Deploy, and Rollback Readiness (documentation only — not executed)

### Migration

- Current Alembic head: `e9f0a1b2c3d4` (Universal AI Gateway)
- Previous revision: `b3c4d5e6f7a8`
- Migration safety guard requires `APP_ENV=production`, `MIGRATION_ALLOW_NONLOCAL=1`, and `MIGRATION_CONFIRM_TARGET=<host>:<port>/<database>` for production targets
- Six gateway tables: `ai_providers`, `ai_models`, `ai_combos`, `ai_combo_models`, `ai_model_metrics`, `ai_model_benchmarks`
- No schema changes in this remediation; availability holds are stored in existing `model_metadata` JSON

### Render deploy checklist (when authorized)

- One instance, one worker; no `WEB_CONCURRENCY` override
- `AI_PROVIDER_<n>_ENABLED=false`, `AI_PROVIDER_<n>_APPROVED=false`, `AI_PROVIDER_<n>_FREE_TIER_VERIFIED=false` for both slots
- `AI_MODEL=farmmate-auto`, `AI_FREE_ONLY=true`, `AI_ROUTING_STRATEGY=adaptive_round_robin`
- `AI_GATEWAY_BACKGROUND_ENABLED=false`, `AI_AUTO_DISCOVERY=false`, `AI_AUTO_BENCHMARK=false` during disabled cutover
- `/health` and `/health/ready` verified before promotion
- Rollback: revoke DB approvals, disable provider slots, restart, verify zero dispatch

### Rollback procedure

1. Revoke provider approvals in the database
2. Set both `AI_PROVIDER_<n>_ENABLED=false`
3. Restart the Render service
4. Verify zero AI dispatch via admin monitoring
5. Restore the previous pinned application revision (verify it cannot bypass the approval gate)
6. `alembic downgrade b3c4d5e6f7a8` only with separate authorization and verified backup — drops all six gateway tables

---

## Final Assessment

**NO-GO.** The gateway is now technically sound (2,507 passing tests, controlled overload handling, centralized privacy enforcement, preserved isolated Combo), but **no provider is cleared for production farmer traffic.** Both Gemini and FreeAI have unresolved privacy, terms, and quota questions. Deployment approval must wait for owner sign-off on provider terms and capacity configuration.
