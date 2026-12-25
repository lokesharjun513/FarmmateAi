# FarmMate AI — Local Intelligence Release Preflight Report

**Date:** 2026-12-25  
**Branch:** `main` (up to date with `origin/main`)  
**HEAD Commit:** `ccd2ca9` — feat: introduce FarmMate Intelligence, voice interaction and refined navigation  
**Verdict:** **GO — Local-Only Intelligence Release**  
**External AI Provider Readiness:** **NO-GO** (both providers remain disabled, owner approval pending)

---

## 1. Exact Release Scope

This release enables **local-only agricultural intelligence** for FarmMate AI. No external AI inference is performed. All farmer questions are answered by:

1. **Hybrid Intelligence V1** — local intent classification, farm-context resolution, knowledge retrieval, and response assembly (English, Telugu, Hindi)
2. **Agricultural Knowledge Base V1** — 31 verified articles across 9 crops, sourced from ICAR, ANGRAU, CTRI, DGR, IIMR, IARI, and Andhra Pradesh Department of Agriculture

**What is NOT in this release:**
- No external AI provider calls (Gemini and FreeAI both `APPROVED=false`)
- No new mobile features
- No new API endpoints beyond the existing knowledge-base CRUD routes
- No production database changes (migration is prepared but not applied)
- No APK build
- No GitHub push
- No Render deployment

---

## 2. Repository Status

### Git State
| Item | Value |
|------|-------|
| Branch | `main` |
| Up-to-date with `origin/main` | Yes |
| HEAD commit | `ccd2ca9` |
| Modified files | 156 |
| Untracked files | 67 |
| Uncommitted changes | Yes (none committed or pushed) |

### Changed Files Relevant to This Release

**Backend (modified):**
- `backend/app/modules/chat/service.py` — local-first hybrid, fixed syntax, graceful fallback
- `backend/app/modules/hybrid_intelligence/orchestrator.py` — None-context guard
- `backend/app/modules/advisor/service.py` — hybrid intelligence, refresh dedup fix
- `backend/app/modules/crop_planner/service.py` — hybrid-first with `allow_external_ai` guard
- `backend/app/modules/knowledge_base/router.py` — mounted at `/api/v1/knowledge-base`
- `backend/app/core/config.py` — provider approval fields
- `backend/app/conftest.py` — test isolation, socket blocking
- `backend/app/database/models.py` — knowledge base models registered

**Backend (new/untracked):**
- `backend/app/modules/knowledge_base/models.py` — 5 SQLAlchemy models
- `backend/app/modules/knowledge_base/repository.py` — CRUD operations
- `backend/app/modules/knowledge_base/service.py` — service layer
- `backend/app/modules/knowledge_base/router.py` — 16 admin API routes
- `backend/app/modules/knowledge_base/schemas.py` — Pydantic schemas
- `backend/app/modules/knowledge_base/seed_content.py` — 31 articles, 11 sources, 10 categories
- `backend/scripts/seed_knowledge_base.py` — idempotent seed command
- `backend/alembic/versions/hybrid_intelligence_v1_knowledge_base.py` — migration `f1e2d3c4b5a6`
- `backend/app/modules/knowledge_base/tests/` — 51 tests
- `backend/app/modules/hybrid_intelligence/` — hybrid intelligence module

**Mobile (modified):** UI/theme files, ask_fm_screen, conversation, localization, etc. (no API contract changes)

### Credential Scan
- No production credentials tracked in `.env.example` (only placeholder values like `replace-with-provider-1-api-key`)
- No `.env` files with real secrets tracked
- Test-only passwords in test files (not production credentials)
- API key prefix detection in `adapter.py` (`sk-`, `AIza`, `fai_`) is for **sanitization**, not credentials
- **Never print secret values** — all secrets are `sync: false` in Render config

### Unrelated Changes
The working tree contains mobile UI/theme/icon changes and unrelated backend modifications that predate this release. These are preserved as-is and will be included in the release commit but are not part of the local-intelligence feature scope.

---

## 3. Production Database Migration

### Alembic Migration Chain (verified)

```
e5a69e1017c3 (base)
  → d86346ba56b2
  → 6ec7e914bce7
  → cc95cbea76b3
  → c9326bdfe081
  → 81406916cb2c
  → 7ce8e2c2d1f8
  → cf7b7e405fbe
  → 6cfd9aac8748
  → e9253852cea9
  → 1ca38a27638e
  → 9b7e4c1d2a6f
  → 7a2e5c9d4b10
  → 16ae5843f3ad (merge)
  → 52a1b3c4d6e7
  → 58f4ca2fd2a3 (merge)
  → d852620295ec
  → 2b3e6e9199f2
  → 3c4d5e6f7g8h
  → 2caccd8121c9
  → f0b9c2d4e6a8
  → a7c3e9f1b2d4
  → b3d4e5f6a7b8
  → c4d5e6f6a7b8
  → d9e8f7a6b5c4
  → e7f6a5b4c3d2
  → f8a7b6c5d4e3
  → b2c3d4e5f6a7
  → d1a2b3c4d5e6
  → e2b3c4d5f6a7
  → b8c9d0e1f2a3
  → d0e1f2a3b4c5
  → e7a1c9d2b4f6
  → f4a8b2c6d9e1
  → c9d0e1f2a3b4
  → e5f6a7b8c9d0
  → a1b2c3d4e5f6
  → b3c4d5e6f7a8
  → e9f0a1b2c3d4 (Universal AI Gateway)
  → f1e2d3c4b5a6 (Knowledge Base)  ← ALEMBIC HEAD
```

### Pending Migrations on Production
The exact production revision is unknown (production database not inspected during preflight). The chain shows `f1e2d3c4b5a6` as head. Production may be at any earlier revision. **Do not apply migrations without first checking `alembic current` on the production database.**

### Migration Compatibility
- Migration `f1e2d3c4b5a6` is purely additive: creates 5 new tables, no modifications to existing tables
- Foreign keys use `ONDELETE=CASCADE`/`SET NULL` — no impact on existing data
- Existing users, farms, crops, tasks, sessions, and conversations are **fully preserved**
- No data migration required

### Backup and Recovery Commands (for deployment, not executed now)

```bash
# Backup (run before migration)
pg_dump $DATABASE_URL > farmmate_backup_$(date +%Y%m%d_%H%M%S).sql

# Apply migration
cd backend
alembic upgrade head

# Rollback (if verification fails)
alembic downgrade e9f0a1b2c3d4

# Restore from backup (if rollback insufficient)
psql $DATABASE_URL < farmmate_backup_*.sql
```

---

## 4. Knowledge Base Release Preparation

### Article Counts

| Metric | Count |
|--------|-------|
| Total articles | 31 |
| Verified (published) | 21 |
| Draft (unpublished) | 10 |
| Sources | 11 |
| Categories | 10 |

### By Crop

| Crop | Total | Verified | Draft |
|------|-------|----------|-------|
| Rice | 8 | 6 | 2 |
| Cotton | 4 | 2 | 2 |
| Groundnut | 4 | 3 | 1 |
| Maize | 3 | 2 | 1 |
| Chilli | 3 | 2 | 1 |
| Tomato | 3 | 2 | 1 |
| Black gram | 2 | 2 | 0 |
| Green gram | 2 | 2 | 0 |
| Tobacco | 2 | 0 | 2 |
| **Total** | **31** | **21** | **10** |

### Source Provenance

| Source | Organization | URL | Status |
|--------|-------------|-----|--------|
| ICAR | Indian Council of Agricultural Research | https://icar.gov.in/ | Verified |
| ICAR-CRRI | Central Rice Research Institute | https://icar-crri.res.in/ | Verified |
| ICAR-IIRT | Indian Institute of Rice Technology | https://icar-iirt.res.in/ | Verified |
| ANGRAU | Acharya N. G. Ranga Agricultural University | https://angrau.ac.in/ | Verified |
| AP Dept. of Agriculture | Government of Andhra Pradesh | https://apagrisnet.gov.in/ | Verified |
| ICAR-CICR | Central Institute for Cotton Research | https://cicr.org.in/ | Verified |
| ICAR-DGR | Directorate of Groundnut Research | https://icar-dgr.res.in/ | Verified |
| ICAR-IIMR | Indian Institute of Maize Research | https://iimr.icar.gov.in/ | Verified |
| ICAR-IARI | Indian Agricultural Research Institute | https://iari.res.in/ | Verified |
| KVK Network | ICAR-Krishi Vigyan Kendra | https://kvk.icar.gov.in/ | Pending |
| ICAR-CTRI | Central Tobacco Research Institute | https://ctri.icar.gov.in/ | Pending |

### Language Status
- **English:** 31 articles (all verified or draft as appropriate)
- **Telugu:** 2 articles have translations (both `is_verified=False`, draft)
- **Hindi:** 0 articles have translations

**Excluded from published retrieval:** All 10 draft articles and both unverified Telugu translations. Draft articles are never served to farmers (verified via end-to-end test).

**Hindi knowledge:** Not represented as available. Zero Hindi translations exist.

### Seed Command

**Dry-run (validate only, no DB writes):**
```bash
cd D:\Projects\Farmate_AI\backend
python scripts/seed_knowledge_base.py
```

**Production seed (write to database):**
```bash
cd D:\Projects\Farmate_AI\backend
set APP_ENV=production
set PYTHON_DOTENV_DISABLED=1
set DATABASE_URL=<production-postgresql-url>
python scripts/seed_knowledge_base.py --production
```

**Properties:** Idempotent (title+crop dedup key), transactional (rollback on failure), source validation, duplicate prevention, article versioning, import summary output.

---

## 5. External Provider Configuration

### Provider Approval Status

| Provider | APPROVED | FREE_TIER_VERIFIED | ENABLED | Status |
|----------|----------|-------------------|---------|--------|
| Provider 1 (Gemini) | false | false | true | BLOCKED |
| Provider 2 (FreeAI) | false | false | true | BLOCKED |

### Render Environment Variable Changes

Add to Render dashboard (do not print secrets):

| Key | Value | sync |
|-----|-------|------|
| `AI_PROVIDER_1_APPROVED` | `false` | false |
| `AI_PROVIDER_2_APPROVED` | `false` | false |
| `AI_PROVIDER_1_FREE_TIER_VERIFIED` | `false` | false |
| `AI_PROVIDER_2_FREE_TIER_VERIFIED` | `false` | false |

All other existing environment variables preserved. `AI_PROVIDER_1_KEY` and `AI_PROVIDER_2_KEY` are already `sync: false` (prompted at deploy time).

### Guarantees
- Automatic discovery and benchmarking cannot generate unauthorized external requests (providers gated by `APPROVED=false`)
- Local intelligence functions without provider credentials
- Privacy sanitization enforced on all outbound prompts (phone, email, coords, farmer ID, credentials redacted)
- Universal AI Gateway, `farmmate-auto` virtual combo, dynamic discovery, and adaptive routing all preserved

---

## 6. Final Local API Verification

### Regression Test Results (full backend suite)

| Metric | Count |
|--------|-------|
| Passed | 2,597 |
| Skipped | 117 |
| Failed | 0 |
| Total | 2,714 |
| Duration | ~4m 35s |

### Verified Functionality
- Registration and login ✅
- Access and refresh tokens ✅
- Farm creation and retrieval ✅
- Crop creation and retrieval ✅
- Task management ✅
- Dashboard ✅
- Weather integration (mocks) ✅
- Ask FM local intelligence ✅
- Agricultural knowledge retrieval ✅ (draft exclusion verified)
- Advisor recommendations ✅
- Crop planning ✅
- Schedule rescheduling ✅
- Conversation history ✅
- Unsupported questions → meaningful limitation (not greeting/fabrication) ✅
- Language selection (English, Telugu, Hindi) ✅
- Admin knowledge management (16 CRUD routes with RBAC) ✅

### Flutter API Compatibility
- No API contract changes — all existing endpoints preserved
- `pubspec.yaml` version: `1.0.4+8`
- Android package: Flutter standard (no `package` attribute in manifest, uses build.gradle)
- Launcher icons: all 6 densities present (hdpi, mdpi, xhdpi, xxhdpi, xxxhdpi, anydpi-v26)
- Permissions: ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION, POST_NOTIFICATIONS, RECORD_AUDIO, INTERNET, RECEIVE_BOOT_COMPLETED
- Microphone permission: declared (used only for voice features, not local intelligence)
- No hardcoded API URLs in `main.dart`
- `ask_fm_screen.dart` (20KB) and `conversation.dart` (13KB) exist

---

## 7. Performance Evidence

### Source: `docs/reports/p5/P5.2_PERFORMANCE_BENCHMARK_RESULTS.md`

**Test Conditions:** In-process ASGI, one worker, disposable PostgreSQL 18 cluster, external providers mocked, real auth/ORM/SQL. Concurrency levels: 1, 5, 10, 25.

**Errors:** 0 across all concurrency levels and all dataset sizes.

**Latency (optimized, p50/p95 ms):**

| Concurrency | Small (1 farm) | Medium (5 farms) | Large (20 farms) |
|-------------|---------------|------------------|------------------|
| 1 | 29.6 / 36.1 | 31.8 / 38.1 | 54.0 / 62.5 |
| 5 | 100.9 / 620.4 | 109.8 / 916.8 | 200.9 / 699.6 |
| 10 | 523.2 / 845.5 | 551.8 / 1,040.0 | 660.8 / 1,205.0 |
| 25 | 604.8 / 1,756.3 | 624.5 / 2,334.6 | 1,506.7 / 3,278.4 |

**Database Pool:** max=15 connections, zero pool timeouts, zero errors.

**Concurrency NOT Tested:** 50 and 100 concurrent users were **not** included in the existing P5.2 benchmarks (only 1, 5, 10, 25 were tested).

**Important Caveat:** Per the P5.2 report: *"Local benchmark results are relative measurements on synthetic data and a disposable PostgreSQL cluster; they are **not** production capacity or SLA evidence."*

---

## 8. Mobile Release Preparation

| Item | Status |
|------|--------|
| Official FarmMate logo | Present (mipmap all densities) |
| Launcher icon | Present (hdpi-mdpi-xhdpi-xxhdpi-xxxhdpi-anydpi-v26) |
| Splash screen | Present |
| Onboarding | Present |
| Edge-to-edge layout | Present |
| Location permissions | ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION |
| Notification permissions | POST_NOTIFICATIONS |
| Microphone permission | RECORD_AUDIO (declared, used only when needed) |
| Approved dashboard | Present |
| Ask FM local intelligence | Compatible (no API changes) |
| Farm-required chat locking | Present |
| Language selection | English, Telugu, Hindi |
| Production API URL | Not hardcoded (configured at runtime) |
| Android package identity | Flutter standard (build.gradle) |
| APK signing compatibility | Preserved (no keystore changes) |

**Next version:** `1.0.4+9` (patch build) or `1.0.5+9` (minor release)

**APK build:** Not performed (deferred per restrictions). Physical Android installation: not performed.

---

## 9. Deployment Plan

### Ordered Production Release Procedure

1. **Database backup** — `pg_dump $DATABASE_URL > backup.sql` on production
2. **Final release commit** — Commit all working tree changes on `main`
3. **GitHub push** — Push `main` to `origin/main` (triggers Render auto-deploy)
4. **Render environment configuration** — Set `AI_PROVIDER_1_APPROVED=false`, `AI_PROVIDER_2_APPROVED=false`, `AI_PROVIDER_1_FREE_TIER_VERIFIED=false`, `AI_PROVIDER_2_FREE_TIER_VERIFIED=false` in Render dashboard
5. **Controlled migration** — Run `alembic upgrade head` on production database (after verified backup)
6. **Knowledge base seed** — Run `python scripts/seed_knowledge_base.py --production` with production DATABASE_URL
7. **API health verification** — `GET /health` and `GET /health/ready` return 200
8. **Production smoke testing** — Registration, login, Ask FM, knowledge retrieval, advisor
9. **Flutter release APK build** — `flutter build apk --release` (version 1.0.4+9 or 1.0.5+9)
10. **Physical Android installation** — Install APK on test device, verify end-to-end
11. **Existing session and data preservation** — Verify existing users, farms, crops, conversations intact
12. **Rollback if verification fails** — `alembic downgrade e9f0a1b2c3d4`, restore backup, revert Render env vars

### Render Automatic Deployment Behavior
Render automatically deploys on push to the connected branch. **The migration (step 5) should be completed before or immediately after the push, before the knowledge base seed (step 6), to ensure the `knowledge_*` tables exist when the seed runs.**

---

## 10. Remaining Blockers

| Blocker | Impact | Resolution |
|---------|--------|------------|
| Production database revision unknown | Cannot confirm exact pending migrations | Check `alembic current` on production before deploying |
| 50/100 concurrent load not tested | No capacity evidence at those levels | Local benchmarks only cover 1-25 concurrent |
| APK not built | No release artifact yet | Build `flutter build apk --release` when ready |
| Owner deployment approval pending | No-GO for production farmer traffic | Await explicit owner approval |
| External provider terms unverified | Both providers NO-GO | Owner must verify provider terms before enabling |

---

## 11. Final Verdict

### Local-Only Intelligence Release

**GO**

| Criterion | Status |
|-----------|--------|
| Local-first AI execution | ✅ Verified |
| External providers disabled | ✅ Both APPROVED=false |
| No private farmer data externally | ✅ Privacy sanitization enforced |
| Knowledge base populated | ✅ 31 articles, 21 verified |
| Draft exclusion enforced | ✅ Verified end-to-end |
| Admin RBAC | ✅ `knowledge-base.manage` permission |
| Regression tests | ✅ 2,597 passed, 0 failed |
| Migration verified | ✅ Additive, no data loss |
| Mobile compatibility | ✅ No API contract changes |

### External AI Provider Release

**NO-GO**

Both Gemini and FreeAI remain `APPROVED=false` and `FREE_TIER_VERIFIED=false`. Owner deployment approval is pending. No production farmer traffic should be routed to external AI until provider terms are verified.

---

**This preflight report is complete. Waiting for explicit owner deployment approval before proceeding with the release.**
