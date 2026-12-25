# Gateway V1 — local verification, 2026-12-24

**Release decision: BLOCKED.** Mocked behavior and actual provider eligibility are different checks. Only synthetic content was used for historical upstream probes. No live calls were made during the resumed verification.

## Results

| Check | Status | Evidence |
|---|---|---|
| Targeted gateway, facade, chat, advisor and admin checks | PASS | 177 passed, 1 warning, 93.83 s. This includes the fixes for the seven earlier failures. |
| Broader affected modules | PASS | 385 passed, 1 deselected, 1 warning (106.09 s), including alias, restart and routing distribution. |
| Final gateway, gateway admin and environment isolation | PASS | 133 passed, 1 warning, 17.03 s after the final discovery/benchmark gate change. |
| Configuration and admin security regression | PASS | 66 passed, 1 warning, after consolidating test environment isolation. Additional environment isolation run: 22 passed. |
| Earlier backend non-external regression | FAIL | 2492 passed, 19 failed, 117 skipped, 1 deselected. That run preceded registry fixes and collection isolation. The manual SMTP script was loading the developer `.env` on import during pytest collection; it now loads the file only when explicitly invoked to send a test email. |
| Intermediate backend non-external regression | FAIL | 2458 passed, 33 failed, 117 skipped, 1 deselected (370.25 s). This run started before the SMTP import fix and showed failures in environment-sensitive configuration tests, not the gateway routing and discovery tests. |
| Full test collection and provider environment isolation | PASS | 2607 tests collected, 1 external test deselected, no numbered provider settings imported; 13.42 s. |
| Environment-sensitive checks after full collection | PASS | 58 passed, 1 skipped, 2550 deselected, 1 warning (20.50 s) with full-repository collection and a test filter. |
| Final backend non-external regression | PASS | 2491 passed, 117 skipped, 1 deselected, 2 warnings (294.55 s). The opt-in disposable PostgreSQL migration was run separately and passed. |
| Migration on local test DB | PASS | Parent → head → parent → head; the earlier run used `test_db.public`, not the intended separate schema. Left at head. |
| Disposable PostgreSQL migration, permissions and restart | PASS | 1 passed, 51.25 s. PostgreSQL on a random loopback port: empty database → parent → head → parent → head. Compared table sets, verified RLS and denied table reads for the three simulated Supabase API roles, and routed a mocked request after recreating the gateway and connection pool. |
| FastAPI startup/shutdown | PASS | TestClient, isolated SQLite, scheduler disabled; `/health` and `/health/ready` both 200. No external reachability implied. |
| Scoped Ruff check | PASS | Gateway package and tests, gateway admin view, facade, its new tests/fixture and disposable PostgreSQL test. |
| Git hygiene | PASS | `git diff --check -- backend`; ignored local environment files. Exact-value scan of modified/new source, docs and local JSON artifacts found zero matches for long credential values from `.env` and `.env.test`. All five documents and relative Markdown links verified. |
| Real Gemini | BLOCKED | Missing `AI_PROVIDER_1_KEY`, approval, privacy and cost verification. |
| Historical FreeAI inventory | PASS | 8 returned IDs; not 8 approved routes. |
| Historical FreeAI synthetic evaluation | FAIL | 9 failed attempts: 3 invalid requests, 1 timeout and 5 connection errors. No successful language evidence. |
| Historical live Combo answers | FAIL | English, Telugu and Hindi each had no eligible model. Refusing dispatch was correct; real answer quality is unverified. |
| New real provider calls | BLOCKED | Owner evidence outstanding. |
| Production migration, Render deployment, mobile build, real load or billing tests | NOT RUN | Outside the authorized local run. |

The earlier FreeAI probes preceded verified authorization. Prior use was incorrectly treated as approval. The local approval and free-tier flags were reset, and the local test registry's free verification was revoked. No farmer prompts were submitted. There is no evidence to claim zero upstream cost or actual model quality. An earlier local DB error exposed a test password in tool output; the owner should rotate it.

## Mocked burst measurements

One gateway, one fake provider/model, 50 ms asynchronous response delay, provider and model concurrency explicitly set to 10, global concurrency 10, queue 50, 5 s queue timeout, 30 s overall request deadline. File SQLite with WAL, one request per distinct synthetic message. These are gateway calls, not full HTTP/chat or production PostgreSQL measurements. Other checks ran concurrently.

| Incoming | Accepted | Queued¹ | Rejected | Completed | Peak | Mean ms | p95 ms | Upstream calls | Retries | Fallbacks | Deadline overruns | Duplicate texts |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | 10 | 0 | 0 | 10 | 10 | 175.0 | 254.8 | 10 | 0 | 0 | 0 | 0 |
| 50 | 50 | 40 | 0 | 50 | 10 | 558.0 | 917.9 | 50 | 0 | 0 | 0 | 0 |
| 100 | 60 | 50 | 40 | 60 | 10 | 1670.8 | 2340.0 | 60 | 0 | 0 | 0 | 0 |

¹ Queued is a subset of accepted. Durations cover completed requests, including their queue time. Earlier, a contended SQLite run completed 59 rather than 60 at 100; the WAL-backed fixture subsequently passed all three workloads in 6.77 s. Production defaults of two per provider and one per model can yield lower throughput. Zero duplicate texts is not proof of persistent exactly-once delivery. A separate mocked `/ask-fm` test checks that fallback saves one exchange.

## Reproduction (from `backend`, isolated test environment)

```powershell
.\.venv\Scripts\python -m pytest -m "not external" -q
.\.venv\Scripts\python -m pytest app/modules/ai_gateway/tests/test_concurrency.py -q -s
$env:GATEWAY_LOCAL_PG = '1'
.\.venv\Scripts\python -m pytest tests/test_gateway_postgres.py -q
Remove-Item Env:GATEWAY_LOCAL_PG
```

Use Python 3.14 and the project dependencies, without exported developer or production settings. The opt-in cluster requires `initdb` and `pg_ctl` on PATH and creates a new disposable database with an ephemeral password. It must not be pointed at an existing database. Do not run the live smoke script without separate eligibility verification and authorization.
