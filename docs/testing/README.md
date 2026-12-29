# Verification

Run from a clean shell with the [backend dependencies](../../backend/README.md) installed. Keep real credentials and `TEST_PG_URL` out of unit runs. These PowerShell overrides are for isolated checks only, from `backend/`:

```powershell
$env:APP_ENV = 'testing'
$env:DATABASE_URL = 'postgresql+psycopg://localhost:1/p6_test'
$env:JWT_SECRET_KEY = [guid]::NewGuid().ToString('N')
$env:AI_API_URL = 'https://example.invalid'
$env:AI_API_KEY = 'inert'
$env:AI_MODEL = 'mock'
$env:SCHEDULER_ENABLED = 'false'
$env:EMAIL_PROVIDER = 'disabled'
Remove-Item Env:TEST_PG_URL -ErrorAction SilentlyContinue
uv run --frozen alembic heads
uv run --frozen python -m pytest --collect-only -q
uv run --frozen python -m pytest -q app/core/tests/test_migration_safety.py app/modules/ai_engine/tests/test_parser.py tests/test_ai_smoke_test.py
```

Use an isolated checkout without `.env` files for reproducible runs; fallback dotenv values can enable unrelated integrations. For the controlled suite use `uv run --frozen python -m pytest -q -ra -m "not external"`. The external AI probe requires explicit approval. PostgreSQL suites need a separate disposable cluster. Confirm port 55433 is free **before** provisioning a new loopback-only cluster with a unique temporary data directory and ephemeral credentials. Verify `SHOW data_directory` privately. Supply `TEST_PG_URL` through the process environment using the `postgresql` scheme, loopback address, explicit 55433 port and `postgres` maintenance database without query options. Never reuse a persistent cluster even if the port matches. Stop only the newly provisioned cluster after testing.

From `mobile/` after `flutter pub get`:

```powershell
flutter analyze --no-pub
flutter test --no-pub test/api_config_test.dart test/localization_coverage_test.dart test/weather_condition_resolver_test.dart
```

Record skipped tests, device and platform coverage, failures and environment differences in [Phase 7](../reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md).
