# Agricultural Knowledge Base

**Document date:** 2026-12-25
**Version:** 1.0

## Overview

The agricultural knowledge base is a structured repository of verified
farming information used by Hybrid Intelligence V1 to provide local AI
assistance without external providers. All content is sourced from
trusted agricultural organizations and reviewed for accuracy.

## Data model

### knowledge_sources

Trusted organizations that provide agricultural information:

| Field | Type | Description |
|-------|------|-------------|
| id | UUID | Primary key |
| name | String(255) | Source organization name |
| organization | String(255) | Parent organization |
| url | String(2048) | Source website URL |
| verification_status | String(40) | Verification status |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last update time |

### knowledge_categories

Topic categories for organizing articles:

| Field | Type | Description |
|-------|------|-------------|
| id | UUID | Primary key |
| name | String(255) | Category name |
| slug | String(255) | URL-friendly identifier |
| description | Text | Category description |
| created_at | DateTime | Record creation time |

Initial categories:
- Crop cultivation
- Soil preparation
- Irrigation
- Nutrient deficiencies
- Fertilizer guidance
- Pest identification
- Disease symptoms
- Weather precautions
- Harvesting
- Post-harvest management

### knowledge_articles

Individual knowledge articles:

| Field | Type | Description |
|-------|------|-------------|
| id | UUID | Primary key |
| category_id | UUID | FK to knowledge_categories |
| source_id | UUID | FK to knowledge_sources (nullable) |
| title | String(500) | Article title |
| content | Text | Article content |
| crop | String(100) | Target crop |
| variety | String(100) | Crop variety (nullable) |
| growth_stage | String(100) | Growth stage (nullable) |
| topic | String(255) | Topic classification |
| region | String(100) | Geographic region (nullable) |
| language | String(10) | Article language |
| source_url | String(2048) | Original source URL |
| publication_date | Date | Original publication date |
| last_review_date | Date | Last review date |
| verification_status | String(40) | Verification status |
| version | String(32) | Article version |
| is_draft | Boolean | Draft status |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last update time |

### knowledge_translations

Multilingual translations of articles:

| Field | Type | Description |
|-------|------|-------------|
| id | UUID | Primary key |
| article_id | UUID | FK to knowledge_articles |
| language | String(10) | Translation language |
| title | String(500) | Translated title |
| content | Text | Translated content |
| is_verified | Boolean | Translation verified |
| created_at | DateTime | Record creation time |
| updated_at | DateTime | Last update time |

### knowledge_review_history

Audit trail for article reviews:

| Field | Type | Description |
|-------|------|-------------|
| id | UUID | Primary key |
| article_id | UUID | FK to knowledge_articles |
| reviewer_id | UUID | Reviewer (nullable) |
| review_date | Date | Review date |
| verification_status | String(40) | Review outcome |
| notes | Text | Review notes |
| created_at | DateTime | Record creation time |

## Indexes

| Index | Table | Columns | Purpose |
|-------|-------|---------|---------|
| ix_knowledge_articles_category_id | knowledge_articles | category_id | Category lookups |
| ix_knowledge_articles_source_id | knowledge_articles | source_id | Source lookups |
| ix_knowledge_articles_language | knowledge_articles | language | Language filtering |
| ix_knowledge_articles_crop | knowledge_articles | crop | Crop filtering |
| ix_knowledge_articles_topic | knowledge_articles | topic | Topic filtering |
| ix_knowledge_articles_verification_status | knowledge_articles | verification_status | Verification filtering |
| ix_knowledge_articles_is_draft | knowledge_articles | is_draft | Draft status filtering |
| ix_knowledge_translations_article_id | knowledge_translations | article_id | Translation lookups |
| ix_knowledge_translations_language | knowledge_translations | language | Language filtering |
| ix_knowledge_review_history_article_id | knowledge_review_history | article_id | Review history lookups |

## Content guidelines

### Permitted content

- Crop cultivation practices
- Soil preparation and management
- Irrigation techniques and scheduling
- Nutrient deficiencies and correction
- Fertilizer application guidance (general, not crop-specific doses)
- Pest identification and integrated pest management
- Disease symptoms and prevention
- Weather precautions and farming advisories
- Harvesting and post-harvest management

### Restricted content

- **Crop-specific pesticide/fertilizer dosages** — Only permitted when
  supported by verified crop-specific guidance, applicable product labels,
  and relevant local conditions
- **Unverified claims** — Must remain in draft status until verified
- **Fabricated citations** — Prohibited
- **Personal farmer data** — Never stored in knowledge base

## Source provenance

Knowledge articles should reference trusted sources such as:

- ICAR (Indian Council of Agricultural Research)
- State agricultural universities
- Government agricultural departments
- Established extension services

All articles must include:
- Source organization name
- Source URL (where available)
- Publication date
- Verification status
- Last review date

## Verification workflow

1. **Draft** — Article submitted but not yet reviewed
2. **Under review** — Article being reviewed by subject matter expert
3. **Verified** — Article approved for publication
4. **Retired** — Article superseded or withdrawn

Only verified, non-draft articles are served to farmers through knowledge
retrieval.

## Multilingual support

Articles can have translations in English, Telugu, and Hindi. Translations
can be marked as verified or unverified. Knowledge retrieval prioritizes
the farmer's preferred language, falling back to English.

## API endpoints

### GET /api/v1/knowledge-base/articles

Search and list knowledge articles.

Query parameters:
- `language` — Filter by language
- `crop` — Filter by crop
- `topic` — Filter by topic (partial match)
- `region` — Filter by region
- `verification_status` — Filter by verification status
- `is_draft` — Filter by draft status
- `limit` — Maximum results (default 50)

### GET /api/v1/knowledge-base/articles/{id}

Get a single article by ID.

### GET /api/v1/knowledge-base/sources

List all knowledge sources.

### GET /api/v1/knowledge-base/categories

List all knowledge categories.

### POST /api/v1/knowledge-base/articles (admin only)

Create a new knowledge article. Requires `ai_gateway.manage` permission.

### POST /api/v1/knowledge-base/categories (admin only)

Create a new knowledge category. Requires `ai_gateway.manage` permission.

### POST /api/v1/knowledge-base/sources (admin only)

Create a new knowledge source. Requires `ai_gateway.manage` permission.

### POST /api/v1/knowledge-base/translations (admin only)

Create a new article translation. Requires `ai_gateway.manage` permission.

### POST /api/v1/knowledge-base/review-history (admin only)

Add review history for an article. Requires `ai_gateway.manage` permission.
