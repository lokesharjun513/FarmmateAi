# AI Gateway V2 — Provider Activation Plan (DRAFT — NOT APPROVED)

**Branch:** `feature/ai-gateway-premium`
**Frozen implementation:** `d432e5d` (Admin Portal frozen after owner visual acceptance on 2026-12-30)
**Document status:** Phase 1 (Gemini compliance and free-tier verification) complete on **2026-12-30**; pending owner approval. **No provider is activated, no API key is installed, and no external AI request has been made.** All steps remain blocked until the configuration and privacy requirements in §0 and the Phase 1 owner checklist are explicitly approved.

Scope: enable `farmmate-auto` routing through two providers only after independent verification:

- Provider 1 — `gemini` (`AI_PROVIDER_1_*`, `https://generativelanguage.googleapis.com/v1beta/openai/`) — **Phase 1 reviewed below**
- Provider 2 — `freeai` (`AI_PROVIDER_2_*`, `https://www.freeai.com/api/v1`) — **deferred; not evaluated in Phase 1**

No Admin Portal redesign, mobile APK rebuild, merge, push, deploy or production database write is part of this plan.

---

## 0. Mandatory approval gate (before any provider contact)

The frozen implementation already fails closed: `maintenance.py` blocks discovery unless the provider row is `enabled`, `approved`, `free_tier_verified`, and `api_url` matches configuration; `eligibility.py` blocks models without free-cost evidence; `AI_FREE_ONLY=true` is mandatory by configuration validation. **These gates must not be bypassed or relaxed.**

Owner must approve, in writing, each item before activation:

1. Recorded commercial-use terms and privacy review for **both** Gemini (Phase 1 findings above, pending owner approval) and FreeAI (separate future evaluation) (§3).
2. Account-specific `RPM`, `TPM`, `RPD` values set below verified account ceilings (§5, §1.2 — public docs do not publish text-model quotas).
3. Exact verified free model IDs for `AI_PROVIDER_n_FREE_MODELS` where discovery cost evidence is untrustworthy (§7, §1.1 finding 6).
4. Explicit confirmation that the Gemini project is **Free Tier with no Cloud Billing account/payment method** (and, when evaluated, FreeAI has no automatic paid spillover) with hard billing controls in place (§11, §1.1 finding 9).
5. Strictly isolated activation environment and manual-only admin actions first (no farmer traffic during verification).

Only after 1–5 are approved may credentials be supplied and `enabled=true` applied in an isolated environment. Approval flags and free-tier verification are then granted explicitly in the protected Admin Portal (`POST /admin/ai-gateway/providers/approval`, confirmation required, audit-logged) — **never** inferred from a successful response, model name or past usage.

---

## Phase 1 — Gemini compliance and free-tier verification (2026-12-30)

**Scope:** Gemini Developer API (`generativelanguage.googleapis.com`), **Free Tier only**. FreeAI is not evaluated here. All findings are from current official Google documentation fetched and verified on **2026-12-30**; no API key was installed, no model endpoint was called, and no farmer data was sent.

### 1.1 Findings (each with official source, conditions and unresolved risks)

| # | Finding | Official source URL (verified 2026-12-30) | Applicable conditions | Unresolved risks |
|---|---|---|---|---|
| 1 | **Commercial-use eligibility for the free API tier:** Yes for professional/business developers building API clients, including unpaid quota; not for consumer use. No explicit commercial ban on the free tier. 18+ only; API clients must not be directed at or likely accessed by under-18s. Must comply with Google API ToS, Gemini Additional Terms and Prohibited Use Policy. | https://ai.google.dev/gemini-api/docs/terms (effective 2026-03-23); https://developers.google.com/terms (2021-11-09); https://policies.google.com/terms/generative-ai/use-policy (2024-12-17; update 2027-01-05) | Entity-level acceptance; comply with law and third-party rights; keep credentials confidential; no competing models, no reverse engineering; no clinical/medical-advice use; required attribution where returned by API. | Prohibited Use Policy update effective 2027-01-05; agronomic advice accuracy/disclaimers and local farmer consent obligations remain owner responsibilities. Terms may change with 30 days' notice (immediately for new features/legal reasons). |
| 2 | **Privacy and farmer-data processing conditions:** Unpaid Services explicitly instruct **"Do not submit sensitive, confidential, or personal information to the Unpaid Services."** Google uses submitted content and responses to provide, improve and develop Google products/services/ML technologies; human reviewers may read, annotate and process API input/output (disconnected from Google Account, API key and Cloud project before review). API Terms §5b grants Google a perpetual, irrevocable, worldwide, sublicensable, royalty-free license to Use submitted content to provide, secure and improve the APIs. Paid Services instead process under the Data Processing Addendum (Google as Data Processor) and do not use prompts/responses to improve products. | https://ai.google.dev/gemini-api/docs/terms#unpaid-services ; https://ai.google.dev/gemini-api/docs/terms#data-use-paid ; https://developers.google.com/terms#b_submission_of_content ; https://business.safety.google/processorterms/ | Free tier is suitable only for non-personal, non-confidential, synthetic content. Paid tier requires active Cloud Billing; paid prompts/responses still logged for a limited period solely for Prohibited Use Policy/security/legal disclosures, potentially stored/cached in any country where Google or agents operate. | **Farmer personal data (names, mobile, email, precise location, farm identifiers) cannot be sent on the free tier.** India DPDP Act / local consent, data-transfer and processor-agreement review not covered by these docs; owner legal review required. |
| 3 | **Are prompts/responses used for model training?** **Yes on Free/Unpaid Services** — pricing tables state "Used to improve our products: Yes" for every free text model; Additional Terms state content is used to improve and develop Google products and ML technologies. **No on Paid Services** ("Used to improve our products: No"), except the invite-only Contributor Tier (50% discount on Carbon/Neon in exchange for data use) and voluntary dataset donation/feedback via AI Studio Logs. | https://ai.google.dev/gemini-api/docs/pricing ; https://ai.google.dev/gemini-api/docs/terms#data-use-unpaid ; https://ai.google.dev/gemini-api/docs/logs-policy ; https://ai.google.dev/gemini-api/docs/terms#grounding-with-google-search | Human-review disconnection applies to Unpaid Services and to datasets voluntarily shared with Google. Grounding (not used by this gateway) stores prompts/context/output for 30 days for debugging/testing. | No opt-out of product improvement on the free tier (except EEA/CH/UK where Paid data-use terms apply regardless of payment). Any accidental billing upgrade changes the data terms; any opted-in dataset donation or Contributor Tier re-enables training use. |
| 4 | **Data retention and privacy controls:** Paid/billing-enabled projects: developer API logs are private to the Cloud project, **default maximum retention 55 days**, adjustable to **7 / 14 / 28 / 55 days** via AI Studio Logs; logging on by default for Interactions API calls and Generate Content calls in projects created on/after 2026-10-26; can be toggled off. Prompts/responses in logs are **not** used for product improvement by default. Unpaid tier: no numeric retention window published in Terms; "limited period" for safety logging on Paid Services. Other operational/usage data remains under Google Controller-Controller DPT and Privacy Policy. | https://ai.google.dev/gemini-api/docs/logs-policy ; https://ai.google.dev/gemini-api/docs/terms#data-use-paid ; https://business.safety.google/controllerterms/ ; https://policies.google.com/privacy | Controls: shorten or disable AI Studio logging, do not create/donate datasets, do not enable Contributor Tier, do not enable Grounding, restrict key to Gemini API and IP, monitor AI Studio Usage. | Exact safety-log retention duration not numerically stated; transient caching "in any country" is permitted; the Gemini Developer API does not provide per-request Cloud Audit `DATA_READ` logs, caller IP or user-agent telemetry (per API-key docs) — migrate to Gemini platform API (`aiplatform.googleapis.com`) if required. |
| 5 | **India-specific service availability and applicable terms:** **India is listed as an available region** for Gemini API and Google AI Studio; the Paid-only restriction applies to EEA, Switzerland and UK, **not India**. Free tier may require mobile-device QR verification (physical phone required; desktop/emulator/rooted Android cannot; unverified projects return `403 FREE_TIER_VERIFICATION_REQUIRED`). For billing addresses in India, Google Cloud Regional Modifications substitute **laws of India / exclusive courts of New Delhi**, claims against **Google Cloud India Private Limited** (non-exclusive reseller; services provided by Google Asia Pacific Pte. Ltd.), and India-specific GSTIN, withholding-tax and 60-day invoice terms. New India self-serve billing signups use INR; older USD accounts in India cannot enable Prepay (must create a new Cloud Billing account). | https://ai.google.dev/gemini-api/docs/available-regions ; https://ai.google.dev/gemini-api/docs/verification ; https://cloud.google.com/terms/regional-modifications (Asia Pacific – India) ; https://ai.google.dev/gemini-api/docs/billing#cannot-setup-prepay | Free tier available in India subject to verification; paid tier subject to India Cloud terms and local tax compliance. | India DPDP Act obligations (consent, notice, processor contract, cross-border transfer, deletion) are **not** addressed in the cited Gemini docs; legal review required before any farmer personal data processing. |
| 6 | **Current free-tier model availability:** Free Tier "Free of charge" input and output (Standard) for text-capable models: `gemini-helium`, `gemini-4-hydrogen`, `gemini-3.8-flash`, `gemini-3.6-flash`, `gemini-3.5-flash-lite`, `gemini-3.1-flash-lite`. **Not available on Free:** `gemini-4-carbon`, `gemini-4-neon`, `gemini-3.1-pro-preview`. Deprecated/redirected: `gemini-2.5-flash` → `gemini-3.5-flash-lite`; `gemini-2.5-pro` → `gemini-3.8-flash`; `gemini-2.0-flash` / `gemini-2.0-flash-lite` shut down; `gemini-2.5-flash-lite` restricted to past active users. All free text models show "Used to improve our products: Yes". | https://ai.google.dev/gemini-api/docs/pricing ; https://ai.google.dev/gemini-api/docs/models ; https://ai.google.dev/gemini-api/docs/deprecations | `/models` returns many non-text and paid/unknown-cost models (image, audio, video, Live, Decision, Embedding); frozen `eligibility.py` requires text capability plus free-cost evidence (`free: true`, verified zero pricing, or exact `AI_PROVIDER_1_FREE_MODELS`). | Model availability, aliases and free-tier status change over time; deprecations can silently reroute old IDs to replacements at different prices. Owner must verify exact free IDs in their own project and set `AI_PROVIDER_1_FREE_MODELS` explicitly. |
| 7 | **Account-specific RPM, TPM and RPD limits:** Public docs define three dimensions (RPM, input TPM, RPD per project, not per API key; RPD resets at midnight Pacific time), state that **"Specified rate limits are not guaranteed and actual capacity may vary"**, and no longer publish general text-model RPM/TPM/RPD tables — they direct owners to the authenticated AI Studio rate-limits dashboard. Public numeric Free tables exist only for specialized models (e.g., Gemini Transcribe 1: 30 RPM / 100,000 TPM / 300 RPD; Gemini Decision 2: 200 RPM / 50,000 TPM / 10,000 RPD), which are **not** our chat models. Spend-based rate limits: Free = N/A, Tier 1 = $10 / 10 min, Tier 2–3 = $200 / 10 min. | https://ai.google.dev/gemini-api/docs/rate-limits ; https://aistudio.google.com/rate-limit?timeRange=last-28-days (requires sign-in) | Limits are tied to the billing account usage tier and model; rate limits are enforced per Google Cloud project and shared across all keys in the project. | **Actual RPM/TPM/RPD for the candidate free text models cannot be established from public documentation.** Must be read manually from the owner's AI Studio dashboard (§1.2); do not configure `AI_PROVIDER_1_RPM/TPM/RPD` until verified. |
| 8 | **Billing requirements and paid-usage risks:** Free tier requires no payment method (some projects need verification) and offers free input/output tokens. Paid tier requires an active Cloud Billing account and usually a **$5 minimum Prepay purchase** (Prepay is default for new users from 2026-03-23; Postpay transition possible); tier spend caps $250 / $2,000 / $20k–$100k+; project spend caps are experimental with ~10-minute billing latency and possible overages; Prepay balance $0 → HTTP 402 and all keys on the billing account stop; auto-reload and monthly auto-charge limit exist. Google Cloud $300 Welcome credit is excluded from Gemini API from March 2026. | https://ai.google.dev/gemini-api/docs/billing ; https://ai.google.dev/gemini-api/docs/pricing ; https://ai.google.dev/gemini-api/docs/api-key | Free vs Paid data terms are determined by whether the project has an active Cloud Billing account — **any billing link upgrades the data terms**, even for AI Studio usage with a paid key in the project. | Risks: accidental billing-account link; auto-reload; unverified model IDs rerouting to paid models; ~10-minute billing/overages latency on paid accounts; price changes on 30-day notice; key compromise consuming quota/billing. |
| 9 | **Can paid usage be reliably prevented?** **Yes at account level for a dedicated Free-Tier-only project** with no Cloud Billing account/payment method, auto-reload off, a restricted single-purpose auth key, and no paid models; **application-side controls reinforce but cannot replace account-level isolation.** The frozen gateway enforces `AI_FREE_ONLY=true` (settings validation), free-cost eligibility evidence, nonzero-cost/HTTP 402 provider suspension, 2 concurrent calls per provider / 1 per model, and bounded admin discovery/benchmarks (60 s cooldown, 5 models/run, 90 calls/day UTC). | https://ai.google.dev/gemini-api/docs/billing ; https://ai.google.dev/gemini-api/docs/api-key ; https://ai.google.dev/gemini-api/docs/terms#unpaid-services ; frozen `backend/app/core/config.py`, `app/modules/ai_gateway/{eligibility,maintenance,service}.py` | Use a dedicated Google Cloud project with **billing disabled** and a key restricted to the Generative Language API (auth key default since 2026-05-28; unrestricted standard keys rejected). | No absolute guarantee against Google-side price/model changes, account upgrades performed by an owner, or billing lag on paid accounts. Conversely, **real farmer-data processing requires the Paid Tier (DPA, no training), which necessarily incurs cost** — free-tier-only and real farmer data are mutually incompatible. |
| 10 | **Suitability: synthetic-only testing vs real farmer requests:** **Synthetic-only testing: suitable** (deterministic non-personal agricultural prompts in `en`/`te`/`hi`, provider discovery, bounded synthetic benchmarking). **Real farmer requests: NOT suitable on the Free Tier** (personal/confidential data prohibited; content used for product improvement and human review). Real farmer traffic requires a separate Paid Tier + DPA + billing/spend approval + legal/consent review. | https://ai.google.dev/gemini-api/docs/terms#unpaid-services ; https://ai.google.dev/gemini-api/docs/terms#data-use-paid ; https://ai.google.dev/gemini-api/docs/benchmarking (synthetic checks are not agronomic validation) | Synthetic prompts must contain no farmer PII, location, mobile, email or confidential business data. Passing synthetic checks are not agronomic correctness validation. | Free-tier quota volatility and model deprecation make synthetic results non-reproducible over time; any accidental farmer PII submitted on free tier is subject to product-improvement use and cannot be recalled. |

### 1.2 Public limits vs actual account-specific quotas — manual owner verification

Public documentation does **not** provide RPM/TPM/RPD numbers for `gemini-helium`, `gemini-4-hydrogen`, `gemini-3.8-flash`, `gemini-3.6-flash`, `gemini-3.5-flash-lite` or `gemini-3.1-flash-lite`. The owner must verify these manually in the **dedicated free-tier Google Cloud project** before any values are entered in `backend/.env`:

1. Sign in to Google AI Studio (`https://aistudio.google.com`) with the dedicated account and select/confirm the intended project on **Projects** (`https://aistudio.google.com/projects`): confirm **Billing Tier = Free**, no linked Cloud Billing account, no payment method, no auto-reload.
2. If the project shows **Verification needed**, complete mobile-device QR verification at `https://aistudio.google.com/verify?project=PROJECT_NUMBER` using a physical non-rooted Android phone with Play services or iPhone iOS 16.4+ with App Clips (desktop/emulator cannot verify). Creating a new key does not bypass project verification.
3. Open **Rate limits** (`https://aistudio.google.com/rate-limit?timeRange=last-28-days`) and record per-model **Free** tier RPM, input TPM and RPD (plus any TPD or context-window restrictions) for the exact model IDs to be allowlisted. Note the reporting date and screenshot the dashboard into the owner's private compliance record (no secrets in screenshots).
4. Open **Usage** (`https://aistudio.google.com/usage`) and confirm zero spend / Free plan; confirm **Logs** (`https://aistudio.google.com/logs`) has no voluntary dataset donations and Contributor Tier is off; on **API Keys** (`https://aistudio.google.com/api-keys`) confirm the key is restricted to the Generative Language API (auth key preferred) and never embedded client-side.
5. Supply only the **account-specific** conservative values (strictly below observed ceilings, e.g. well under 50% to leave discovery/benchmark headroom) as `AI_PROVIDER_1_RPM`, `AI_PROVIDER_1_TPM`, `AI_PROVIDER_1_RPD`, and supply the exact verified free IDs as `AI_PROVIDER_1_FREE_MODELS`. Keep `AI_PROVIDER_1_APPROVED=false` and `AI_PROVIDER_1_FREE_TIER_VERIFIED=false` until owner sign-off; grant only through the Admin Portal approval flow.

### 1.3 Phase 1 GO / NO-GO recommendation (Gemini Free Tier)

| Activity | Recommendation | Required conditions / rationale |
|---|---|---|
| **Synthetic model discovery** | **CONDITIONAL GO** — permitted for non-personal synthetic verification; **not authorized to execute yet** | Owner completes §1.2 verification, confirms Free-tier-only project with no billing account, records account-specific RPM/TPM/RPD and exact free model IDs, and approves written terms/privacy findings. Then enable in isolated environment with `SCHEDULER_ENABLED=false`, `AI_GATEWAY_BACKGROUND_ENABLED=false`, manual audited admin action only. No farmer data. |
| **Synthetic benchmarking (`en`/`te`/`hi`)** | **CONDITIONAL GO** — permitted for non-personal synthetic verification; **not authorized to execute yet** | Same conditions plus `AI_PROVIDER_1_FREE_MODELS` allowlist of verified free text IDs, bounded caps (5 models/run, 90 calls/day UTC, 60 s cooldown), synthetic-only prompts, no agronomic-validity claim. |
| **Production farmer-data processing** | **NO-GO** | Free-tier terms prohibit sensitive/confidential/personal information and explicitly use submitted content/responses to improve Google products and ML technologies, including human review. Requires a **separate** paid-tier decision: active Cloud Billing, DPA review, no-training confirmation, logging/retention controls, spend caps, India DPDP/consent legal review, and owner approval. Free-tier-only with zero paid usage cannot satisfy this path. |

**Next gate:** Wait for owner written approval of these Phase 1 findings and §1.2 manual verification results. FreeAI (Provider 2) will be evaluated separately afterward. Phase 2 (credential entry, provider approval, discovery/benchmark execution) is **not started**.

---

## 1. Gemini configuration (`AI_PROVIDER_1_*`)

| Variable | Planned value / rule |
|---|---|
| `AI_PROVIDER_1_NAME` | `gemini` (stable identity; name, not number, is identity in the registry) |
| `AI_PROVIDER_1_URL` | `https://generativelanguage.googleapis.com/v1beta/openai/` (HTTPS OpenAI-compatible base; adapter appends `/models` and `/chat/completions`) |
| `AI_PROVIDER_1_KEY` | Owner-supplied key in ignored local env / deployment secret store only; never in tracked files or logs |
| `AI_PROVIDER_1_ENABLED` | `false` until §0 approval; then `true` in isolated environment |
| `AI_PROVIDER_1_APPROVED` | `false` until §3 and §4 pass; set via Admin Portal |
| `AI_PROVIDER_1_FREE_TIER_VERIFIED` | `false` until §4 passes; set via Admin Portal |
| `AI_PROVIDER_1_RPM`, `_TPM`, `_RPD` | Conservative positive integers below the verified account limits (§5) |
| `AI_PROVIDER_1_FREE_MODELS` | Exact, case-sensitive, independently verified free model IDs only if discovery pricing is untrustworthy |
| `AI_PROVIDER_1_MAX_CONCURRENT` / `_MODEL_CONCURRENT` | Conservative (configuration safety cap of 2 concurrent calls per provider, 1 per model; `model_concurrent <= max_concurrent`) |
| `AI_PROVIDER_1_TEMPERATURE_ENABLED` / `_TOKEN_FIELD` / `_REASONING_EFFORT` | Set only if verified against the chosen models' payload compatibility (`max_tokens`, `max_completion_tokens` or `none`; reasoning effort `none/minimal/low/medium/high`) |

Global invariants stay unchanged: `AI_MODEL=farmmate-auto`, `AI_FREE_ONLY=true`, `AI_ROUTING_STRATEGY=adaptive_round_robin`, `AI_GATEWAY_BACKGROUND_ENABLED` disabled in isolated test mode; numbered provider config takes precedence over legacy `AI_API_*`.

## 2. FreeAI configuration (`AI_PROVIDER_2_*`)

Same field contract with `AI_PROVIDER_2_NAME=freeai`, `AI_PROVIDER_2_URL=https://www.freeai.com/api/v1`, and owner-supplied `AI_PROVIDER_2_KEY`. Because FreeAI is a third-party aggregator, §3 verification is stricter: confirm the exact domain ownership, OpenAI-compatible endpoint version, whether it proxies paid upstream models, how free-tier claims are enforced, and whether any model can bill the account. If any of those cannot be verified, leave `ENABLED=false`, `APPROVED=false`, `FREE_TIER_VERIFIED=false` and exclude the provider from routing.

A changed `URL` clears approvals; for an account/key change, revoke approvals and free-tier verification first, then re-verify. Unused provider numbers must remain explicitly disabled.

## 3. Commercial-use terms and privacy verification

Record outside the secret store (review date, terms version, account/project ID, reviewer) for **each** provider:

- Commercial use permitted for a farming assistant serving end users; no prohibition on automated/completion API use.
- Training on prompts/completions: opt-out or no-training guarantee for API traffic; documented retention window and deletion rights.
- Data location, sub-processors, and any cross-border transfer constraints relevant to farmer data.
- Free-tier restrictions (non-production clauses, rate ceilings, advertising/data-sharing conditions).
- Billing controls: hardZero-spend or no-card-free account, spending caps/alerts, and what triggers auto-upgrade or paid spillover.
- Outbound sanitization confirmation: `privacy.sanitize_outbound()` on `ComboGateway.generate()` and `filter_context()` removes farmer PII (names, mobile, email, precise location, credentials) before any upstream request; only sanitized synthetic prompts are used during verification.

**Do not approve using past usage, a model name, or a successful response as evidence of terms or free-tier compliance.** Written/documented provider terms and account settings are the only acceptable evidence.

## 4. Free-tier verification

1. Confirm each account is free tier with no automatic paid conversion; capture dated evidence of the account plan and billing controls.
2. After §0 approval and explicit Admin Portal approvals, run bounded read-only discovery (`POST /admin/ai-gateway/discovery`, audit-logged, 60 s cooldown).
3. Require per-model free evidence: `free: true` or verified zero input/output pricing from `/models` metadata, or exact case-sensitive IDs in `AI_PROVIDER_n_FREE_MODELS`. Unknown pricing, `:free` suffix alone, or positive/contradictory prices do not qualify.
4. Any nonzero reported completion cost or HTTP 402 immediately suspends the provider; investigate the account before any circuit reset.

## 5. Account-specific RPM, TPM and RPD limits

Set `AI_PROVIDER_n_RPM`, `AI_PROVIDER_n_TPM`, `AI_PROVIDER_n_RPD` as **positive integers strictly below** the verified account ceilings, with headroom for multiple models and synthetic completions (quotas are shared across the provider's model IDs and benchmark traffic). Missing values mean **unknown, not unlimited**; do not route to a provider with unknown quotas. Single-process deployment only, so in-process counters reflect actual concurrency.

Record the source of each ceiling (provider dashboard/terms, dated) and re-check after any plan change.

## 6. Model discovery

- Trigger only via the authenticated Admin Portal `POST /admin/ai-gateway/discovery` (`ai_gateway.manage` + CSRF + audit row), with 60 s cooldown; or bounded background discovery only when explicitly enabled outside isolated test mode.
- Discovery fetches `/models`, classifies candidates, and writes sanitized metadata only (no upstream response bodies, keys or prompts persisted).
- Verify `discovery_status=SUCCEEDED`, `last_discovery_at`, discovered model count, and any `last_error_code` / `blocked_reason` on provider cards. `not_approved` means the approval/free-tier gate held, not a network failure.

## 7. Model eligibility

A model enters `farmmate-auto` only when all frozen gates hold:

1. Provider `enabled`, `approved`, `free_tier_verified`, with matching configured `api_url`.
2. Text-generation capability and verified free-cost evidence (`free: true`, zero input/output pricing, or verified `FREE_MODELS` allowlist entry).
3. Unexpired **passing** synthetic benchmark evidence in all three languages (`en`, `te`, `hi`).
4. Output/context budget fits the request, provider/model circuits are closed, rate-limit block elapsed, and concurrency/quota permits admission.
5. `repo.sync` refreshes combo membership; `active_members > 0` in the portal is the signal that routing is possible.

Disable unsuitable models explicitly; never relax eligibility to populate the combo.

## 8. Synthetic benchmarking (English, Telugu, Hindi)

- Run bounded `POST /admin/ai-gateway/benchmark` (`ai_gateway.manage` + CSRF + audit row): max **5 models per run**, **90 calls per UTC day**, with cooldown.
- `benchmark.py` uses deterministic non-farmer agricultural prompts in `en`, `te`, `hi` (SHA-1, 30 s step not used here; synthetic checks only), checks completion, non-empty visible answer, language terms, and sanitized evidence. Response text is **never persisted**.
- Inspect per-language evidence and latency in the portal's Benchmark & quality review. **Passing synthetic checks are not agronomic validation** — owner review of answer quality remains a separate gate before farmer traffic.
- Re-run after any model inventory, key, or provider approval change; revoked free evidence automatically expires old passing benchmarks (`expire_model_benchmarks`).

## 9. Intelligent routing and fallback

- `farmmate-auto` remains the stable virtual model; `adaptive_round_robin` selects among eligible combo members using sanitized language/context, capacity and health signals.
- `AI_MAX_ATTEMPTS=3`, `AI_CONNECT_TIMEOUT=5`, `AI_ATTEMPT_TIMEOUT=12`, `AI_REQUEST_TIMEOUT=30`, `AI_TOTAL_TIMEOUT=55` (effective deadline `min(30, 55)=30 s` for the gateway).
- Verify fallback through isolated synthetic requests: primary model/provider error categories (410 model retired, 429 rate limit, timeout, 5xx, safety classification limited to 400/403) must advance to another eligible member rather than hard-fail; `promptFeedback: null` must not crash the adapter.
- Verify zero farmer data leaves the isolated test environment; no real farmer prompts are used for activation verification.

## 10. Rate-limit and circuit-breaker verification

- `AI_CIRCUIT_BREAKER_ENABLED=true`, `AI_FAILURE_THRESHOLD=3`, `AI_MODEL_COOLDOWN=60`; authentication, payment and rate-limit blocks remain mandatory regardless of circuit state.
- `service.py` sets `quota[name].blocked_until` from rate-limit retry hints and suspends providers on `authentication` / `payment_required`; `maintenance.py` skips discovery while blocked.
- Verify against admin `Runtime overview` and provider cards: circuit `CLOSED/OPEN`, `blocked_until`, `health_status`, `discovery_status`, and `config_warnings` (variable names only, never values).
- Verify `POST /admin/ai-gateway/providers/reset-circuit` clears circuit, `suspended`, `removed`, `restored`, `blocked_until` and persisted block metadata **only after** the underlying account/quota issue is resolved and owner authorizes reset.

## 11. Prevention of paid API usage

- `AI_FREE_ONLY=true` is required by settings validation and cannot be disabled for this deployment without an explicit owner decision; paid routing is unsupported.
- Keep both provider accounts strictly free with no automatic paid spillover; enforce hard provider-side spend caps/billing alerts before supplying keys.
- Only verified free models with cost evidence or exact `FREE_MODELS` allowlist entries are eligible; positive/contradictory prices veto the allowlist.
- Any nonzero reported completion cost or HTTP 402 triggers immediate provider suspension and investigation before any reset.
- For Gemini specifically, keep the dedicated Google Cloud project on **Free Tier with no Cloud Billing account or payment method**, auto-reload off, and one restricted auth key — the strongest available prevention of paid usage (§1.1 finding 9). Never send farmer personal/confidential data to this free-tier project (§1.1 findings 2–3).
- Keep `AI_GATEWAY_BACKGROUND_ENABLED=false` and `SCHEDULER_ENABLED=false` during isolated verification so no unsolicited discovery/benchmark calls consume quota; run only deliberate audited admin actions.
- Stop/rollback immediately if either account reports billed usage: set `AI_PROVIDER_n_ENABLED=false`, revoke approvals and free-tier verification in the Admin Portal, remove keys from the environment, and restart.

---

## 12. Owner sign-off checklist (all unchecked = NO-GO)

- [ ] Gemini Phase 1 findings (§1.1) reviewed and approved for **synthetic-only** discovery and benchmarking
- [ ] Gemini §1.2 manual owner verification completed: Free project with no billing account, verification status, account-specific RPM/TPM/RPD and exact free model IDs recorded privately
- [ ] Separate paid-tier + DPA + India DPDP/consent + spend-cap decision recorded before any real farmer-data processing (**currently NO-GO**)
- [ ] FreeAI commercial-use terms, domain ownership, aggregator/free-tier behavior, privacy and billing controls recorded and approved (Phase 2, deferred)
- [ ] Both accounts confirmed free tier with no automatic paid spillover; hard billing controls verified
- [ ] Account-specific `RPM`, `TPM`, `RPD` documented and configured below ceilings for each provider
- [ ] Free model IDs / cost evidence verified and approved
- [ ] Isolated environment confirmed (no production database, no farmer traffic, scheduler/background disabled)
- [ ] Credentials supplied privately only after the above approvals
- [ ] Explicit Admin Portal approval + free-tier verification granted and audit-reviewed
- [ ] Discovery, eligibility, `en`/`te`/`hi` synthetic benchmarks, routing/fallback and rate-limit/circuit checks pass
- [ ] Owner authorizes any production rollout in a separate decision (not part of this plan)

---

## 13. Automatic discovery — implementation and final verification (2026-12-30)

> This section supersedes the discovery-gate statements in §0/§6 above for the
> *metadata-only* discovery path. Inference gates are unchanged: discovery
> never grants approval, free-tier verification, benchmark passage, or routing
> eligibility. **No live provider call has been made; owner approval is still
> required before live Gemini (or FreeAI) discovery.**

### 13.1 Implementation

- Any enabled `AI_PROVIDER_<n>_*` block with key + base URL is auto-detected
  from environment configuration. On startup (never in test/testing) and via
  the background maintenance loop (default refresh `AI_MODEL_REFRESH_HOURS=6`),
  the gateway fetches `GET /models` — metadata only, never completions, never
  farmer data — from OpenAI-compatible providers (FreeAI/compatible) and the
  Gemini native/OpenAI-compatible shapes, with pagination, deduplication
  (by completion model ID) and repeated-cursor protection.
- Retry/backoff is bounded (`AI_DISCOVERY_MAX_RETRIES`,
  `AI_DISCOVERY_BACKOFF_SECONDS`) and applies only to 429/5xx/timeout;
  authentication failures suspend the provider instead of looping.
- A complete, successful inventory reconciles the DB inventory: new models
  are added, missing models are deactivated as `retired`, reappearing models
  reactivate. Any partial/failed discovery preserves the previous inventory
  and records `FAILED` + error category. Concurrent runs (startup, background,
  manual Admin refresh, provider reload) share one `refresh_lock`.
- Capabilities are classified from metadata + model ID (`capabilities.py`):
  text generation vs image/video/audio/embeddings/other. Pricing evidence is
  `free` / `paid` / `unknown`: explicit nonzero (including negative or
  malformed) input/output pricing overrides conflicting free metadata and
  fails closed; incomplete pricing stays unknown. Unknown/paid/unverified
  models are excluded from `farmmate-auto` routing; all existing free-only,
  quota, synthetic-benchmark (separately authorized, synthetic prompts only)
  and privacy gates remain enforced. Gemini Free Tier therefore still cannot
  process real farmer requests (see §1.1 finding 10).
- The Admin Portal shows actual discovery status/error/last success/next
  refresh per provider and per-model capability + pricing evidence +
  exclusion reason. **Reload providers** (`POST /admin/ai-gateway/providers/reload`)
  requires `ai_gateway.manage` + CSRF, is cooldown-limited and audit-logged
  (provider names only), rebuilds adapters for added/removed/URL/key/discovery
  changes, then queues discovery. It re-reads `.env`, but platform-injected
  variables (present before dotenv preload) always win over the local file;
  no request data can modify environment variables. Key rotation alone also
  rebuilds the adapter.
- Security: provider URLs must be full `https://` dotted-host base URLs —
  literal loopback/private/link-local IPs, `localhost`, `.local`/`.internal`,
  credentials-in-URL and non-HTTPS are rejected at config validation; redirects
  are never followed (`follow_redirects=False`, `trust_env=False`) so bearer
  keys cannot leak cross-origin; for real transports the hostname is resolved
  before each request phase and any non-global address (private, loopback,
  link-local incl. cloud metadata `169.254.169.254`, reserved/multicast,
  CGNAT) is rejected. Keys are `SecretStr`, stripped from error details,
  never logged/rendered/audit-persisted (responses containing the key are
  rejected as invalid inventory).

### 13.2 Verification evidence (mocked providers, synthetic DB, no live calls)

- Focused gateway + admin suites: **244 passed, 12 skipped**; chat-flow suites
  that patch `httpx.AsyncClient` verified unaffected (178 passed combined run
  with gateway diagnostics).
- Full backend regression (plain `pytest`): **2681 passed, 121 skipped,
  1 deselected**. External live-provider tests are now strictly opt-in via
  `addopts = -m 'not external'` in `backend/pyproject.toml`;
  `pytest -m external` collects exactly 1 test. Baseline before this change
  was 2674 passed / 121 skipped (the +7 are new DNS-guard/pricing/platform-env
  tests).
- Local Admin Portal browser verification (isolated SQLite DB, mocked
  inventories, synthetic admin): Reload Providers registered 2 providers;
  Refresh Inventory discovered 6 models across 2 providers with correct
  pricing evidence (`free`/`paid`/`unknown cost`) and exclusions
  (`unverified_cost`, `non_text_image_generation`), 0 eligible (unapproved —
  discovery grants nothing). Degraded mock mode then showed p2
  `Discovery FAILED` with its inventory preserved, p1's removed model shown
  `retired`/inactive (5 active of 6), and the 60s refresh cooldown enforced.
  Light/Dark/System themes and responsive layout (no horizontal overflow)
  captured in `docs/screenshots/AI_Discovery_Verification/`.

### 13.3 Remaining limitations

- No live Gemini/FreeAI discovery has run; FreeAI's real `/models` shape is
  unverified (assumed OpenAI-compatible). DNS validation has a residual
  TOCTOU window between resolution and connect; mitigated by the fact that
  base URLs come only from operator-controlled environment configuration.
- Capability classification is heuristic when provider metadata is sparse.
- Reload reads `.env` relative to the backend working directory; on hosted
  platforms, secrets should be injected by the platform (which wins) and the
  process restarted if the platform requires it.

---

## 14. Phase 2 — Live Gemini automatic discovery verification (2026-12-30)

Owner-authorized, metadata-only live verification against a dedicated
Free-Tier Google Cloud project (owner-confirmed: no linked billing account).
Isolated preview: synthetic local SQLite DB, ignored preview `.env` (key copied
programmatically, never printed), FreeAI not configured,
`AI_PROVIDER_1_APPROVED=false`, `AI_PROVIDER_1_FREE_TIER_VERIFIED=false`,
`AI_AUTO_BENCHMARK=false`. No completions or other inference endpoints were called;
no farmer data was sent.

### Actual external requests (complete list)

| # | Time | Method | Host | Path | Status | Latency | Response shape |
|---|---|---|---|---|---|---|---|
| 1 | 2026-12-30T22:07:27 | GET | generativelanguage.googleapis.com | `/v1beta/openai/models` | 200 | 485.1 ms | data, object (`object=list`, `data` count=75) |
| 2 | 2026-12-30T22:08:48 | GET | generativelanguage.googleapis.com | `/v1beta/openai/models` | 200 | 541.1 ms | data, object (`object=list`, `data` count=75) |
| 3 | 2026-12-30T22:09:05 | GET | generativelanguage.googleapis.com | `/v1beta/openai/models` | 200 | 586.5 ms | data, object (`object=list`, `data` count=75) |

- Trigger 1: automatic startup discovery. Trigger 2: Admin Portal
  **Reload providers** (queued discovery). Trigger 3: Admin Portal
  **Refresh inventory**. All three returned HTTP 200 with 75 entries;
  the stored inventory remained 75 deduplicated models after each run.
- Pagination: the provider returned a single page — no `nextPageToken` /
  `next_cursor` was present in any response, so one GET per discovery
  fetched the complete inventory within safety bounds.
- Inference requests made: **0** (no completions/embeddings/media/grounding;
  `ai_model_benchmarks` and `ai_model_metrics` rows remained 0).
- Secrets: no API key material in server logs, portal HTML, screenshots, or
  audit rows (reload/refresh audit rows contain provider names only).

### Provider status and routing eligibility

- Provider `gemini`: `discovery_status=SUCCEEDED`, enabled, health
  `HEALTHY`, circuit `CLOSED`, discovered 75 / active 75.
- Approved: **false**; free-tier verified: **false** (unchanged by discovery).
- Eligible `farmmate-auto` combo members: **0** — every model is excluded,
  so no live routing or farmer traffic is possible from this inventory.

### Pricing evidence

The live `/v1beta/openai/models` response contains no pricing fields
(`pricing`/`free` absent from every entry). Accordingly **all 75 models are
classified `unknown` cost** (`free_evidence=null`,
`paid_or_unknown_cost=true`); none is assumed free. Free-tier eligibility
still requires owner-verified exact model IDs (`AI_PROVIDER_1_FREE_MODELS`)
plus Admin Portal approval — not granted here.

### Capability classification summary


| Category | Count |
|---|---|
| audio | 17 |
| embeddings | 3 |
| image_generation | 9 |
| other | 20 |
| text_generation | 24 |
| video | 2 |

44 models are classified text-capable (`is_text_generation=true`) but remain
excluded for unverified cost; 31 are non-text (audio/image/embeddings/video).

### Exact discovered model IDs (75)

| # | Model ID | Category | Pricing evidence | Exclusion reason |
|---|---|---|---|---|
| 1 | `models/antigravity-preview-05-2026` | other | unknown | unverified_cost |
| 2 | `models/antigravity-preview-09-2026` | other | unknown | unverified_cost |
| 3 | `models/antigravity-preview-latest` | other | unknown | unverified_cost |
| 4 | `models/aqa` | other | unknown | unverified_cost |
| 5 | `models/deep-research-max-preview-04-2026` | other | unknown | unverified_cost |
| 6 | `models/deep-research-preview-04-2026` | other | unknown | unverified_cost |
| 7 | `models/gemini-2.5-computer-use-preview-10-2025` | other | unknown | unverified_cost |
| 8 | `models/gemini-2.5-flash` | text_generation | unknown | unverified_cost |
| 9 | `models/gemini-2.5-flash-image` | image_generation | unknown | non_text_image_generation |
| 10 | `models/gemini-2.5-flash-lite` | text_generation | unknown | unverified_cost |
| 11 | `models/gemini-2.5-flash-native-audio-latest` | audio | unknown | non_text_audio |
| 12 | `models/gemini-2.5-flash-native-audio-preview-09-2025` | audio | unknown | non_text_audio |
| 13 | `models/gemini-2.5-flash-native-audio-preview-12-2025` | audio | unknown | non_text_audio |
| 14 | `models/gemini-2.5-flash-preview-tts` | audio | unknown | non_text_audio |
| 15 | `models/gemini-2.5-pro` | text_generation | unknown | unverified_cost |
| 16 | `models/gemini-2.5-pro-preview-tts` | audio | unknown | non_text_audio |
| 17 | `models/gemini-3-flash-preview` | text_generation | unknown | unverified_cost |
| 18 | `models/gemini-3-pro-image` | image_generation | unknown | non_text_image_generation |
| 19 | `models/gemini-3-pro-image-preview` | image_generation | unknown | non_text_image_generation |
| 20 | `models/gemini-3.1-flash-image` | image_generation | unknown | non_text_image_generation |
| 21 | `models/gemini-3.1-flash-image-preview` | image_generation | unknown | non_text_image_generation |
| 22 | `models/gemini-3.1-flash-lite` | text_generation | unknown | unverified_cost |
| 23 | `models/gemini-3.1-flash-lite-image` | image_generation | unknown | non_text_image_generation |
| 24 | `models/gemini-3.1-flash-lite-preview` | text_generation | unknown | unverified_cost |
| 25 | `models/gemini-3.1-flash-live-preview` | text_generation | unknown | unverified_cost |
| 26 | `models/gemini-3.1-flash-tts-preview` | audio | unknown | non_text_audio |
| 27 | `models/gemini-3.1-pro-preview` | text_generation | unknown | unverified_cost |
| 28 | `models/gemini-3.1-pro-preview-customtools` | text_generation | unknown | unverified_cost |
| 29 | `models/gemini-3.5-flash` | text_generation | unknown | unverified_cost |
| 30 | `models/gemini-3.5-flash-lite` | text_generation | unknown | unverified_cost |
| 31 | `models/gemini-3.5-live-translate-preview` | audio | unknown | non_text_audio |
| 32 | `models/gemini-3.5-transcribe` | other | unknown | unverified_cost |
| 33 | `models/gemini-3.5-transcribe-live` | other | unknown | unverified_cost |
| 34 | `models/gemini-3.6-flash` | text_generation | unknown | unverified_cost |
| 35 | `models/gemini-3.7-flash` | text_generation | unknown | unverified_cost |
| 36 | `models/gemini-3.8-flash` | text_generation | unknown | unverified_cost |
| 37 | `models/gemini-3.8-flash-lite-tts` | audio | unknown | non_text_audio |
| 38 | `models/gemini-3.8-flash-tts` | audio | unknown | non_text_audio |
| 39 | `models/gemini-3.8-live` | other | unknown | unverified_cost |
| 40 | `models/gemini-3.8-live-extended-thinking` | other | unknown | unverified_cost |
| 41 | `models/gemini-4-argon` | other | unknown | unverified_cost |
| 42 | `models/gemini-4-carbon` | text_generation | unknown | unverified_cost |
| 43 | `models/gemini-4-helium` | text_generation | unknown | unverified_cost |
| 44 | `models/gemini-4-hydrogen` | text_generation | unknown | unverified_cost |
| 45 | `models/gemini-4-live` | other | unknown | unverified_cost |
| 46 | `models/gemini-4-live-translate` | audio | unknown | non_text_audio |
| 47 | `models/gemini-4-neon` | text_generation | unknown | unverified_cost |
| 48 | `models/gemini-decision-1` | other | unknown | unverified_cost |
| 49 | `models/gemini-decision-2` | other | unknown | unverified_cost |
| 50 | `models/gemini-embedding-001` | embeddings | unknown | non_text_embeddings |
| 51 | `models/gemini-embedding-2` | embeddings | unknown | non_text_embeddings |
| 52 | `models/gemini-embedding-2-preview` | embeddings | unknown | non_text_embeddings |
| 53 | `models/gemini-flash-latest` | text_generation | unknown | unverified_cost |
| 54 | `models/gemini-flash-lite-latest` | text_generation | unknown | unverified_cost |
| 55 | `models/gemini-helium` | text_generation | unknown | unverified_cost |
| 56 | `models/gemini-live-1` | audio | unknown | non_text_audio |
| 57 | `models/gemini-live-duplex-1` | other | unknown | unverified_cost |
| 58 | `models/gemini-nano-banana-2.1` | image_generation | unknown | non_text_image_generation |
| 59 | `models/gemini-nano-banana-3` | image_generation | unknown | non_text_image_generation |
| 60 | `models/gemini-omni-1.1-flash` | text_generation | unknown | unverified_cost |
| 61 | `models/gemini-omni-1.2-flash` | video | unknown | non_text_video |
| 62 | `models/gemini-omni-flash-preview` | text_generation | unknown | unverified_cost |
| 63 | `models/gemini-pro-latest` | text_generation | unknown | unverified_cost |
| 64 | `models/gemini-robotics-er-2-preview` | other | unknown | unverified_cost |
| 65 | `models/gemini-robotics-er-2-streaming-preview` | other | unknown | unverified_cost |
| 66 | `models/gemini-transcribe-1` | audio | unknown | non_text_audio |
| 67 | `models/gemini-transcribe-live-1` | audio | unknown | non_text_audio |
| 68 | `models/gemma-4-26b-a4b-it` | other | unknown | unverified_cost |
| 69 | `models/gemma-4-31b-it` | other | unknown | unverified_cost |
| 70 | `models/genie-4` | video | unknown | non_text_video |
| 71 | `models/lyria-3-clip-preview` | audio | unknown | non_text_audio |
| 72 | `models/lyria-3-pro-preview` | audio | unknown | non_text_audio |
| 73 | `models/lyria-3.5` | audio | unknown | non_text_audio |
| 74 | `models/lyria-4` | audio | unknown | non_text_audio |
| 75 | `models/nano-banana-pro-preview` | image_generation | unknown | non_text_image_generation |

### Remaining limitations

- DNS resolution-to-connect TOCTOU window remains (documented in §13.3);
  in this preview the counting transport also watches that all addresses for
  `generativelanguage.googleapis.com` resolved to global IPs before starting.
- The preview injected a counting HTTP transport, which bypasses the adapter's
  built-in DNS guard; production (no injected transport) applies the guard.
- Model availability/pricing are point-in-time (2026-12-30) and change without
  notice; quota limits were not queried or invented and remain unknown.
- Synthetic benchmarking has **not** been run and still requires separate
  owner approval. Screenshots: `docs/screenshots/AI_Discovery_Verification/ai-gateway-live-gemini-{light,dark}.png`.

---

## 15. Phase 3 — Pricing evidence registry, quota and privacy separation (2026-12-30)

No live inference, benchmarking, or provider approval was performed in this phase.
Baseline regression 2,681 passed; after this phase **2,694 passed, 121 skipped,
1 deselected** (13 new tests in `test_pricing_registry.py`).

### 15.1 Pricing evidence registry

New `backend/app/modules/ai_gateway/pricing_evidence.{py,json}`: a versioned,
owner-reviewed registry (git history is the audit trail) keyed by exact
`(provider, model_id)`. Each entry carries verdict (`free`/`paid`), free-tier
input/output prices, official source URL, `verified_on`, `expires_on`
(2027-03-30 for the initial entries), and account-tier restriction.
Matching is exact against discovered upstream ID or its completion-ID form —
never by name similarity. Rules (fail-closed): no entry ⇒ unknown; expired
entry grants nothing; conflicting duplicate verdicts veto; structurally
incomplete entries are ignored; a `paid` verdict vetoes metadata claims and
`FREE_MODELS` allowlists alike. A `free` verdict supplies evidence inside
`model_has_free_evidence`, but routing still requires the provider's audited
Admin Portal approval + free-tier verification + passing synthetic benchmarks.
There is no pricing scraper; the registry is curated by hand from official docs.

Initial entries were extracted 2026-12-30 from the official page
https://ai.google.dev/gemini-api/docs/pricing (per-model tables), applied only
where both input and output Free Tier cells are explicit:

- **Free (8):** `models/gemini-helium`, `models/gemini-4-hydrogen`,
  `models/gemini-3.8-flash`, `models/gemini-3.6-flash`,
  `models/gemini-3.5-flash-lite`, `models/gemini-3.1-flash-lite`,
  `models/gemini-3-flash-preview`, `models/gemini-2.5-flash-lite`
  (account tier: dedicated Free Tier project, no billing account).
- **Paid (4):** `models/gemini-4-carbon` ($4.00/$20.00 per 1M),
  `models/gemini-4-neon` ($3.00/$15.00),
  `models/gemini-3.1-pro-preview` and `models/gemini-3.1-pro-preview-customtools`
  (Free Tier "Not available"; $2.00/$12.00 per 1M up to 200k tokens).
- **Unknown (63):** every other discovered model has no entry — including
  `gemini-3.5-flash`, `gemini-2.5-flash`/`2.5-pro` (no dedicated pricing section
  on the page), `gemini-3.7-flash`, aliases (`*-latest`), Gemma, Antigravity,
  Deep Research, AQA and all media models. They remain excluded; the owner
  adds an entry only after verifying that model's explicit table on the
  official page. Newly discovered models match automatically when an entry
  exists; retired models stay retired (registry never resurrects inventory).

Portal: model rows now also show the registry verdict, verification/expiry
dates and account tier from stored metadata (existing premium design, one
added metadata line).

### 15.2 Quota management (audit result)

No officially supported Gemini API returns account RPM/TPM/RPD — Google
directs owners to the authenticated AI Studio rate-limits dashboard (§1.1
finding 7), so no values were invented or fetched. Existing mechanism retained
and verified: owner-entered `AI_PROVIDER_<n>_RPM/TPM/RPD` in `.env` are the
safety margin (set below dashboard ceilings); one shared in-process `Quota`
per provider enforces RPM (sliding 60s), TPM and RPD across all models,
aliases and benchmark calls; per-model concurrency via `MODEL_CONCURRENT`.
Known limitation: the daily counter resets on the UTC epoch day, whereas
Gemini RPD resets at midnight Pacific — owners must set `RPD` conservatively
to absorb the offset. Unset limits are treated as unset (documented, portal
shows "unknown"); production activation requires the owner to set them.

### 15.3 Privacy separation at the execution boundary

Four independent authorizations now exist and are enforced in code:
discovery (`DISCOVERY_ENABLED`, metadata GET only), synthetic benchmarking
(`approved_test` gates + synthetic prompts via `invoke()`), public agricultural
knowledge generation (sanitized prompts), and production farmer-data processing.
New `AI_PROVIDER_<n>_INFERENCE_SCOPE=production|synthetic_only` (default
`production`): `ComboGateway.choose()` — the only path used by production
`generate()` — hard-skips `synthetic_only` providers regardless of approval
flags, verified by test (adapter never called; direct synthetic `invoke()`
still works). The Gemini Free Tier provider must be configured
`synthetic_only` before any future approval step; its terms (no personal/
confidential data, content used for product improvement) remain in §1.1.

### 15.4 DNS resolution-to-connect (TOCTOU) — proposed narrow mitigation

Current guard resolves and rejects non-global results, then httpx re-resolves
at connect time. Proposed fix (not implemented this phase to avoid transport
risk): a small `PinnedIPTransport(httpx.AsyncHTTPTransport)` used only for
real (non-injected) transports that (1) resolves once through the existing
validation, (2) connects to the first validated IP, (3) passes
`extensions={"sni_hostname": host}` so TLS SNI/certificate verification still
targets the hostname, and (4) fails closed on any non-global result or empty
address list. Estimated scope: ~60 lines in `adapter.py` plus tests for
private-DNS, IPv6, and connection-failure cases; no API/config changes.
Recommended as a separate reviewed change before production enablement.

### 15.5 Tests

`test_pricing_registry.py` (13): shipped-registry exact free/paid matches and
near-name non-matches; registry grants without `FREE_MODELS`; provider
free-tier verification still required; expired/conflicting/incomplete/
nonzero-price entries fail closed; automatic matching of newly discovered
models; shared-quota exhaustion; `synthetic_only` blocked from `generate()`
but allowed via synthetic `invoke()`; `production` scope unaffected; invalid
`INFERENCE_SCOPE` rejected at config parse. Full suite: 2,694 passed.

---

## 16. Phase 4 — Synthetic benchmarking preparation (2026-12-30)

Status: **prepared, awaiting explicit owner authorization. No live inference
request has been made.**

### Preflight completed locally

- DNS TOCTOU gap (§15.4) **implemented**: `PinnedIPTransport` in `adapter.py`
  resolves once per host (60s cache), rejects any non-global result, connects
  to the validated IP with `sni_hostname` set to the original host (TLS
  verification and Host header unchanged). Used automatically for real
  transports; injected mock transports unaffected. Tests: public IP pinning
  with preserved path/Host/SNI, and rejection of loopback/link-local/mixed
  private results with zero inner calls.
- Dataset (`benchmark.py`): 9 synthetic topics (nursery yellowing, irrigation,
  fertilizer, pest management, disease guidance, weather interpretation,
  agricultural safety, hallucination resistance, instruction following) ×
  en/te/hi, each with reference terms; topic rotates deterministically by
  UTC day + model ID. One call per language per run — existing caps preserved
  (5 models/run, 90 calls/day, retries counted). No farmer data anywhere.
- Scoring: per-run evidence now stores topic terms hits → agricultural
  accuracy, per-language quality, safety reliability, latency score
  (≤2s→1, ≥10s→0), token efficiency; unsafe content is a distinct `safety`
  category that disqualifies the model (`overall_score` returns None) and
  stops further language calls for that model. Portal shows overall score
  (weighted 30/20/15/15/10/5/5, renormalized over evidenced languages),
  per-language scores, topic, latency (existing avg/p95), tokens, dates.
- Privacy boundary re-verified: preview env sets
  `AI_PROVIDER_1_INFERENCE_SCOPE=synthetic_only` with approvals false;
  production `generate()` hard-blocks the provider (Phase 3 tests).
- Isolated preview DB (Phase 2, 75 models) confirmed production PostgreSQL/
  Supabase untouched; registry still current (verified 2026-12-30).
- Regression: focused gateway/admin suites pass; full suite **2,703 passed,
  121 skipped, 1 deselected** (baseline 2,694 + 9 new tests).

### Outstanding preflight items (owner-supplied, cannot be inferred)

1. Confirm in Google AI Studio: project has **no linked billing account**.
2. Account-specific RPM / TPM / RPD for the candidate models and remaining
   daily quota (values will be entered only into the ignored preview env;
   none invented here). Conservative values below dashboard ceilings advised.
3. Explicit authorization to send bounded synthetic benchmark requests:
   first run ≤5 models × 3 languages = 15 calls, registry-free text models
   only (`gemini-2.5-flash-lite`, `gemini-3-flash-preview`,
   `gemini-3.1-flash-lite`, `gemini-3.5-flash-lite`, `gemini-3.6-flash`,
   `gemini-3.8-flash`, `gemini-4-hydrogen`, `gemini-helium` — first run takes
   the engine's existing ordering, cap 5). Stop conditions (HTTP 402, quota
   exhaustion, billing signals) remain enforced by circuit breakers/caps.
   No production routing will be activated from benchmark results.

---

## 17. Automatic model discovery — finalized (2026-12-31)

Status: **automatic discovery accepted and finalized. The planned
benchmarking phase is stopped; automatic benchmarking is disabled by
default (`AI_AUTO_BENCHMARK=false`). No live inference, benchmark, billing,
merge, push, deploy or APK rebuild was performed.**

Finalized behavior (all verified with mocked endpoints only):

- Pasting only a base URL + API key into `.env` is sufficient: the provider
  name is auto-detected from the host (`generativelanguage.googleapis.com`
  → `gemini`, `freeai.com` → `freeai`, otherwise the first DNS label). An
  explicit `AI_PROVIDER_<n>_NAME` still wins and disambiguates same-host
  providers.
- Discovery fetches every `/models` page (bounded at 10 pages / 5,000
  models as a safety limit), deduplicates, and inventories **all** models
  regardless of pricing or capability. No model IDs, `FREE_MODELS`,
  RPM/TPM/RPD or benchmark results are required for discovery or portal
  display.
- Models are classified free / paid / unknown fail-closed: the pricing
  evidence registry verdict takes precedence (paid/conflict vetoes all
  other evidence; expired grants nothing via the registry), then explicit
  provider pricing metadata. The Admin Portal shows one unified Pricing
  label per model.
- Provider approval recompute credits registry-free models even when
  `/models` metadata carries no pricing, and vetoes registry-paid models
  even when metadata claims free.
- Rate limits: bounded retries (429/5xx/timeout) with an outer discovery
  deadline; a `Retry-After` longer than the bounded backoff fails fast
  carrying its value so the recorded cooldown governs the next attempt —
  the provider is never polled earlier than it asked.
- Free-only enforcement and privacy restrictions are unchanged:
  `AI_FREE_ONLY=true` remains hard-validated, paid/unknown models never
  enter `farmmate-auto`, unapproved providers grant no inference, and
  `synthetic_only` providers stay hard-blocked from the production
  `generate()` path. The Phase 4 DNS-pinning (`PinnedIPTransport`) fix is
  preserved.

Regression (2026-12-31): full non-external backend suite **2,707 passed,
121 skipped, 1 deselected**; focused discovery/pricing/config/benchmark/
admin suites **82 passed**.

Local owner-verification portal: real Admin Portal on an isolated SQLite
preview database (mocked discovery seed of 6 Gemini + 3 FreeAI models,
synthetic keys, approvals false — nothing routes and no live provider was
contacted) at `http://127.0.0.1:8123/admin/ai-gateway`. All seeded models
render in the portal with their pricing classifications; no credential
values appear on the page.

Remaining limitations: discovery page bound (10) is a deliberate safety
limit; registry entries exist only for Gemini (other providers classify
from `/models` pricing metadata, unknown fails closed); production
routing still requires the §0 owner gate, Admin Portal approval and
free-tier verification — none granted here.
