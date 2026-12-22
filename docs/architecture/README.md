# Runtime map

1. Flutter starts in `mobile/lib/main.dart`. Provider state connects feature screens to repositories and HTTP services. The connection gate distinguishes network loss from backend failure; protected local data supports recovery, not unrestricted offline operation.
2. `backend/app/main.py` composes middleware, HTTP routes and lifespan hooks. Trace `/api/v1` from `app/api/v1/router.py` to domain routers, schemas, services and repositories under `app/modules`. The optional admin surface is under `app/admin`.
3. SQLAlchemy binds models through `app/database`; Alembic uses the metadata to manage PostgreSQL revisions. Preserve registration imports even if a linter cannot see their side effects.
4. Persistent scheduler jobs, farm-local dates, reminders and notification outbox delivery share database state. The dispatcher requires production mode and explicit enablement. AI, weather, geocoding, mail and push are separate external boundaries.

See [design history](ARCHITECTURE.md), [timezone contract](INT_02_TIMEZONE_CONTRACT.md) and [weather timestamps](INT_04_WEATHER_TIMESTAMP_CONTRACT.md).
