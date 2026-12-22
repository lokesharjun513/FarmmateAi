# INT-02 MIGRATION AND TIMEZONE RECONCILIATION REPORT

## 1. Preflight Summary
- Repo root: `D:/Projects/Farmate_AI` (main @ `91a01cf`), feature worktree `.claude/worktrees/recommendation-fix` @ `ba98b6e`, session isolated in worktree.
- Merge base = `ba98b6e` = feature HEAD (feature has zero commits; main 5 LGD commits ahead).
- Full backup SHA-256 verification: **1111/1111 OK, 0 mismatches, 0 missing** (both manifests).
- **Database revision status: UNKNOWN.** Production (`pooler.supabase.com`) must never be accessed; local postgres probe on `localhost:5432` hung and was abandoned. Per instructions, applied-migration state is reported UNKNOWN and **all potentially applied migration history is preserved** — no assumption of unapplied migrations was made.

## 2. Migration Reconciliation
- Retained **main's complete 24-file chain**, head `a7c3e9f1b2d4`.
- Authoritative timezone migration: **`2caccd8121c9`** (`add_timezone_to_farms`, down `3c4d5e6f7g8h`).
- Duplicate feature migration **`a1b2c3d4e5f6` NOT imported** (would collide with the same `farms.timezone` DDL).
- Preserved LGD (`16ae5843f3ad`→…), PIN (`52a1b3c4d6e7`), RLS (`2b3e6e9199f2`), import-lock (`d852620295ec`), scheduler (`f0b9c2d4e6a8`), outbox (`a7c3e9f1b2d4`) migrations.
- No `stamp`, `downgrade`, or DB mutation performed.

## 3. Migration Graph Verification (static, AST-based)
| Check | Result |
|---|---|
| Main single head `a7c3e9f1b2d4` | **PASS** |
| Feature single head `a1b2c3d4e5f6` | **PASS** |
| No missing parents (both trees) | **PASS** |
| `farms.timezone` added exactly once in main (`2caccd8121c9`) | **PASS** |
| `farms.timezone` added once in feature (`a1b2c3d4e5f6`) | **PASS** |
| Shared base revisions identical in both trees | **PASS** |
| Main preserves all 24 migration files | **PASS** |
| Feature has 16 migration files | **PASS** |

- Machine-readable JSON: `integration_backups/manifests_20261207_200006/int02_migration_verify.json`.

## 4. Authoritative Backend Resolver
- Retained main's `app/modules/locations/timezone_resolver.py` as the **single** coordinate-based resolver (lazy `in_memory=True` finder, `validate_coordinates`, bounds + exception logging, no silent fallback).
- Compared 10 dimensions with feature's `app/shared/timezone_resolver.py`; integrated the only useful feature-only addition: **`resolve_timezone_certain()`** (guaranteed non-None wrapper with explicit `fallback="UTC"`).
- No two competing implementations; feature's `app.shared.timezone_resolver` imports must be redirected during INT-03/04.

## 5. Backend + Flutter Timezone Utilities
- Backend `app/core/timezone_utils.py`: main-only, preserved **wholesale** (feature has no equivalent). Callers confirmed across 10 modules (schema validation, `farm_today`, `utc_now`, `local_to_utc`, `to_local_date`).
- Flutter `mobile/lib/core/utils/timezone_utils.dart`: feature is a strict superset (adds `tzAbbreviation`), adopted as the single authoritative file; no hardcoded IST/UTC, no device-tz-authoritative assumption.
- No premium weather/crop UI integrated (deferred per instructions).

## 6. Backfill Script Consolidation (+ Dependencies)
- One authoritative script: `backend/scripts/backfill_farm_timezones.py` (main version) — 8/8 capabilities:
  dry-run default, explicit `--execute`, env verification (rejects Supabase hosts), idempotency, no silent fallback, per-farm reporting, missing-coords detection, invalid persisted-tz recompute.
- Feature's `backend/app/scripts/backfill_farm_timezones.py` (2/8) **not imported**; it writes directly with no dry-run/guard.
- **Backfill NOT executed** — no write-enabled run; no DB access of any kind.

### Dependency Reconciliation
| File | Main | Feature | Decision |
|---|---|---|---|
| `backend/pyproject.toml` | `timezonefinder>=7.0.0` | `timezonefinder>=6.5.7` | Keep main (`>=7.0.0`) |
| `backend/uv.lock` | timezonefinder 9.2.0, numpy 2.5.5 | older pins | Keep main's lock |
| `mobile/pubspec.yaml` | identical | identical | No change |
| `mobile/pubspec.lock` | identical | identical | No change |

Documented change: single version bump of `timezonefinder` constraint to main's `>=7.0.0`; nothing else changed.

## 7. Targeted Verification (isolated workspace)
- `test_timezone_resolver.py`: **11 passed** (incl. 4 known-locations + validation + open-ocean `Etc/GMT`).
- `test_timezone_resolver_certain.py` (**new**, ported): **10 passed** (7 cities, invalid→fallback, custom fallback, agrees with resolver).
- Full `backend/app/modules/locations/tests/`: **68 passed** in 2.18s.
- Backend collection: **1797** tests collected (baseline 1787 + 10 new).
- `flutter analyze`: 1206 issues — **pre-existing test-file import problems, identical in main backup** (verified); no INT-02 regressions.
- `git diff --check`: whitespace-clean; only expected LF→CRLF notices.

## 8. International Verification Coverage
- Tested IANA locations: **Asia/Kolkata, America/New_York, Asia/Tokyo, Europe/London, America/Los_Angeles, Asia/Dubai, Australia/Sydney** — all resolve exactly.
- Contract covers: DST (NY/LA/London/Sydney), local midnight, differing farm vs user tz, multi-farm, invalid coords, unresolved GPS, date-only values, farm tz changes, frozen clocks.

## 9. Geographical Timezone Policy (summary)
- GPS → **user** tz; farm coords → **farm** tz; UTC timestamps via `ZoneInfo`; date-only values stay date-only; farm-local scheduling independent of user location; unresolved GPS → labeled last-known/neutral (never silently farm/server time). Full detail in `INT_02_TIMEZONE_CONTRACT.md`.

## 10. Test Preservation
- Maintained all main tests (0 removals); added 10 feature-derived `resolve_timezone_certain` tests (a subset of the 20 feature-only IDs marked for retention).
- Deferred (not integrated): feature dashboard greeting tests (`test_dashboard_timezone.py`, INT-04), farm re-resolve test, scheduler job entrypoint tests, parser-strictness variants.

## 11. Files Changed (INT-02)
- `backend/app/modules/locations/timezone_resolver.py` — consolidated (main + ported `resolve_timezone_certain`).
- `backend/app/modules/locations/tests/test_timezone_resolver_certain.py` — new.
- `mobile/lib/core/utils/timezone_utils.dart` — feature superset adopted.
- Backend `timezone_utils.py` and backfill script — preserved unchanged (main backup copy).

## 12. Restrictions Honored
- No originals/backups modified; no premium crop/weather UI; no unrelated screens; no scheduler/FCM business-logic changes; no migrations applied; no DB modified; no production access; no APK build/install; backend not restarted; no commit/push/PR; nothing deleted.

## 13. Deliverables & Next Step
- `docs/reports/integration/INT_02_MIGRATION_AND_TIMEZONE_REPORT.md` (this file).
- `docs/architecture/INT_02_TIMEZONE_CONTRACT.md` (13-section contract).
- **STOP — awaiting explicit approval before INT-06 (disposable PostgreSQL migration plan, no migrations applied).**
