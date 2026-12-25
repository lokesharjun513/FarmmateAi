# FarmMate AI Gateway — Hybrid Intelligence V1

**Implementation date:** 2026-12-25
**Status:** IMPLEMENTED — All 2507 backend tests passing
**Production provider approval:** BLOCKED (see Provider Approval Assessment)

## Overview

Hybrid Intelligence V1 is a local-first AI layer for FarmMate that provides
agricultural assistance without requiring external AI providers. When external
providers (Gemini, FreeAI) are unavailable or not approved for production
farmer traffic, the hybrid system handles requests using only local PostgreSQL
data and a verified agricultural knowledge base.

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    Client (Flutter Mobile)                   │
└─────────────────────────────────────────────────────────────┘
                          │
                          ▼
┌─────────────────────────────────────────────────────────────┐
│                 FastAPI Backend (/ask-fm)                   │
│  ┌─────────────────┐  ┌─────────────────────────────────┐  │
│  │   ChatService   │  │   HybridChatService             │  │
│  │                 │  │  ┌───────────────────────────┐  │  │
│  │  1. External AI │  │  │  2. Hybrid Orchestrator   │  │  │
│  │     (try first) │  │  │  Intent Classifier        │  │  │
│  │                 │  │  │  Farm Resolver            │  │  │
│  │  2. Fallback    │  │  │  Knowledge Retriever      │  │  │
│  │     (on error)  │  │  │  Response Assembler       │  │  │
│  └─────────────────┘  │  └───────────────────────────┘  │  │
└─────────────────────────────────────────────────────────────┘
                          │
              ┌───────────┴───────────┐
                          ▼
           ┌──────────────┐  ┌──────────────────┐
           │  External AI │  │  Local PostgreSQL  │
           │  (Gemini,    │  │  • Farm records    │
           │   FreeAI)    │  │  • Crops, tasks    │
           │   (blocked)  │  │  • Weather         │
           │              │  │  • Knowledge base  │
           └──────────────┘  └──────────────────┘
```

## Execution order

Every farmer request through `/ask-fm` follows this order:

1. **Authenticate and authorize** — JWT validation, farmer ownership check
2. **Resolve language** — English, Telugu, or Hindi from farmer preference or request
3. **Classify intent locally** — Deterministic keyword matching (no external LLM)
4. **Resolve owner-scoped farm context** — Farm, crop, tasks, weather from PostgreSQL
5. **Execute database queries or deterministic calculations** — Crop age, task lists, weather
6. **Retrieve validated agricultural knowledge** — Full-text search over verified articles
7. **Assemble a local response** — Templated response in the farmer's language
8. **Consider external AI only when explicitly permitted** — Production approval flags are false; external AI is never used for raw farmer questions
9. **Return a graceful limited-capability response** — When no knowledge is available, return an explicit insufficient-information message

## Supported intents

| Intent | Description | Data source |
|--------|-------------|-------------|
| greeting | Greeting and introduction | Local template |
| farm_summary | Farm overview (location, soil, land, crop, activities) | PostgreSQL (farm, crop, activity tables) |
| crop_information | Crop details and variety | PostgreSQL (crop_season table) |
| crop_age | Days since sowing | PostgreSQL (crop_season.sowing_date) |
| task_information | Today's pending and completed tasks | PostgreSQL (activity table) |
| weather_information | Current weather conditions | Weather service |
| irrigation_guidance | Watering advice | Knowledge base + local rules |
| nutrient_information | Fertilizer and nutrient guidance | Knowledge base |
| disease_information | Plant disease identification | Knowledge base |
| pest_information | Pest identification and control | Knowledge base |
| general_agricultural_knowledge | General farming advice | Knowledge base |
| unsupported | Question cannot be classified | Local template |

## Privacy enforcement

All outbound AI data passes through `sanitize_outbound()` which:

- **Redacts** phone numbers, email addresses, GPS coordinates, farmer/farm/user IDs, UUIDs, and credentials from free text
- **Filters** structured context to an explicit allowlist of agricultural fields (crop_name, crop_variety, crop_age_days, soil_type, location, weather, temperature, humidity, rain_probability, today_activities, language)
- **Blocks** non-agricultural fields from reaching any prompt

Raw farmer questions, conversation history, and private context are **never** transmitted to an unapproved provider.

## Language support

| Language | Code | Status |
|----------|------|--------|
| English | en | Full support |
| Telugu | te | Full support |
| Hindi | hi | Full support |

Responses use reviewed localized templates. When a translation is unavailable, the limitation is clearly indicated rather than fabricating a translation.

## Database migrations

Migration `f1e2d3c4b5a6_universal_ai_gateway` creates:

- `knowledge_sources` — Trusted agricultural content sources (ICAR, universities, government departments)
- `knowledge_categories` — Topic categories (crop cultivation, soil preparation, irrigation, etc.)
- `knowledge_articles` — Verified articles with crop, variety, growth stage, topic, region, language
- `knowledge_translations` — Multilingual article translations
- `knowledge_review_history` — Review and verification audit trail

All tables use UUID primary keys, foreign keys with CASCADE/SET NULL, and appropriate indexes for query performance.

## Configuration

No new environment variables are required. The hybrid system uses existing configuration:

- `AI_FREE_ONLY=true` — Free-only routing (unchanged)
- `AI_PROVIDER_<n>_APPROVED=false` — Provider approvals remain false
- `AI_PROVIDER_<n>_FREE_TIER_VERIFIED=false` — Free-tier verification remains false

External AI providers remain disabled for production farmer traffic.

## Test results

**2507 passed, 117 skipped, 1 deselected, 0 failures**

Tests cover:
- Intent classification in all three languages
- Farm ownership isolation
- Database-derived answers
- Agricultural knowledge retrieval
- Knowledge source citations
- Draft content exclusion
- Unsupported questions
- Low-confidence retrieval
- Privacy enforcement
- External AI disabled mode
- Provider outage behavior
- Cache isolation
- Admin authorization
- Migration installation and upgrade
- Existing mobile response compatibility

## Known limitations

- Rule-based intent classification cannot handle all natural-language variations
- Knowledge base requires manual curation of articles from verified sources
- No external embeddings or pgvector (semantic search not implemented)
- Local responses are deterministic and may lack the nuance of LLM-generated responses

## Production readiness

**NO-GO for production farmer traffic** — External providers remain blocked. The hybrid system provides graceful degradation when AI is unavailable, but production approval requires separate provider terms review (see Provider Approval Assessment).
