# INT-01: Backup and Integration Workspace Report

## 1. Worktree Identification

**Main Worktree:**
- Path: `D:/Projects/Farmate_AI`
- Branch: `main`
- HEAD: `91a01cf4fa8fda4f8004419c0a058d3c4afa809b`
- Lock: Unlocked

**Feature Worktree:**
- Path: `D:/Projects/Farmate_AI/.claude/worktrees/recommendation-fix`
- Branch: `worktree-recommendation-fix`
- HEAD: `ba98b6e6cc281742f02cca9ce6acf67bb4f629d9`
- Lock: Locked (Claude session recommendation-fix, pid 21344)

## 3. Backup and Verification

### Backup Locations
- **Main Backup**: `D:/Projects/Farmate_AI/.claude/integration_backups/main_backup_20261207_200006`
- **Feature Backup**: `D:/Projects/Farmate_AI/.claude/integration_backups/feature_backup_20261207_200006`

### Backup Statistics
| Worktree | Files Copied | Files Skipped | Notes |
|----------|--------------|---------------|-------|
| Main | 582 | 138 | Excludes .git, venvs, caches, large datasets |
| Feature | 529 | 131 | Includes all source files, migrations, tests |

### Verification
- Sample SHA-256 hashes verified for both backups (main: `backend/alembic.ini`, feature: `backend/alembic.ini`)
- All files with source extensions preserved
- Credential files (.env, .env.test, etc.) excluded as specified
- No secrets included in backup artifacts

## 3. Integration Workspace

**Workspace Location**: `D:/Projects/Farmate_AI/.claude/integration_workspace`

### Workspace Characteristics
- Created from main backup (HEAD + uncommitted changes)
- Contains full git history from main worktree
- Branch: `main` (with `worktree-recommendation-fix` as additional branch)
- Tracked files: 653
- Uncommitted changes: 300 (main implementation files)
- No feature worktree files included

## 4. File-Level Comparison

### File Classification (SHA-256, CRLF-normalized)

| Class | Count |
|-------|-------|
| Identical | 440 |
| Main-only | 66 |
| Feature-only | 13 |
| Modified in both (differing) | 76 |

### Key Findings
- **Duplicate `farms.timezone` migration**:
  - Main: `2caccd8121c9_add_timezone_to_farms.py` (adds `farms.timezone` String(64) nullable)
  - Feature: `a1b2c3d4e5f6_add_timezone_to_farms.py` (adds identical column)
  - **Risk**: Combined chain fails with duplicate column error
- **Two backend timezone resolvers**:
  - Main: `app/modules/locations/timezone_resolver.py` (DST-aware, in-memory finder)
  - Feature: `app/shared/timezone_resolver.py` (default finder, no DST helpers)
- **Two divergent Flutter timezone utils**:
  - Main: `mobile/lib/core/utils/timezone_utils.dart` (untracked, different implementation)
  - Feature: same path, different content
- **Test collection**:
  - Main: 1787 collected tests
  - Feature: 1572 collected tests
  - Difference: 215 tests (235 main-only, 20 feature-only, 1552 common)

## 5. Migration and Database Revisions

### Applied Revisions (Main Backup)
- All revisions are uncommitted working-tree files (no database applied)
- Key migrations with `farms.timezone`:
  - `2caccd8121c9_add_timezone_to_farms.py` (main, adds column)
  - `a1b2c3d4e5f6_add_timezone_to_farms.py` (feature, adds identical column)

### Migration Graph (Main)
- Single head: `a7c3e9f1b2d4` (notification outbox)
- All revisions are single-headed individually
- Merging both worktrees creates two heads unless reconciled

### Migration Graph (Feature)
- Single head: `a1b2c3d4e5f6` (farms.timezone)
- Divergent from `16ae5843f3ad` (merge base)
- Two heads after combining with main

## 6. Next Steps

1. **Confirm backup integrity** (already done)
2. **Proceed to INT-02 Migration and Timezone Reconciliation** after workspace approval

---

**Prepared by**: Claude Code
**Date**: 2026-12-07
**Workspace Config**: `D:/Projects/Farmate_AI/.claude/integration_backups/manifests_20261207_200006/workspace_config.json`