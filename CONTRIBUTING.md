# Contributing

1. Read the [documentation index](docs/README.md) and check `git status --short` before editing. Keep work focused and preserve local changes.
2. Keep domain behavior in services, data access in repositories and HTTP contracts in routers and schemas. Register new models with `backend/app/database/models.py` and review Alembic discovery. Add forward revisions; never rewrite applied history.
3. Follow the existing Flutter feature structure and Provider ownership. Check routing, accessibility, English/Telugu/Hindi strings, light/dark/system appearance, session isolation and reconnect behavior.
4. Run [targeted checks](docs/testing/README.md) and `git diff --check`. Include commands, outcomes, skipped checks, migration impact and recovery steps in review notes.
5. Keep `backend/uv.lock` and `mobile/pubspec.lock` with their manifests. Review generated native registration changes separately. Never include configuration secrets, database copies or unredacted device evidence.

Keep historical verification in `docs/reports/`; document new acceptance against a specific revision and environment.
