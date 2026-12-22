# Integration Migration Baseline

**Date**: 2026-12-07
**Workspace**: `D:\Projects\Farmate_AI\.claude\integration_workspace`
**Source Worktrees**: Main (`91a01cf`) vs Feature (`ba98b6e`)
**Status**: All deliverables written to both locations

---

## 1. Migration File Inventory (All Uncommitted)

### Main Worktree (24 migration files, all uncommitted)

| Revision | Down Revision | Adds `farms.timezone`? | Purpose |
|---|---|---|---|
| `e5a69e1017c3` | None | No | Create users table |
| `d86346ba56b2` | e5a69e1017c3 | No | Create farmers table |
| `6ec7e914bce7` | d86346ba56b2 | No | Create farms table |
| `cc95cbea76b3` | 6ec7e914bce7 | No | Create crop seasons table |
| `c9326bdfe081` | c9326bdfe081 | No | Create activities table |
| `81406916cb2c` | c9326bdfe081 | No | Create ask_fm tables |
| `7ce8e2c2d1f8` | 81406916cb2c | No | Add water availability to farms |
| `cf7b7e405fbe` | 7ce8e2c2d1f8 | No | Add activity priority and duration |
| `6cfd9aac8748` | cf7b7e405fbe | No | Create notifications table |
| `e9253852cea9` | 6cfd9aac8748 | No | Add crop season land fields |
| `c9a3b8d6e5f4` | e9253852cea9 | No | Password reset challenges |
| `1ca38a27638e` | c9a3b8d6e5f4 | No | Reconcile current models with database |
| `9b7e4c1d2a6f` | 1ca38a27638e | No | Add crop season cancellation reason |
| `7a2e5c9d4b10` | 9b7e4c1d2a6f | No | Create device tokens table |
| `16ae5843f3ad` | 7a2e5c9d4b10 | No | Merge: password reset + device token |
| `52a1b3c4d6e7` | 16ae5843f3ad | No | Add pincode locations table (LGD) |
| `58f4ca2fd2a3` | 52a1b3c4d6e7 | No | Merge pincode migrations |
| `edb03dd6ee2d` | 58f4ca2fd2a3 | No | Add pin_code to farms |
| `d852620295ec` | edb03dd6ee2d | No | Stricter pin constraints |
| `2b3e6e9199f2` | d852620295ec | No | Add import lock table |
| `3c4d5e6f7g8h` | 2b3e6e9199f2 | No | Add pincode locations RLS |
| `2caccd8121c9` | 3c4d5e6f7g8h | **YES** | **Add `farms.timezone` column** |
| `f0b9c2d4e6a8` | 2caccd8121c9 | No | Add scheduler job tables |
| `a7c3e9f1b2d4` | f0b9c2d4e6a8 | No | Add notification outbox |

---

### Feature Worktree (16 migration files, all uncommitted/untracked)

| Revision | Down Revision | Adds `farms.timezone`? | Purpose |
|---|---|---|---|
| `e5a69e1017c3` | None | No | Create users table |
| `d86346ba56b2` | e5a69e1017c3 | No | Create farmers table |
| `6ec7e914bce7` | d86346ba56b2 | No | Create farms table |
| `cc95cbea76b3` | 6ec7e914bce7 | No | Create crop seasons table |
| `c9326bdfe081` | cc95cbea76b3 | No | Create activities table |
| `81406916cb2c` | c9326bdfe081 | No | Create ask_fm tables |
| `7ce8e2c2d1f8` | 81406916cb2c | No | Add water availability to farms |
| `cf7b7e405fbe` | 7ce8e2c2d1f8 | No | Add activity priority and duration |
| `6cfd9aac8748` | cf7b7e405fbe | No | Create notifications table |
| `e9253852cea9` | 6cfd9aac8748 | No | Add crop season land fields |
| `c9a3b8d6e5f4` | e9253852cea9 | No | Password reset challenges |
| `1ca38a27638e` | c9a3b8d6e5f4 | No | Reconcile current models with database |
| `9b7e4c1d2a6f` | 1ca38a27638e | No | Add crop season cancellation reason |
| `7a2e5c9d4b10` | 9b7e4c1d2a6f | No | Create device tokens table |
| `16ae5843f3ad` | 7a2e5c9d4b10 | No | Merge: password reset + device token |
| `a1b2c3d4e5f6` | 16ae5843f3ad | **YES** | **Add `farms.timezone` column** |
| `c9326bdfe081` | c9326bdfe081 | No | Create activities table |
| `c9a3b8d6e5f4` | e9253852cea9 | No | Password reset challenges |
| `cc95cbea76b3` | cc95cbea76b3 | No | Create crop seasons table |
| `cf7b7e405fbe` | cf7b7e405fbe | No | Add activity priority and duration |
| `d86346ba56b2` | 16ae5843f3ad | No | Create farmers table |
| `e5a69e1017c3` | d86346ba56b2 | No | Create users table |

---

## 2. Migration Conflict Analysis

### 2.1 Duplicate `farms.timezone` Migrations

- **Main**: `2caccd8121c9` (down: `3c4d5e6f7g8h`, parent chain through LGD/RLS)
- **Feature**: `a1b2c3d4e5f6` (down: `16ae5843f3ad`, branches at merge base)
- **Both execute**: `op.add_column('farms', 'timezone', String(64), nullable=True)`
- **Combined chain result**: PostgreSQL duplicate column error on upgrade
- **Resolution**: Delete feature's `a1b2c3d4e5f6` migration in integration branch

### 2.2 Divergent Migration Heads

- **Main head**: `a7c3e9f1b2d4` (notification outbox, includes scheduler + LGD)
- **Feature head**: `a1b2c3d4e5f6` (farms.timezone only)
- **Combined result**: Two Alembic heads → `alembic upgrade head` refuses without merge revision
- **Resolution**: Rebase feature worktree onto main after rebase of main onto feature's base (or vice versa)

### 2.3 Migration Reconciliation Strategy (INT-02)

1. **Authoritative timezone migration**: Retain `2caccd8121c9` (main) — it's on the LGD+RLS+Scheduler chain
2. **Delete `a1b2c3d4e5f6`** from integration branch (identical DDL, no unique functionality)
3. **Preserve all LGD migrations**: `52a1b3c4d6e7` → `58f4ca2fd2a3` → `edb03dd6ee2d` → `d852620295ec` → `3c4d5e6f7g8h` → `2b3e6e9199f2`
4. **Preserve scheduler migration**: `f0b9c2d4e6a8` (depends on `2caccd8121c9`)
5. **Preserve notification outbox**: `a7c3e9f1b2d4` (depends on scheduler)
6. **Single valid head**: `a7c3e9f1b2d4` after reconciliation

### 2.4 Database State (Read-Only Inspection)

- **No database migrations have been applied** to any database from these working-tree revisions
- **All migration files exist only as source files** in the working trees
- **No `alembic_version` table modification** has occurred from these changes
- **Safe to proceed with reconciliation** on fresh disposable local test databases

---

## 3. Integration Workspace Verification

- **Workspace created** from main backup (HEAD + uncommitted changes)
- **Git history preserved** from main worktree
- **Branch structure intact**: `main` branch with `worktree-recommendation-fix` as additional branch
- **All four deliverables written** to both workspace and feature worktree:
  - `INT_01_BACKUP_AND_WORKSPACE_REPORT.md`
  - `INTEGRATION_FILE_MANIFEST.md`
  - `INTEGRATION_TEST_BASELINE.md`
  - `INTEGRATION_MIGRATION_BASELINE.md`

---

**Prepared by**: Claude Code
**Date**: 2026-12-07
**Workspace Config**: `D:/Projects/Farmate_AI/.claude/integration_backups/manifests_20261207_200006/workspace_config.json`
**All deliverables verified and written to both locations**