# Phase 6 — repository organization

The working tree started at `91a01cf` on `main`, with 238 unstaged modifications, the existing deletion of `backend/check_settings.py`, and 1,829 untracked entries. Nested Git worktrees count differently from files. No staging, commits or pushes. The earlier deletion remains in place.

## Recovery and scope

Private recovery root: `D:\Projects\FarmMate-P6-Recovery` (restricted Windows ACL). `original/` mirrors baseline paths for affected files, including untracked work and cache copies. `before.status`, `before.json` and `before.tree` record the baseline. Compare a file with its original before copying it back; for a move restore the old path first, verify its hash, then review the new path separately. Do not restore the directory wholesale over newer work or publish the recovery folder.

The inventory covers file entries under the working tree, excluding Git internals. Links are counted without following directory targets. Logical bytes are not allocated disk blocks. Nested checkouts, integration backups, local data and generated products are separate from project-owned files. Local includes dotenv, dumps, logs, LGD datasets/checkpoints and machine configuration. Generated includes environments, caches, wrappers, build and IDE output. Source-controlled generated registration code may be counted as owned. Counts include this report and the project manifest.

## Organization

- Historical reports and benchmarks are grouped by phase, with legacy, admin, design and integration evidence retained. The [index](../README.md) separates active guidance from snapshots. The longer pincode runbook contains the shorter copy plus local-mode instructions; regional verification was identical. Previous backend overview is in recovery. The new setup guides supersede legacy installation, configuration, testing and deployment notes. Historical evidence is not a new pass.
- Updated Markdown links, repository-relative paths, launcher working directories, timezone contract reference and test wrapper. Prior command transcripts and file manifests can still name retired paths. [Script catalog](../../scripts/README.md) groups stable backend modules by purpose. Schema checks share a single diagnostic; manual SMTP and OTP require explicit recipients. P5 migration tooling writes temporary progress outside historical reports.
- Preserved endpoint contracts, model-registration imports, admin assets, native identity, signing, state and migration history. Renamed seven private Dart implementations and their references to lower camel case. Excluded generated build harnesses from analysis; kept rollback APKs and historical artifacts.
- Removed direct APScheduler (replaced by persistent dispatch), Loguru (standard logging) and Redis (no client or dynamic loading found); `tzlocal` and `win32-setctime` left the lock transitively. Pytest now appears only in dev. Declared the LGD downloader's `requests` in dev at the already locked version. No Flutter dependency changes. No remaining package version upgrades intended.
- Added local backup, nested checkout, credential and signing ignore rules. Corrected the Render Blueprint service sequence, repository-relative root and missing provider inputs. No GitHub workflow directory was present.

## Limits and handoff

The audit used programmatic whole-file text, AST, reference and duplicate scans plus targeted manual inspection. It was not a line-by-line human review, binary content audit or proof of runtime reachability. Reference hits include docs and tests; no hit does not establish disuse. Generated dependencies, private local data and alternate snapshots were inventoried separately. Treat screenshots and logs as potentially private. Credential-pattern and local-value comparisons found no confirmed live server secret in the tracked working files. Firebase client configuration is tracked; verify API restrictions and project ownership. History and remote exposure were not certified. No credentials rotated.

Keep uncertain registrations, old screens, dynamic thumbnails, native plugins and authentication dependencies pending regression evidence. The LGD disk-space fallback still refers to a specific local PostgreSQL directory; verify the actual data volume before a local import. The old malformed crop fragment has unique test logic stored privately. The local environment selection and database migration provenance need owner review. Debug Android release signing is a release blocker.

[Phase 7 acceptance and P5 carry-forward](../roadmap/PHASE_7.md) covers remaining connectivity/device tests, live provider permissions, migration and backup evidence, hardening, builds and production gates. No persistent database changes, migrations, deployment, push notifications, paid calls or device installation were authorized here.

## Structural verification

| Check | Result |
|---|---|
| Backend | Isolated copy without project dotenv files, fake AI settings, disabled scheduler and service connections blocked. Mapper configuration and FastAPI lifespan, `/health` and OpenAPI passed (104 paths, 29 metadata tables). Initial harness lacked three required AI settings, then blocked Windows asyncio's internal socket pair; corrected the harness before rerunning. |
| Database | Alembic graph has one head `a1b2c3d4e5f6`. Revision files byte-compared with baseline. No database readiness or actual schema check. |
| Python tests | 2,454 collected. Migration safety, parser and mock AI smoke suites: 61 passed. Model imports and both parser demonstrations ran successfully. `uv lock --check --offline` passed, with no surviving version changes. Existing venv used; fresh sync is a Phase 7 gate. Ruff identified 96 F401 findings in the initial app/scripts/tests scan; review side effects before any bulk removal. |
| Flutter | `flutter analyze --no-pub` clean. 72 passing cases across API configuration, localization, weather resolver, farm/crop deduplication, farmer repository, auth restoration, clock and geocoding. Five relative imports corrected to resolve on disk; 1,330 internal import/export/part paths checked. 22 library files without inbound directives (including `main.dart`) listed privately in `dart-review.txt`; retained. |
| Assets and platforms | 51 bundled asset files; 18 dynamic Meteocons animation names have JSON and fallback SVG. Parsed asset JSON, SVG, Android source XML and iOS Info.plist. Crop thumbnails use fallbacks. No native release build or install. |
| Tooling | Four PowerShell scripts parsed. Batch paths and PostgreSQL fixture guards reviewed statically. Render YAML parsed locally and environment key names checked against settings; provider validation pending. Relative Markdown targets checked, not external URLs or anchors. Git diff whitespace check passed. |

## Inventory and recovery records

[Project file ledger](P6_FILES.csv) lists before and after paths, Git index membership, classification, action and review notes. Git compares the unchanged index to the working tree, so a tracked move initially appears as a deletion plus an untracked destination. A new `mobile/test/auth_restore_resilience_test.dart` appeared during the session outside the cleanup edits; retained and tested.

The private `complete.csv` in the recovery root extends the ledger to local data, generated files, nested checkouts and backups. `before.tree` and `after.tree` contain the complete directory and file lists. `mapping.json` records each relocation and removal with rationale. Private paths and sensitive hashes are excluded from the published ledger. Unknown means unresolved, not unused. Reference indicators are lexical filename/module matches (including documentation); runtime and development classifications are inferred roles, not coverage measurements.

## Measured tree

| Class | Before files | Before bytes | After files | After bytes |
|---|---:|---:|---:|---:|
| owned | 1,336 | 56,784,210 | 1,323 | 56,874,024 |
| generated | 33,726 | 6,009,813,048 | 33,152 | 6,010,749,811 |
| local | 14 | 285,271,771 | 14 | 285,271,771 |
| workspace | 19,747 | 1,844,092,784 | 19,747 | 1,844,092,784 |
| backup | 1,149 | 14,389,431 | 1,149 | 14,389,431 |
| all | 55,972 | 8,210,351,244 | 55,385 | 8,211,377,821 |

199 moves (including renames), 599 removals from the active tree, including 570 bytecode/cache entries. The malformed empty screen-review directory under mobile was mirrored outside the tree and removed. Flutter verification grew the test build cache by 14,080,432 bytes and changed two generated hook locks. The private ledger omits self-referential byte fields for this report and the project CSV.

### Original root (recursive file counts)

```
.claude/ (20896)
.env.test (1)
.flutter-plugins-dependencies (1)
.gitignore (1)
.pytest_cache/ (4)
.ruff_cache/ (5)
.venv/ (8807)
P0.2_Authentication_Test_Integrity_Report.txt (1)
P0.3_Authentication_Security_Certification_Report.txt (1)
apply_fix.py (1)
backend/ (10055)
debug_forgot.py (1)
debug_revoke.py (1)
debug_tables.py (1)
docs/ (289)
fix_test.py (1)
fix_test2.py (1)
mobile/ (15895)
rebuild_test.py (1)
run_tests.bat (1)
scripts/ (4)
start_pg_cluster.py (1)
start_pg_direct.py (1)
test_backup.py (1)
verify_psycopg2_password.py (1)
```

### Final root (recursive file counts)

```
.claude/ (20896)
.env.test (1)
.gitignore (1)
.venv/ (8807)
CHANGELOG.md (1)
CONTRIBUTING.md (1)
README.md (1)
SECURITY.md (1)
backend/ (9491)
docs/ (300)
mobile/ (15880)
scripts/ (5)
```

### Consolidations and other non-cache removals

| Original | Reason for private archival |
|---|---|
| `.flutter-plugins-dependencies` | Flutter-generated plugin index outside mobile project |
| `apply_fix.py` | Previous OTP test or one-off rewrite; active suite now uses test_resend_email_otp_replaces_challenge_and_old_otp_fails |
| `backend/DProjectsFarmate_AIbackendappmodulescrop_seasonteststest_crop_season_service.py` | Uncollected crop test fragment; unique pending reconciliation, stored intact |
| `backend/docs/LGD_REGION_VERIFICATION.md` | Identical content covered by docs/database/LGD_REGION_VERIFICATION.md |
| `backend/docs/PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md` | Identical content covered by docs/deployment/PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md |
| `backend/scripts/test_smtp_delivery.py` | Fixed recipient SMTP probe replaced by manual_smtp_test --to |
| `backend/test_ai_connectivity_script.py` | Live AI probe superseded by scripts/ai_smoke_test.py with safe error handling |
| `backend/test_check_tables_script.py` | Subset of table and enum queries in inspect_schema |
| `backend/test_enum_check_script.py` | Subset of table and enum queries in inspect_schema |
| `debug_forgot.py` | Local credential/cluster or direct DB diagnostic; quarantined intact outside discovery, use guarded PG fixtures |
| `debug_revoke.py` | Local credential/cluster or direct DB diagnostic; quarantined intact outside discovery, use guarded PG fixtures |
| `debug_tables.py` | Local credential/cluster or direct DB diagnostic; quarantined intact outside discovery, use guarded PG fixtures |
| `fix_test.py` | Previous OTP test or one-off rewrite; active suite now uses test_resend_email_otp_replaces_challenge_and_old_otp_fails |
| `fix_test2.py` | Previous OTP test or one-off rewrite; active suite now uses test_resend_email_otp_replaces_challenge_and_old_otp_fails |
| `mobile/_recover_home_tab.py` | One-off source reconstruction; current Dart sources present, original recovery material preserved |
| `mobile/_recovery_chunks.txt` | One-off source reconstruction; current Dart sources present, original recovery material preserved |
| `mobile/fix_test.py` | One-off source reconstruction; current Dart sources present, original recovery material preserved |
| `mobile/flutter_01.png` | Zero-byte screenshot; not a valid PNG or bundled asset |
| `mobile/flutter_02.png` | Zero-byte screenshot; not a valid PNG or bundled asset |
| `mobile/flutter_03.png` | Zero-byte screenshot; not a valid PNG or bundled asset |
| `mobile/test_conn_out.txt` | Local test output retained privately, not a fixture |
| `mobile/test_full_output.txt` | Local test output retained privately, not a fixture |
| `mobile/tmp_full_suite.txt` | Local test output retained privately, not a fixture |
| `rebuild_test.py` | Previous OTP test or one-off rewrite; active suite now uses test_resend_email_otp_replaces_challenge_and_old_otp_fails |
| `scripts/test_smtp_delivery.py` | Byte-identical backend copy, duplicate fixed recipient |
| `start_pg_cluster.py` | Local credential/cluster or direct DB diagnostic; quarantined intact outside discovery, use guarded PG fixtures |
| `start_pg_direct.py` | Local credential/cluster or direct DB diagnostic; quarantined intact outside discovery, use guarded PG fixtures |
| `test_backup.py` | Previous OTP test or one-off rewrite; active suite now uses test_resend_email_otp_replaces_challenge_and_old_otp_fails |
| `verify_psycopg2_password.py` | Local credential/cluster or direct DB diagnostic; quarantined intact outside discovery, use guarded PG fixtures |

### Moved or renamed

| Previous | Current |
|---|---|
| `P0.2_Authentication_Test_Integrity_Report.txt` | `docs/reports/p0/P0.2_Authentication_Test_Integrity_Report.txt` |
| `P0.3_Authentication_Security_Certification_Report.txt` | `docs/reports/p0/P0.3_Authentication_Security_Certification_Report.txt` |
| `backend/README_DEPLOYMENT.md` | `docs/reports/legacy/BACKEND_DEPLOYMENT.md` |
| `backend/docs/PINCODE_ADDRESS_RESOLUTION_REPORT.md` | `docs/reports/legacy/PINCODE_ADDRESS_RESOLUTION_REPORT.md` |
| `backend/test_check_migration_script.py` | `backend/scripts/debug/inspect_schema.py` |
| `backend/test_daily_advisor_parser.py` | `backend/scripts/debug/daily_advice.py` |
| `backend/test_imports.py` | `backend/scripts/debug/model_imports.py` |
| `backend/test_parser.py` | `backend/scripts/debug/crop_plan.py` |
| `docs/AI_AGENT_CONTEXT.md` | `docs/development/AI_AGENT_CONTEXT.md` |
| `docs/AI_CROP_PLANNING_ASSISTANT_IMPLEMENTATION_REPORT.md` | `docs/reports/legacy/AI_CROP_PLANNING_ASSISTANT_IMPLEMENTATION_REPORT.md` |
| `docs/AI_ML_FEATURES.md` | `docs/features/AI_ML_FEATURES.md` |
| `docs/API_DOCUMENTATION.md` | `docs/api/API_DOCUMENTATION.md` |
| `docs/ARCHITECTURE.md` | `docs/architecture/ARCHITECTURE.md` |
| `docs/AUTHENTICATION.md` | `docs/security/AUTHENTICATION.md` |
| `docs/BACKEND.md` | `docs/architecture/BACKEND.md` |
| `docs/BUSINESS_LOGIC.md` | `docs/features/BUSINESS_LOGIC.md` |
| `docs/CHANGELOG.md` | `docs/reports/legacy/CHANGELOG.md` |
| `docs/CLOUDINARY_INTEGRATION.md` | `docs/features/CLOUDINARY_INTEGRATION.md` |
| `docs/COMPLETE_FEATURES.md` | `docs/features/COMPLETE_FEATURES.md` |
| `docs/DATABASE.md` | `docs/database/DATABASE.md` |
| `docs/DEPLOYMENT.md` | `docs/reports/legacy/DEPLOYMENT.md` |
| `docs/DEVELOPMENT_GUIDE.md` | `docs/development/DEVELOPMENT_GUIDE.md` |
| `docs/DOCUMENTATION_AUDIT.md` | `docs/reports/legacy/DOCUMENTATION_AUDIT.md` |
| `docs/ENVIRONMENT_CONFIGURATION.md` | `docs/reports/legacy/ENVIRONMENT_CONFIGURATION.md` |
| `docs/ERROR_HANDLING.md` | `docs/architecture/ERROR_HANDLING.md` |
| `docs/EXTERNAL_INTEGRATIONS.md` | `docs/architecture/EXTERNAL_INTEGRATIONS.md` |
| `docs/FARM_LOCATION_TIMEZONE_AND_SCHEDULER_AUDIT.md` | `docs/reports/legacy/FARM_LOCATION_TIMEZONE_AND_SCHEDULER_AUDIT.md` |
| `docs/FEATURE_MATRIX.md` | `docs/features/FEATURE_MATRIX.md` |
| `docs/FINAL_IMPLEMENTATION_CHANGE_REPORT.md` | `docs/reports/legacy/FINAL_IMPLEMENTATION_CHANGE_REPORT.md` |
| `docs/FINAL_RELEASE_READINESS_REPORT.md` | `docs/reports/legacy/FINAL_RELEASE_READINESS_REPORT.md` |
| `docs/FINAL_VERIFICATION.md` | `docs/reports/legacy/FINAL_VERIFICATION.md` |
| `docs/FRONTEND.md` | `docs/architecture/FRONTEND.md` |
| `docs/IMPLEMENTATION_REPORT.md` | `docs/reports/legacy/IMPLEMENTATION_REPORT.md` |
| `docs/IMPLEMENTATION_SUMMARY.md` | `docs/reports/legacy/IMPLEMENTATION_SUMMARY.md` |
| `docs/INSTALLATION_SETUP.md` | `docs/reports/legacy/INSTALLATION_SETUP.md` |
| `docs/KNOWN_ISSUES.md` | `docs/roadmap/KNOWN_ISSUES.md` |
| `docs/LGD_REGION_VERIFICATION.md` | `docs/database/LGD_REGION_VERIFICATION.md` |
| `docs/P1.14_AI_RECOVERY_DROPDOWN_POLISH_REPORT.md` | `docs/reports/p1/P1.14_AI_RECOVERY_DROPDOWN_POLISH_REPORT.md` |
| `docs/P1.15_AI_CONFIGURATION_REPORT.md` | `docs/reports/p1/P1.15_AI_CONFIGURATION_REPORT.md` |
| `docs/P1.1_FARMER_ONBOARDING_LIFECYCLE_REPORT.md` | `docs/reports/p1/P1.1_FARMER_ONBOARDING_LIFECYCLE_REPORT.md` |
| `docs/P1_COMPLETE_FARM_MANAGEMENT_REPORT.md` | `docs/reports/p1/P1_COMPLETE_FARM_MANAGEMENT_REPORT.md` |
| `docs/P2_COMPLETE_DASHBOARD_WEATHER_REPORT.md` | `docs/reports/p2/P2_COMPLETE_DASHBOARD_WEATHER_REPORT.md` |
| `docs/P3.16_CROP_LIFECYCLE_HARDENING_REPORT.md` | `docs/reports/p3/P3.16_CROP_LIFECYCLE_HARDENING_REPORT.md` |
| `docs/P3.17_DYNAMIC_CROP_SCHEDULING_REPORT.md` | `docs/reports/p3/P3.17_DYNAMIC_CROP_SCHEDULING_REPORT.md` |
| `docs/P3.18_ACTIVITY_LIFECYCLE_REPORT.md` | `docs/reports/p3/P3.18_ACTIVITY_LIFECYCLE_REPORT.md` |
| `docs/P3_COMPLETE_CROP_RECOMMENDATION_PLANNING_REPORT.md` | `docs/reports/p3/P3_COMPLETE_CROP_RECOMMENDATION_PLANNING_REPORT.md` |
| `docs/P4.10_REAL_DEVICE_ACCEPTANCE_REPORT.md` | `docs/reports/p4/P4.10_REAL_DEVICE_ACCEPTANCE_REPORT.md` |
| `docs/P4.11_DASHBOARD_IMPLEMENTATION_PLAN.md` | `docs/reports/p4/P4.11_DASHBOARD_IMPLEMENTATION_PLAN.md` |
| `docs/P4.11_LIQUID_GLASS_DASHBOARD_REPORT.md` | `docs/reports/p4/P4.11_LIQUID_GLASS_DASHBOARD_REPORT.md` |
| `docs/P4.12_DEVICE_ACCEPTANCE_REPORT.md` | `docs/reports/p4/P4.12_DEVICE_ACCEPTANCE_REPORT.md` |
| `docs/P4.13_PROGRESS.md` | `docs/reports/p4/P4.13_PROGRESS.md` |
| `docs/P4.14_DEVICE_VERIFICATION_REPORT.md` | `docs/reports/p4/P4.14_DEVICE_VERIFICATION_REPORT.md` |
| `docs/P4.1_PREMIUM_TASKS_REPORT.md` | `docs/reports/p4/P4.1_PREMIUM_TASKS_REPORT.md` |
| `docs/P4.2_FARM_CALENDAR_HISTORY_REPORT.md` | `docs/reports/p4/P4.2_FARM_CALENDAR_HISTORY_REPORT.md` |
| `docs/P4.3_OFFLINE_SYNC_REPORT.md` | `docs/reports/p4/P4.3_OFFLINE_SYNC_REPORT.md` |
| `docs/P4.4_NOTIFICATION_SYSTEM_REPORT.md` | `docs/reports/p4/P4.4_NOTIFICATION_SYSTEM_REPORT.md` |
| `docs/P4.5_APPLE_DESIGN_SYSTEM.md` | `docs/reports/p4/P4.5_APPLE_DESIGN_SYSTEM.md` |
| `docs/P4.6_APP_WIDE_REDESIGN_REPORT.md` | `docs/reports/p4/P4.6_APP_WIDE_REDESIGN_REPORT.md` |
| `docs/P4.7_INTEGRATION_ACCEPTANCE_REPORT.md` | `docs/reports/p4/P4.7_INTEGRATION_ACCEPTANCE_REPORT.md` |
| `docs/P4.8_COMPLETE_REQUIREMENTS_HARDENING_REPORT.md` | `docs/reports/p4/P4.8_COMPLETE_REQUIREMENTS_HARDENING_REPORT.md` |
| `docs/P4.9_FINAL_UI_LOCALIZATION_REPORT.md` | `docs/reports/p4/P4.9_FINAL_UI_LOCALIZATION_REPORT.md` |
| `docs/P4.9_SCREEN_AUDIT.md` | `docs/reports/p4/P4.9_SCREEN_AUDIT.md` |
| `docs/P4_COMPLETE_IMPLEMENTATION_REPORT.md` | `docs/reports/p4/P4_COMPLETE_IMPLEMENTATION_REPORT.md` |
| `docs/P4_MASTER_IMPLEMENTATION_PLAN.md` | `docs/reports/p4/P4_MASTER_IMPLEMENTATION_PLAN.md` |
| `docs/P5.1.1_FINAL_SECURITY_CLOSURE_REPORT.md` | `docs/reports/p5/P5.1.1_FINAL_SECURITY_CLOSURE_REPORT.md` |
| `docs/P5.1.2_AUTH_DEPENDENCY_HARDENING_REPORT.md` | `docs/reports/p5/P5.1.2_AUTH_DEPENDENCY_HARDENING_REPORT.md` |
| `docs/P5.1.3_FINAL_SECURITY_REGRESSION_REPORT.md` | `docs/reports/p5/P5.1.3_FINAL_SECURITY_REGRESSION_REPORT.md` |
| `docs/P5.1_PROGRESS.md` | `docs/reports/p5/P5.1_PROGRESS.md` |
| `docs/P5.1_SECURITY_AUDIT_PLAN.md` | `docs/reports/p5/P5.1_SECURITY_AUDIT_PLAN.md` |
| `docs/P5.1_SECURITY_FINDINGS.md` | `docs/reports/p5/P5.1_SECURITY_FINDINGS.md` |
| `docs/P5.1_SECURITY_HARDENING_REPORT.md` | `docs/reports/p5/P5.1_SECURITY_HARDENING_REPORT.md` |
| `docs/P5.1_SECURITY_TEST_MATRIX.md` | `docs/reports/p5/P5.1_SECURITY_TEST_MATRIX.md` |
| `docs/P5.2_BACKEND_PERFORMANCE_REPORT.md` | `docs/reports/p5/P5.2_BACKEND_PERFORMANCE_REPORT.md` |
| `docs/P5.2_BASELINE_BENCHMARKS.md` | `docs/reports/p5/P5.2_BASELINE_BENCHMARKS.md` |
| `docs/P5.2_DATABASE_QUERY_AUDIT.md` | `docs/reports/p5/P5.2_DATABASE_QUERY_AUDIT.md` |
| `docs/P5.2_PERFORMANCE_BENCHMARK_RESULTS.md` | `docs/reports/p5/P5.2_PERFORMANCE_BENCHMARK_RESULTS.md` |
| `docs/P5.2_PERFORMANCE_IMPLEMENTATION_PLAN.md` | `docs/reports/p5/P5.2_PERFORMANCE_IMPLEMENTATION_PLAN.md` |
| `docs/P5.2_PROGRESS.md` | `docs/reports/p5/P5.2_PROGRESS.md` |
| `docs/P5.3.1_DEVICE_PERFORMANCE_ACCEPTANCE_REPORT.md` | `docs/reports/p5/P5.3.1_DEVICE_PERFORMANCE_ACCEPTANCE_REPORT.md` |
| `docs/P5.3.2_FINAL_MOBILE_ACCEPTANCE_REPORT.md` | `docs/reports/p5/P5.3.2_FINAL_MOBILE_ACCEPTANCE_REPORT.md` |
| `docs/P5.3.2_PERFORMANCE_COMPARISON.md` | `docs/reports/p5/P5.3.2_PERFORMANCE_COMPARISON.md` |
| `docs/P5.3.2_PROGRESS.md` | `docs/reports/p5/P5.3.2_PROGRESS.md` |
| `docs/P5.3.3_AUTHENTICATED_ACCEPTANCE_REPORT.md` | `docs/reports/p5/P5.3.3_AUTHENTICATED_ACCEPTANCE_REPORT.md` |
| `docs/P5.3_BASELINE_METRICS.md` | `docs/reports/p5/P5.3_BASELINE_METRICS.md` |
| `docs/P5.3_FLUTTER_PERFORMANCE_AUDIT.md` | `docs/reports/p5/P5.3_FLUTTER_PERFORMANCE_AUDIT.md` |
| `docs/P5.3_FLUTTER_PERFORMANCE_REPORT.md` | `docs/reports/p5/P5.3_FLUTTER_PERFORMANCE_REPORT.md` |
| `docs/P5.3_PERFORMANCE_BENCHMARK_RESULTS.md` | `docs/reports/p5/P5.3_PERFORMANCE_BENCHMARK_RESULTS.md` |
| `docs/P5.3_PERFORMANCE_IMPLEMENTATION_PLAN.md` | `docs/reports/p5/P5.3_PERFORMANCE_IMPLEMENTATION_PLAN.md` |
| `docs/P5.3_PROGRESS.md` | `docs/reports/p5/P5.3_PROGRESS.md` |
| `docs/P5.4.1_SCHEDULER_RELIABILITY_REPORT.md` | `docs/reports/p5/P5.4.1_SCHEDULER_RELIABILITY_REPORT.md` |
| `docs/P5.4.2_NOTIFICATION_OUTBOX_REPORT.md` | `docs/reports/p5/P5.4.2_NOTIFICATION_OUTBOX_REPORT.md` |
| `docs/P5.4.3_ACTIVITY_REMINDER_REPORT.md` | `docs/reports/p5/P5.4.3_ACTIVITY_REMINDER_REPORT.md` |
| `docs/P5.4.4_FIREBASE_NOTIFICATION_REPORT.md` | `docs/reports/p5/P5.4.4_FIREBASE_NOTIFICATION_REPORT.md` |
| `docs/P5.4.5_WEATHER_AI_ALERT_REPORT.md` | `docs/reports/p5/P5.4.5_WEATHER_AI_ALERT_REPORT.md` |
| `docs/P5.4.6_PRIVACY_INTEGRATION_REPORT.md` | `docs/reports/p5/P5.4.6_PRIVACY_INTEGRATION_REPORT.md` |
| `docs/P5.4.7_LIVE_NOTIFICATION_ACCEPTANCE_REPORT.md` | `docs/reports/p5/P5.4.7_LIVE_NOTIFICATION_ACCEPTANCE_REPORT.md` |
| `docs/P5.4.8_NOTIFICATION_NAVIGATION_REPORT.md` | `docs/reports/p5/P5.4.8_NOTIFICATION_NAVIGATION_REPORT.md` |
| `docs/P5.4_COMPLETE_RELIABILITY_REPORT.md` | `docs/reports/p5/P5.4_COMPLETE_RELIABILITY_REPORT.md` |
| `docs/P5.4_IMPLEMENTATION_PLAN.md` | `docs/reports/p5/P5.4_IMPLEMENTATION_PLAN.md` |
| `docs/P5.4_PROGRESS.md` | `docs/reports/p5/P5.4_PROGRESS.md` |
| `docs/P5.5.2_CACHE_PERSISTENCE_REPORT.md` | `docs/reports/p5/P5.5.2_CACHE_PERSISTENCE_REPORT.md` |
| `docs/P5.5.3_SYNCHRONIZATION_REPORT.md` | `docs/reports/p5/P5.5.3_SYNCHRONIZATION_REPORT.md` |
| `docs/P5.5.4_CONFLICT_RESOLUTION_REPORT.md` | `docs/reports/p5/P5.5.4_CONFLICT_RESOLUTION_REPORT.md` |
| `docs/P5.5.5_ONLINE_CONNECTIVITY_REPORT.md` | `docs/reports/p5/P5.5.5_ONLINE_CONNECTIVITY_REPORT.md` |
| `docs/P5.5_IMPLEMENTATION_PLAN.md` | `docs/reports/p5/P5.5_IMPLEMENTATION_PLAN.md` |
| `docs/P5.5_OFFLINE_ARCHITECTURE_AUDIT.md` | `docs/reports/p5/P5.5_OFFLINE_ARCHITECTURE_AUDIT.md` |
| `docs/P5.5_PROGRESS.md` | `docs/reports/p5/P5.5_PROGRESS.md` |
| `docs/P5.6_PRODUCTION_CONFIGURATION_REPORT.md` | `docs/reports/p5/P5.6_PRODUCTION_CONFIGURATION_REPORT.md` |
| `docs/P5.7_MONITORING_BACKUP_RECOVERY_REPORT.md` | `docs/reports/p5/P5.7_MONITORING_BACKUP_RECOVERY_REPORT.md` |
| `docs/P5.8_DEPLOYMENT_PREPARATION_REPORT.md` | `docs/reports/p5/P5.8_DEPLOYMENT_PREPARATION_REPORT.md` |
| `docs/P5.9_FINAL_ACCEPTANCE_PLAN.md` | `docs/reports/p5/P5.9_FINAL_ACCEPTANCE_PLAN.md` |
| `docs/P5_OWNER_APPROVAL_REQUEST.md` | `docs/reports/p5/P5_OWNER_APPROVAL_REQUEST.md` |
| `docs/P5_PRODUCTION_READINESS_TRACKER.md` | `docs/reports/p5/P5_PRODUCTION_READINESS_TRACKER.md` |
| `docs/PERFORMANCE.md` | `docs/operations/PERFORMANCE.md` |
| `docs/PHASE_03_04_BACKEND_AGRICULTURAL_CALENDAR_AND_FLUTTER_TIMEZONE_REPORT.md` | `docs/reports/legacy/PHASE_03_04_BACKEND_AGRICULTURAL_CALENDAR_AND_FLUTTER_TIMEZONE_REPORT.md` |
| `docs/PREMIUM_DASHBOARD_AND_FARM_DELETION_REPORT.md` | `docs/reports/legacy/PREMIUM_DASHBOARD_AND_FARM_DELETION_REPORT.md` |
| `docs/PREMIUM_UI_AND_CROP_RECOMMENDATION_FIX_REPORT.md` | `docs/reports/legacy/PREMIUM_UI_AND_CROP_RECOMMENDATION_FIX_REPORT.md` |
| `docs/PRE_RELEASE_AUDIT_REPORT.md` | `docs/reports/legacy/PRE_RELEASE_AUDIT_REPORT.md` |
| `docs/PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md` | `docs/deployment/PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md` |
| `docs/PROJECT_OVERVIEW.md` | `docs/architecture/PROJECT_OVERVIEW.md` |
| `docs/PROJECT_STRUCTURE.md` | `docs/reports/legacy/PROJECT_STRUCTURE.md` |
| `docs/REDISIGN_SUMMARY.md` | `docs/reports/legacy/REDISIGN_SUMMARY.md` |
| `docs/ROADMAP.md` | `docs/roadmap/ROADMAP.md` |
| `docs/SECURITY.md` | `docs/security/SECURITY.md` |
| `docs/TECH_STACK.md` | `docs/architecture/TECH_STACK.md` |
| `docs/TESTING.md` | `docs/reports/legacy/TESTING.md` |
| `docs/USER_FLOWS.md` | `docs/features/USER_FLOWS.md` |
| `docs/USER_ROLES_PERMISSIONS.md` | `docs/security/USER_ROLES_PERMISSIONS.md` |
| `docs/admin/ADMIN_ARCHITECTURE.md` | `docs/architecture/ADMIN_ARCHITECTURE.md` |
| `docs/admin/ADMIN_LOCAL_ACCEPTANCE.md` | `docs/testing/ADMIN_LOCAL_ACCEPTANCE.md` |
| `docs/admin/ADMIN_RENDER_DEPLOYMENT.md` | `docs/deployment/ADMIN_RENDER_DEPLOYMENT.md` |
| `docs/admin/ADMIN_SECURITY.md` | `docs/security/ADMIN_SECURITY.md` |
| `docs/admin/ADMIN_SETUP_GUIDE.md` | `docs/development/ADMIN_SETUP_GUIDE.md` |
| `docs/admin/ADMIN_TEST_REPORT.md` | `docs/reports/admin/ADMIN_TEST_REPORT.md` |
| `docs/admin/screenshots/desktop_audit.jpeg` | `docs/reports/admin/screenshots/desktop_audit.jpeg` |
| `docs/admin/screenshots/desktop_dashboard.png` | `docs/reports/admin/screenshots/desktop_dashboard.png` |
| `docs/admin/screenshots/desktop_delete.jpeg` | `docs/reports/admin/screenshots/desktop_delete.jpeg` |
| `docs/admin/screenshots/desktop_suspend.jpeg` | `docs/reports/admin/screenshots/desktop_suspend.jpeg` |
| `docs/admin/screenshots/desktop_user_detail.jpeg` | `docs/reports/admin/screenshots/desktop_user_detail.jpeg` |
| `docs/admin/screenshots/desktop_users.jpeg` | `docs/reports/admin/screenshots/desktop_users.jpeg` |
| `docs/admin/screenshots/mobile_audit.png` | `docs/reports/admin/screenshots/mobile_audit.png` |
| `docs/admin/screenshots/mobile_dashboard.png` | `docs/reports/admin/screenshots/mobile_dashboard.png` |
| `docs/admin/screenshots/mobile_sidebar_open.png` | `docs/reports/admin/screenshots/mobile_sidebar_open.png` |
| `docs/admin/screenshots/mobile_users.png` | `docs/reports/admin/screenshots/mobile_users.png` |
| `docs/authentication/AUTHENTICATION_API_CONTRACT.md` | `docs/api/AUTHENTICATION_API_CONTRACT.md` |
| `docs/authentication/AUTHENTICATION_FINAL_IMPLEMENTATION_REPORT.md` | `docs/reports/authentication/AUTHENTICATION_FINAL_IMPLEMENTATION_REPORT.md` |
| `docs/authentication/AUTHENTICATION_MIGRATION_PLAN.md` | `docs/reports/authentication/AUTHENTICATION_MIGRATION_PLAN.md` |
| `docs/authentication/AUTHENTICATION_SECURITY_DESIGN.md` | `docs/security/AUTHENTICATION_SECURITY_DESIGN.md` |
| `docs/authentication/AUTH_01_EXISTING_AUTHENTICATION_AUDIT.md` | `docs/reports/authentication/AUTH_01_EXISTING_AUTHENTICATION_AUDIT.md` |
| `docs/authentication/AUTH_02_DATABASE_ENVIRONMENT_REPORT.md` | `docs/reports/authentication/AUTH_02_DATABASE_ENVIRONMENT_REPORT.md` |
| `docs/authentication/BREVO_EMAIL_SETUP.md` | `docs/development/BREVO_EMAIL_SETUP.md` |
| `docs/design/APPLE_INSPIRED_DASHBOARD_REFINEMENT_REPORT.md` | `docs/reports/design/APPLE_INSPIRED_DASHBOARD_REFINEMENT_REPORT.md` |
| `docs/design/ASSET_INVENTORY.md` | `docs/ui-ux/ASSET_INVENTORY.md` |
| `docs/design/COMPONENT_IMPLEMENTATION_PLAN.md` | `docs/reports/design/COMPONENT_IMPLEMENTATION_PLAN.md` |
| `docs/design/FLUTTER_ANALYZER_AND_CODE_QUALITY_REPORT.md` | `docs/reports/design/FLUTTER_ANALYZER_AND_CODE_QUALITY_REPORT.md` |
| `docs/design/IMAGE_GENERATION_PROMPTS.md` | `docs/ui-ux/IMAGE_GENERATION_PROMPTS.md` |
| `docs/design/MODERN_AGRICULTURAL_DESIGN_SYSTEM.md` | `docs/ui-ux/MODERN_AGRICULTURAL_DESIGN_SYSTEM.md` |
| `docs/design/PHASE_01_VISUAL_ACCEPTANCE_FAILURE_REPORT.md` | `docs/reports/design/PHASE_01_VISUAL_ACCEPTANCE_FAILURE_REPORT.md` |
| `docs/design/PREMIUM_MINIMAL_DASHBOARD_REPORT.md` | `docs/reports/design/PREMIUM_MINIMAL_DASHBOARD_REPORT.md` |
| `docs/design/PREPARATION_REPORT.md` | `docs/reports/design/PREPARATION_REPORT.md` |
| `docs/design/SKILL_DISCOVERY_REPORT.md` | `docs/reports/design/SKILL_DISCOVERY_REPORT.md` |
| `docs/design_system/FARMER_FIRST_PREMIUM_DESIGN_SYSTEM.md` | `docs/ui-ux/FARMER_FIRST_PREMIUM_DESIGN_SYSTEM.md` |
| `docs/design_system/design_guidelines.md` | `docs/ui-ux/design_guidelines.md` |
| `docs/integration/CLOSURE_AUDIT_REPORT.md` | `docs/reports/integration/CLOSURE_AUDIT_REPORT.md` |
| `docs/integration/INTEGRATION_FILE_MANIFEST.md` | `docs/reports/integration/INTEGRATION_FILE_MANIFEST.md` |
| `docs/integration/INTEGRATION_MIGRATION_BASELINE.md` | `docs/reports/integration/INTEGRATION_MIGRATION_BASELINE.md` |
| `docs/integration/INTEGRATION_TEST_BASELINE.md` | `docs/reports/integration/INTEGRATION_TEST_BASELINE.md` |
| `docs/integration/INT_01_BACKUP_AND_WORKSPACE_REPORT.md` | `docs/reports/integration/INT_01_BACKUP_AND_WORKSPACE_REPORT.md` |
| `docs/integration/INT_02_MIGRATION_AND_TIMEZONE_REPORT.md` | `docs/reports/integration/INT_02_MIGRATION_AND_TIMEZONE_REPORT.md` |
| `docs/integration/INT_02_TIMEZONE_CONTRACT.md` | `docs/architecture/INT_02_TIMEZONE_CONTRACT.md` |
| `docs/integration/INT_03_PREMIUM_CROP_INTEGRATION_REPORT.md` | `docs/reports/integration/INT_03_PREMIUM_CROP_INTEGRATION_REPORT.md` |
| `docs/integration/INT_04A_LOCAL_ANDROID_TESTING_READINESS.md` | `docs/reports/integration/INT_04A_LOCAL_ANDROID_TESTING_READINESS.md` |
| `docs/integration/INT_04_WEATHER_INTEGRATION_REPORT.md` | `docs/reports/integration/INT_04_WEATHER_INTEGRATION_REPORT.md` |
| `docs/integration/INT_04_WEATHER_TIMESTAMP_CONTRACT.md` | `docs/architecture/INT_04_WEATHER_TIMESTAMP_CONTRACT.md` |
| `docs/integration/INT_05_SCHEDULER_AND_FCM_VERIFICATION_REPORT.md` | `docs/reports/integration/INT_05_SCHEDULER_AND_FCM_VERIFICATION_REPORT.md` |
| `docs/integration/INT_06_FULL_REGRESSION_VERIFICATION_REPORT.md` | `docs/reports/integration/INT_06_FULL_REGRESSION_VERIFICATION_REPORT.md` |
| `docs/integration/INT_07_FINAL_PROJECT_CONSOLIDATION_REPORT.md` | `docs/reports/integration/INT_07_FINAL_PROJECT_CONSOLIDATION_REPORT.md` |
| `docs/maintenance/PRODUCTION_MIGRATION_READINESS_REPORT.md` | `docs/reports/maintenance/PRODUCTION_MIGRATION_READINESS_REPORT.md` |
| `docs/maintenance/PROJECT_ROOT_CLEANUP_REPORT.md` | `docs/reports/maintenance/PROJECT_ROOT_CLEANUP_REPORT.md` |
| `docs/maintenance/RUNTIME_STABILIZATION_FINAL_REPORT.md` | `docs/reports/maintenance/RUNTIME_STABILIZATION_FINAL_REPORT.md` |
| `docs/p52_results/baseline_v2_large.json` | `docs/reports/p5/p52_results/baseline_v2_large.json` |
| `docs/p52_results/baseline_v2_medium.json` | `docs/reports/p5/p52_results/baseline_v2_medium.json` |
| `docs/p52_results/baseline_v2_small.json` | `docs/reports/p5/p52_results/baseline_v2_small.json` |
| `docs/p52_results/optimized_v2_large.json` | `docs/reports/p5/p52_results/optimized_v2_large.json` |
| `docs/p52_results/optimized_v2_medium.json` | `docs/reports/p5/p52_results/optimized_v2_medium.json` |
| `docs/p52_results/optimized_v2_small.json` | `docs/reports/p5/p52_results/optimized_v2_small.json` |
| `docs/screen_reviews/01_CROPS_DASHBOARD.md` | `docs/reports/screen_reviews/01_CROPS_DASHBOARD.md` |
| `docs/screen_reviews/01_FARMER_FIRST_PREMIUM_DASHBOARD.md` | `docs/reports/screen_reviews/01_FARMER_FIRST_PREMIUM_DASHBOARD.md` |
| `docs/screen_reviews/01_HOME_DASHBOARD_FINAL_POLISH.md` | `docs/reports/screen_reviews/01_HOME_DASHBOARD_FINAL_POLISH.md` |
| `docs/screen_reviews/01_PREMIUM_HOME_DASHBOARD_REPORT.md` | `docs/reports/screen_reviews/01_PREMIUM_HOME_DASHBOARD_REPORT.md` |
| `docs/screen_reviews/02_PREMIUM_WEATHER_DETAILS_REPORT.md` | `docs/reports/screen_reviews/02_PREMIUM_WEATHER_DETAILS_REPORT.md` |
| `docs/screen_reviews/04_05_06_CROP_RECOMMENDATIONS_AND_PLANNING.md` | `docs/reports/screen_reviews/04_05_06_CROP_RECOMMENDATIONS_AND_PLANNING.md` |
| `docs/timezone_scheduler/05_06_PERSISTENT_SCHEDULER_IMPLEMENTATION_REPORT.md` | `docs/reports/timezone_scheduler/05_06_PERSISTENT_SCHEDULER_IMPLEMENTATION_REPORT.md` |
| `docs/timezone_scheduler/SCHEDULER_OPERATIONS_RUNBOOK.md` | `docs/operations/SCHEDULER_OPERATIONS_RUNBOOK.md` |
| `mobile/flutter_04.png` | `docs/screenshots/flutter_04.png` |
| `run_tests.bat` | `scripts/testing/identity-postgres.bat` |
| `scripts/build-production-apk.ps1` | `scripts/deployment/build-production-apk.ps1` |
| `scripts/start-backend-test.ps1` | `scripts/development/start-backend-test.ps1` |
| `scripts/start-flutter-web.ps1` | `scripts/development/start-flutter-web.ps1` |
