# Feature and integration acceptance matrix

The [feature inventory](../../features/COMPLETE_FEATURES.md) contains 16 `Feature:` sections plus administration. The [matrix](../../features/FEATURE_MATRIX.md) lists 53 rows in 12 groups. These are different units. Include subsequent P5 behaviors and verify runtime routes rather than counting headings as delivered functionality.

The table is a traceability plan. Component, router, PostgreSQL and widget results do **not** constitute one uninterrupted end-to-end transaction. Each journey row remains pending observed acceptance on the candidate. Run against isolated synthetic accounts A and B with controlled mail, weather and AI.

| Step | Expected observation | Automated evidence area |
|---|---|---|
| 1 Register | One inactive account and one challenge; duplicate request safe | identity registration, concurrent PostgreSQL |
| 2 Verify email | Correct code activates once; wrong, expired and replayed codes rejected | identity OTP and verification |
| 3 Sign in | Correct identifier resolves only A, expired credentials denied | identity, auth screens, JWT |
| 4 Onboard | Profile completion gates the shell | farmer onboarding, restore |
| 5 Add farm | Retry after lost response returns one farm | farm lifecycle, repository dedup |
| 6 Configure location | GPS denial and manual fallback; timezone and location owned by A | geocoding, timezone, farm form |
| 7 Weather | Carousel switches farms; stale/error state labeled; local clock correct | weather providers, Meteocons, clock |
| 8 Plan crop | Farm-specific controlled recommendations and parser validation | advisor, AI engine, crop planner |
| 9 Activate | No duplicate season or cross-farm access | crop lifecycle and season service |
| 10 Start stage | Eligible transition, correct farm-local day | stage and dynamic schedule |
| 11 Complete activity | Progress and reminder update exactly once | activity service and task queue |
| 12 Actual dates | Preserve recorded completion; reject invalid dates | schedule and activity validation |
| 13 Reschedule | Valid changes reflected in calendar and reminders | schedule and task provider |
| 14 Skip | Reason persisted and reconciled | activity lifecycle, tasks |
| 15 Review progress | Farm-first cards, progress fill and calendar agree | dashboard and task widgets |
| 16 Resolve conflict | Detect stale revision, review current data, retry only by policy | task conflict queue |
| 17 Complete crop | Terminal-state rules and final totals | crop season and lifecycle |
| 18 History | Completed crop and activities visible only to owner | crop history, isolation |
| 19 Ask AI | One submission, controlled answer, no replay after ambiguous failure | chat, provider, Ask FM |
| 20 Notifications | Inbox, badge, read state, quiet hours, advance reminders and activity links | outbox, preferences, local reminders, navigation |
| 21 Profile | Save and reload profile, locale and theme | farmer and appearance providers |
| 22 Sign out | Clear local account state, reminders and registration; sign in as B to check isolation | auth, cache and push service |
| 23 Return as A | Restore correct route and server truth without duplicate work | session restoration, cache refresh |

Verify bottom navigation in this order: Home, Farms, Crops, Tasks, Ask AI. Test empty, populated, slow, invalid and failed responses independently. Validate password recovery and revocation outside the happy path.

## Administration

The final controlled backend suite passed all 136 admin tests, including both disposable PostgreSQL migration tests. This verifies server-side cases independently of the browser journey below.

Run with a distinct session secret and test administrators. Check disabled portal, login throttling, MFA enrollment/recovery and enforcement, CSRF, secure cookies, idle/absolute expiry, least privilege, dashboard aggregation, search, suspension/reinstatement, deletion guards, audit trail and logout. Use synthetic accounts only. The admin test suite covers server behavior; no live administrator bootstrap or production account action was performed.
