# FarmMate AI 1.0.5+24 — production release

**Status: production APK installed and smoke-tested on RMX3031. Server-side release (push, Render deployment, migrations, seed) remains on hold.** The live Render database binding, a readable backup of that database, and deployment ordering are not confirmed. No GitHub push, Render redeploy, production migration, seed, or production configuration change was made.

## Git and validation

- Release commit: `a3261a565876f2e7a72382a3ae504eac047c4570` (`release: FarmMate AI v1.0.5+24`).
- Fetched `origin/main` at `ccd2ca95d752d1ece236d891f0072fe863560595`. No remote-only commits at preflight. The release commit is five commits ahead of that ref; the report is separate.
- Reviewed and staged the backend, mobile, migration, test, and two bundled WebP files. Left local reports and screenshots, loose diagnostic and migration scripts, provider benchmark exports, local databases, secrets, and APKs outside the release commit. Staged whitespace check passed. Targeted secret-pattern and local-secret comparisons found no exposed credentials in the release delta; two outgoing-history URL matches were a disposable test connection and a seed usage example.
- Backend: **633 passed, 1 deselected**. The deselected test targets an external AI provider. The test run included the disposable PostgreSQL migration rehearsal and verified that the Supabase-style API roles cannot read or write the gateway or knowledge-base tables even when PostgreSQL grants those roles privileges on new tables by default.
- Flutter: reused the **1,122 passing tests and clean analysis** for the unchanged Flutter source. The Android packaging change was verified by building and inspecting the release artifact.

## Database and deployment gate

- On the resumed pass, public Render `/health` and `/health/ready` again returned HTTP 200 (`healthy`; `ready` with database `connected`). Unauthenticated `/api/v1/auth/me` returned 401. `origin/main` still points to `ccd2ca95d752d1ece236d891f0072fe863560595`. These endpoint responses do not identify the deployed Git commit or database binding.
- A TLS, read-only check of the Supabase connection in the local backend configuration found Alembic `b3c4d5e6f7a8` and no gateway or knowledge-base tables. The Render dashboard asks for sign-in; the local configuration cannot be verified as the live service’s database. No backup was made from an unconfirmed target.
- If Render confirms that target and revision, the pending chain is `b3c4d5e6f7a8` → `e9f0a1b2c3d4` (gateway) → `f1e2d3c4b5a6` (knowledge base, expected head). These upgrades add tables and protect them from the public API roles; neither upgrade deletes or rewrites existing farmer records. Re-evaluate the pending chain if the actual production revision differs.
- The seed dry-run passed locally: **31 articles, 21 verified published, 10 drafts, 11 sources, and 10 categories**. The two translation records are unverified and excluded from retrieval. Seed and retrieval tests covered source attribution, draft/translation exclusions and idempotence. The production seed now refuses to create missing tables. No claims are made about production knowledge-base rows or real multilingual responses.
- To resume: authenticate to the existing Render service and confirm its current commit, deploy trigger and database binding. Create a fresh, access-restricted custom-format backup outside Git, verify the archive with `pg_restore --list`, and verify a restore to an isolated database. Review production preconditions against that verified target. Hold auto-deploy while applying the approved pending migrations with the existing guarded Alembic procedure, recheck the head and table permissions, dry-run and apply the seed using an environment-provided connection string, and verify row counts and attribution. Then push without force and deploy the exact release commit.
- Before deploying, verify `APP_ENV=production`, no local OTP capture or debug overrides, HTTPS client configuration, and the existing database, authentication, SMTP and weather settings without exposing or rotating credentials. Confirm both numbered AI providers have `ENABLED=false` and `APPROVED=false`; confirm `AI_AUTO_DISCOVERY`, `AI_AUTO_BENCHMARK`, and `AI_GATEWAY_BACKGROUND_ENABLED` are `false`. The committed chat service requests local Hybrid Intelligence without external inference. Do not test agricultural inference against the currently deployed backend until the local-only policy is verified.

## APK and RMX3031

| Item | Verified result |
| --- | --- |
| Local APK | `.local-testing/FarmMate-AI-1.0.5-24-PRODUCTION.apk` |
| Size | 25,896,560 bytes (24.7 MiB) |
| SHA-256 | `8388A36D2F356D97FBC9EE5D80E40D7FE7D3811F866088C599A7DCE9E337D396` |
| Package and ABI | `com.example.mobile`, version name `1.0.5`, version code `24`, `arm64-v8a` only |
| API | `https://farmate-ai-api.onrender.com/api/v1`; cleartext disabled; known LAN, loopback, and emulator API literals absent from AOT |
| Release payload | Non-debuggable AOT APK, no debug kernel or Vulkan validation library; official launcher resource and both WebPs included, with the WebPs matching source |
| Signing | APK signature verified; certificate SHA-256 `63c479d56a4ce9b177da30c36ccc222ec41d934277312815031727629f74afae`, matching prior production direct-distribution APKs. This is the existing Android Debug certificate used for those releases; no signing identity change or store publishing. |
| Device installation | RMX3031 reconnected via wireless ADB. `adb install -r` succeeded; the previous package was absent, so Android created a fresh install (UID `10307`). Android reports `com.example.mobile`, version code `24`, version name `1.0.5`, `arm64-v8a`. The installed `base.apk` SHA-256 matches the local release file exactly. No uninstall, data clear, or Wi-Fi change was performed. |

| Production device smoke test | RMX3031 cold launch against the existing deployed Render service |
| --- | --- |
| Launch result | Cold launch completed in 1568 ms directly to the authenticated dashboard; no sign-in screen |
| Session restored | Existing farmer session preserved: farmer "Bharath Mamidi", primary farm "Test farm", Dubagrunta, Prakasam, Andhra Pradesh — no application data cleared |
| Live weather | 26 °C, Partly cloudy, "Updated 13 min ago" — end-to-end HTTPS connectivity to `https://farmate-ai-api.onrender.com/api/v1` verified |
| Dashboard UI | Weather card 1 of 2 with humidity, rain chance, wind, sunrise/sunset; Add Crop, Add Farm, Farm Tasks, Ask AI; floating bottom navigation (Home, Farms, Crops, Tasks) |
| Permissions | Android reports `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `POST_NOTIFICATIONS` all granted; prompts not observed because already granted |
| Startup animation | Story and final sunrise scene are backend-gated per `StartupOrchestrator` design. Production backend healthy (`/health`, `/health/ready` HTTP 200), so cold launch proceeds directly to the dashboard — correct behavior. Both animation assets verified bundled and byte-identical to source: `farmmate_journey_story.webp`, `farmmate_sunrise_waiting.webp`. The unavailable-backend path was not exercised because that would require stopping or modifying the production backend, which is prohibited. Existing development captures document the full sequence: native splash → Welcome splash → permissions → story → waiting sunrise → final sunrise → dashboard. |
| Evidence | Screenshot saved: `docs/screenshots/Production_1.0.5_24/dashboard_main.png` |

## Rollback

Record the live Render deploy ID and commit before changing it. If migration, seed, or application verification fails, stop the rollout and retain or restore the previous known-good Render deployment using the same environment settings. Do not run a production downgrade: both pending migrations add tables and downgrades would drop them. Investigate partial changes using the verified backup in an isolated database; restore production only through a separately reviewed recovery plan that preserves writes since the backup. If an APK correction is needed after distribution, ship a compatible, same-signer update with a higher version code.
