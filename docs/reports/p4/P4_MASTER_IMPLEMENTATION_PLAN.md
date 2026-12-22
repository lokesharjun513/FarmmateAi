# P4 Master Implementation Plan

Audit date: 2026-12-19. Scope: P3.16-P4.7 (dynamic crop lifecycle, intelligent
scheduling, offline tasks, notifications, Apple-inspired UI/UX).

This document records the verified audit that precedes implementation. It is
updated as phases complete. Nothing below is claimed as implemented unless a
phase report says so.

## Implementation status (this cycle)

| Phase | Status | Notes |
|---|---|---|
| P3.16 | Verified complete | Existing report; regression suites pass. |
| P3.17 | Implemented (backend + review UI) | Stage start early/late, planned dates, reschedule, bulk preview/apply, AI proposal validation, revision + idempotency. Outbox reconciliation pending P4.4. |
| P3.18 | Implemented | Skip reasons, actual dates, history, restore/reopen/correct, shared progress definition. |
| P4.1 | Implemented | Farm-first dashboard, gradient progress card, timeline, activity details. |
| P4.2 | Implemented | Calendar view, crop filter, History screen. |
| P4.3 | Implemented (core) | Durable account-scoped queue, optimistic updates, exactly-once replay, backoff, conflict states. Conflict UI sheet pending. |
| P4.4 | Partial | Notification centre implemented; preferences, local notifications, reminder reconciliation pending. |
| P4.5 | Partial | Semantic light/dark tokens, appearance persistence, core components; legacy screens not migrated. |
| P4.6 | Partial | Five-tab navigation, Profile relocated and redesigned, Tasks/Notifications redesigned; other screens pending. |
| P4.7 | Regression run | Full backend and Flutter suites executed; see P4.7 report. |
| P4.8 | Partial | Notification preferences/reconciliation/local boundary, conflict sheet, localization layer, design tokens. App-wide redesign, full dark mode, full localization and device acceptance remain. |
| P4.9 | Implemented (device acceptance pending) | Every routed screen redesigned and tokenized, full EN/TE/HI catalogs with coverage tests, goldens rendered. Real-device acceptance and the full 13-screen golden matrix remain. |

---

## 1. Existing implementation (verified by source inspection)

### Backend (FastAPI + PostgreSQL + SQLAlchemy + Alembic)

| Area | State |
|---|---|
| Identity/auth | JWT access tokens, OTP, email verification, password reset, account lockout, admin portal. Working. |
| Farm management | CRUD, ownership checks, primary farm, land units, PIN-code location, farm timezone column. Working. |
| Crop season | PLANNED -> ACTIVE -> HARVESTED; PLANNED/ACTIVE -> CANCELLED. Row-locked transitions, client request id idempotency, land-allocation validation. P3.16 hardened. |
| Crop stage | Sequential PENDING -> ACTIVE -> COMPLETED/SKIPPED, actual `started_at`/`completed_at`, farm-local dates, row-locked transitions. |
| Activity | PENDING/IN_PROGRESS/COMPLETED/SKIPPED, `scheduled_date`, `original_scheduled_date`, `completed_date`, priority, source. Complete requires IN_PROGRESS; skip has no reason. No revision/history/idempotency. |
| AI planning | `ai_engine` context builder, recommendation planner, provider abstraction, orchestrator; `chat` Ask AI; advisor. Provider calls are the only external AI dependency. |
| Weather | Provider abstraction, cache, farm coordinates, timezone-aware. |
| Scheduler | Persistent job/execution tables, dispatcher/executor with leases and idempotency keys, farm-local execution, outbox coordination. |
| Notifications | Notification records, FCM device tokens, delivery service, outbox with leases and idempotency keys. No farmer preferences, no in-app notification centre UI, no local notifications. |
| Timezones | Farm timezone resolution and `farm_today()`; P3.16 removed agricultural server-date fallbacks. |
| Migrations | 35 revisions; single head `d0e1f2a3b4c5` (verified with `alembic heads`). |

### Flutter

| Area | State |
|---|---|
| Navigation | Six-tab bottom bar (Home, Farms, Ask AI, Crops, Tasks, Profile). Profile must move to Home top-right (P4.6). |
| Tasks | `_TasksTab` in `main_shell_screen.dart` is only a farm list that routes to `FarmDetailScreen`. No farm-first timeline, no progress card, no calendar, no history. |
| Farms/Crops/Weather/Ask AI | Working screens with providers and repositories. |
| Profile | Profile tab with edit profile, placeholder theme/settings entries, logout. |
| Design | `AppColors` + `app/theme/design_system.dart` exist; no dark mode, no appearance persistence, no semantic light/dark token set. |
| Offline | None. No local persistence of server data, no mutation queue, no sync. Only an in-memory weather cache. |
| Localization | None. No ARB files, no `AppLocalizations`, no Telugu/Hindi strings. |
| Notifications | FCM push plumbing and deep-link helper exist; no notification centre screen, no preferences screen. |
| Tests | ~658 Flutter tests recorded at P3.16; widget/unit tests per feature. |

### Prior phase reports

P0, P1, P2, P3 and P3.16 reports exist under `docs/`. P3.16 is complete per its
report: farm-timezone hardening, crop row locks, creation idempotency, deletion
coordination, typed `farm_timezone_unresolved` error, Flutter harvest-date fix.

### Git state

Working tree contains extensive uncommitted user work (backend, mobile, docs,
untracked migrations and tests). This work is treated as user-owned: it is not
reverted, overwritten or committed.

---

## 2. Verified defects and gaps relative to P3.17-P4.7

| # | Gap | Phase |
|---|---|---|
| 1 | No stage planned-date override; stage start always uses farm today; no early/late start review | P3.17 |
| 2 | No activity reschedule endpoint; `PUT /activities/{id}` edits only PENDING and has no revision check | P3.17 |
| 3 | No schedule revision, no idempotent mutation ids, no stale-proposal rejection | P3.17 |
| 4 | No AI rescheduling proposal workflow (context, structured validation, preview/confirm) | P3.17 |
| 5 | No bulk schedule preview/apply | P3.17 |
| 6 | No skip reason fields; skip date overloads `completed_date` | P3.18 |
| 7 | No activity audit history, no restore/reopen/correct operations | P3.18 |
| 8 | Completion only from IN_PROGRESS, cannot record an actual historical completion date | P3.18 |
| 9 | No single backend progress definition shared by Home/Farms/Crops/Tasks (dashboard has per-crop progress; activity completion percentage is not exposed per farm) | P3.18 |
| 10 | Tasks tab is a farm list, not the farm-first workspace | P4.1 |
| 11 | No farm calendar or crop history entry point | P4.2 |
| 12 | No offline cache, durable mutation queue, sync, or conflict resolution | P4.3 |
| 13 | No notification centre UI, no preferences, no local notifications, no dynamic reminder reconciliation for reschedule/skip | P4.4 |
| 14 | No Apple-inspired light/dark semantic token set or appearance setting | P4.5 |
| 15 | Profile still a bottom tab; Home header needs profile access; screens are not redesigned | P4.6 |
| 16 | No Telugu/Hindi localization infrastructure | P4.5/P4.6 |

---

## 3. Reusable components (do not duplicate)

- `backend/app/modules/activity/*`: extend the existing Activity model,
  service, repository and router. No parallel task system.
- `backend/app/modules/crop_stage/*` and `crop_season/*`: extend the existing
  stage/crop lifecycle; do not create a second planner.
- `backend/app/modules/ai_engine/*`: reuse the provider abstraction, context
  builder and orchestrator for AI proposals. The backend validates and applies
  proposals; the AI never writes to the database.
- `backend/app/modules/notifications/*` and `scheduler/*`: reuse notification
  records, FCM delivery, outbox and persistent scheduler. No second
  notification engine.
- `backend/app/core/timezone_utils.py`: farm-local dates for all agricultural
  calculations.
- Flutter `FarmProvider`, `CropProvider`, `DashboardProvider`, `AuthProvider`,
  repositories and `app_router.dart`: extend, keep provider instances shared.
- `mobile/lib/app/theme/*`: evolve into semantic light/dark tokens instead of
  adding a second design system.
- Existing widget tests and `mobile/test/fake_farm_repository.dart` patterns.

---

## 4. Required schema changes (additive, migration-gated)

Proposed (each reviewed against existing columns before creation):

1. `activities`
   - `skip_reason` (nullable enum: RAIN_OR_WEATHER, NOT_REQUIRED,
     RESOURCES_UNAVAILABLE, LABOUR_UNAVAILABLE, MISSED_WINDOW, OTHER).
   - `skip_reason_note` (nullable text).
   - `actual_start_date` (nullable date) - separate from `completed_date`.
   - Index `(crop_season_id, status, scheduled_date)`.
2. `crop_seasons`
   - `schedule_revision` (integer, not null, default 0) for optimistic
     concurrency across stage/activity schedule changes.
3. `crop_stages`
   - `planned_start_date`, `planned_end_date` (nullable date overrides; when
     null the date derives from sowing date + relative day fields).
4. `activity_events` (new audit table)
   - activity_id, crop_season_id, event_type, previous/new status,
     previous/new scheduled date, previous/new completed date, skip reason,
     change method (MANUAL/AI), schedule revision, actor farmer id, note,
     created_at.
5. `schedule_operations` (new idempotency table)
   - farmer_id, crop_season_id, operation_type, idempotency_key,
     result_summary (JSON), created_at. Unique (farmer_id, idempotency_key).
6. `schedule_proposals` (new)
   - crop_season_id, base_revision, trigger, proposed_changes (JSON),
     status (PENDING/CONFIRMED/REJECTED/SUPERSEDED), created_at, expires_at.

Legacy rows are preserved. New enum columns are nullable and backfilled only
where a value is unambiguous. No destructive migration.

---

## 5. Required API changes

Extended/additive endpoints (existing contracts preserved):

- `PATCH /activities/{id}/complete` - optional actual completion date,
  expected revision, operation id.
- `PATCH /activities/{id}/skip` - required skip reason (+ note), revision,
  operation id.
- `PATCH /activities/{id}/reschedule` - manual date change with revision and
  operation id.
- `PATCH /activities/{id}/restore`, `PATCH /activities/{id}/reopen`,
  `PATCH /activities/{id}/correct`.
- `GET /activities/{id}/history`.
- `PATCH /crop-stages/{id}/start` - optional explicit farm-local start date.
- `PATCH /crop-stages/{id}/reschedule` - planned start/end override.
- `POST /crop-seasons/{id}/schedule/preview` and `/schedule/apply` - manual bulk
  rescheduling, atomic.
- `POST /crop-seasons/{id}/schedule/ai-proposal` and
  `/schedule/ai-proposal/confirm`.
- `GET /farms/{id}/task-summary` - farm-level progress/counts for the Tasks
  workspace (or extend the dashboard payload; decided during implementation).
- Notification preferences endpoints and notification-centre pagination
  (extend existing notifications router).

Every client/AI identifier is validated against the authenticated farmer's
ownership; all mutations are transactional.

---

## 6. Required Flutter changes

- Tasks workspace: dashboard -> selected farm -> activity details, reusable
  `FarmProgressCard` with gradient background fill, timeline sections,
  overdue/skipped treatments, calendar view, history.
- Activity actions, skip reason sheet, reschedule sheet, AI preview/confirm,
  bulk editor.
- Offline: durable local cache and mutation queue, sync states, conflict
  resolution UI, account isolation.
- Notification centre, preferences, deep links, local notification boundary.
- Design system: semantic light/dark tokens, appearance setting and
  persistence, typography scale, grouped lists, sheets, skeleton/empty/error
  states, accessibility semantics and reduced motion.
- Five-tab navigation with Profile moved to Home top-right; router and tests
  updated.
- App-wide redesign of Home, Farms, Crops, Ask AI, Weather, auth/onboarding.
- English/Telugu/Hindi localization infrastructure for new and existing
  surfaces.

---

## 7. Dependencies

- Existing: FastAPI, SQLAlchemy, Alembic, APScheduler, Firebase Admin,
  Flutter, Provider, go_router, Dio, firebase_messaging, flutter_secure_storage,
  timezone package.
- Required for offline durability: a local persistent store. Decision during
  P4.3 - prefer `sqflite`/`drift` if available in the environment, otherwise a
  documented secure-storage-backed JSON queue (bounded, account-scoped).
- Local notifications require `flutter_local_notifications` (or equivalent)
  if not present.
- Firebase platform credentials (push), weather provider key and AI provider
  credits are external: if unavailable, the boundary is implemented and
  tested with mocks; live delivery is not claimed.

---

## 8. Implementation sequence

1. P3.16 verification (report exists; regression check).
2. P3.17 backend schedule revision, stage planned dates, manual reschedule,
   bulk preview/apply, AI proposal lifecycle; Flutter schedule editor.
3. P3.18 activity lifecycle fields, skip reasons, history, restore/reopen/
   correct, progress definition.
4. P4.1 Tasks workspace + FarmProgressCard.
5. P4.2 Calendar and history.
6. P4.3 Offline cache/queue/sync/conflicts.
7. P4.4 Notification reconciliation, centre, preferences, deep links.
8. P4.5 Design system tokens, dark mode, components.
9. P4.6 Five-tab navigation, Profile relocation, app-wide redesign.
10. P4.7 Full regression, accessibility, device acceptance checklist.

Each phase: implement, test, run targeted suites, write its report, then
proceed.

---

## 9. Risks and external blockers

| Risk | Mitigation |
|---|---|
| Huge uncommitted working tree owned by the user | Only additive/scoped edits; never revert user work; no commits. |
| Scope is very large for one implementation cycle | Sequential phases with per-phase reports; honest remaining-work lists. |
| AI provider credits / live model | Mocked tests; AI failure falls back to manual scheduling. |
| Firebase push credentials | Implement boundary, document setup, do not claim delivery. |
| Weather provider key | Preserve existing graceful degradation; never fabricate data. |
| PostgreSQL required for row-lock/migration tests | Disposable local cluster under the temp dir; never the acceptance DB. |
| Offline queue dependency availability | Documented storage decision and migration strategy. |
| Telugu/Hindi translation quality | Provide infrastructure and reviewed key strings; mark translations needing native review. |
| Existing uncommitted changes may already alter tests | Record baseline before edits; separate pre-existing failures from introduced ones. |
