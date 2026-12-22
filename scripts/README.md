# Script directory

Run launchers from the repository root. PowerShell paths resolve from each script's own location.

| Task | Entry point | Effect |
|---|---|---|
| Development | `development/start-backend-test.ps1` | Starts local test API on 8000; configure `backend/.env.test` first |
| Development | `development/start-flutter-web.ps1` | Chrome on 3000; `-ApiBaseUrl` accepts a host including scheme and port |
| Testing | `testing/identity-postgres.bat` | Requires explicit `TEST_PG_URL`; creates and drops disposable databases on the dedicated local test cluster |
| Release preparation | `deployment/build-production-apk.ps1` | Builds with production API selection; signing still requires review |

## Backend tools

From `backend/`, use `uv run --frozen python -m scripts.<module>`. The flat module names below are also used by tests and operator instructions.

- Debug: `debug.model_imports`, `debug.daily_advice`, `debug.crop_plan` are local examples. `debug.inspect_schema` queries the configured database.
- Database: `download_lgd_dataset` contacts the data provider; `seed_lgd_pincodes`, `backfill_farm_timezones` and `pincode_locations_rls.sql` can change persistent data. Follow the [runbook](../docs/deployment/PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md) only after target review.
- Security and operations: `create_super_admin` writes privileged data; `onboarding_status_report` reads account data. Protect output.
- Testing: `p52_benchmark` seeds disposable data. `backend/scripts/p51_pg_migration_check.ps1` provisions, migrates and removes a temporary PostgreSQL cluster. Use only in an authorized test environment.
- External effects: `ai_smoke_test` can incur charges. `manual_smtp_test --to` sends real email; `send_test_otp --to` initiates recovery and can write challenges. Use owner-controlled recipients and explicit authorization.

`backend/run_migrations.py` is an operational entry point. Do not run it as a startup or discovery check.
