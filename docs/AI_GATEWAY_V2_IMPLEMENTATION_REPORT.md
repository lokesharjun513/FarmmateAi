# AI Gateway V2 & Premium Admin Portal — Implementation Report

**Branch:** `feature/ai-gateway-premium` (created from `main` at `2cfe7a8`)
**Date:** 2026-12-30
**Status:** Implemented and locally verified; not merged, pushed or deployed.

## 1. Confirmed root causes (Phase 1 audit)

The gateway's V1 engine was intact. The six reported symptoms were primarily **configuration plus intentional fail-closed security gates**, with several real implementation defects.

| Symptom | Confirmed cause | Classification |
|---|---|---|
| Discovery `PENDING` | `backend/.env` sets `AI_PROVIDER_1_APPROVED=false`, `AI_PROVIDER_1_FREE_TIER_VERIFIED=false` (same for provider 2). `maintenance.py:113-126` blocks any network discovery until both approvals and free-tier verification are granted; `mark_provider_discovery` is never called, leaving the DB default `PENDING`. Locally `settings.ai_gateway_background_enabled=False` (`config.py:924-930`) because `SCHEDULER_ENABLED=false` and DB is remote. | Configuration + intentional gate; observability defect (D7) |
| Health `UNKNOWN` | Column default; no connectivity probe updates health. Only discovery/benchmark/runtime attempts write `HEALTHY`/`OPEN`, and none ran. | Intentional consequence + missing diagnostic (D8) |
| Zero discovered / eligible models | Discovery never called; even after discovery, eligibility requires text capability, provider approvals, free-tier evidence (`free: true`, zero pricing or exact `FREE_MODELS`), and unexpired passing synthetic checks in `en`/`te`/`hi`. | Intentional gate + configuration |
| Empty active model combinations | `repo.sync` adds combo members only when passing benchmarks and all approval/free-tier gates hold. | Intentional gate |
| Empty model inventory | Same approval gate prevented `reconcile_models` from running. | Intentional gate |
| Missing quota information | No `AI_PROVIDER_n_RPM/TPM/RPD` in `.env`, `.env.test`, `.env.example` or Render blueprint; defaults `None` mean unknown, not unlimited capacity. Dashboard previously showed only `'?'` for active runtime providers and nothing for excluded ones. | Configuration + reporting gap |

**Confirmed implementation defects fixed:**

| ID | Location | Defect | Fix |
|---|---|---|---|
| D1 | `service.py:507`, `ai_gateway_views.py:207` | Circuit reset left `OPEN` in snapshot and did not clear rate-limit `blocked_until`, `suspended`, `removed`, `restored` or persisted block metadata | Full `CircuitBreaker.reset()`, clear quota/sets and persisted `blocked_until`/`recover_at` |
| D2 | `adapter.py:126` | HTTP 410 mapped to non-retryable `invalid_request`, halting fallback | Map 410 to `GatewayModelRetiredError` |
| D3 | `adapter.py:583` | `promptFeedback: null` raised `AttributeError` | Null-safe dict check |
| D4 | `adapter.py:548` | Safety regex over any non-200 body turned 429/5xx into safety refusal, halting fallback | Restrict safety classification to HTTP 400/403 |
| D5 | `privacy.py:8` | Docstring misstated where `sanitize_outbound()` runs | Corrected to `ComboGateway.generate()` and `filter_context()` |
| D6 | `config.py:183` | Global `AI_MAX_TOKENS_FIELD` allowed `none`, per-provider `TOKEN_FIELD` rejected it | Allow `none` in per-provider validation |
| D7 | `maintenance.py:125` | Blocked discovery left `PENDING` indistinguishable from never attempted | Persist `last_error_code="not_approved"` and `provider_metadata.blocked_reason` while preserving approval gate and `PENDING` status |
| D8 | `service.py`, `ai_gateway_views.py` | No connectivity diagnostic; health stayed `UNKNOWN` | Bounded read-only `check_connectivity()` + audited admin `POST /ai-gateway/providers/check` (updates `HEALTHY`/`DEGRADED` only; never approvals or inventory) |
| D10 | `maintenance.py:71`, `repository.py` | Revoking free evidence did not expire old passing benchmarks | Shared `expire_model_benchmarks()` used in both reconciliation and initialize |
| D11 | `repository.py:395` | `set_provider_approved` set model free-verified from stale `owner_verified` when `free_evidence is None` | Require `free_evidence is True` |
| D12 | `ai_gateway_views.py:177` | Re-approving an auth/payment-suspended provider left suspension intact | Clear suspension, reset circuit and enqueue discovery when both flags become true |

`D9` (hard-coded concurrency ceiling of 2 for `gemini`/`freeai`) is retained deliberately as a documented safety cap.

## 2. Functional improvements (Phase 2)

- Credential configuration status derived from `settings.ai_providers` and `ai_provider_warnings` — **status and missing variable names only, never values**.
- Sanitized provider error explanations mapped from categories (`not_approved`, `authentication`, `payment_required`, `rate_limit`, `timeout`, etc.); no upstream bodies or keys exposed.
- Last successful discovery timestamp, next refresh, quota config/process usage, circuit state, rate-limit block and per-provider eligibility exclusion reasons surfaced in the portal.
- Manual inventory refresh, bounded benchmark (`5` models/run, `90` calls/day UTC) and read-only connectivity check with cooldowns.
- Virtual model `farmmate-auto` preserved; no automatic approval, free-tier verification or paid usage.

## 3. Remaining provider configuration requirements (owner action)

No provider capabilities, quotas, model names or health status were fabricated. Before any external routing:

1. Independently verify commercial-use terms, privacy/training/retention, data location, deletion rights, free-tier restrictions and billing controls for each provider.
2. Set positive `AI_PROVIDER_n_RPM`, `TPM`, `RPD` below account limits (missing values remain **unknown**).
3. Where discovery lacks trustworthy price evidence, provide exact case-sensitive `AI_PROVIDER_n_FREE_MODELS` allowlist entries.
4. Grant `approved` **and** `free_tier_verified` explicitly in `/admin/ai-gateway/providers/approval` (confirmation required, audit-logged).
5. Refresh inventory, run bounded synthetic checks, and inspect per-language evidence. Synthetic checks are **not agronomic validation**.

## 4. Security verification (Phase 6)

- RBAC (`ai_gateway.view` / `ai_gateway.manage`, 15 permissions), TOTP/MFA, mandatory MFA flow, CSRF double-submit + per-session tokens, HttpOnly/Strict/Secure cookies, absolute/idle session expiration, append-only redacted audit logging and production safeguards are unchanged.
- Every gateway POST requires `ai_gateway.manage` + `verify_csrf` and writes an audit row in the same transaction; new connectivity check adds `ai_gateway.provider_connectivity_checked`.
- CSP remains `default-src 'self'; style-src 'self'; script-src 'self'; font-src 'self'; ...`, `X-Frame-Options: DENY`, `Cache-Control: no-store`. No inline styles/scripts, CDN assets or external fonts were added; removed pre-existing inline `onfocus` from `security.html`.
- No API keys, passwords, database URLs or TOTP secrets are rendered; connectivity probe sends only the configured bearer credential to the configured `/models` host and never farmer data.
- `156 passed, 12 skipped` in `tests/admin` (RBAC, CSRF, MFA, audit, secret redaction). No administrator maintenance scripts were executed.

## 5. Design system & redesigned screens (Phases 3–5)

Shared `admin.css` tokens: light `#F4F7F4` / `#FFFFFF` / `#23482F` / sidebar `#1C3425` / text `#172D21` / secondary `#68776D` / border `#E0E8E0`; dark `#101713` / `#19231D` / elevated `#222E26` / text `#F1F5F2` / secondary `#A1B0A5` / border `#344239` / accent `#91C69E`. Inter with system fallbacks; 4/8px spacing; 16px cards, 10px buttons, 24px card padding, 24px section spacing, 32px desktop content padding; subtle tinted shadows; restrained transitions with reduced-motion support; Light/Dark/System switcher.

Applied across all admin templates (login, MFA, dashboard, users, audit, security, AI Gateway) with breadcrumbs, collapsible sidebar, active navigation, accessible confirmation `<dialog>`, dismissible notices, loading states, empty states and pagination.

AI Gateway screen sections: header (breadcrumb, description, Refresh inventory, Run benchmark, last updated), runtime overview (8 actual metrics), compact provider cards + Manage modal, active model routing with exclusion reasons and next actions, filterable/searchable/paginated model inventory with details and owner controls, benchmark & quality review with synthetic-only distinction, and actual sanitized recent activity.

## 6. Actual screenshots (Phase 7)

Captured from real Chromium rendering against an isolated temporary SQLite preview (no production data or provider calls):

- AI Gateway at **1920, 1440, 1024, 768, 390, 320 px**, each in Light and Dark:
  `docs/screenshots/Admin_Gateway_V2/ai-gateway-<width>px-<theme>.png`
- Login, Dashboard, Users, Audit Logs, Security at 1440px Light and Dark:
  `docs/screenshots/Admin_Gateway_V2/<screen>-1440px-<theme>.png`
- Machine-readable checks: `docs/screenshots/Admin_Gateway_V2/viewport_checks.json` — **22 captures, 0 horizontal overflow, 0 console errors**. Visual review caught and fixed three issues: long routing badges overflowing mobile viewports, off-canvas sidebar opening by default on mobile, and inline stat labels on dashboard cards.

## 7. Test results

| Check | Result |
|---|---|
| Focused gateway tests (`app/modules/ai_gateway/tests`) | 137 passed |
| Admin portal tests (`tests/admin`) | 156 passed, 12 skipped |
| Full backend regression (`pytest -q -m "not external"`, `APP_ENV=test`) | **2,658 passed, 121 skipped, 1 deselected** (baseline 2,645 + 13 new tests, 0 failures) |
| Alembic migration graph | Single head `f2a3b4c5d6e7`, unchanged |
| Frozen APK & mobile source | Untouched |

## 8. Changed files & commits

- Backend gateway: `app/core/config.py`, `app/modules/ai_gateway/{adapter,maintenance,privacy,repository,service}.py`, `app/modules/ai_gateway/tests/test_reliability_fixes.py`
- Admin portal: `app/admin/{ai_gateway_views,audit,templating}.py`, `app/admin/static/{css/admin.css,js/admin.js}`, `app/admin/templates/**`, `tests/admin/test_ai_gateway_diagnostics.py`
- Evidence: `docs/screenshots/Admin_Gateway_V2/**`, this report
- Commits on `feature/ai-gateway-premium`: `78397d4` (gateway defect fixes + diagnostics),
  `fe991d3` (design system + AI Gateway redesign), `7f4d8f1` (diagnostic context/test),
  `d40ad93` (responsive polish + verified viewport screenshots), plus final report commit.

## 9. Release-readiness decision

- **Local implementation: GO.** Verified with zero new regressions and complete responsive/theme evidence.
- **External provider enablement: NO-GO pending owner review** of provider terms, quota configuration, free-tier evidence and explicit approvals.
- **Publish/deploy: NO-GO.** Render Auto-Deploy remains unverified; branch is not merged, pushed or deployed, and production service/database were untouched.
