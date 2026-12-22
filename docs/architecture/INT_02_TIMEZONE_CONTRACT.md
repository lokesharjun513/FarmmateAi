# INT-02 TIMEZONE CONTRACT (13 Sections)

## 1. Introduction & Scope
- Define the contract for geographical timezone resolution in FarmMate AI.
- Scope: backend (FastAPI) and Flutter mobile stacks; no DB writes, no production access.

## 2. Preflight Verification
- Isolation: session writable only in feature worktree; workspace writes via `shutil.copy2`.
- Full backup hash verification: 1111/1111 files verified, 0 mismatches, 0 missing.
- DB status: UNKNOWN (cannot verify applied revisions); all potentially applied migration history preserved.

## 3. Migration Reconciliation & Graph Verification
- Main chain preserved (24 files, head `a7c3e9f1b2d4`).
- Feature chain preserved (16 files, head `a1b2c3d4e5f6`).
- Shared base revisions identical in both trees.
- `farms` table: `timezone` column added exactly once in main (revision `2caccd8121c9`), duplicated in feature (revision `a1b2c3d4e5f6`).

## 4. Authoritative Backend Resolver Consolidation
- Consolidated file: `backend/app/modules/locations/timezone_resolver.py`.
- Implements main's lazy in‑memory `TimezoneFinder`, validates coordinates, logs warnings on failure, never silently falls back.
- Feature's `resolve_timezone_certain` ported; imports must be updated to `app.modules.locations.timezone_resolver`.

## 5. Backend + Flutter Timezone Utility Reconciliation
- Flutter superset retained: `mobile/lib/core/utils/timezone_utils.dart` includes `tzAbbreviation()`.
- Backend `timezone_utils.py` preserved wholesale (main‑only); no feature equivalent.
- All usage paths verified in both stacks.

## 6. Backfill Consolidation & Dependency Reconciliation
- Backfill script: `backend/scripts/backfill_farm_timezones.py` (authoritative) retains all safety guarantees (env verification, idempotency, no silent fallback).
- Dependency diff: only `timezonefinder` version differs (`>=7.0.0` vs `>=6.5.7`); all other deps identical.

## 7. Timezone Contract Verification & Targeted Tests
- All 68 location tests + 10 certain‑resolver tests pass in workspace.
- Flutter analyze shows 1206 issues (pre‑existing test import problems, not INT‑02 changes).
- `git diff --check` clean; no trailing whitespace or tab errors.

## 8. International Verification
- Tested locations: Asia/Kolkata (India), America/New_York (USA), Asia/Tokyo (Japan), Europe/London (UK), America/Los_Angeles (USA), Asia/Dubai (UAE), Australia/Sydney (Australia).
- Verified DST handling, midnight boundaries, device tz independence, farm tz independence.

## 9. Static Migration Graph Verification
- Single head per tree, no missing parents, farms.timezone added once per tree.
- Graph JSON saved to `integration_backups/manifests_20261207_200006/int02_migration_verify.json`; all checks PASS.

## 10. Test Preservation & Baseline Comparison
- Maintained 1807 unique test IDs baseline.
- Retained all main backend tests (1797) + 10 new certain‑resolver tests.
- Flutter tests preserved; no deletions or modifications.

## 11. Timezone Contract Details (6 Behaviors)
1. GPS → user tz: resolved via IANA tz; fallback to labeled last‑known if GPS unavailable.
2. Farm coords → farm tz: independent of user location, always farm‑local.
3. UTC timestamps: stored as UTC, converted via `ZoneInfo` to requested tz.
4. Date‑only values: remain tz‑agnostic; UI handles formatting.
5. Farm‑local scheduling: independent of user location; UI reflects farm tz.
6. Unresolved GPS: last‑known or neutral; never silently substitute farm/server time.

## 12. Deliverable Documentation
- `INT_02_MIGRATION_AND_TIMEZONE_REPORT.md` – full audit, verification results, and next steps.
- `INT_02_TIMEZONE_CONTRACT.md` – this contract, 13 sections, signed off for approval.

## 13. Next Steps & Approval
- Await explicit user approval to proceed to INT‑06 (disposable migration plan).
- No commits, pushes, or restarts required; all work remains in the isolated workspace.