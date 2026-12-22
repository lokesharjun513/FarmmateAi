# Database integrity and performance

## Disposable PostgreSQL 18.6

Two independent loopback clusters were initialized in new private directories with random credentials, SCRAM authentication and verified `data_directory`. Neither used the application's dotenv files. Stand-in roles `anon`, `authenticated` and `service_role` were created without login. PostgreSQL-backed regression fixtures use a different disposable cluster on 55433.

- Empty to head, downgrade to `f4a8b2c6d9e1`, then upgrade to `a1b2c3d4e5f6` succeeded twice. This does not certify arbitrary historical downgrades. Existing Alembic revisions were not edited.
- 30 public tables including `alembic_version`; 29 with RLS, only the migration marker without. No direct table grants reported for the three stand-in roles. Local role simulation does not prove hosted defaults, API exposure, inherited grants or owner privileges in Supabase.
- Catalog totals: 31 foreign keys, 20 check constraints, 15 unique constraints, 30 primary keys and 132 indexes. The separate `ai_workflows` model appears only when explicitly importing the dormant workflow module; no active migration or runtime route was identified for it. Do not create tables automatically. Resolve its intended use before enabling it.
- Custom-format `pg_dump`, restore with `pg_restore --exit-on-error` into a second **empty** database, matching all 31 public table counts including a synthetic restore probe, sentinel value and migration head. SHA-256 matched before and after restore. Second archive: `884fdabe92caaf06ce6bed68f6ec9e17f086cfb8f2f75d54655f7cc0e5b232fb`. No persistent backup was examined or modified. First `pg_ctl` shutdown exceeded its default wait; subsequent status confirmed stopped. Second shutdown succeeded with a longer bound.

## Reproducible dashboard exercise

Use the isolated `backend/` copy with the frozen dev lock. Initialize an empty disposable database through guarded migrations, confirm its data directory and use `python -m scripts.p52_benchmark` with `--size medium --requests 30 --concurrency 1,5,10 --output <private-json-file>` and a credential-free local `--database-url` using separately supplied ephemeral authentication. The script **truncates** fixture data. Never run against an existing application database.

In-process ASGI, 5 farms, 10 crop seasons, 300 activities, 50 notifications, 20 chat messages, mocked AI/weather. Other tests/builds were running on the machine. These results measure a loaded host, not provider latency or Render capacity.

| Measurement | Run 1 | Run 2 |
|---|---:|---:|
| Cold / warm SQL count | 8 / 8 | 8 / 8 |
| Cold / warm ms | 3293.71 / 74.24 | 3190.16 / 66.89 |
| p95 ms at 1 | 173.08 | 73.29 |
| p95 ms at 5 | 3450.93 | 1181.05 |
| p95 ms at 10 | 3450.94 | 1946.69 |
| Errors at these levels | 0 | 0 |
| Checkouts / checkins / outstanding | 96 / 96 / 0 | 96 / 96 / 0 |

Query count matches the [P5 medium result](../p5/P5.2_PERFORMANCE_BENCHMARK_RESULTS.md). Cold and warm latency exceeded the earlier measurements. Retest on an idle, fixed host and vary dataset size before asserting a regression or improvement. No query-growth or throughput guarantee follows from one size. Verify the deployment pool budget and downstream deadlines under staging load.

## Final repeat after fixes

A third independent PostgreSQL 18.6 cluster passed fresh upgrade, downgrade, re-upgrade, production-mode smoke, backup and restoration of all 31 relations including the probe, and clean shutdown. RLS, role and constraint counts matched the earlier runs. Final dump SHA-256: `3cb6001e79dc8d389b54205c2618abf7ba991094a622707b57529462b1b32c2e`.

Cold and warm requests each issued eight queries, taking 3,918.68 and 125.70 ms respectively. At concurrency 1, 5 and 10, p95 was 166.24, 844.45 and 1,142.68 ms, with zero errors. All 96 pool checkouts were returned, with 10 in use at peak.

The first two runs returned null working-set samples. After typing the Windows process handle and counters explicitly, the final benchmark measured 73.7 MiB at start, 128.7 MiB after seeding and 136.2 MiB at end. These are snapshots, not peak usage or a leak test. Mobile frame timing, secure-storage cost, large timelines, battery and resident memory still require [device evidence](DEVICE_ACCEPTANCE.md).

See the [operations runbook](../../operations/P7_RECOVERY.md) for alerting, database recovery, backup provenance and restart gates.
