# Operations and recovery checklist

## Signals

| Signal | Operator response |
|---|---|
| `/health` fails or latency rises | Distinguish process restart, cold start, network failure and application saturation. Check provider events before restarting. |
| `/health` succeeds but `/health/ready` returns 503 | Inspect database reachability, TLS, DNS, pool waits, active connections and capacity. Do not repeatedly restart healthy processes or log connection strings. |
| Scheduler falls behind | Check enablement, instance uptime, job due times and execution outcomes. Compare `scheduled_jobs.next_run_at` with current UTC and `scheduled_job_executions` status counts. Keep manual routes disabled publicly. |
| Delivery backlog | Track `notification_outbox` counts by status, oldest due `scheduled_delivery_at`, `next_retry_at`, stale PROCESSING rows and FAILED growth. Distinguish provider acceptance from device delivery. Check suppressed/unconfigured Firebase before retrying. |
| Auth, errors or latency regress | Correlate sanitized event timestamps, route templates, status, duration and deployment ID. Check rate limits, downstream failures and migrations. Never collect raw user payloads, identifiers, full query strings, GPS, tokens or stack traces with credentials. |

Use approved read-only access and aggregate telemetry. Route incidents to an assigned responder; agree alert thresholds and response times before launch. Existing privacy-filtered logs do not establish a managed structured-log sink, retention, uptime paging or error-reporting service. Test delivery of a synthetic alert and a restart in staging. Confirm free-plan sleep, quotas, database retention and PITR availability with providers. Sleeping web instances cannot guarantee timely reminders. Budget always-on compute and sufficient recovery retention separately.

## Recovery

1. Record incident time, change set, last known healthy revision and affected capabilities. Contain exposure, pause deployment and isolate writers/dispatchers when necessary. Preserve sanitized evidence; notify owners.
2. Before migration, record both backup and database revision. Use a provider snapshot/PITR point and an access-restricted logical archive where appropriate. A custom-format `pg_dump` covers one database; plan separately for roles, managed services, object storage and external configuration. Keep database authentication out of shell history. Verify archive SHA-256 and `pg_restore --list`; neither replaces a restore.
3. Restore into a **new isolated** target, never over the source. Disable schedulers, real email, push and paid providers. Use `pg_restore --exit-on-error` with reviewed ownership/role mapping. Check revision, critical row counts, constraints, indexes, sequences, RLS, role access and representative reads/writes on synthetic data. Record achieved recovery time and recovery point. Require authorization for any real data copy.
4. For application regressions, revert to the last approved Render revision only after checking schema compatibility. For database regressions prefer a reviewed forward repair or provider restore into a separate target with validation and approved cutover. Rehearsed disposable downgrades are not permission to downgrade production. Reconcile writes after the recovery point and avoid duplicate notifications or paid requests.
5. Resume traffic in stages, verify `/health`, readiness, authentication, farm ownership and queue processing. Watch for duplicate scheduling across restarting instances. Record resolution, impact, root cause, corrective actions and owners.

**Provenance:** [P5.7](../reports/p5/P5.7_MONITORING_BACKUP_RECOVERY_REPORT.md) recorded a pre-migration logical backup at `f4a8b2c6d9e1`. The operator/time of the subsequent apply and a verified post-apply backup/PITR point remain outstanding. No fresh persistent-state check was authorized in Phase 7. Agree RTO/RPO, restoration permissions and a production-sized drill before sign-off.
