# Android device acceptance - RMX3031 (LIVE-05, executed)

**Result: PASS within the authorized QA scope.** Physical-device acceptance ran on the owner's RMX3031 (Android 13 / API 33) over authorized wireless ADB, against an isolated QA backend on loopback and a disposable PostgreSQL cluster. Two defects found during acceptance were fixed, regression-tested and re-verified on the device. No uninstall, data clearing, signing-key change or production-system access occurred.

## Preflight and safety

- Package `com.example.mobile`, version `1.0.0` (code 1), single installed base APK.
- Rollback binary: `D:\Projects\FM7QA\device\rollback.apk`, 24,777,344 bytes, SHA-256 `fc230f4f6cb64784e09bf4b4a562672264ba8b5a0c0ea1e5a4eb32be1d815975`. Signature verified and matched the installed app and the pre-existing local release artifact.
- App data was preserved throughout: `ceDataInode=155615` before, during and after every replacement; installs used `adb install -r` only.
- QA APK builds came from the private workspace `D:\Projects\FM7QA` (patched copy), signed with the same release key, with `--dart-define=API_BASE_URL=http://127.0.0.1:58481` and no production `APP_ENV`. Backend: loopback QA API via `adb reverse`; database: disposable PostgreSQL 18.6 on `127.0.0.1:55479` (`p7_device_test`). The persistent cluster on 5432 was never touched.
- After acceptance the original APK was reinstalled (`adb install -r`, data inode unchanged), the QA database was dropped, the QA cluster and API were stopped, and the regular backend was verified read-only: `/health` 200, `/health/ready` 200.

## Verified builds

Production-mode APK and AAB were previously built from the isolated copy with `--dart-define=APP_ENV=production` and `ORG_GRADLE_PROJECT_allowLanCleartext=false` (debug signing):

| Relative path | Bytes | SHA-256 |
|---|---:|---|
| `flutter-apk/app-release.apk` | 71,120,222 | `a82b6e135ca78ded47a2d8df8e591489f679de0f3246f6811655db9bcf7cc0a8` |
| `bundle/release/app-release.aab` | 67,672,014 | `4c93e49917e105605ddbd3d3c8027b498dae978cbd0251422146505e2936ef1e` |

The installed QA APK used for this acceptance is the separate QA build (71,021,918 bytes, release mode, QA base URL). Debug signing still blocks distribution.

## Feature journey on device

| Area | Result |
|---|---|
| Splash / startup / session restore | Pass. Cold start `TotalTime` 389-539 ms (final 426 ms); hot start 143 ms. Session restored across force-stops and reinstalls. |
| Registration / auth | Pass. Register, email OTP (captured locally), login, `/auth/me`, profile. Cross-user access returned 404; duplicate farm creation was idempotent. |
| Onboarding | Pass. Language, experience, location-denied fallback ("Location unavailable", "Continue Without Location"), farm choice, skip to dashboard, farmer profile PATCH 200. |
| Dashboard / GPS / weather | Pass. Permission-needed GPS card with recovery action; weather carousel cards 1-3 swipe; weather details with hourly forecast; Meteocons icons. Location was denied/restored through system Settings UI only. |
| Farms | Pass. List, detail, edit (PATCH `/farms/{id}` 200, "Farm updated."), primary farm display, totals (2 farms, 7.68 acres). |
| Crops | Pass. List/filters, crop detail with stages, complete stage (PATCH 200), cancel-crop menu, guarded "Mark harvested" (expected 400 business rule). New-crop wizard: farm/date selection, AI recommendation fallback, manual creation. |
| Crop plan generation | Environment-limited. `POST /crop-recommendation` and `POST /crop-planner/{id}/generate` return 400 because no AI provider is configured in the QA environment; the UI degrades gracefully ("Your crop has been saved", Re-generate Plan / Continue to Crops). No paid AI call was made. |
| Activities / tasks | Pass. Timeline groups (Overdue/Today/Upcoming), farm progress cards, calendar view with per-day counts. Complete (date sheet, "Keep remaining schedule unchanged"), correct record (reason required, PATCH 200), reopen (reason, PATCH 200), skip (reason, PATCH 200), restore (PATCH 200), reminder update (PATCH 200, exact OS alarm scheduled), reschedule (PATCH 200, database date updated), AI schedule review (mocked endpoint 200, "The AI found no changes worth making."). |
| Ask FarmMate AI | Pass (form/state). Screen, farm selector, language chip, input; text preserved across an offline/online cycle. No message was sent because the QA environment has no AI provider and paid calls were not authorized. |
| Notification centre | Pass. List with unread count, mark-all-read, per-item read (PATCH 200), tapping an item opened the linked Activity detail. |
| Local reminders / deep links | Pass. Exact `RTC_WAKEUP` alarm scheduled; notification delivered while backgrounded ("Today's activity - Crop 0-0: Activity 6 is due today."); tapping it deep-linked to Activity 6. OS-level deep-link intent filters are not declared in the manifest; routing is from the notification payload. Real FCM push was not tested (not authorized; QA build disables Firebase push). |
| Profile / languages / themes | Pass. Personal info, account security, notification settings, about, logout confirmation. Device UI language switched English -> Telugu -> Hindi -> English with the full profile screen localized. Appearance System/Light/Dark all applied. |
| Online-first behavior | Pass. Offline: premium "You're not connected" screen with mobile-data/Wi-Fi instruction, Try Again, Network Settings (opened system wireless settings) and "Automatically reconnects". Automatic recovery observed in about 22 s after connectivity returned; all five tabs (Home, Farms, Crops, Tasks, Ask AI) gated and restored; Ask AI form text survived; new mutations are blocked behind the gate. |
| Interrupted request / conflicts | Pass. A reschedule confirmed just as connectivity dropped was persisted locally, then synced exactly once on reconnect (one `ACTIVITY_RESCHEDULE` operation, one RESCHEDULED event, database date updated - no duplicates). Earlier stale-revision conflict opened the review sheet (Keep my change / Keep saved server state / Choose another date / Resolve later) and the unresolved-changes list. |
| Account isolation | Pass. A second synthetic account saw none of the first account's farms; switching back restored them. |
| Stability | Pass. No crash across the session, including repeated force-stops, reinstalls and network switching. |

## Performance (RMX3031, release QA build)

| Metric | Value |
|---|---|
| Cold start (`am start -W` TotalTime) | 426 ms final (range 389-539 ms) |
| Hot start | 143 ms |
| Memory (`dumpsys meminfo`) | TOTAL PSS 105,419 KB; TOTAL RSS 236,428 KB |
| QA APK size | 71,021,918 bytes (67.7 MB) |
| Connectivity recovery | ~22 s automatic after network returned |

## Defects found and fixed

1. **Onboarding farm-form back dead-end.** System back from the farm details step left a blank screen. Fixed in `mobile/lib/features/farm/presentation/widgets/add_farm_form.dart` and `mobile/lib/features/onboarding/screens/post_login_onboarding_screen.dart`; two regression widget tests added (`mobile/test/add_farm_form_test.dart`). Re-verified on device: back returns to step 3, dirty form shows "Discard farm details?" with Keep editing/Discard.
2. **Stale activity revision after reminder update.** After `Reminder time` updated the schedule revision (1 -> 2), the Activity details screen kept revision 1, so the next reschedule returned 409 while the UI optimistically showed the new date. Fixed in `mobile/lib/features/tasks/providers/task_provider.dart` (`activityById`) and `mobile/lib/features/tasks/presentation/screens/activity_details_screen.dart` (adopt the freshest revision before every mutation). Regression test `mobile/test/activity_details_revision_test.dart` passes; on device reminder -> reschedule now returns 200 and the database date updates.

## Findings and limitations

- Crop-create business-rule 400 ("Total allocated crop area ... cannot exceed farm area") was correct server behavior, but the message was not visibly surfaced in the form; treated as a minor UX observation, not a defect.
- AI recommendation/plan endpoints are unavailable without provider configuration; acceptance covered the fallback UI only.
- Real Firebase push, paid AI, production backend and release-signed distribution were not exercised.
- Test artifacts (screenshots, traces, logs) remain sanitized in the private QA workspace; no identifiers, OTPs, GPS coordinates or payload content are reproduced here.

## P7.15 crop/Tasks refinement addendum (2026-12-22)

The crop journey/Tasks UX refinement was accepted on the same RMX3031 with the
same isolated QA backend and a disposable PostgreSQL cluster
(`p715_device_test`): crop overview counts (42.9% -> 71.4%), exact farm/crop
selection from "View Crop Tasks" for two farms, live synchronization after
complete/skip/restore/reschedule with direct database verification, exact
activity details with back navigation, read-only harvested history, and the
connection-required screen with automatic route-preserving recovery. Light,
dark and system themes plus English, Telugu and Hindi were checked. Two QA APKs
and the final LAN APK were installed with `adb install -r`; `ceDataInode=155615`
was unchanged throughout. The final LAN APK (71,152,990 bytes, SHA-256
`12aa37b8d9eef41c2a3c32235ae2fc2ea358dde761b68321bff9b7a9ba211b23`) launched
cold in 449 ms, logged in over LAN and completed the crop-to-Tasks navigation.
Full detail: [P7.15 report](P7.15_CROP_TASKS_UX_REFINEMENT_REPORT.md).

## Remaining approvals

1. Release signing and store identity/version policy.
2. Production configuration secrets (email, weather, AI, maps, admin, Firebase, JWT) and explicit authorization for each real provider test.
3. Real Firebase push registration and labeled delivery per state.
4. Render deployment and Supabase production database authorization, backup/PITR evidence and migration provenance.
5. Owner sign-off against [Phase 7](../../roadmap/PHASE_7.md); Phase 8 remains preparation only.
