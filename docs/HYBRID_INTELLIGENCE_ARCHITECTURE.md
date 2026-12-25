# Hybrid Intelligence Architecture

**Document date:** 2026-12-25
**Version:** 1.0

## System overview

Hybrid Intelligence V1 is a local-first AI architecture for FarmMate that
provides agricultural assistance without requiring external AI providers. The
system is designed to operate reliably when external AI providers are
unavailable, not approved, or not permitted for processing farmer data.

## Architectural principles

1. **Local-first**: All processing happens on the FarmMate backend using
   PostgreSQL data and a local knowledge base. External AI is a fallback,
   not the primary path.
2. **Privacy by design**: Farmer data never leaves the system unless
   explicitly permitted through an approved provider with verified terms.
3. **Graceful degradation**: When external AI is unavailable, the system
   continues to function using local intelligence.
4. **Owner-scoped**: All data access is filtered by the authenticated farmer.
5. **No new infrastructure**: Uses existing PostgreSQL, Python, and FastAPI
   without Redis, Kafka, Celery, or other new services.

## Component diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                     API Layer (FastAPI)                         │
│  POST /ask-fm  POST /knowledge-base/*  GET /knowledge-base/*    │
└─────────────────────────────────────────────────────────────────┘
                          │
                          ▼
┌─────────────────────────────────────────────────────────────────┐
│                    Hybrid Orchestrator                          │
│  Intent Classifier → Farm Resolver → Knowledge Retriever        │
│         ↓                    ↓                    ↓             │
│   Local Template          DB Query              Knowledge       │
│   Response                Execution             Articles        │
└─────────────────────────────────────────────────────────────────┘
                          │
          ┌───────────────┴───────────────┐
                          ▼
┌─────────────────────────┐  ┌────────────────────────────────┐
│   External AI Gateway   │  │   Local Data Layer (PostgreSQL)  │
│   (Gemini, FreeAI)      │  │                                  │
│   (blocked in prod)     │  │  • farmers, farms                │
│                         │  │  • crop_seasons, crop_stages     │
│                         │  │  • activities, activity_events   │
│                         │  • knowledge_sources, categories     │
│                         │  • knowledge_articles, translations  │
│                         │  • knowledge_review_history          │
└─────────────────────────┘  └────────────────────────────────┘
```

## Data flow

### Request path (local AI)

1. **Request received** at `POST /api/v1/ask-fm` with farmer authentication
2. **Language resolved** from farmer preference or request parameter
3. **Intent classified** using multilingual keyword matching (EN/TE/HI)
4. **Farm context resolved** from PostgreSQL — farm, crop, tasks, weather
5. **Database queries executed** — crop age, task lists, weather conditions
6. **Knowledge retrieved** — full-text search over verified articles matching
   crop, topic, language, and region
7. **Response assembled** — localized template with data and knowledge
8. **Response returned** to farmer with source citations

### Fallback path (external AI unavailable)

1. External AI provider raises `AIProviderError` (404, 403, 503, etc.)
2. Error caught by `ChatService._exchange()`
3. `HybridChatService.orchestrator.handle()` invoked with farmer context
4. Local intent classification and knowledge retrieval performed
5. Local response assembled and returned to farmer
6. Assistant message persisted to `ask_fm_messages`

## Module responsibilities

| Module | Responsibility |
|--------|--------------|
| `intent_classifier.py` | Deterministic intent classification using multilingual keyword dictionaries |
| `knowledge_retriever.py` | PostgreSQL full-text search over verified knowledge articles |
| `farm_resolver.py` | Owner-scoped farm context resolution from PostgreSQL |
| `response_assembler.py` | Localized response template assembly (EN/TE/HI) |
| `orchestrator.py` | Central coordination — intent → context → knowledge → response |
| `service.py` | Hybrid chat service wrapping external AI with local fallback |

## Privacy boundary

```
┌─────────────────────────────────────────────────────────────┐
│                    PRIVACY BOUNDARY                         │
│  ┌───────────────────────────────────────────────────────┐  │
│  │  INSIDE (safe):                                        │  │
│  │  • Farmer name (redacted from prompts)                │  │
│  │  • Phone/email (redacted)                              │  │
│  │  • GPS coordinates (redacted)                          │  │
│  │  • Farm/crop/task data (allowed in prompts)            │  │
│  │  • Knowledge base articles (safe to share)             │  │
│  └───────────────────────────────────────────────────────┘  │
│  ┌───────────────────────────────────────────────────────┐  │
│  │  OUTSIDE (blocked):                                    │  │
│  │  • Raw farmer questions (never sent externally)        │  │
│  │  • Conversation history (never sent externally)        │  │
│  │  • Private context (sanitized before any external      │  │
│  │    transmission through approved provider)             │  │
│  └───────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

## API contracts

### POST /api/v1/ask-fm

Request:
```json
{
  "message": "string (1-2000 chars)",
  "farm_id": "uuid",
  "language": "English | Telugu | Hindi | null"
}
```

Response:
```json
{
  "success": true,
  "message": "AI response generated successfully.",
  "data": {
    "answer": "string"
  }
}
```

### GET /api/v1/knowledge-base/articles

Query parameters: `language`, `crop`, `topic`, `region`, `verification_status`, `is_draft`, `limit`

Response: Array of article objects with title, content, crop, topic, language, source attribution.

## Performance characteristics

- **Intent classification**: <1ms (in-memory dictionary matching)
- **Farm context resolution**: ~10-50ms (indexed PostgreSQL queries)
- **Knowledge retrieval**: ~50-200ms (indexed full-text search)
- **Response assembly**: <5ms (template rendering)
- **Total local response**: <200ms (typical)

## Scalability

- Single event-loop process (no new workers required)
- Indexed PostgreSQL queries for all data access
- Bounded knowledge retrieval results (configurable limit)
- Owner-isolated caching for private results
- Cache invalidation when farm data changes

## Security

- All AI paths route through `sanitize_outbound()` before any external
  transmission
- Provider approval flags remain false in production
- Admin portal requires `ai_gateway.manage` permission with CSRF
- No API keys or credentials stored in knowledge base

## Limitations

- Rule-based intent classification has limited coverage of natural language
- Knowledge base requires manual curation from verified sources
- No semantic search (pgvector/embeddings not implemented)
- Local responses are deterministic templates
- External AI providers remain blocked for production farmer traffic
