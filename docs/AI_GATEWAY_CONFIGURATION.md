# FarmMate AI gateway configuration

`farmmate-auto` is a local routing name. The backend resolves it to an eligible, discovered model for each attempt. No upstream model ID is required to start. An empty Combo makes AI unavailable; it does not change the rest of the API.

## Register a provider

Use `backend/.env.example` for field names. Put credentials only in the ignored local environment or deployment secret store. Example for a disabled third provider:

```dotenv
AI_MODEL=farmmate-auto
AI_FREE_ONLY=true
AI_PROVIDER_3_NAME=example
AI_PROVIDER_3_URL=https://provider.example/v1
AI_PROVIDER_3_ENABLED=false
AI_PROVIDER_3_APPROVED=false
AI_PROVIDER_3_FREE_TIER_VERIFIED=false
AI_PROVIDER_3_MAX_CONCURRENT=2
AI_PROVIDER_3_MODEL_CONCURRENT=1
```

1. Supply `AI_PROVIDER_3_KEY` privately. Set `URL` to the provider's HTTPS OpenAI-compatible base, including its version. No query, embedded credentials, API key in the path or redirect. The adapter appends `/models` and `/chat/completions`. Verify domain ownership independently.
2. Use a positive number (gaps allowed) and a unique, stable name. `API_URL` and `API_KEY` are aliases for `URL` and `KEY` under the same prefix. Conflicts, duplicate credentials or endpoints, invalid limits and unknown numbered fields fail validation. Missing required values on enabled providers exclude them locally and prevent production startup. Disable unused providers explicitly.
3. Record account/project, terms version, commercial use, retention/training, privacy, data location, deletion rights, free-tier restrictions, billing controls, limits and review date outside the secret store. **Do not approve using past usage, a model name or a successful response as evidence.** Use only free accounts without automatic paid spillover.
4. Set `ENABLED=true` and restart in an isolated environment. Approval flags seed *new* provider rows only. Use the protected gateway page to approve or revoke existing rows. Both approval and free-tier verification are required even for discovery. A changed URL clears approvals; for an account/key change revoke first, then re-verify. `ENABLED=false` plus restart prevents dispatch even with old membership.
5. A model also needs explicit free inventory evidence (`free: true` or verified zero input/output pricing) or inclusion in `FREE_MODELS`, a comma-separated list of exact, case-sensitive, independently verified IDs. Positive/contradictory prices veto an allowlist. With untrustworthy inventory, leave the provider unapproved. Unknown pricing and `:free` alone do not qualify. A nonzero reported completion cost or HTTP 402 suspends the provider; investigate the account before reset.
6. Configure provider `RPM`, `TPM`, `RPD` as positive integers below account limits. Missing limits are unknown, not evidence of capacity. Defaults are two simultaneous calls per provider, one per model. Quotas are shared across the provider's model IDs and synthetic completions. Use one process. Restrict upstream billing independently.
7. Refresh discovery, run due benchmarks and inspect per-language evidence before allowing users. Keep the verification environment isolated from farmer traffic: a passing result can immediately create membership. Disable unsuitable models. Test removal, invalidation and one successful exchange per language before rollout.

Numbered configuration takes precedence. Without it the complete `AI_API_URL` / `AI_API_KEY` / `AI_MODEL` trio is parsed as a migration input. It cannot force a direct upstream request. Migrate to numbered settings before enabling traffic.

## Controls and defaults

All settings below use the `AI_` prefix. Time values are seconds unless indicated.

| Setting | Default / meaning |
|---|---|
| `MODEL`, `ROUTING_STRATEGY`, `FREE_ONLY` | `farmmate-auto`, `adaptive_round_robin`, `true`; paid routing is unsupported |
| `GATEWAY_BACKGROUND_ENABLED`, `AUTO_DISCOVERY`, `AUTO_BENCHMARK` | true; automatic maintenance disabled in tests. Disabling background work does not disable manual admin actions or valid cached routes. |
| `MODEL_REFRESH_HOURS`, `BENCHMARK_INTERVAL_HOURS` | 6, 24 |
| `BENCHMARK_MAX_MODELS_PER_RUN`, `BENCHMARK_MAX_DAILY_CALLS` | 5, 90 across providers, UTC day |
| `TEMPERATURE`, `MAX_TOKENS` | 0.2, 2500; callers can request another budget subject to known model limits |
| `TEMPERATURE_ENABLED`, `MAX_TOKENS_FIELD` | true, `max_tokens`; per-provider `TEMPERATURE_ENABLED`, `TOKEN_FIELD` (`max_tokens` or `max_completion_tokens`) and optional `REASONING_EFFORT` adapt the payload |
| `CONNECT_TIMEOUT`, `ATTEMPT_TIMEOUT`, `REQUEST_TIMEOUT`, `TOTAL_TIMEOUT` | 5, 12, 30, 55; the smaller of the last two bounds the entire request |
| `MAX_ATTEMPTS`, `MAX_CONCURRENT_REQUESTS`, `MAX_QUEUE_SIZE`, `QUEUE_TIMEOUT` | 3, 10, 50, 5 |
| `CIRCUIT_BREAKER_ENABLED`, `FAILURE_THRESHOLD`, `MODEL_COOLDOWN` | true, 3, 60; mandatory auth, pricing and rate-limit blocks still apply |
| `GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS`, `GATEWAY_METRICS_RETENTION_DAYS` | 60, 14 |

For a missing model, check registration, approvals, discovery time, cost evidence, text capability, enabled state, latest unexpired language result, output/context limits, capacity and circuits, in that order. Do not bypass a refusal or relax the free-only gate to restore service.
