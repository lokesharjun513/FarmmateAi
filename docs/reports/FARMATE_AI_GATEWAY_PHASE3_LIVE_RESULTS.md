# FarmMate AI Gateway — Phase 3 controlled live verification

**FreeAI and Gemini replacement isolated trials: PASS. Production approval: BLOCKED.** The old Gemini model is account-restricted after both interfaces returned Google's `404 NOT_FOUND`. The dynamically selected replacement passed all three languages and joined FreeAI in the isolated `farmmate-auto` Combo. **14 of 14 authorized requests used.**

## Request accounting

| Operation | Authorized ceiling | Actual | Result |
|---|---:|---:|---|
| Prior trial | 8 | 6 | FreeAI used four; initial Gemini inventory and English used two |
| Final Gemini inventory refresh | 1 | 1 | HTTP 200; complete single-response inventory |
| Final Gemini synthetic completions | 3 | 1 | English HTTP 404; Telugu and Hindi not run |
| Gemini diagnostics, from the unused allocation | 2 reallocated | 2 | Native and OpenAI-compatible requests both returned HTTP 404 |
| Availability-intelligence round | 4 new | 4 | One refresh and three sequential completions, all HTTP 200 |
| **Cumulative upstream gateway requests** | **14** | **14** | No remaining requests |

The isolated process disabled background discovery and benchmarking. The transport counted each attempt before dispatch and blocked retries, pagination and out-of-scope requests. Only one task ran at a time. The final benchmark round used existing official pricing evidence, with no extra pricing lookup. The owner subsequently authorized the two unspent requests for the diagnostics only.

## Security and provider evidence

| Check | Status | Evidence and scope |
|---|---|---|
| Local database password rotation | **PASS — owner attested** | The owner confirmed rotation on **December 24, 2026**, for the local test PostgreSQL instance: the old password was rejected, the new password authenticated, and `backend/.env.test` was updated and verified with SQLAlchemy `SELECT 1`. The agent did not replay the old password or rotate it again. The live trial used its own isolated SQLite registry. |
| Local provider configuration | **PASS — local verification** | Both key assignments were present and passed the existing numbered-provider parser. The configured virtual model remained `farmmate-auto`. No environment values or credentials were emitted. |
| Gemini billing and quota | **PASS for the isolated trial — screenshots and owner attestation** | The owner's AI Studio screenshots show **Free tier**, per-model quota ceilings and **“No billing account.”** The owner confirmed that the configured key belongs to that project. Google AI Pro trial status is separate from [Gemini API billing](https://ai.google.dev/gemini-api/docs/billing). The live inventory authenticated successfully; it did not independently verify project ownership or billing. The [Gemini unpaid-service terms](https://ai.google.dev/gemini-api/terms) prohibit submitting sensitive, confidential or personal information. |
| FreeAI free-only synthetic scope | **PASS — limited trial** | The owner identified FreeAI as free. The configured destination matched FreeAI's [API reference](https://freeai.com/docs) and [quickstart](https://freeai.com/docs/quickstart). The [error guide](https://freeai.com/docs/errors) documents rejection of models outside its free list, a two-active-task limit and `Retry-After`. The selected model had explicit `free: true` evidence from the current catalog, with no contradictory price metadata accepted by the gateway. Gateway approval and free-tier verification were scoped to the isolated test registry. |

The [FreeAI privacy policy](https://freeai.com/privacy) discloses storage and downstream processing, including possible training. The trial used only fictional agricultural questions under the publicly documented API usage. It does not establish permission for real farmer data, acceptable retention/deletion and subprocessors for production, or downstream commercial rights. Historical local exports showed eight `free: true` records and five visible answers reporting zero cost; those were not counted as trial requests or results. No billing settings were changed.

## Live inventory and candidate decision

**FreeAI:** eight discovered, all with supported free-tier evidence, six classified as text candidates for evaluation. This is catalog evidence; only the selected model was tested with completions.

| FreeAI model ID | Advertised or classified capability | Context / output limit, tokens | Trial status |
|---|---|---:|---|
| `auto/chat:free` | Chat routing alias; text candidate | 128,000 / not reported | Discovered; not selected |
| `auto/coding:free` | Coding-only alias | 128,000 / not reported | Excluded by `coding_only` |
| `auto/reasoning:free` | Reasoning routing alias; text candidate | 128,000 / not reported | Discovered; not selected |
| `cheaperinference/beam-contributor` | Text candidate; reasoning and streaming advertised | 1,048,576 / 131,072 | Selected; passed all three languages |
| `cheaperinference/flint-v1.1` | Text candidate; reasoning and streaming advertised | 262,144 / 262,144 | Discovered; not selected |
| `cheaperinference/glyph-cluster` | Text candidate; reasoning and streaming advertised | 256,000 / 256,000 | Discovered; not selected |
| `cheaperinference/nemotron-3.5-lightning-free` | Text candidate; reasoning and streaming advertised | 1,000,000 / 65,000 | Discovered; not selected |
| `cheaperinference/toolcall` | Tool selection only; streaming not advertised as supported | 1,000,000 / not reported | Excluded by `tool_selection_only` |

For the bounded benchmark, the local test harness preferred a direct candidate over an `auto/` routing alias and selected the eligible direct model with the largest reported context. Other text candidates were held out of the isolated trial, not deleted. No model IDs were hardcoded into gateway routing.

**Gemini:** the single authenticated response produced **75 models**. Seven exact IDs matched the [official Standard Free Tier input and output price tables](https://aistudio.google.com/docs/pricing.md). The pricing comparison was computed at trial time and used only as isolated eligibility evidence. It was not added to application routing code. The existing classifier excluded eight non-text IDs; the other 60 IDs without independently verified pricing/endpoint eligibility were held out. Catalog eligibility did not establish completion compatibility.

| Gemini catalog IDs with verified trial pricing | Status |
|---|---|
| `models/gemini-2.5-flash-lite` | Selected dynamically by preferring the Flash-Lite class; English completion failed with HTTP 404 |
| `models/gemini-3.1-flash-lite`, `models/gemini-3.5-flash-lite`, `models/gemini-3.6-flash`, `models/gemini-3.8-flash`, `models/gemini-4-hydrogen`, `models/gemini-helium` | Discovered and price-matched; not tested or admitted |

<details>
<summary>Remaining 68 Gemini inventory IDs held out of the trial</summary>

All IDs below are returned under the `models/` prefix.

**Excluded by the gateway as non-text (8):** `gemini-2.5-flash-preview-tts`, `gemini-2.5-pro-preview-tts`, `gemini-3.1-flash-tts-preview`, `gemini-3.8-flash-lite-tts`, `gemini-3.8-flash-tts`, `gemini-embedding-001`, `gemini-embedding-2`, `gemini-embedding-2-preview`.

**Not matched to verified Standard text pricing for this trial (60):**

```text
antigravity-preview-05-2026           antigravity-preview-09-2026
antigravity-preview-latest            aqa
deep-research-max-preview-04-2026      deep-research-preview-04-2026
gemini-2.5-computer-use-preview-10-2025 gemini-2.5-flash
gemini-2.5-flash-image                 gemini-2.5-flash-native-audio-latest
gemini-2.5-flash-native-audio-preview-09-2025 gemini-2.5-flash-native-audio-preview-12-2025
gemini-2.5-pro                         gemini-3-flash-preview
gemini-3-pro-image                     gemini-3-pro-image-preview
gemini-3.1-flash-image                 gemini-3.1-flash-image-preview
gemini-3.1-flash-lite-image            gemini-3.1-flash-lite-preview
gemini-3.1-flash-live-preview          gemini-3.1-pro-preview
gemini-3.1-pro-preview-customtools     gemini-3.5-flash
gemini-3.5-live-translate-preview      gemini-3.5-transcribe
gemini-3.5-transcribe-live             gemini-3.7-flash
gemini-3.8-live                        gemini-3.8-live-extended-thinking
gemini-4-argon                         gemini-4-carbon
gemini-4-helium                        gemini-4-live
gemini-4-live-translate                gemini-4-neon
gemini-decision-1                      gemini-decision-2
gemini-flash-latest                    gemini-flash-lite-latest
gemini-live-1                         gemini-live-duplex-1
gemini-nano-banana-2.1                 gemini-nano-banana-3
gemini-omni-1.1-flash                  gemini-omni-1.2-flash
gemini-omni-flash-preview              gemini-pro-latest
gemini-robotics-er-2-preview           gemini-robotics-er-2-streaming-preview
gemini-transcribe-1                    gemini-transcribe-live-1
gemma-4-26b-a4b-it                     gemma-4-31b-it
genie-4                               lyria-3-clip-preview
lyria-3-pro-preview                    lyria-3.5
lyria-4                               nano-banana-pro-preview
```

</details>

## Live multilingual benchmark

Requested identity for all three calls: `cheaperinference/beam-contributor`. Returned identity: `beam-contributor`. The existing gateway recorded both separately.

| Language | Result | Gateway elapsed | Visible answer, language and relevance | Finish | Prompt / completion / reasoning tokens | Upstream-reported cost |
|---|---|---:|---|---|---:|---:|
| English | PASS | 3,787.3 ms | Passed | `stop` | 114 / 353 / 306 | 0.0 |
| Telugu | PASS | 6,266.1 ms | Passed | `stop` | 329 / 941 / 606 | 0.0 |
| Hindi | PASS | 8,036.6 ms | Passed | `stop` | 243 / 846 / 586 | 0.0 |

**Success rate: 3/3.** Latencies are gateway-observed attempt times. Reasoning is a breakdown within completion usage, not extra completion tokens. The passes reflect the benchmark's protocol, visible-content, language, relevance and safety checks; they do not establish agronomic accuracy. Reported zero cost is response metadata, not an independently reconciled billing statement. No real farmer information was used.

**Gemini** — requested `models/gemini-2.5-flash-lite` exactly as returned by the inventory:

| Language | Result | Gateway elapsed | Returned model / finish / tokens / reported cost |
|---|---|---:|---|
| English | FAIL — HTTP 404 (`model_not_found`), no visible answer | 293.0 ms | Not returned |
| Telugu | NOT RUN — selected model was deactivated after the 404 | — | — |
| Hindi | NOT RUN — selected model was deactivated after the 404 | — | — |

This initial Gemini round passed **0 of 1 attempted** completions. The subsequent authorized bare-ID attempt is recorded below.

### Offline Gemini model-ID correction — December 25, 2026

| Investigation check | Verified result |
|---|---|
| Configured base URL | `https://generativelanguage.googleapis.com/v1beta/openai` |
| Final completion endpoint | `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` — matched Google's documented endpoint |
| Catalog ID and stable registry identity | `models/gemini-2.5-flash-lite` and `gemini::models/gemini-2.5-flash-lite` |
| Original request payload | Before the fix, `model` was `models/gemini-2.5-flash-lite`. The retained trial harness required the payload to match the selected catalog ID. |
| Retained sanitized provider result | HTTP 404, classified as `model_not_found`, with no returned model. No raw provider error body was retained. |
| Documented completion form | Google's [official OpenAI-compatibility examples](https://aistudio.google.com/docs/openai.md), retrieved during the original trial, use bare model IDs in `chat/completions` requests. The corrected request ID is `gemini-2.5-flash-lite`. |

**Confirmed offline defect:** the adapter passed a catalog resource name unchanged to an endpoint whose documented completion payload uses a bare model ID. The endpoint URL was correct. The subsequent bare-ID attempt also returned 404, so the prefix mismatch was not sufficient to explain or resolve the live failure. The server's full reason was not retained.

`adapter.py` now normalizes only Google's OpenAI-compatible destination and preserves namespaced IDs on FreeAI and other endpoints. The conversion is idempotent and applied at the completion boundary for both routed generation and synthetic benchmarks. Runtime results and benchmark evidence distinguish the original catalog ID (`requested_model`), sent ID (`completion_model_id`), stable registry ID (`qualified_id`) and actual `returned_model`. Pre-fix records retain their original fields and evidence.

Registry reconciliation now groups catalog aliases by their completion ID for the same provider, reuses the existing row and stable qualified ID, and never creates an additional row when the prefix changes. A remaining historical duplicate is deactivated on reconciliation rather than deleted. Metrics and benchmark rows remain attached to their original records; conflicting aliases cannot override explicit paid evidence. No schema migration is needed. A read-only check of the actual isolated database confirmed 83 inventory rows, four historical benchmarks and the original FreeAI member with no changes. The live request ledger remains **6 of 8 used; two requests remain unspent**.

**Offline verification: PASS.** The gateway, provider facade, Ask FM and gateway admin regression suites passed **161 tests** (one Starlette warning). Added cases cover prefixed and bare Gemini IDs, provider-scoped normalization and idempotence, unchanged FreeAI and unknown-provider IDs, endpoint and payload construction, alias deduplication without losing history, conflicting price evidence, Gemini benchmark and routed payloads, 404 handling, and preserved FreeAI membership. The separate opt-in disposable PostgreSQL migration, privileges and restart test passed (**1 test**); no existing database was migrated. Scoped Ruff checks and formatting passed.

### Final authorized Gemini round — December 25, 2026

The refresh returned **75 models**. Reconciliation updated all 75 existing rows with **zero additions or removals**. The gateway selected `models/gemini-2.5-flash-lite` dynamically from the seven price-matched candidates. It preserved the catalog ID and stable registry ID `gemini::models/gemini-2.5-flash-lite`, while the transport enforced the corrected completion ID `gemini-2.5-flash-lite`.

| Language | HTTP/result | Gateway elapsed | Visible answer / returned model / finish / token usage / cost |
|---|---|---:|---|
| English | **FAIL — HTTP 404** (`model_not_found`) | 191.9 ms | No visible answer; no returned model, finish reason, usage, or reported cost |
| Telugu | **NOT RUN** — English did not pass | — | — |
| Hindi | **NOT RUN** — English did not pass | — | — |

The corrected attempt passed the payload-format check but did not pass live completion verification. The candidate was deactivated and held out of the isolated Combo. FreeAI's existing member retained its English, Telugu, and Hindi eligibility. Since Gemini did not join, the requested post-pass two-provider selection, failover, breaker, concurrency, restart and authenticated admin checks were **NOT RUN in this round**. Earlier mocked and admin results below remain valid for their original runs.

### Offline investigation of both Gemini 404s

The request ledgers, retained trial harnesses, adapter code and isolated registry establish the following. The URLs and JSON below are reconstructed from that evidence; neither ledger stored a wire capture.

| Request | Method and resolved URL | December 24 original | December 25 normalized |
|---|---|---|---|
| Inventory | `GET https://generativelanguage.googleapis.com/v1beta/openai/models` | HTTP 200 | HTTP 200 |
| Completion | `POST https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` | HTTP 404, 293.0 ms | HTTP 404, 191.9 ms |
| Completion JSON `model` | Catalog identity: `models/gemini-2.5-flash-lite` | `models/gemini-2.5-flash-lite` | `gemini-2.5-flash-lite` |

The configured base was `https://generativelanguage.googleapis.com/v1beta/openai`. Both requests used the same `v1beta` OpenAI-compatible interface and bearer authentication. No duplicated segment, missing `/openai`, query parameter, redirect, or method mismatch was found. Discovery used no request body or page token. The reconstructed completion JSON was the following, with only `model` changed in the normalized attempt:

```json
{
  "model": "models/gemini-2.5-flash-lite",
  "messages": [
    {
      "role": "system",
      "content": "You are FarmMate AI, an agricultural assistant. Reply briefly in the same language as the farmer."
    },
    {
      "role": "user",
      "content": "A farmer asks: My paddy nursery leaves are turning yellow after 20 days. What are two likely causes and one quick check he can do today? Answer in 2-3 short sentences."
    }
  ],
  "stream": false,
  "max_tokens": 2500
}
```

**Exact upstream response body and provider error fields: unavailable for both failures.** Both ledgers recorded HTTP `404` only. The adapter mapped it to `model_not_found` with the local message `AI provider returned HTTP 404 (model not found).` That message and category were generated locally; Google's error `code`, `status`, and `message` cannot be recovered. The full HTTP bodies were not retained by the trial harness or adapter. The official [OpenAI compatibility examples](https://ai.google.dev/gemini-api/docs/openai) already reviewed in Phase 3 use the same completion URL, a bare model ID, bearer authentication and a `messages` array. This investigation did not fetch the page again.

The exact raw **trial** catalog entry also was not retained. The isolated registry preserves the ID and display name `Gemini 2.5 Flash-Lite`; context length, output limit, capability map and provider-supplied cost evidence were not populated there. Trial free verification was based on price evidence, not on cost fields in the returned item. The separate historical native catalog export `backend/gemini_models.json` contains the following complete matching object. It is not an OpenAI-compatible completion entitlement or a capture of either trial inventory:

```json
{
  "name": "models/gemini-2.5-flash-lite",
  "version": "001",
  "displayName": "Gemini 2.5 Flash-Lite",
  "description": "Stable version of Gemini 2.5 Flash-Lite, released in July of 2025",
  "inputTokenLimit": 1048576,
  "outputTokenLimit": 65536,
  "supportedGenerationMethods": [
    "generateContent",
    "countTokens",
    "createCachedContent",
    "batchGenerateContent"
  ],
  "temperature": 1,
  "topP": 0.95,
  "topK": 64,
  "maxTemperature": 2,
  "thinking": true
}
```

**Git history comparison.** The historical provider facade (`a421f11:backend/app/modules/ai_engine/providers/ai_provider.py`, with the same basic contract in `62c375a`, `ae7382c`, and `c1a1d00`) appended `/chat/completions` to `AI_API_URL` unless it already ended there, sent the configured `AI_MODEL` verbatim and used bearer authentication with `AI_API_KEY`. It sent system/user `messages`, optional `temperature` and a configured token-limit field; the inspected version did not explicitly set `stream`. The gateway now discovers the model, selects a provider, sends explicit `stream: false`, and applies Gemini-specific model-ID normalization. No tracked `.env` or committed Gemini-specific endpoint, model ID, native authentication path, or successful request capture was found in reachable history. The historical implementation is comparable; its exact previously working Gemini configuration is not recoverable from Git. AI Studio usage evidence does not identify the interface or payload of those past calls.

**Assessment.** The correct URL and the normalized attempt rule out malformed URL joining and the prefix mismatch as sufficient explanations for both failures. A model appearing in `/models`, in a historical native catalog, or in a Free-tier price table does not prove the current project can call it through this interface. Current model/version availability, project access, and OpenAI-compatible exposure remain plausible; the missing Google error details prevent a confirmed upstream root cause.

#### Prepared diagnostic design

Use the same configured key and selected catalog row in both requests. Derive `{catalog_id}` from the row, including its `models/` prefix; derive `{completion_id}` with the existing completion-ID normalizer. The placeholders below are substituted at execution, not hardcoded in routing. Supply authentication privately; capture and sanitize the response before any gateway error mapping. No retries or model substitutions.

**A — native:** `POST https://generativelanguage.googleapis.com/v1beta/{catalog_id}:generateContent`, using the native Gemini API-key header.

```json
{"contents":[{"parts":[{"text":"Reply in one short English sentence: Why might rice seedlings turn yellow?"}]}]}
```

**B — OpenAI-compatible:** `POST https://generativelanguage.googleapis.com/v1beta/openai/chat/completions`, using bearer authentication.

```json
{"model":"{completion_id}","messages":[{"role":"user","content":"Reply in one short English sentence: Why might rice seedlings turn yellow?"}]}
```

| Diagnostic outcome | What it would show |
|---|---|
| A succeeds; B returns 404 | The model is callable natively for the project. Investigate OpenAI-compatible exposure or request handling rather than general model availability. |
| Both return 404 | Prioritize current model/version and project access; inspect Google's actual error fields before drawing a conclusion. |
| Both succeed | The simple requests work on both interfaces. The historical failures may depend on benchmark payload differences or changed availability; these two probes do not isolate which. |
| A returns 404; B succeeds | OpenAI-compatible access works for the bare ID; investigate the native resource path and method. |

The offline preparation preserved the isolated FreeAI link and the ledger at **8 of 10** requests used. The subsequent authorized executions are recorded below.

### Final live Gemini diagnostics — December 25, 2026

Both POST requests ran independently, even after A failed. They used the same configured Free-tier project key, identical synthetic English text, and a 256-token output cap. No streaming, discovery, retry, fallback, tools or additional request was used. The diagnostics captured Google's response directly before any gateway error mapping.

| Evidence | A — native Gemini | B — OpenAI-compatible |
|---|---|---|
| UTC dispatch time | `2026-12-25T01:56:58.122411+00:00` | `2026-12-25T01:56:59.112236+00:00` |
| Method and resolved endpoint | `POST https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent` | `POST https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` |
| Requested model | `models/gemini-2.5-flash-lite` | `gemini-2.5-flash-lite` |
| HTTP status / actual Google error | `404` / `404 NOT_FOUND` | `404` / `404 NOT_FOUND` |
| Client elapsed | 989.3 ms | 301.6 ms |
| Returned model / token usage / reported cost | Not returned | Not returned |
| Response `Date` | `Fri, 25 Dec 2026 01:57:02 GMT` | `Fri, 25 Dec 2026 01:57:03 GMT` |
| Response `Content-Type` | `application/json; charset=UTF-8` | `application/json; charset=UTF-8` |
| Request ID / retry headers | Not returned | Not returned |

**Sanitized request payloads**

```json
{"contents":[{"parts":[{"text":"Reply in one short English sentence: Why might rice seedlings turn yellow?"}]}],"generationConfig":{"maxOutputTokens":256}}
```

```json
{"model":"gemini-2.5-flash-lite","messages":[{"role":"user","content":"Reply in one short English sentence: Why might rice seedlings turn yellow?"}],"max_tokens":256,"stream":false}
```

**Actual sanitized upstream JSON.** Response A was an object; response B was a one-element array containing the same object. The error message below is Google's, not gateway-generated.

```json
{
  "error": {
    "code": 404,
    "message": "This model models/gemini-2.5-flash-lite is no longer available to new users. Please update your code to use models/gemini-3.5-flash-lite for the latest features and improvements. We recommend you to use the Interactions API (https://aistudio.google.com/docs/get-started).",
    "status": "NOT_FOUND"
  }
}
```

```json
[
  {
    "error": {
      "code": 404,
      "message": "This model models/gemini-2.5-flash-lite is no longer available to new users. Please update your code to use models/gemini-3.5-flash-lite for the latest features and improvements. We recommend you to use the Interactions API (https://aistudio.google.com/docs/get-started).",
      "status": "NOT_FOUND"
    }
  }
]
```

**Root cause supported by live evidence:** Google rejected this model for the configured project under its new-user availability restriction, even though it appeared in the catalog. Both interfaces independently returned the same explicit reason, so neither the payload prefix nor an OpenAI-specific request problem explains the persistent 404. Google suggested a replacement; its compatibility and eligibility for the actual account were not tested. No correction or model substitution was implemented.

The sanitized evidence is retained in `gemini-diagnostic-evidence.json` and the two-attempt `gemini-diagnostic-ledger.jsonl` in the existing isolated OpenCode temp directory. No credentials or request authentication headers are stored there. A read-only check confirmed FreeAI's verified Combo entry was unchanged. At that point, the cumulative budget was **10/10**.

### Model availability intelligence and bounded replacement verification

The existing gateway now separates inventory presence from eligibility and per-language verification. Circuit cooldowns or missing inventory can show as temporarily unavailable; an operator-disabled model shows as quarantined. An explicit account restriction or retirement creates a persistent hold scoped to that provider's registry row. Refresh, restart and a generic model-enable toggle do not clear it, and old successful benchmarks cannot override it. The hold is not a global model-name blacklist. Deliberate revalidation after new evidence is required before a held row may return.

The adapter distinguishes recognized account restrictions and retirements from generic 404s, quota exhaustion, authentication and server failures. It records allowlisted provider code/status, recognized message text, vetted request IDs when supplied, and UTC observation time. Unrecognized free-form message text is redacted because it may echo prompts or credentials. Runtime events and the registry retain sanitized evidence; benchmark rows retain per-attempt evidence. Provider suggestions are displayed as candidates and checked against inventory, free-tier and approval evidence, capability and availability gates. They do not grant verification or automatically activate a model. No schema migration was needed.

The prior diagnostic evidence marked `models/gemini-2.5-flash-lite` **account-restricted** in the isolated registry. The new inventory refreshed **75 Gemini rows** with no additions or removals. The hold survived rediscovery. Google's suggested `models/gemini-3.5-flash-lite` matched the live catalog, the recent official Standard Free Tier input/output pricing evidence and the text capability checks. Its earlier disabled state came from being held out of the prior one-model trial; the test harness explicitly enabled only that selected candidate for this authorized benchmark. It was selected from evidence, not hardcoded into routing.

| Language | Result | Gateway elapsed | Finish | Prompt / completion tokens | Reasoning / reported cost |
|---|---|---:|---|---:|---|
| English | PASS, HTTP 200 | 3,260.3 ms | `stop` | 62 / 58 | Not reported |
| Telugu | PASS, HTTP 200 | 2,228.1 ms | `stop` | 85 / 110 | Not reported |
| Hindi | PASS, HTTP 200 | 2,080.7 ms | `stop` | 73 / 73 | Not reported |

All answers were visible and passed the language and relevance checks. The catalog ID was `models/gemini-3.5-flash-lite`; the normalized request ID and returned ID were both `gemini-3.5-flash-lite`. The trial used the owner-confirmed project with no billing account and an independently price-matched free model. Gemini did not report a cost; this is not a provider billing statement. No retries or extra requests were made.

The isolated registry now contains `gemini::models/gemini-3.5-flash-lite` and `freeai::cheaperinference/beam-contributor`, both for `en`, `te` and `hi`. Fresh-process verification using a copy of the persisted registry and fake adapters selected **9 FreeAI and 9 Gemini** routes across 18 requests, passed cross-provider failover with the failing circuit opening, and observed a peak of **one in-flight call per provider** under the configured one-call test caps. The authenticated admin rendered the held model, Google evidence, replacement and both Combo members; unauthenticated access redirected to login. A read-only check confirmed the original registry and **14-request** ledger. The offline harness's verification assertions passed before Windows returned a temporary-copy cleanup error; the subsequent independent read-only check confirmed membership and request accounting.

**Offline regression:** 154 focused gateway, admin and provider-facade tests passed (one Starlette warning); Ruff and formatting passed. No live request was used for routing, failover, concurrency, admin or persistence verification.

## Combo, routing, persistence and admin monitoring

| Check | Result |
|---|---|
| Isolated `farmmate-auto` membership | **PASS.** FreeAI and the verified Gemini replacement are enabled for all three tested languages; the old Gemini catalog entry is held. The original registry was verified read-only after the mocked checks. |
| Adaptive routing, failover, circuits and concurrency | **PASS mocked.** `test_routing.py`, `test_gateway_service.py` and `test_concurrency.py`: **34 passed in 10.14 seconds**. Covered weighted distribution and provider fairness, cross-provider fallback on 503, shared rate-limit blocking, half-open recovery, quota sharing, queue saturation and cancellation. Offline selection on the persisted live evidence also resolved FreeAI for its three passing languages. Live dual-provider generation was **NOT RUN**; Gemini failed before it could join. |
| Admin monitoring | **PASS offline using live evidence.** The authenticated gateway view rendered both inventories, the Gemini `model_not_found` benchmark and the preserved FreeAI membership. Unauthenticated access redirected to login. The admin gateway had no upstream adapters and the request ledger was unchanged. |
| Isolated evidence | The registry, public pricing evidence and two sanitized request ledgers are in the local OpenCode temp directory `farmmate_phase3_freeai_trial_20261224`. The ledgers store operation labels and HTTP statuses, not credentials, prompts or answers. |
| Existing local and production registries | No changes. The prior read-only check of the existing local registry found zero enabled links. Production membership was **NOT RUN** and remains unknown; the isolated approval is not production approval. |

## Remaining gates

1. **Gemini:** The replacement passed the isolated synthetic trial. The old model remains held for the trial account, Gemini unpaid terms still restrict personal data, and the live request budget is exhausted. Database rotation verification is already complete.
2. **FreeAI:** The isolated candidate passed. Keep normal farmer traffic disabled pending commercial-use and data-processing review, downstream processing and retention/deletion checks, and owner production approval.
3. **Production and deployment:** No production settings, database, billing, or application code were changed. No GitHub push, Render deployment, production migration, APK rebuild, or full regression rerun was performed.
