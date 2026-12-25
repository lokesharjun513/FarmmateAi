# Universal Dynamic Combo Gateway V1

## Request path

```text
Authenticated API / background advisor
  → FarmMate planner → AIProvider.generate → farmmate-auto
  → admission and deadline → eligible language snapshot
  → provider selection → model selection → reserve capacity
  → pooled HTTPX chat → validate → metrics → answer or bounded fallback
```

The planner still owns prompt construction and parsing. Chat validates farm ownership, reads recent session history, uses the explicit language instruction before the selected/profile language and saves one user/assistant pair after success. A session row lock protects message ordering. Concurrent identical messages are coalesced within farmer, farm and language scope; this is not durable idempotency. Prompts can include user-entered text and history. Reducing structured location detail does not anonymize that text.

The gateway performs synchronous SQLAlchemy operations in short, independent sessions on worker threads. No gateway transaction spans provider HTTP. Registry reads cache for up to 15 seconds with generation-based invalidation on local changes. The router rechecks expiry, configured destination, enabled adapters, current allowlists, cooldowns and capacity at selection. Disabling an account cannot recall an in-flight request.

## Registry and maintenance

Alembic `e9f0a1b2c3d4` follows `b3c4d5e6f7a8`. `ai_providers` stores destinations, approvals and refresh/health state; `ai_models` stores provider-qualified identities and inventory; `ai_combos` and `ai_combo_models` hold the virtual name and membership. `ai_model_benchmarks` records language-specific evidence; `ai_model_metrics` records runtime outcomes. No provider keys or prompt/answer bodies belong in these tables. PostgreSQL API-role policies are conditional on role presence.

FastAPI lifespan schedules a single maintenance loop, checks due times every five minutes after work and closes background tasks and HTTP clients on shutdown. Each approved provider has its own client, bearer credential, timeout and connection limits. Redirects and environment proxies are disabled. Discovery collects supported pages before one provider transaction. Malformed or incomplete responses fail without replacing the previous inventory. A complete successful list marks missing entries inactive, preserving history. Material capability, pricing, description or limit changes invalidate old benchmark evidence.

Synthetic questions concern yellowing paddy seedlings, in English, Telugu and Hindi. Sequential checks use the same completion adapter, quotas and admission limits as user traffic. Evidence includes protocol, visible content, script, relevance, basic safety checks, latency, finish reason and reported usage. An expired or failed latest result cannot authorize that language. This is a screening test, **not agronomic validation**. Human review on an isolated system is required before release.

The registry keeps the original catalog ID and its stable provider-qualified identity. At Google's Gemini OpenAI-compatible completion endpoint, a catalog ID such as `models/<id>` is sent as the bare `<id>`; other providers' identifiers are sent unchanged. Reconciliation compares Gemini aliases by the completion ID without rewriting existing rows or metric references. Benchmark evidence and runtime events record the completion ID separately from the catalog and returned IDs.

## Routing and failure policy

Smooth weighted round robin first chooses a provider and then a model for the language. Provider weight reflects remaining configured quota, in-flight load, smoothed success and latency. Model weight incorporates per-language evidence, completion usage, latency, confidence and recent performance. A large inventory does not multiply provider quota. Known returned aliases share runtime capacity; previously unseen aliases cannot be identified before a response. Requested and returned IDs remain distinct.

The gateway reserves estimated prompt bytes plus output budget before HTTP and reconciles reported usage where available. Queue time, attempts and jittered backoff consume one monotonic deadline. No attempt repeats a tried identity or known alias. Saturated providers may yield no eligible candidate even when the global gate has room.

| Failure | Action |
|---|---|
| Bad request / validation, safety refusal | Stop; no alternate model to evade a refusal |
| Authentication/authorization | Suspend provider, revoke approval; another eligible provider may answer |
| Payment or nonzero/invalid reported cost | Stop and suspend; require owner investigation |
| Missing model | Deactivate, schedule throttled rediscovery, try another candidate |
| Rate limit | Block the provider across aliases, respect retry/reset hints, consider other providers |
| Timeout, transport, server, malformed or empty completion | Record failure and try another eligible candidate within budget |
| No candidate, expired queue or deadline | Return controlled failure, without upstream details |

Breakers move from closed to open to one half-open probe; a failed probe extends cooldown. Persisted recovery timestamps and rate-limit blocks assist restart. Telemetry writes are best effort, not an exactly-once billing ledger. Logs use request ID, timings, status/category, identity, circuit state and optional token/cost fields. Missing usage is unknown.

## Dashboard and scope

An in-process advice cache uses farmer, farm, crop, date and context digest. Fresh advice lasts 30 minutes. Through two hours, stale data triggers refresh; the dashboard marks advice unavailable rather than showing it as current. A cold dashboard also returns immediately and requests background refresh. At most two refresh tasks and 512 entries are retained. Missing weather avoids another synchronous dashboard weather lookup.

**One worker, one instance.** Queue, reservations, rolling quotas, adaptive weights, probes, coalescing, maintenance locks and advisor cache are process-local. Restart resets local counters. External processes or other users of the same upstream account can exhaust quotas independently. Multiple workers need shared coordination before use. No extra service is required for V1.
