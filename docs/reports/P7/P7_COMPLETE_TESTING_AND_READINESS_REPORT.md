# Phase 7 — testing and production readiness

**Decision: HOLD for release. Phase 7 owner gates have not passed.** The application has not been deployed. Physical-device acceptance on the authorized RMX3031 was completed on 2026-12-22 and passed within the isolated QA scope; two defects were found, fixed and re-verified. Production configuration, release signing, backup/PITR evidence and deployment authorization remain outstanding. Automated results below describe specific test environments and do not certify a release.

**Final controlled regression: 3,501 passed, zero failures, errors or skips.** The backend and Flutter totals below exclude targeted reruns. The paid external AI probe was deselected. APK and AAB builds succeeded with debug signing.

**P7.15 addendum (2026-12-22):** after the crop journey/Tasks UX refinement the backend still reports 2,510 passed and Flutter reports **991 passed** (previous P7 run: 966), analyzer clean. Device acceptance was repeated for the refined flows on the RMX3031 and passed; see the [P7.15 report](P7.15_CROP_TASKS_UX_REFINEMENT_REPORT.md) and the [device addendum](DEVICE_ACCEPTANCE.md#p715-croptasks-refinement-addendum-2026-12-22).

## Scope and reproducibility

Baseline `91a01cf` plus existing local work: 238 modified, 50 deleted and 718 untracked entries in the initial status. A separate owner-restricted `D:\Projects\FM7QA` workspace holds isolated copies, test reports, disposable data and local artifacts. No baseline files were reset, staged or committed. The Phase 6 recovery directory was not used as a working copy.

The audit checked 1,348 P6 ledger entries with no missing move destinations. All 183 relative documentation links resolved. The isolated source copies matched the working files. Validated internal Dart paths, asset declarations, Android XML, iOS plist, Render service structure and environment key names. Eleven HTML templates and four static directory entries were identified; admin test results are recorded separately from browser/device acceptance. No `.github/workflows` directory was present.

## Test evidence

The initial backend run stopped at 89% with three failure markers and no JUnit summary. Collection order pointed to readiness, reminder restoration and admin migration role protection. The updated Flutter run stopped after 667 visible passes without a completion event. The Android bundle job also lost its shell before producing a verified artifact. All three were restarted with separate logs. Partial results are excluded from acceptance counts.

| Area | Fresh result |
|---|---|
| Frozen installation | Clean Python 3.14 dev and runtime-only environments installed. Flutter offline dependency resolution with enforced lock succeeded. |
| Runtime integrity | Imported application modules outside tests and configured SQLAlchemy mappers without pytest, APScheduler, Redis or Loguru installed. 104 OpenAPI paths. No removed dependency needed reinstatement. |
| Production shell | Local uvicorn using frozen no-dev command, injected port, inert settings and loopback binding: liveness/readiness 200, OpenAPI 404, wrong host 400, allowed CORS origin echoed. Real PostgreSQL readiness also exercised in the disposable drill. |
| Backend | Final `python -m pytest -q -ra -m "not external" --durations=10 --junitxml <private-path>`: **2,510 passed**, zero failures, errors or skips, 1 deselected, 3 warnings in 949.47 seconds. Includes 136 admin tests. Private evidence: `confirmed.xml` and `confirmed.log`. The disposable integration cluster shut down successfully; `pg_ctl status` confirmed no server running. |
| Flutter | Final `flutter test --no-pub --concurrency=3 --reporter json`: **966 passed, 0 failed, 0 skipped** across 93 files in 790 seconds. Successful completion event and exit 0; excluded 97 hidden events. P7.15 re-run after the crop/Tasks refinement: **991 passed, 0 failed, 0 skipped** in 623 seconds. Includes 26 controller/gate tests, 1 connectivity account-isolation test, 1 location privacy test, 15 mocked push service tests and 12 secure logging tests. Analyzer clean. Earlier 964-pass baseline is not added to the final count. |
| External boundaries | Live paid AI probe deliberately excluded via `-m "not external"`. The separate live Nominatim integration file is not part of the controlled Flutter test run. No real message, paid call, production test record or real push authorized. |
| Static quality | Fatal Python syntax/undefined-name selection clean after fixes. Broader isolated Ruff defaults reported 1,186 findings including import ordering, FastAPI dependency defaults and unused imports. Black would reformat 296 of 440 Python files, leaving 144 unchanged. Dart format verification would change 54 of 283 files. `git diff --check` passed. Repository-wide style debt is open; no mass rewriting of existing changes. |
| Security | [Security, connectivity and Firebase](SECURITY_AND_CONNECTIVITY.md). Fresh runtime audit: no known findings in 68 packages. |
| Data and performance | [Disposable PostgreSQL, restore checks and benchmark](DATABASE_AND_PERFORMANCE.md). No persistent migration or production performance claim. |
| Android | After correcting `Settings.Panel.ACTION_INTERNET_CONNECTIVITY`, production-mode APK and AAB builds passed. Both archives passed integrity checks. APK identity and signer match the installed app; cleartext disabled. AAB JAR signature verified. [Artifact hashes and limitations](DEVICE_ACCEPTANCE.md#verified-builds). Debug signing blocks distribution. |
| Product | [23-step journey and admin scope](FEATURE_ACCEPTANCE.md) and [RMX3031 device acceptance](DEVICE_ACCEPTANCE.md). Component tests are not device acceptance. |
| Device acceptance | Completed on RMX3031 (API 33) against the isolated QA backend and disposable PostgreSQL. All feature areas passed; cold start 426 ms, hot start 143 ms, PSS 105,419 KB. Original APK reinstalled with `ceDataInode=155615` preserved, QA database dropped and regular backend verified (`/health` and `/health/ready` 200). Two defects fixed (see [device report](DEVICE_ACCEPTANCE.md#defects-found-and-fixed)). Real FCM push, paid AI and production backend were not exercised. |

## Defects and fixes

The first completed backend run had 2,508 passes and two failures. After fixing both fixtures, all 18 reminder and two admin migration tests passed together before the full green rerun. Earlier targeted checks covered guards/provider/LGD (109 passed) and health/JWT/recovery/auth (65 passed). The first full run reported TestClient and UTC timestamp deprecations plus a key-length warning in the algorithm-confusion rejection test.

See [changed-file inventory](CHANGED_FILES.md) for paths relative to the pre-existing working tree.

- Import scan: missing Enum import, placeholder calls executed at module load and an obsolete scheduler implementation importing nonexistent modules. Fixed the namespace imports and routed the dormant legacy service path to the current scheduler. Included both challenge models explicitly in Alembic registration.
- LGD network retries referenced an undefined delay. Both paths use the existing bounded schedule; tests simulate transient failures with no external calls.
- Reproduced the reminder restoration failure: the test fixed the farm date but used the real UTC clock during reconciliation, making every candidate overdue. Fixed both clocks in the fixture. The admin RLS fixture used a database name rejected by migration safety; added the required `test` marker without relaxing the guard.
- The readiness endpoint ran synchronous SQL inside an async coroutine, preventing its own deadline from firing. Offloaded the operation; test successful local queries and a redacted failure off the event loop. A timed-out worker can still finish later; bound database and pool timeouts operationally.
- Required JWT expiry, tightened local database verification, prevented query-based target overrides and constrained administrative fixtures. Removed automatic ambiguous paid-generation replay and honored provider backoff. See [security review](SECURITY_AND_CONNECTIVITY.md).
- Corrected captive portal handling, blocked focus behind the connection screen, fixed the native network settings API and removed sensitive location/plugin diagnostics. No navigation, application ID or signing-key changes.
- Refreshed vulnerable development lock entries; removed development tools from Render build/start commands. Corrected Windows benchmark pointer typing.
- Device: onboarding farm-form system back left a blank screen. Fixed in `add_farm_form.dart`/`post_login_onboarding_screen.dart`; two regression tests in `mobile/test/add_farm_form_test.dart`; re-verified on device (back returns to step 3, dirty form offers Keep editing/Discard).
- Device: after a reminder update bumped the schedule revision, Activity details kept the stale revision, so the next reschedule returned 409 while the UI optimistically showed the new date. Fixed by adopting the freshest activity revision from `TaskProvider` before every mutation (`task_provider.dart`, `activity_details_screen.dart`); regression test `mobile/test/activity_details_revision_test.dart` passes; on-device reminder -> reschedule now returns 200 and the database date updates.

## Remaining gates and approvals

1. Resolve or formally disposition static quality findings, CI/locking and benchmark variance. Record the exact approved source revision and repeat verification from a clean checkout.
2. Device acceptance is complete for the authorized RMX3031/QA scope ([device report](DEVICE_ACCEPTANCE.md)). Separately approve device registration and labeled push after Firebase setup; real FCM delivery remains untested.
3. Provide configuration through secure channels for email, weather, AI, maps, admin, Firebase and signing. Explicitly authorize each real provider test and any security assessment. Choose MFA, JWT lifetime, app identity/version, release signing and hosting policies.
4. Resolve current database backup/PITR evidence, migration provenance, restore permissions, connection budget, monitoring and incident ownership. **Do not authorize a migration implicitly by authorizing deployment.**
5. Require sign-off against [Phase 7](../../roadmap/PHASE_7.md). The [Phase 8 plan](../../roadmap/PHASE_8.md) is preparation only. Real Render/Supabase availability, production API checks and release-signed mobile distribution remain future gates.
