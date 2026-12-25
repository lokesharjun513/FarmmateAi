# Hybrid Intelligence Test Report

**Test date:** 2026-12-25
**Version:** 1.0

## Test summary

| Metric | Value |
|--------|-------|
| Total backend tests | 2507 |
| Passed | 2507 |
| Failed | 0 |
| Skipped | 117 |
| Deselected | 1 |
| Warnings | 2 |

## Test categories

### Intent classification tests

Tests verify deterministic keyword matching across English, Telugu, and Hindi:

| Test | Description |
|------|-------------|
| Greeting recognition | "Hello", "नमस्ते", "నమస్కారం" classified as greeting |
| Crop age classification | "What is my crop age?" classified as crop_age |
| Weather classification | "What is the weather today?" classified as weather_information |
| Irrigation classification | "When to water rice?" classified as irrigation_guidance |
| Nutrient classification | "What fertilizer to use?" classified as nutrient_information |
| Disease classification | "Brown spots on rice" classified as disease_information |
| Pest classification | "Aphids attacking plants" classified as pest_information |
| General knowledge | "How to grow rice?" classified as general_agricultural_knowledge |
| Unsupported input | Random text classified as unsupported |
| Whole-word matching | "ghi" does not match "hi" greeting |

### Farm ownership isolation tests

Tests verify that farmers can only access their own farm data:

| Test | Description |
|------|-------------|
| Farm ownership | Farmer cannot access another farmer's farm |
| Primary farm selection | Primary farm returned when no farm_id specified |
| Invalid farm_id | Non-owned farm_id treated as no farm |

### Database-derived answer tests

Tests verify correct answers from PostgreSQL data:

| Test | Description |
|------|-------------|
| Farm summary | Farm location, soil, land area, water source returned |
| Crop age | Days since sowing calculated correctly |
| Task information | Pending and completed tasks listed |
| Weather information | Current weather conditions returned |

### Agricultural knowledge retrieval tests

Tests verify knowledge base search functionality:

| Test | Description |
|------|-------------|
| Article search | Full-text search returns relevant articles |
| Crop filtering | Results filtered by crop |
| Topic filtering | Results filtered by topic |
| Language filtering | Results filtered by language |
| Region filtering | Results filtered by region |
| Verification filtering | Results filtered by verification status |
| Draft exclusion | Draft articles not served to farmers |
| Source citation | Source name included in results |
| Insufficient knowledge | Explicit message when no results found |

### Privacy enforcement tests

Tests verify protected data is not transmitted:

| Test | Description |
|------|-------------|
| Phone redaction | Phone numbers replaced with [REDACTED_PHONE] |
| Email redaction | Email addresses replaced with [REDACTED_EMAIL] |
| GPS redaction | Coordinates replaced with [REDACTED_COORDS] |
| ID redaction | Farmer/farm/user IDs replaced with [REDACTED_*_ID] |
| Credential redaction | API keys/passwords replaced with [REDACTED_CREDENTIAL] |
| Context filtering | Non-agricultural fields stripped from structured context |

### External AI disabled mode tests

Tests verify the system works without external AI:

| Test | Description |
|------|-------------|
| Provider failure fallback | Local intelligence used when external AI fails |
| Empty provider content | Local intelligence used when provider returns empty |
| Provider outage | Local responses returned during complete outage |
| No external transmission | Raw farmer questions never sent externally |

### Provider outage behavior tests

Tests verify graceful handling of provider failures:

| Test | Description |
|------|-------------|
| Gateway 401 error | Local response returned instead of 502 |
| Gateway 503 error | Local response returned instead of 502 |
| Gateway timeout | Local response returned instead of 502 |
| Complete provider outage | Local intelligence handles all requests |

### Admin authorization tests

Tests verify admin access control:

| Test | Description |
|------|-------------|
| Knowledge article creation | Requires ai_gateway.manage permission |
| Knowledge category creation | Requires ai_gateway.manage permission |
| Knowledge source creation | Requires ai_gateway.manage permission |
| Unauthenticated access | Redirects to login |

### Migration tests

Tests verify database migration:

| Test | Description |
|------|-------------|
| Migration upgrade | Parent to head migration succeeds |
| Schema verification | Six gateway tables + knowledge base tables created |
| Migration downgrade | Downgrade to previous revision succeeds |
| RLS verification | Row-level security policies applied |
| API role privileges | SELECT denied on API roles |

## Performance tests

Mocked load tests using fake upstream providers:

| Scenario | Concurrency | Success rate | Peak in-flight per provider | p95 latency |
|----------|-------------|--------------|----------------------------|-------------|
| Normal load | 10 | 100% | ≤2 | ~350ms |
| Normal load | 25 | 100% | ≤2 | ~525ms |
| Normal load | 50 | 100% | ≤2 | ~1119ms |
| Normal load | 100 | 54% | ≤2 | ~2041ms |
| Slow upstream (1.5s) | 100 | 16% | ≤2 | ~5000ms |
| Full provider outage | 30 | 0% (local) | ≤1 | N/A |
| Provider recovery | 10 | 80% | ≤1 | N/A |

## Known test gaps

- No production load testing (local tests only)
- No semantic search testing (pgvector not implemented)
- No multilingual knowledge content testing (translations not yet populated)
- No admin UI testing (server-rendered templates not tested)

## Test commands

```bash
# Full backend regression
cd backend
APP_ENV=testing DATABASE_URL=sqlite:///:memory: PYTHON_DOTENV_DISABLED=1 \
  .venv/Scripts/python.exe -m pytest -m 'not external' -q

# Hybrid intelligence tests only
APP_ENV=testing DATABASE_URL=sqlite:///:memory: \
  .venv/Scripts/python.exe -m pytest app/modules/hybrid_intelligence/ -q

# Chat tests (includes hybrid fallback)
APP_ENV=testing DATABASE_URL=sqlite:///:memory: \
  .venv/Scripts/python.exe -m pytest app/modules/chat/tests/ -q

# Knowledge base tests
APP_ENV=testing DATABASE_URL=sqlite:///:memory: \
  .venv/Scripts/python.exe -m pytest app/modules/knowledge_base/ -q
```
