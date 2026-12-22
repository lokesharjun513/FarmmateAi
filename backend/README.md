# FarmMate API

Python 3.14, FastAPI, SQLAlchemy, Alembic, PostgreSQL and uv. Run these commands **inside `backend/`**. The working directory matters for dotenv loading and imports.

```powershell
uv sync --frozen
if (!(Test-Path .env.test)) { Copy-Item .env.test.example .env.test }
```

## Configure local development

Use a dedicated loopback PostgreSQL instance and role, separate from persistent FarmMate data. For a new disposable database, have the local operator create a database such as `farmmate_dev_test` owned by that role on a non-default port. Set `DATABASE_URL` using the `postgresql+psycopg` driver, explicit loopback host, port and database. Check the actual target and credentials privately. For an authorized **empty disposable** target only, `APP_ENV=test` and `uv run --frozen alembic upgrade head` initialize the schema. This writes data; `uv run --frozen alembic heads` only inspects the revision graph.

| Setting | Purpose |
|---|---|
| `APP_ENV` | Export `test` before startup to read `.env.test` then `.env`. Process variables win. `testing` is the pytest mode; it does not select `.env.test`. |
| `JWT_SECRET_KEY`, `JWT_ALGORITHM` | Private signing secret and algorithm. Generate unique secrets for each environment. |
| `AI_API_URL`, `AI_API_KEY`, `AI_MODEL` | Required nonempty settings. Use an invalid provider domain and dummy values for isolated checks. |
| `WEATHERAPI_API_KEY`, `NOMINATIM_USER_AGENT` | Weather access and geocoder identification |
| `EMAIL_PROVIDER`, `BREVO_API_KEY`, `EMAIL_FROM`, `SMTP_*` | Delivery configuration. Test modes disable delivery through the application. |
| `FIREBASE_SERVICE_ACCOUNT_KEY_PATH` | Private Admin credential mount for authorized push delivery |
| `SCHEDULER_ENABLED`, `ADMIN_ENABLED` | Explicit opt-ins; keep off for local smoke tests. Admin requires a distinct `ADMIN_SESSION_SECRET`. |

Review [settings](app/core/config.py) for validation and defaults. Never assume an existing `.env` is local. Clear inherited service variables in the development shell before selecting local configuration.

```powershell
$env:APP_ENV = 'test'
uv run --frozen uvicorn app.main:app --reload --port 8000
```

`/health` checks liveness; `/health/ready` queries the database. Interactive docs at `/docs` are disabled in production. API registration starts at `app/api/v1/router.py`; `app/database/models.py` registers SQLAlchemy relationships. Scheduler state is persisted in PostgreSQL.

[Tests](../docs/testing/README.md) · [Operator tools](../scripts/README.md) · [Deployment preparation](../docs/deployment/README.md)
