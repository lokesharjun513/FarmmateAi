# Deployment preparation — gated

Phase 7 must pass before Phase 8 Render/Supabase work. No production deployment is certified here.

- Review [backend/render.yaml](../../backend/render.yaml) from the repository root. It selects `backend`, syncs the frozen runtime lock without development tools and starts `app.main:app` on `$PORT`. Validate the Blueprint with Render during the authorized phase. `/health` is the configured liveness probe; monitor `/health/ready` separately.
- Configure PostgreSQL TLS (`sslmode=require` or stronger remotely), pool limits, host/origin allowlists, distinct secrets, HTTPS AI endpoint, weather, contact-bearing Nominatim user agent and the chosen email provider. Use secret storage; supply Firebase Admin credentials as a private file.
- Verify actual target, revision, backup/PITR and restore evidence. Review `backend/app/core/migration_safety.py`. Nonlocal migration approval and exact target confirmation are separate from deployment approval. Never auto-upgrade on startup.
- Confirm always-on scheduler hosting before enabling dispatch; validate outbox retries, monitoring and rollback. Decide admin MFA policy and signing separately.
- Treat the [pincode procedure](PRODUCTION_PINCODE_DEPLOYMENT_RUNBOOK.md) as dataset-specific. Earlier revision IDs describe that change, not the current head. Verify with `uv run --frozen alembic heads` in `backend/`.

[Owner decisions](../reports/FARMATE_AI_WEATHER_FINAL_RELEASE_VERIFICATION.md) · [Monitoring and recovery evidence](../reports/p5/P5.7_MONITORING_BACKUP_RECOVERY_REPORT.md)
