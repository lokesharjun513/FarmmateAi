# Integration Test Baseline

**Date**: 2026-12-07
**Workspace**: `D:\Projects\Farmate_AI\.claude\integration_workspace`
**Source Worktrees**: Main (`D:\Projects\Farmate_AI`) vs Feature (`D:\Projects\Farmate_AI\.claude\worktrees\recommendation-fix`)

---

## 1. Test Collection Inventory

| Inventory | Count | Notes |
|---|---|---|
| Main backend collected | **1787** | Includes LGD, persistent scheduler, timezone utils, agricultural date tests |
| Feature backend collected | **1572** | Lacks LGD, scheduler store, and core timezone utility tests |
| Common test IDs | **1552** | Present in both trees |
| Main-only test IDs | **235** | LGD (93), persistent scheduler (43), timezone utils (46), farm-local date (8), crop evolution (~20) |
| Feature-only test IDs | **20** | Dashboard timezone tests (4), farm re-resolve test (1), scheduler job entrypoint tests (2), parser/schema strictness variants (~13) |
| **Combined unique inventory** | **1807** | Total unique test cases across both branches |

---

## 2. Test Coverage Mapping & Reconciliation Plan

| Category | Main Count | Feature Count | Resolution Strategy for INT-02 / INT-06 |
|---|---|---|---|
| **Timezone Utils** | 46 tests (`test_timezone_utils.py`) | 0 | **Retain Main's** comprehensive DST-aware, fold-policy, and bounds-checked unit tests. |
| **Locations / LGD** | 93 tests (`test_locations_*.py`, seed tests) | 0 | **Retain Main's** LGD PIN lookup and RLS tests. |
| **Persistent Scheduler** | 43 tests (`test_persistent_scheduler.py`) | 0 | **Retain Main's** DB-backed scheduler leasing, fencing, idempotency, and missed-run recovery tests. |
| **Dashboard Timezone** | 0 | 4 tests (`test_dashboard_timezone.py`) | **Retain Feature's** greeting & timezone fallback tests. |
| **Farm Re-resolve** | 0 | 1 test (`test_update_farm_re_resolves_timezone_when_coordinates_change`) | **Retain Feature's** update coordination test. |
| **Crop Recommendation Contract** | Stricter (feature) vs Evolved (main) | Feature requires 3 recs + sowing date; Main accepts 1-2 + optional sowing date | **Retain Main's** evolved parser/schema tests; ensure feature UI renders successfully with Main contract. |

---

## 3. Environmental and Execution Notes

- **AI-Live Test**: `test_ai_provider_call` is environmental (requires live AI endpoint credentials) and fails identically in both worktrees if unmocked. It is excluded from regression gating.
- **FCM Tests**: Zero failures in both trees.
- **Flutter Test Suite**: All 404+ existing Flutter tests preserved; integration workspace will run full suite during INT-06 verification.
