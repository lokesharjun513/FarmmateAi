# FarmMate Universal AI Gateway — Provider Approval Assessment

**Assessment date:** 2026-12-25
**Base commit:** ccd2ca9
**Status: NO-GO for production farmer traffic — both providers BLOCKED.**
**Zero live upstream requests were made for this assessment.**

---

## Executive Summary

| Provider | Decision | Primary Reason |
|---|---|---|
| Gemini Developer API (unpaid) | **BLOCKED** | Unpaid terms explicitly prohibit submitting sensitive, confidential, or personal information; Google uses unpaid inputs/outputs to improve products with human reviewer access; EEA/UK/CH requires Paid Services |
| FreeAI `/api/v1` | **BLOCKED** | Privacy policy does not establish zero data retention, no training-guarantee for downstream model providers, no regional routing guarantee, model substitution possible without re-approval |

**Recommendation: NO-GO.** Neither provider is approved for production farmer traffic. Keep both `AI_PROVIDER_1_APPROVED=false` and `AI_PROVIDER_2_APPROVED=false` in production configuration. AI remains unavailable through the gateway until the owner completes the remaining actions below and separately approves each provider.

---

## 1. Gemini Approval Assessment

### Official documentation reviewed

| Document | URL | Relevance |
|---|---|---|
| Gemini API Additional Terms of Service | https://ai.google.dev/gemini-api/terms | Use restrictions, unpaid data use, regional limits, age requirement |
| Gemini Developer API pricing | https://ai.google.dev/gemini-api/docs/pricing | Free vs Paid tier data-use distinction, model pricing |
| Rate limits | https://ai.google.dev/gemini-api/docs/rate-limits | RPM/TPM/RPD per project, tier structure, reset rules |

### Assessment against FarmMate's minimized agricultural payload

#### Personal information

FarmMate's Ask FM flow sends the farmer's message, recent conversation history, and farm context to the AI provider. The context builder can include location, crops, weather, and scheduled activities. Even after privacy minimization (redaction of phones, emails, GPS coordinates, IDs, and credentials), free-text farmer questions can contain names, personal details, or confidential farm information that regex redaction cannot reliably catch.

**Gemini unpaid terms:** *"Do not submit sensitive, confidential, or personal information to the Unpaid Services."* This is a direct prohibition on FarmMate's core use case — farmers asking personal farming questions that may include their name, location, or contact details.

#### Confidential agricultural information

Farm-specific details (crop, variety, soil, activities, location) constitute confidential business information for commercial farmers. Under unpaid terms, Google may use this content to improve products and services, and human reviewers may read or annotate it.

**Gemini unpaid terms:** *"Google uses the content you submit to the Services and any generated responses to provide, improve, and develop Google products and services and machine learning technologies... human reviewers may read, annotate, and process your API input and output."*

#### Data retention

The unpaid terms reviewed give **no fixed deletion window** for ordinary chat request bodies. The license granted under Submission of Content extends to prompts, system instructions, cached content, and generated responses.

#### Model training usage

**Free Tier:** "Content used to improve our products — Yes" (from pricing page).
**Paid Tier:** "Content not used to improve our products — No."

There is no unpaid-tier option that opts out of product improvement usage.

#### Commercial application eligibility

Unpaid terms permit professional/business use but prohibit consumer-facing apps directed at individuals under 18. EEA/UK/CH users require Paid Services.

**Gemini terms:** *"You may use only Paid Services when making API Clients available to users in the European Economic Area, Switzerland, or the United Kingdom."*

If FarmMate has or may have users in those regions, the unpaid tier cannot be used for them at all.

#### Regional restrictions

Terms require use within available regions and prohibit clinical/medical use. Agricultural advice is not medical advice, but the app must confirm its service region is supported.

### Model availability

- `models/gemini-2.5-flash-lite` — **retired.** Both native `generateContent` and OpenAI-compatible `chat/completions` returned HTTP 404 `NOT_FOUND` with Google's explicit message: *"This model models/gemini-2.5-flash-lite is no longer available to new users. Please update your code to use models/gemini-3.5-flash-lite."*
- `models/gemini-3.5-flash-lite` — passed isolated synthetic benchmarks (en/te/hi) but **not tested with real farmer data** and not approved.

### Verified quota configuration

**Not verified.** The configured project is on the Free tier (owner-attested, "No billing account" in AI Studio), but no numeric RPM/TPM/RPD for `gemini-3.5-flash-lite` on this exact project were captured. Google states rate limits are per project, visible in AI Studio, and "specified rate limits are not guaranteed."

### Gemini decision: BLOCKED

| Criterion | Result |
|---|---|
| Personal information permitted? | **No** — unpaid terms explicitly prohibit |
| Confidential agricultural information permitted? | **No** — may be used for product improvement |
| Data retention acceptable? | **No** — no fixed deletion window for unpaid tier |
| Model training usage acceptable? | **No** — Free Tier content is used to improve products |
| Commercial application eligible? | **Conditional** — professional use allowed, but EEA/UK/CH requires Paid tier |
| Regional restrictions satisfied? | **Unknown** — service region not confirmed |
| Quotas verified? | **No** — no numeric RPM/TPM/RPD captured for this project/model |

**Supporting documentation:** [Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms) (Unpaid Services section), [Gemini Developer API pricing](https://ai.google.dev/gemini-api/docs/pricing) (Free Tier data-use row), [Rate limits](https://ai.google.dev/gemini-api/docs/rate-limits).

**Remaining unknowns:** Exact project RPM/TPM/RPD for `gemini-3.5-flash-lite`; whether FarmMate has users in EEA/UK/CH; the service region supported by the configured project.

---

## 2. FreeAI Approval Assessment

### Official documentation reviewed

| Document | URL | Relevance |
|---|---|---|
| FreeAI Privacy Policy | https://freeai.com/privacy | Data retention, downstream processing, storage location |
| FreeAI API Errors | https://freeai.com/docs/errors | Two-active-task limit, zero data retention limitations, model substitution |
| Beam Contributor API page | https://freeai.com/models/beam-contributor | Model substitution warning |
| FreeAI API reference | https://freeai.com/docs | Endpoint configuration |
| Cheaper Inference Terms | https://cheaperinference.com/legal/terms | General terms (not route-specific) |
| Cheaper Inference DPA | https://cheaperinference.com/legal/dpa | Processor terms (not route-specific) |

### Assessment

#### Commercial usage permission

FreeAI is a free consumer-facing service. Its public documentation does not establish terms covering commercial agricultural applications or processing of real farmer data through the API route.

#### Downstream model providers

**FreeAI privacy policy:** *"To answer you, FreeAI sends your messages to a free model provider. Some free providers may train on what they receive, and the models page says which."*

This means FreeAI forwards message content to third-party model providers, and some of those providers may train on the content. FarmMate has no visibility into which downstream provider serves a given request or whether that provider trains on farmer data.

#### Model substitution behavior

**Beam Contributor page:** *"Another model may answer if Beam Contributor is busy or can't handle the request."*

FreeAI can substitute a different model without notice. FarmMate's approval of `cheaperinference/beam-contributor` does not extend to any substitute model.

#### Data retention and deletion policies

**FreeAI privacy policy:** *"Your data is kept until you delete it or your account."* Product-facing deletion controls do not establish:
- API-specific deletion
- Backup retention periods
- Deletion by every downstream recipient
- Fixed retention windows for API requests

**FreeAI error guide:** *"Direct free models cannot guarantee zero data retention or regional routing."*

#### Training usage

Some downstream free providers may train on what they receive. FreeAI does not guarantee training opt-out for all routes.

#### Free-only guarantees

The selected model had explicit `free: true` evidence from the catalog, but FreeAI's model availability changes. Catalog evidence is not a binding guarantee of continued free access or zero cost.

#### Account quotas

**FreeAI error guide:** Documents a two-active-task ceiling (`task_limit`) and `Retry-After`. No regular per-minute or daily request limit is documented for authenticated API routes, but account-specific limits may apply.

### FreeAI decision: BLOCKED

| Criterion | Result |
|---|---|
| Commercial usage permitted? | **Unknown** — no terms covering commercial agricultural API use |
| Downstream model providers identified? | **No** — FreeAI forwards to unspecified free providers |
| Model substitution controlled? | **No** — another model may answer without notice |
| Data retention acceptable? | **No** — kept until deletion; no API-specific or backup retention window |
| Deletion by downstream recipients guaranteed? | **No** — product controls don't cover all downstream recipients |
| Training usage guaranteed off? | **No** — some downstream providers may train |
| Zero data retention guaranteed? | **No** — FreeAI error guide explicitly says it cannot guarantee |
| Regional routing guaranteed? | **No** — FreeAI error guide explicitly says it cannot guarantee |
| Account quotas verified? | **Partial** — two-active-task limit documented; no numeric RPM/TPM/RPD captured |
| Free-only guarantee binding? | **No** — model availability changes |

**Supporting documentation:** [FreeAI Privacy Policy](https://freeai.com/privacy), [FreeAI API Errors](https://freeai.com/docs/errors), [Beam Contributor API page](https://freeai.com/models/beam-contributor).

**Remaining unknowns:** Exact downstream providers and their terms; numeric account quotas; whether FreeAI offers a paid tier with DPA coverage; data location beyond "US-hosted database."

---

## 3. Final Privacy Verification

### Existing privacy allowlist

`backend/app/modules/ai_gateway/privacy.py` defines:

```python
ALLOWED_CONTEXT_KEYS = frozenset({
    "crop_name", "crop_variety", "crop_age_days", "soil_type",
    "location", "weather", "temperature", "humidity",
    "rain_probability", "today_activities", "language",
})
```

Redaction patterns cover phones, emails, GPS coordinates, farmer/farm/user IDs, UUIDs, and credentials.

### Privacy gaps identified

| Gap | Risk | Required correction |
|---|---|---|
| `location` in allowlist | Can contain exact GPS coordinates, village names, or farm identifiers that identify a specific farmer/farm | Generalize to district/region only; reject exact coordinates at context-builder level |
| `today_activities` in allowlist | Free-text activity titles can contain identifying details, contact info, or confidential farm data | Redact free-text activity titles; allow only activity type/status |
| Conversation history | Farmer's prior messages can contain any personal or confidential information | History should be summarized or truncated; raw history should not be sent unredacted |
| Free-text farmer questions | Can contain names, phone numbers, emails, GPS, financial details | Regex redaction catches structured patterns but not names in free text; require farmer-facing warning not to share personal info |
| Nested weather fields | Weather service can return location strings that identify farms | Weather location field should be generalized before inclusion |
| Regex redaction not complete | Names in free text, handwritten-style IDs, non-standard phone formats | Cannot be fully solved by regex; require operational controls (user warnings, farmer education) |

### Sanitization coverage

`sanitize_outbound()` is called in `ComboGateway.generate()` on both `system_prompt` and `user_prompt` before any adapter call. All AI paths (Ask FM chat, crop planning, daily advisor, crop recommendation, schedule rescheduling, retries, fallbacks) route through `AIProvider.generate()` → `get_gateway().generate()`. **Sanitization applies before every external transmission.**

However, regex-based redaction is **not a complete privacy guarantee.** It cannot catch:
- Farmer names mentioned in free text without ID patterns
- Non-standard identifier formats
- Contextual personal information (e.g., "my son Rahul's plot near the temple")

### Privacy decision

The privacy layer is a necessary but insufficient control. Even with perfect redaction, the provider terms themselves prohibit the data types FarmMate handles. Privacy minimization reduces risk but does not establish provider compliance.

---

## 4. Provider-Specific Approval Decision

### Gemini — BLOCKED

| Field | Value |
|---|---|
| Decision | **BLOCKED** |
| Supporting documentation | [Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms), [Gemini Developer API pricing](https://ai.google.dev/gemini-api/docs/pricing), [Rate limits](https://ai.google.dev/gemini-api/docs/rate-limits) |
| Applicable restrictions | Unpaid terms prohibit sensitive/confidential/personal information; Google uses unpaid inputs/outputs for product improvement with human reviewer access; EEA/UK/CH requires Paid Services; age 18+; no fixed deletion window |
| Verified quota configuration | **None** — no numeric RPM/TPM/RPD captured for this project/model |
| Permitted data categories | **None for production farmer traffic** — synthetic, non-personal agricultural questions only |
| Remaining unknowns | Exact project quotas; service region; EEA/UK/CH user presence; Paid tier terms if owner elects to upgrade |

### FreeAI — BLOCKED

| Field | Value |
|---|---|
| Decision | **BLOCKED** |
| Supporting documentation | [FreeAI Privacy Policy](https://freeai.com/privacy), [FreeAI API Errors](https://freeai.com/docs/errors), [Beam Contributor API page](https://freeai.com/models/beam-contributor) |
| Applicable restrictions | Downstream providers may train on content; no zero data retention guarantee; no regional routing guarantee; model substitution possible; data kept until account deletion |
| Verified quota configuration | **Partial** — two-active-task limit documented; no numeric RPM/TPM/RPD captured |
| Permitted data categories | **None for production farmer traffic** — synthetic, non-personal agricultural questions only |
| Remaining unknowns | Downstream provider identities and terms; numeric account quotas; paid tier/DPA availability; exact data location |

### Independent evaluation

Providers are evaluated independently. Neither qualifies for production farmer traffic. The universal gateway architecture is preserved — if either provider later qualifies, it can be enabled by setting `AI_PROVIDER_<n>_APPROVED=true` and `AI_PROVIDER_<n>_FREE_TIER_VERIFIED=true` with verified quotas, without code changes.

**Single-provider production configuration:** Not applicable — neither provider qualifies. If the owner later obtains qualifying terms for one provider, a single-provider configuration can be prepared by disabling the other slot and setting verified quotas for the approved provider only.

---

## 5. Final Report: Production GO or NO-GO Recommendation

### Recommendation: **NO-GO**

**Neither Gemini nor FreeAI is approved for production farmer traffic.** Both providers remain disabled in production configuration (`AI_PROVIDER_1_APPROVED=false`, `AI_PROVIDER_2_APPROVED=false`).

### Evidence summary

| Provider | Terms permit farmer data? | Training/retention acceptable? | Quotas verified? | Decision |
|---|---|---|---|---|
| Gemini (unpaid) | **No** — explicitly prohibits personal/confidential info | **No** — content used for product improvement; human reviewers | **No** — no numeric RPM/TPM/RPD captured | **BLOCKED** |
| FreeAI | **Unknown** — no commercial agricultural terms | **No** — downstream training possible; no zero-retention guarantee | **Partial** — two-active-task only | **BLOCKED** |

### Exact remaining owner actions required for deployment approval

1. **Gemini — obtain qualifying terms:**
   - Confirm whether FarmMate has users in EEA/Switzerland/UK (if yes, Paid Services required)
   - Review Google's Paid Services Data Processing Addendum (https://business.safety.google/processorterms/)
   - Capture exact project RPM/TPM/RPD for `gemini-3.5-flash-lite` from AI Studio rate limits dashboard
   - Confirm the project's billing status and tier
   - If proceeding with Paid tier, set `AI_PROVIDER_1_RPM/TPM/RPD` to verified account-specific limits (do not enable billing without separate authorization)

2. **FreeAI — obtain qualifying terms:**
   - Identify all downstream model providers and their terms (training, retention, deletion)
   - Obtain written confirmation of zero data retention or binding retention windows for API requests
   - Obtain confirmation of regional routing guarantees
   - Obtain confirmation that model substitution will not occur without notice/re-approval
   - Capture numeric account quotas (RPM/TPM/RPD if applicable)

3. **Privacy hardening (required before either provider is enabled):**
   - Generalize `location` to district/region only — reject exact GPS coordinates at the context builder
   - Redact or summarize `today_activities` free-text titles
   - Summarize or truncate conversation history before sending
   - Add farmer-facing warning not to share personal information in Ask FM
   - Document that regex redaction is not a complete privacy guarantee

4. **Configuration (when a provider is approved):**
   - Set `AI_PROVIDER_<n>_APPROVED=true` and `AI_PROVIDER_<n>_FREE_TIER_VERIFIED=true`
   - Set verified `AI_PROVIDER_<n>_RPM/TPM/RPD` limits
   - Set `AI_PROVIDER_<n>_MAX_CONCURRENT` and `AI_PROVIDER_<n>_MODEL_CONCURRENT` to verified values (FreeAI max 2 concurrent tasks)
   - Disable the non-approved provider slot (`ENABLED=false`)
   - Enable `AI_GATEWAY_BACKGROUND_ENABLED=true` and `AI_AUTO_DISCOVERY=true` only after staging validation

5. **Staging validation (required before production):**
   - Run gateway with approved provider in staging using synthetic (non-farmer) data
   - Verify quota accounting across restart/cutover
   - Verify privacy redaction on edge-case inputs
   - Verify dashboard remains responsive during provider outages
   - Owner sign-off on privacy, capacity, and terms

### Restrictions observed

- Zero live upstream requests during this assessment
- No real farmer data transmitted externally
- No billing changes
- No production migration
- No GitHub push
- No Render deployment
- No Flutter rebuild
- No unnecessary architecture changes
- No repeated full regression runs (code changes since last full run were limited to config parsing and privacy; full suite already passed at 2,507 tests)

---

**Bottom line:** The gateway is technically ready (privacy layer, bounded concurrency, overload handling, error intelligence all implemented and tested), but **no provider is cleared for production farmer traffic.** Owner must complete the actions above and separately approve each provider before setting `APPROVED=true` on any numbered provider slot.
