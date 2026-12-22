# P1 - Complete Farm Management and Tasks Navigation

Consolidated implementation report.

## 1. Executive summary

The P1 farm-management phase is implemented on top of the existing
architecture. Most capabilities already existed (My Farms, Add/Edit Farm,
LGD PIN lookup, map picker, server-side timezone resolution, scheduler
reconciliation, safe deletion scaffolding, two-stage deletion UI and the
Tasks/Activities surface on the farm detail screen). Work focused on
verified defects, missing lifecycle guarantees, regression coverage and
navigation completion:

* farm updates no longer clear untouched fields;
* mixed land units are converted instead of being mislabelled;
* concurrent primary-farm switches can no longer leave zero primary farms;
* deleting the primary farm promotes a deterministic replacement;
* farm deletion now coordinates with scheduler and notification-outbox
  claims and refuses while work is running or a delivery lease is active;
* farm creation is idempotent through a client request id;
* farm detail is reachable from My Farms, and the pushed routes now share
  the session providers;
* a Tasks destination was added to the bottom navigation without removing
  Ask AI;
* the bottom navigation is overflow-safe from 320 dp at 1.5x text scale.

## 2. Existing functionality audit

| Requirement | Classification | Outcome |
|---|---|---|
| Farmer onboarding lifecycle (P1.1) | Already implemented and verified | Preserved; no changes to the persisted-flag model. |
| My Farms list, cards, loading/empty/error | Already implemented and verified | Polished; mixed-unit total fixed. |
| My Farms navigation to farm details | Partially implemented | Added details/edit actions; fixed `pushNamed` on a GoRouter app. |
| Add Farm form fields and validation | Partially implemented | Added editable PIN field, finite-area validation, unsaved-changes guard. |
| PIN/LGD lookup, multiple villages | Already implemented and verified | Added network error handling and stale-response protection. |
| Map picker, debounce, attribution | Already implemented and verified | Added permanent-denial/disabled-service settings actions. |
| GPS with bounded timeout | Implemented but defective | Farm location service had no timeout; added the 15 s bound. |
| Soil/water/irrigation selection | Partially implemented | Legacy saved values no longer crash dropdowns; labels unified. |
| Farm creation persistence | Implemented but missing idempotency | Added `client_request_id` + partial unique index. |
| Primary farm rules | Implemented but defective | Fixed concurrent switch to zero primaries; added replacement on delete. |
| Farm deletion | Partially implemented | Added claim coordination, running-work blockers, extended preview. |
| Farm Details screen | Already implemented | Reached from My Farms; added primary action and crop navigation. |
| Multi-farm/account isolation | Implemented and verified | Audited session guards; added a dashboard stale-response test. |
| Tasks bottom navigation | Not implemented | Added Tasks destination reusing the existing farm detail tasks UI. |

## 3. Completed P1.1 - P1.13

* **P1.1** Onboarding closure preserved: backend-authoritative completion,
  atomic persistence, idempotent retry, concurrent-create uniqueness,
  location permission states and admin statistics. No farm is required and
  no historical flag was changed.
* **P1.2** My Farms: premium header, summary, primary indicator, cards,
  expandable details, details/edit actions, pull-to-refresh and all four
  states. Mixed units are converted or separated.
* **P1.3** Add Farm: grouped sections, required markers, inline validation,
  numeric land area, supported units, text trimming, preserved values on
  failure, duplicate-submit guard and discard confirmation.
* **P1.4** PIN/LGD: six-digit validation, lookup, multiple-village choice,
  administrative resolution, no-result and network states, retry, and a
  monotonic guard so late lookups cannot overwrite newer selections.
* **P1.5** GPS/map: device GPS, manual movement, explicit confirmation,
  forward/reverse geocoding, search, marker accuracy, PIN synchronization,
  conflict handling, timeout, denial/settings, retry and cancellation.
  Nominatim stays throttled, cached, deduplicated and explicit-search only.
* **P1.6** Soil/water/irrigation: consistent values, unknown saved values
  remain visible, no silent defaults, round-trip persistence.
* **P1.7** Creation/persistence: server-derived ownership, farmer
  ownership check, one transaction, validated fields, timezone resolution,
  schedule reconciliation, lost-response idempotency and immediate list
  refresh.
* **P1.8** Farm Details/Edit: complete information, edit, set primary,
  delete, crops and tasks, with timezone/schedule/dashboard refresh.
* **P1.9** Primary farm: first-farm rule, single-primary invariant,
  transactional switching, restart persistence, context synchronization and
  deterministic replacement after deletion.
* **P1.10** Safe deletion: ownership, name/counts/consequences, explicit
  confirmation, atomic cascade, coordination with workers and outbox leases.
* **P1.11** Multi-farm/isolation: independent farm details, context,
  crops/activities, primary switching, aggregation, deletion isolation and
  session-generation guards.
* **P1.13** Tasks icon: added to the bottom navigation; opens the existing
  farm Tasks/Activities surface; dashboard shortcut unchanged.

## 4. Root causes of identified defects

1. **Edit Farm cleared untouched fields** -
   `FarmUpdateInput.toJson()` serialized every key, using `null` for
   unchanged fields. `FarmUpdateRequest` is a PATCH schema, so explicit
   nulls were applied to non-nullable columns and cleared optional data.
2. **Mixed-unit total** - `_totalLandArea()` in `farm_tab.dart` added acre
   and hectare numbers and labelled the sum with the first unit.
3. **Zero primary farms after concurrent switches** -
   `FarmRepository.set_primary()` cleared every other row with a bulk
   UPDATE but persisted the target only through the ORM assignment. When a
   loaded instance already held `True`, the assignment was a no-op after a
   concurrent transaction had cleared it in the database.
4. **No primary after deleting the primary farm** - deletion had no
   replacement policy.
5. **Deletion could race background claims** - no advisory coordination,
   running-work check or lease check in the farm deletion path.
6. **Lost creation response could duplicate a farm** - no idempotency key.
7. **Farm routes pushed outside the provider scope** - detail/edit pages
   were built by GoRouter above `MainShellScreen`'s providers.
8. **FarmTab used `Navigator.pushNamed`** on a GoRouter app.
9. **Location failure paths** - one service had no GPS timeout; permanent
   denial had no settings action; PIN lookup had no stale guard or network
   handling.

## 5. Backend changes

* `farm/schemas.py` - supported land units (`Acres`, `Hectares`) with
  normalization; positive finite land area; `client_request_id` on create;
  extended deletion preview fields.
* `farm/models.py` - `client_request_id` column and per-farmer partial
  unique index.
* `farm/repository.py` - idempotent create replay, explicit primary-row
  UPDATE under row locks, deterministic primary replacement on delete,
  extended deletion-preview counts.
* `farm/service.py` - deletion coordination (exclusive advisory lock, row
  lock, RUNNING execution check, active outbox lease check), extended
  preview, existing timezone and scheduler reconciliation preserved.
* `farm/router.py` - unchanged endpoint surface; ownership still derives
  from the JWT user.
* `shared/exceptions.py`, `core/exception_handlers.py` - 409
  `FarmDeletionConflictError`.
* `shared/constants.py` - supported land units.
* `onboarding/service.py` - persisted flag remains authoritative.

## 6. Flutter changes

* `farm_model.dart` - partial PATCH payload with explicit clear fields;
  mixed-unit `FarmAreaSummary`; shared value humanizer; extended deletion
  preview; `client_request_id`.
* `farm_repository.dart` - completion/idempotency payload support in earlier
  P1.1 work; farm create sends the request id.
* `farm_provider.dart` - resynchronize after deletion.
* `farm_tab.dart` - converted summary, details/edit navigation,
  consistent labels.
* `edit_farm_screen.dart` - sends only changed fields, explicit clears,
  validates PIN/finite area, keeps legacy dropdown values.
* `add_farm_form.dart` / `add_farm_sheet.dart` - PIN field, finite area,
  idempotency key, discard guard, non-dismissible sheet during editing.
* `farm_location_picker.dart` - stale PIN/search guards, network handling,
  permission/settings actions.
* `farm_detail_screen.dart` - shared providers, set-primary action, crop
  navigation, loading when the farm list is still resolving.
* `main_shell_screen.dart` - Tasks destination, six-item responsive nav,
  back-to-Home behavior, shared-provider mode.
* `main.dart`, `app_router.dart` - root session providers and explicit
  primary intent for new farms.

## 7. Farm lifecycle rules

* Ownership is always `JWT user → Farmer → Farm`. A client-supplied
  `farmer_id` is ignored.
* Creation is one transaction; `client_request_id` makes retries
  idempotent per farmer.
* Timezone is server-resolved from coordinates; never accepted from the
  client and never defaulted to IST/UTC.
* Schedules are reconciled after create/update; pending outbox deliveries
  are cancelled when coordinates/timezone change.
* Update is partial; omitted fields are preserved.
* Agricultural date-only fields are never rewritten by a timezone change.

## 8. Primary farm rules

* The first farm is created primary by the client when no farms exist.
* Exactly one primary per farmer is maintained by row-locked transitions;
  concurrent switches are serialized.
* Switching primary changes only `farms.is_primary`; crops and activities
  never move between farms.
* Deleting the primary promotes the oldest remaining farm
  (`created_at`, then `id`). If no primary remains for any reason, the
  oldest farm is promoted.
* Zero farms is valid.

## 9. PIN and map synchronization

* One `_LocationSelection` state drives the map, address fields and PIN.
* PIN lookup validates six digits, resolves LGD villages, asks the user
  when several villages share a PIN, and forward-geocodes the chosen
  village.
* Map movement is debounced; reverse geocoding aligns with LGD rows.
* Every async resolution carries a monotonic operation id; stale PIN,
  search, reverse and village responses are discarded.
* Changing the PIN blocks confirmation until the lookup applies it.
* Coordinates are never fabricated from administrative data; when a
  village cannot be located the selection enters a conflict state and the
  user must place the pin manually.
* OSM attribution and the existing Nominatim policy are preserved.

## 10. Timezone and scheduler integration

Farm timezone is resolved from confirmed coordinates. Creation and
coordinate changes reconcile the three daily farm jobs. Moving a farm
cancels pending outbox rows scheduled against the old location. Unresolved
timezones pause schedules instead of silently using a server zone.
PostgreSQL scheduler tests were executed against a disposable cluster.

## 11. Deletion safety

* Two-stage UI confirmation with the farm name, record counts and
  consequences.
* Backend takes the exclusive claim-coordination advisory lock, re-locks the
  farm row, and refuses deletion while a scheduled execution is RUNNING or
  an outbox delivery holds an active lease (HTTP 409).
* Deletion and cascade run atomically; other farms, users, shared LGD data
  and farmer-level AI/notification records are preserved.
* Primary replacement happens in the same transaction.
* Expired leases do not block; fencing prevents stale workers from
  finalizing state, but an external delivery may already have happened -
  that is documented and not assumed away.
* Concurrent deletion and claim-lock behavior is covered on real
  PostgreSQL.

## 12. Account isolation

All session providers use `AuthSession` generation guards and
`SessionScopedChangeNotifier` resets. Added regression coverage for
`DashboardProvider`; existing coverage covers `FarmProvider`,
`WeatherProvider`, `AskFM`, `OnboardingProvider` and `AuthProvider`.
Backend ownership tests include cross-account reads/updates/deletes and
client-supplied `farmer_id` is ignored.

## 13. Tasks navigation

Bottom navigation is now:
`Home | Farms | Ask AI | Crops | Tasks | Profile`.

Ask AI keeps its existing destination. The Tasks destination is a hub that
lists the farmer's farms (primary first) and opens the existing
`FarmDetailScreen` Tasks/Activities section. No second task database or
service was introduced (the P4 redesign remains out of scope).

The nav uses `FittedBox` labels, a 48 dp minimum touch target, semantic
labels and the existing active/inactive colors. The responsive matrix covers
320/360/390/412/480 dp at 1.0/1.3/1.5 text scale. Android back from a
secondary tab returns to Home.

## 14. Database migration requirements

One migration: `b8c9d0e1f2a3_add_farm_client_request_id.py`
(previous head `e2b3c4d5f6a7`, new head `b8c9d0e1f2a3`).

Why: lost-response retries need a durable idempotency key. Farm name cannot
be identity because multiple farms may share a name.

Upgrade/downgrade was verified on a disposable PostgreSQL database. Apply
to a real environment only after approval:

```
cd backend
alembic upgrade head
```

Rollback:

```
alembic downgrade e2b3c4d5f6a7
```

The migration only adds a nullable column and a partial unique index; it
does not modify existing rows. No migration was executed against the
persistent acceptance database.

## 15. Exact test results

| Suite | Result |
|---|---|
| Targeted farm backend (`app/modules/farm`) | 127 passed |
| Targeted farmer/onboarding backend (P1.1) | 90 passed |
| Targeted Flutter farm/location/navigation files | 95 passed |
| Disposable PostgreSQL - combined farm/admin/migrations/backfill/scheduler | 68 passed |
| Disposable PostgreSQL - farm lifecycle rerun (6 tests) | 6 passed |
| Disposable PostgreSQL - admin migration up/down/up rerun | 2 passed |
| Full backend (`pytest -m "not external"`) | 2045 passed, 101 skipped, 1 deselected || Full Flutter (`flutter test`) | 632 passed |
| Flutter analyzer | 0 errors, 0 warnings, 10 pre-existing style infos |
| `git diff --check` | CLEAN_CHECK |

Notes:

* The external paid AI-provider test stays explicitly deselected.
* PostgreSQL suites marked skipped in the full run require `TEST_PG_URL`.
* Identity PostgreSQL suites were not run: their guard requires port 55433
  (the persistent acceptance cluster) and no approved credentials were
  available. Disposable infrastructure was used for every other PostgreSQL
  suite.

## 16. Remaining limitations

* No Android emulator/device session was available, so manual acceptance and
  screenshots are still pending (none are fabricated here).
* The three historical onboarding profiles from P1.1 remain pending until an
  approved backfill.
* Expired outbox leases do not block farm deletion; an external delivery may
  already have occurred even though finalization is fenced. True
  exactly-once external delivery would require provider-side idempotency.
* Uvicorn access logs include query strings (e.g. weather coordinates).
  Global log redaction is deferred to P5; no new sensitive logging was added.
* Legacy farms with a NULL timezone remain paused in the scheduler until
  their location is confirmed.

## 17. Manual Android acceptance checklist

1. Open the app; confirm six bottom destinations fit at default text size.
2. Repeat at Android font scale 1.5 and 320 dp width.
3. Open My Farms: expand a card, view details, edit, set primary, delete.
4. Add a farm with a PIN: choose among multiple villages, confirm the map
   location, save.
5. Deny GPS permanently: confirm Open Settings and manual search still work.
6. Save a farm, kill the app during the response, retry: no duplicate farm.
7. Edit only the farm name: soil/water/PIN/coordinates remain unchanged.
8. Delete the primary farm: another farm becomes primary.
9. Open Tasks: select a farm, complete and skip an activity.
10. Press Android back from Tasks: returns to Home, then exits.
11. Log out and log in as another account: no previous farm/task state.
12. Suspend the account in admin: the mobile session is denied.
