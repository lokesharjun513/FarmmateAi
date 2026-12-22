# P3 - Complete Crop Recommendation, Planning and Lifecycle

Consolidated implementation report.

## 1. Executive summary

The crop stack was already extensive: AI recommendations, manual crop entry, crop season lifecycle (planned → active → harvested/cancelled), AI plan generation with stages and activities, stage progression, activity actions, crop details, and history. P3 fixed verified lifecycle and validation defects rather than rebuilding it:

* mixed land units are now converted before allocation checks (backend and Flutter);
* crop creation is idempotent through a client request id;
* crop deletion coordinates with scheduler claims, running executions and active outbox leases;
* harvest/closest stage dates never fall back to the server calendar date;
* duplicate AI crop recommendations are rejected;
* the Crops dashboard has All/Active/Planning/History filters, per-status counts and a farm filter;
* active crop estimates are labelled as elapsed duration, never as biological stage progress.

No AI provider, weather credential, farm data or LGD data was changed.

## 2. Existing implementation audit

| Area | Classification | Result |
|---|---|---|
| Crops dashboard, cards, states | Already implemented | Preserved; filters/counts/estimate added |
| Farm selection for Add Crop | Already implemented | Preserved |
| AI recommendation screens/provider | Already implemented | Preserved; duplicate output rejected |
| Manual crop entry | Already implemented | Preserved; works without AI |
| Crop season create/update/lifecycle | Implemented but defective | Unit comparison, finite area, idempotency, date fallbacks fixed |
| AI crop planning (stages + activities) | Already implemented | Preserved; validated and idempotent |
| Stage progression/activity actions | Already implemented | Preserved |
| Crop details/history | Already implemented | Preserved |
| Crop deletion coordination | Partially implemented | Added lock + running/lease blockers |
| Dashboard crop aggregation | Already implemented (P2) | Preserved |
| Account isolation | Already implemented | Audited; no client farmer ids trusted |
| Scheduler/outbox hooks | Already implemented | Preserved and used by deletion |

## 3. Completed P3.1 - P3.15

* **P3.1** Crops dashboard: All/Active/Planning/History filters with live counts, farm filter (shared select), per-farm sections, status/season/area/dates, estimated elapsed duration, explicit details navigation, loading/empty/error/stale states.
* **P3.2** Farm selection remains explicit and owned by the authenticated farmer; no silent primary substitution.
* **P3.3** AI analysis context is built from the selected farm (location, coordinates, timezone, soil, water, irrigation, area, local date, season, weather). Missing data stays missing.
* **P3.4** AI recommendations remain validated by `RecommendedCrop` (confidence 0-100) and the parser now rejects duplicate crop names.
* **P3.5** Manual crop selection remains available without AI.
* **P3.6** Crop season creation validates supported units, finite positive area, mixed-unit allocation, overlap allocation, dates and ownership; creation retries are idempotent.
* **P3.7** AI planning remains tied to the crop season/farm, validated before persistence, with safe retry after failure.
* **P3.8** Stage generation remains ordered, sequential and transactional with the plan; duplicate plans are rejected by `has_plan` + row lock.
* **P3.9** Activities remain in the existing Activities/Tasks system, tied to the crop/stage, with idempotent plan persistence.
* **P3.10** Crop details remain complete with plan, stages, activities and actions.
* **P3.11** Progress distinguishes estimated elapsed duration from actual stage/activity completion; no biological stage is claimed from a date alone.
* **P3.12** Completion/harvest remains explicit, requires finished stages, persists the harvest date and cancels pending outbox entries.
* **P3.13** History remains accessible and separate from active counts.
* **P3.14** Duplicate prevention: request id for crop creation, plan existence checks, stage sequence validation.
* **P3.15** AI reliability (P1.15) preserved; each AI operation stays within the shared deadline.

## 4. Root causes of verified defects

1. **Mixed units skipped allocation checks** - `create_crop_season` compared areas only when unit strings matched, so hectares against an acre farm were never checked.
2. **Non-finite area accepted** - `gt=0` accepts `NaN`/`Infinity` in some paths; explicit `allow_inf_nan=False` is required.
3. **Lost-response duplicates** - no idempotency key existed for crop creation.
4. **Server-date fallbacks** - harvest and stage completion used `date.today()` when the farm timezone was unresolved, contradicting the no-IST/no-server fallback rule.
5. **Duplicate AI crops** - the recommendation parser validated ranges but not duplicate names.
6. **No deletion coordination** - crop deletion cancelled outbox rows but did not serialize against worker claims or running work.
7. **Dashboard filter gap** - the Crops screen had no status or farm filters.

## 5. Crop lifecycle rules

PLANNED → ACTIVE → HARVESTED, or PLANNED/ACTIVE → CANCELLED.

* Only PLANNED can be edited or activated.
* Only ACTIVE can be harvested.
* HARVESTED history is permanent (not deletable).
* Only PLANNED/CANCELLED can be deleted.
* Activation requires a generated plan and an active first stage.
* Harvest requires no active stage and all stages completed or skipped.
* No transition is inferred from dates alone.

## 6. Recommendation architecture

`POST /crop-recommendation` → ownership check → `RecommendationContextBuilder` (farm + weather) →
centralized `AIProvider` → `RecommendationParser` → `CropRecommendationResponse`.
The parser validates required fields, bounds confidence 0-100, rejects duplicate crop names and never pads a short list. Flutter `CropRecommendationProvider` keeps the previous result on refresh failure and guards stale/session responses.

## 7. AI planning architecture

`POST /crop-planner/{crop_season_id}/generate` → ownership check → `CropPlanner` → `CropPlanResponse` validation →
row-locked plan persistence (stages, then activities) → commit.
The existing crop season is preserved on failure; retry is safe because a plan already present is rejected. No second crop season is created.

## 8. Growth stage generation

Stages are generated as part of the validated plan: sequential `stage_order` from 1, `end_day >= start_day`, within `estimated_duration_days`, each with activities inside its timeline. Persistence is one transaction. Existing stage progress is never overwritten because a plan cannot be regenerated once stages exist.

## 9. Activity generation

AI activities are mapped to the existing `Activity` model with valid `ActivityType`, farm-local scheduled dates derived from the sowing date and AI day, `source=AI_PLANNED`, and PENDING status. They are never auto-completed. User-completed/skipped activities are preserved.

## 10. Agricultural safety and data validation

Recommendations remain advisory. The system does not auto-apply advice, does not perform physical operations, does not invent dosages, yields or prices, and does not claim guaranteed outcomes. Confidence is presented as a suitability score, not a calibrated probability. Pesticide/chemical guidance still requires label and local-extension verification.

## 11. Crop completion and history

Completion requires ACTIVE status, no active stage and all stages finished. The harvest date is explicit or derived from the farm's local date; when the farm timezone is unresolved and no date is supplied, the request is rejected instead of using the server date. Harvested crops leave active counts and stay in history. Remaining pending activities are **preserved as history** (never silently marked completed) and pending outbox deliveries for the season are cancelled.

## 12. Scheduler integration

Farm-local dates, IANA timezones, UTC storage, execution fencing and lease handling are preserved. Crop deletion now takes the exclusive claim-coordination advisory lock, re-locks the crop row, and refuses deletion while a farm scheduled execution is RUNNING or an outbox delivery for the crop holds an active lease (HTTP 409). Expired leases do not block; fencing prevents stale finalization.

## 13. Duplicate prevention

* Crop creation: `client_request_id` + partial unique index `(farm_id, client_request_id)`; replay returns the existing row.
* Plan generation: `has_plan` check before and after the AI call, under a row lock.
* Stages: sequential-order validation and one-plan-per-season rule.
* Activities: created only with the plan transaction.
* Flutter: submission guards plus one request id reused across retries.

## 14. Dashboard and Tasks synchronization

The P2 dashboard aggregation is preserved: active vs completed crop counts, per-farm local dates, multi-farm task statistics, and the selected-farm context. Crop create/update/complete/delete continue to refresh the crop provider; the shell refreshes the dashboard and weather context after farm-level changes. Completed crops are not counted as active.

## 15. Account isolation

Every crop endpoint derives ownership from the JWT user → farmer → farm. Client farmer ids are ignored. Cross-account get/update/delete and plan generation are rejected. Flutter providers keep `AuthSession` generation guards, and delayed responses from a previous account are discarded.

## 16. Files modified

Backend:

* `backend/app/modules/crop_season/models.py`
* `backend/app/modules/crop_season/schemas.py`
* `backend/app/modules/crop_season/repository.py`
* `backend/app/modules/crop_season/service.py`
* `backend/app/modules/crop_season/tests/test_crop_season_service.py`
* `backend/app/modules/crop_season/tests/test_crop_season_repository.py`
* `backend/app/modules/crop_recommendation/parser.py`
* `backend/app/modules/crop_recommendation/tests/test_parser.py`
* `backend/app/core/exception_handlers.py`
* `backend/app/shared/exceptions.py`
* `backend/alembic/versions/d0e1f2a3b4c5_add_crop_client_request_id.py` (new)
* `backend/tests/admin/test_admin_migrations.py`
* `backend/tests/test_crop_lifecycle_postgres.py` (new)

Flutter:

* `mobile/lib/features/crops/data/models/crop_season_create_input.dart`
* `mobile/lib/features/crops/presentation/crop_form_utils.dart`
* `mobile/lib/features/crops/presentation/screens/crops_tab.dart`
* `mobile/lib/features/crops/presentation/screens/crop_create_screen.dart`
* `mobile/lib/features/crops/presentation/screens/crop_season_details_screen.dart`
* `mobile/lib/features/crops/presentation/screens/edit_crop_screen.dart`
* `mobile/test/crops_tab_test.dart`

Documentation:

* `docs/reports/p3/P3_COMPLETE_CROP_RECOMMENDATION_PLANNING_REPORT.md`
* `docs/api/API_DOCUMENTATION.md`

## 17. Migration requirements

One migration: `d0e1f2a3b4c5_add_crop_client_request_id`
(previous head `b8c9d0e1f2a3`, new head `d0e1f2a3b4c5`).

Why: durable idempotency for crop creation. It adds a nullable column and a partial unique index; existing rows are untouched.

Apply after approval:

```bash
cd backend
alembic upgrade head
```

Rollback:

```bash
alembic downgrade b8c9d0e1f2a3
```

Upgrade/downgrade/upgrade was verified on disposable PostgreSQL. It was not applied to the acceptance database.

## 18. Exact regression results

| Suite | Result |
|---|---|
| Crop backend modules (crop season, planner, stage, recommendation) | 580 passed |
| Crop PostgreSQL integration (concurrent create, deletion blockers) | 3 passed |
| Migration upgrade/downgrade/upgrade with crop column assertions | 2 passed |
| Targeted crop Flutter files | 35 passed (Crops tab 12, crop create/details 23) |
| Full backend | 2092 passed, 104 skipped, 1 deselected |
| Full Flutter | 654 passed |
| Flutter analyzer | 0 errors, 0 warnings, 10 pre-existing style infos |
| `git diff --check` | No whitespace errors (CRLF warnings only) |

The external paid AI-provider test remains deselected; no live AI call was made in P3.

## 19. Remaining blockers

* No Android device/emulator verification was available; screenshots and manual acceptance remain pending.
* Live AI recommendations/planning depend on the owner's provider credits; only mocked verification was performed.
* Crop-stage lifecycle dates in `crop_stage/service.py` still fall back to the server date in a few stage-transition paths when a farm has no timezone. The season-level harvest/cancel paths were fixed; the remaining stage paths are documented for the next cycle rather than silently claimed complete.
* Weekly/season-long harvest analytics remain out of scope (no fabricated harvest data).

## 20. Manual Android acceptance checklist

1. Open Crops: filters All/Active/Planning/History show correct counts.
2. Select a farm filter; only that farm's crops appear.
3. Open a crop card: details show plan, stages and activities.
4. Create a crop manually with a farm in Acres and an area in Hectares; over-allocation is rejected.
5. Retry a failed creation; no duplicate crop appears.
6. Generate an AI plan; review stages/activities; retry after a forced failure.
7. Complete an activity, then a stage; the next stage activates.
8. Harvest a crop only after all stages finish; it leaves Active and appears in History.
9. Attempt to delete an active crop; it is blocked. Cancel, then delete.
10. Switch accounts mid-request; no previous crop or plan appears.
11. Repeat at 320 dp and font scale 1.5.
