# FarmMate AI Gateway — Phase 2 live verification

**Release decision: BLOCKED.** The local gateway passed the repeat regression, mocked two-provider routing, third-provider expansion, populated admin rendering, and disposable PostgreSQL migration and restart checks. No authenticated live provider calls were made in Phase 2. The local registry has **zero active Combo members**. Public policy review found restrictions that matter for farmer data even after credentials are available.

## 1. Environment configuration — PASS with missing credential

Audited `backend/.env` without loading it into the backend process or changing it. All values below are redacted. The 34 non-AI entries were left untouched. These are the AI assignment names present; a redacted assignment does not imply that a nonempty value is present.

```dotenv
AI_MODEL=<REDACTED>
AI_PROVIDER_1_NAME=<REDACTED>
AI_PROVIDER_1_URL=<REDACTED>
AI_PROVIDER_1_KEY=<REDACTED>
AI_PROVIDER_1_ENABLED=<REDACTED>
AI_PROVIDER_1_APPROVED=<REDACTED>
AI_PROVIDER_1_FREE_TIER_VERIFIED=<REDACTED>
AI_PROVIDER_2_NAME=<REDACTED>
AI_PROVIDER_2_URL=<REDACTED>
AI_PROVIDER_2_KEY=<REDACTED>
AI_PROVIDER_2_ENABLED=<REDACTED>
AI_PROVIDER_2_APPROVED=<REDACTED>
AI_PROVIDER_2_FREE_TIER_VERIFIED=<REDACTED>
AI_ATTEMPT_TIMEOUT=<REDACTED>
AI_AUTO_BENCHMARK=<REDACTED>
AI_AUTO_DISCOVERY=<REDACTED>
AI_BENCHMARK_INTERVAL_HOURS=<REDACTED>
AI_CIRCUIT_BREAKER_ENABLED=<REDACTED>
AI_CONNECT_TIMEOUT=<REDACTED>
AI_FAILURE_THRESHOLD=<REDACTED>
AI_FREE_ONLY=<REDACTED>
AI_MAX_ATTEMPTS=<REDACTED>
AI_MAX_CONCURRENT_REQUESTS=<REDACTED>
AI_MAX_QUEUE_SIZE=<REDACTED>
AI_MAX_TOKENS=<REDACTED>
AI_MODEL_COOLDOWN=<REDACTED>
AI_MODEL_REFRESH_HOURS=<REDACTED>
AI_QUEUE_TIMEOUT=<REDACTED>
AI_REQUEST_TIMEOUT=<REDACTED>
AI_ROUTING_STRATEGY=<REDACTED>
AI_TEMPERATURE=<REDACTED>
```

The implemented parser recognizes the requested provider blocks as written; `URL` and `KEY` are canonical. `API_URL` and `API_KEY` under a numbered prefix are supported aliases. The inspected model selection and provider identities matched the requested configuration. Parser and endpoint-builder checks passed for both configured bases; a mock Gemini credential was substituted in memory for the normalization check only. The parser accepted the local numbered configuration, excluded the incomplete slot and rejected the incomplete configuration in a production-mode settings check.

**Legacy removal: PASS.** `AI_API_KEY` and `AI_API_URL` are already absent from `backend/.env`. The numbered provider path starts locally without either; production still rejects an incomplete enabled numbered slot. Keep the legacy compatibility code for other environments until their configuration is migrated. The legacy trio is needed if all numbered configuration is removed.

## 2. Missing configuration names — BLOCKED

- Missing credential: **`AI_PROVIDER_1_KEY`**. Configure it locally; never paste it into a ticket, report or conversation. `AI_PROVIDER_2_KEY` has an assignment with a nonempty value; authentication remains unverified.
- `AI_PROVIDER_1_RPM`, `AI_PROVIDER_1_TPM`, `AI_PROVIDER_1_RPD`, `AI_PROVIDER_2_RPM`, `AI_PROVIDER_2_TPM`, and `AI_PROVIDER_2_RPD` are absent. These are optional to the parser but should be set to defensible account limits or conservative local caps before controlled live benchmarking. An omitted cap is not evidence of unlimited capacity.
- `AI_PROVIDER_1_FREE_MODELS` and `AI_PROVIDER_2_FREE_MODELS` are absent. They are optional; an exact owner-verified list is needed for candidates without supported free-cost metadata. Explicit paid pricing still vetoes routing.

## 3. Provider connectivity — BLOCKED live; PASS with mock transport

| Provider | Live auth and `/models`, Phase 2 | Current verified count | Safe status |
|---|---|---:|---|
| Gemini | BLOCKED | Unknown | Configuration incomplete; provider approval not established |
| FreeAI | BLOCKED | Unknown | Verification paused as requested; approval and account terms unresolved |

Using the existing `OpenAICompatibleAdapter` and `httpx.MockTransport`, the probe verified credential-to-destination binding, normalized paths, OpenAI-shaped lists, OpenAI cursor pagination, UTF-8 round trips, and exact discovered model IDs in completion payloads. Existing adapter tests also passed native Gemini-shaped pagination, malformed inventory rejection, redirect handling and safe HTTP error mapping. Neither mock proves that the live endpoint authenticates, returns a particular catalog or supports a given pagination method.

## 4. Discovered inventory and persistence — PASS locally; BLOCKED for refresh

A read-only query against the guarded loopback test registry confirmed the gateway schema at `e9f0a1b2c3d4`. There was no Gemini row. FreeAI had eight **historical** inventory entries marked present on their last successful discovery, zero cost-verified entries and zero routable entries:

`auto/chat:free`, `auto/coding:free`, `auto/reasoning:free`, `cheaperinference/beam-contributor`, `cheaperinference/flint-v1.1`, `cheaperinference/glyph-cluster`, `cheaperinference/nemotron-3.5-lightning-free`, `cheaperinference/toolcall`.

These IDs are evidence from the stored snapshot, not a current catalog, price allowlist or sourcing recommendation. No live additions or removals could be established. The Gemini mock returned two entries and the FreeAI mock four. Only the two verified free text candidates became members after benchmarking; paid, unknown-cost and embedding entries did not. Returned aliases were kept separate from requested IDs. A replacement inventory removed prior members and retained a new unknown-cost candidate; nine benchmark rows and 12 runtime metric rows remained intact in the disposable database. The existing failed-discovery regression also passed.

The opt-in disposable PostgreSQL test passed separately (**1 passed in 43.16 s**): upgrade, downgrade, re-upgrade, API-role denial and restored membership on gateway restart. The existing local registry was not migrated or altered.

## 5. Free-tier evidence — public sources reviewed; account/model eligibility BLOCKED

| Evidence | Gemini | FreeAI |
|---|---|---|
| Pricing | The [pricing page](https://ai.google.dev/gemini-api/docs/pricing) lists free input/output for specific models and no free availability for others. It does not establish the owner's project tier, feature costs or list availability. | The [API reference](https://freeai.com/docs) describes a free catalog. Independent verification is needed for exact models, downstream conditions and assurance that the selected account cannot incur charges. |
| Commercial use | The [March 23, 2026 additional terms](https://ai.google.dev/gemini-api/terms) describe professional/business use subject to age, region, safety and other restrictions; only Paid Services may be used when making clients available in the EEA, Switzerland or UK. This is not blanket approval of FarmMate or its users. | No explicit grant for FarmMate's farmer-facing API use was established from the public material reviewed. Obtain the applicable API terms and downstream model permissions before approval. |
| Privacy and retention | The unpaid-service terms allow use of inputs and outputs for product improvement and possible human review and say not to submit sensitive, confidential or personal information. No general zero-retention guarantee established. Regional exceptions must be read alongside the paid-only deployment restriction. | The [privacy policy](https://freeai.com/privacy), updated December 22, 2026, describes retaining user data until deletion and sending messages to downstream model providers, some of which may train on them. The API [error guide](https://freeai.com/docs/errors) says direct free models cannot guarantee zero data retention or regional routing. Confirm API-specific scope, retention and downstream deletion obligations. |
| Rate limits and shared quota | Google's [rate-limit guide](https://ai.google.dev/gemini-api/docs/rate-limits) defines RPM, input TPM and RPD per project, not per key; daily limits reset at midnight Pacific. Actual limits depend on tier/model and must be checked in AI Studio. | The current [error guide](https://freeai.com/docs/errors) and [machine-readable guide](https://freeai.com/llms-full.txt) say there are no per-minute or daily request limits; the error guide describes a two-active-task ceiling and `Retry-After`. Search-index excerpts for those guides still list an account-wide 100 RPM limit and may be stale. Verify account limits, concurrency, cross-key sharing and downstream quotas with the provider rather than treating the account as unlimited. |

The local limiter shares reservations across aliases and benchmark completions per configured provider, within one process. Gateway RPD uses UTC-day accounting rather than the Gemini project reset clock. Owner-side limits and other clients remain relevant. Public documentation was consulted without credentials or inference; no billing was enabled.

## 6. Provider approval — BLOCKED

Neither provider has positive commercial/privacy/free-account verification for FarmMate. The queried FreeAI database row did not pass the conjunction of approval and free-tier verification. Environment settings only seed new provider rows; the database controls existing approval. The gateway requires both checks before even fetching a live inventory, plus model price and fresh language evidence before routing. Do not mark a provider approved merely to obtain a catalog.

The existing chat route forwards free-form messages and recent conversation history. On the reviewed unpaid Gemini terms, that route is not appropriate when the text may contain personal, confidential or sensitive information. A key or successful synthetic answer would not remove that blocker. FreeAI's downstream data handling and rights must also be established before farmer traffic.

## 7. Active `farmmate-auto` membership — PASS fail-closed; BLOCKED live

The existing local PostgreSQL registry had **0 enabled links**, **9 historical benchmark rows** and **0 runtime metric rows**. No membership was written in Phase 2. In mock verification, membership progressed from two providers to three after a numbered provider was added and benchmarked, then dropped back to two after removal of Gemini's mocked inventory. Inventory presence and route eligibility are separate.

**Operator-control limitation:** V1 blocks discovery for unapproved providers and retains ineligible entries in an approved provider's registry. Within an approved provider, a newly discovered, enabled, free text model can join automatically after an unexpired per-language pass. There is no separate mandatory per-model owner sign-off after that pass. If the release requires a manual hold for every new model, the current behavior does not pass that requirement; decide the policy before enabling automatic discovery/benchmarks with farmer traffic.

## 8. Multilingual benchmark — BLOCKED live; PASS mock

No new live rows. Historical FreeAI verification **FAIL**: English 0/3 (connection, invalid request, timeout); Telugu 0/3 (two connections, one invalid request); Hindi 0/3 (two connections, one invalid request). There were no successful answers to grade and no verified cost or usage from those attempts.

The isolated probe ran one mock text model per provider, sequentially, with a two-model/run cap, nine-call daily cap, a shared per-provider RPM/RPD cap, and the existing paddy prompts. All six attempts below passed visible-output, script and agricultural relevance checks. These are programmable mock replies, **not** evidence of actual model quality, pricing, token usage or upstream latency.

| Requested mock ID | Returned mock ID | Language | Result | Local elapsed (ms) | Finish | Prompt / completion / reasoning | Reported cost |
|---|---|---|---|---:|---|---|---:|
| `mock-freeai-chat` | `mock-freeai-alias` | English | PASS | 2.4 | stop | 55 / 28 / 5 | 0 |
| `mock-freeai-chat` | `mock-freeai-alias` | Telugu | PASS | 1.6 | stop | 55 / 28 / 5 | 0 |
| `mock-freeai-chat` | `mock-freeai-alias` | Hindi | PASS | 1.4 | stop | 55 / 28 / 5 | 0 |
| `mock-gemini-chat` | `mock-gemini-alias` | English | PASS | 1.5 | stop | 55 / 28 / 5 | 0 |
| `mock-gemini-chat` | `mock-gemini-alias` | Telugu | PASS | 1.8 | stop | 55 / 28 / 5 | 0 |
| `mock-gemini-chat` | `mock-gemini-alias` | Hindi | PASS | 3.3 | stop | 55 / 28 / 5 | 0 |

Reasoning tokens are part of the supplied completion-usage breakdown, not added to the completion total. A further three mock language tests on the third provider filled the nine-call budget.

## 9. Routing verification — PASS mock; BLOCKED live

Started the actual FastAPI lifespan with `TestClient`, a disposable SQLite registry and scheduler disabled; `/health` and `/health/ready` returned 200. Twelve facade completions traversed the real Combo and both mock adapters. The test rejected any payload model other than the fixture's discovered ID, so no `farmmate-auto` escaped upstream. Each completion returned the expected language. Regressions separately verified language-specific eligibility, adaptive weights decreasing with failures and latency, two-tier provider fairness, alias capacity and no duplicate attempts to a known alias. The authenticated `/ask-fm` tests passed.

## 10. Cross-provider fallback — PASS mock

The gateway tests exercised alternate-provider fallback on a server error, all-alias blocking on `429` including across restart, bounded slow attempts, cancellation and half-open recovery with one probe. The authenticated chat fallback test saved only one exchange. No live provider was deliberately rate-limited, failed or overloaded.

## 11. Third provider expansion — PASS mock

Added `AI_PROVIDER_3_NAME`, `AI_PROVIDER_3_URL`, `AI_PROVIDER_3_KEY` and `AI_PROVIDER_3_ENABLED` only in a short-lived test process, with test-only approval and quota settings. The same parser, adapter and router discovered the new inventory, passed three benchmark languages and reconciled membership, using the existing registry on restart. No runtime source changes, real test credentials or test-provider entries were added to `backend/.env`.

## 12. Admin monitoring — PASS locally

The populated page at the test application's `/admin/ai-gateway` rendered providers, inventory, eligible counts, Combo links, weights, model health, benchmark details, request counts and latency, circuit states, last discovery and next refresh. The displayed member weight is the persisted eligibility/benchmark weight; instantaneous adaptive selection also uses runtime health, quotas and in-flight load. The HTML did not contain either mock token. Static review confirmed every mutation uses `ai_gateway.manage` plus CSRF and GET needs `ai_gateway.view`. Regression tests passed unauthenticated redirect, view-only denial, missing-CSRF denial, approval/model toggles and audit recording. The optional admin PostgreSQL migration and flow suites passed separately (**12 passed, 2 warnings, 115.95 s**) on a fresh disposable loopback cluster. Live account monitoring is **NOT RUN**.

## 13. Skipped and deselected tests — PASS classification

Phase 2 repeat of `pytest -m "not external"`: **2,491 passed, 117 skipped, 1 deselected, 2 warnings** in 258.91 s. The focused adapter/gateway/facade/chat/admin run passed **153 tests**. The table below accounts for all 117 skips from the full-run JUnit results.

| Group | Count | Reason |
|---|---:|---|
| Identity identifier resolution (9), identifier OTP (3), core identity (19), registration (10), refresh tokens (5) | 46 | `TEST_PG_URL` absent |
| Admin PostgreSQL flow tests | 10 | `TEST_PG_URL` absent in default run; **PASS** when opted in separately |
| Admin PostgreSQL migration tests | 2 | `TEST_PG_URL` absent in default run; migration-specific skip reason; **PASS** when opted in separately |
| Timezone backfill CLI (4) and farm timezone backfill (7) | 11 | `TEST_PG_URL` absent |
| Crop lifecycle (10), farm lifecycle (6), farmer onboarding (5) | 21 | `TEST_PG_URL` absent |
| Pincode service-role migration (4) and LGD import integration (21) | 25 | `TEST_PG_URL` absent |
| Persistent scheduler test module | 1 | Module-level collection skip: no `TEST_PG_URL` |
| Gateway migration/role/restart | 1 | `GATEWAY_LOCAL_PG` not opted in for the default run; **PASS** on separate opt-in |
| **Total** | **117** | **115 database test cases, one database module collection skip, one separate gateway opt-in** |

**One deselected:** `app/modules/chat/tests/test_ai_repro.py::test_ai_provider_call`, marked `external`, intentionally not run. It is a general provider smoke probe, not a substitute for the controlled, account-scoped multilingual benchmark.

Gateway PostgreSQL migration, privileges and restart, as well as the admin schema and admin flows for an enabled portal, are release-relevant and passed separately. The remaining 104 skips concern identity, scheduler and adjacent data workflows; include those in staging sign-off when affected. None of the skipped database tests requires a live inference call.

## 14. Remaining blockers

1. Missing `AI_PROVIDER_1_KEY` and no verified provider account quotas, plan eligibility or credential authentication.
2. No approved path for current farmer prompts under the reviewed data terms. FreeAI commercial/API and downstream terms, retention guarantees and account-specific limits are unresolved.
3. Current catalogs, live returned aliases, live pricing, real English/Telugu/Hindi results and actual participation of both providers are unverified.
4. Release policy must settle automatic model admission versus a manual per-model hold.
5. The previously exposed **local test DB password** needs owner rotation. No credential was changed here.

## 15. Production deployment readiness — BLOCKED

Local mocked functionality and disposable-schema checks **PASS**. Providing the missing key alone is insufficient for production. Real provider tests remain **BLOCKED**; production migration, deployment, GitHub push, paid calls, Flutter rebuild and uncontrolled external tests were **NOT RUN**. The existing application registry was only read; no existing user data was changed.

## 16. Exact owner actions

1. Rotate the exposed local test database password. Put `AI_PROVIDER_1_KEY` into the ignored local `backend/.env`; if Gemini will be omitted, disable its slot locally and accept that the requested two-provider verification cannot pass. Do not send keys in chat.
2. For each provider, record the exact account/project tier, billing disabled/no spillover, eligible model price, permitted use and user regions, API/delegated processor terms, training, retention/deletion and account quota sharing. Keep personal farmer data off Gemini Unpaid Services. Do not count a public price list as account authorization.
3. Confirm conservative values for the six provider quota names above, concurrency, and a model selection policy. Leave approvals closed if the evidence does not support the intended use. Do not bypass the registry gates; use a separately isolated test registry for any authorized synthetic-only trial and do not carry its approvals into production.
4. Authorize a local synthetic-only attempt once the prerequisites are verified. Use one eligible text candidate per provider, sequentially, at most six benchmark completions for the first pass; limit the tested inventory to independently verified candidates and configure `AI_BENCHMARK_MAX_MODELS_PER_RUN` / `AI_BENCHMARK_MAX_DAILY_CALLS` accordingly. Review actual multilingual output with a qualified reviewer and reconcile usage and charges against the provider accounts before considering live farmer traffic.
5. Review the release policy, PostgreSQL production-role mapping, and [Render runbook](../AI_GATEWAY_RENDER_DEPLOYMENT.md). Grant migration and deployment approval separately, after the live verification and data-policy gates pass.
