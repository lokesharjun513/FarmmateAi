"""Single-event-loop Combo router. No await between candidate choice and reservation."""

import asyncio
import json
import logging
import time
from collections import defaultdict
from dataclasses import dataclass, replace
from uuid import uuid4

from app.core.config import settings
from app.database.session import SessionLocal

from . import repository as repo
from .adapter import ChatResult, OpenAICompatibleAdapter, completion_model_id
from .eligibility import detect_language, model_has_free_evidence
from .errors import (
    AVAILABILITY_HOLDS,
    GatewayError,
    GatewayInvalidResponseError,
    GatewayNoEligibleModelsError,
    GatewaySafetyRefusalError,
    GatewayTimeoutError,
)
from .maintenance import Maintenance
from .privacy import sanitize_outbound
from .routing import (
    CircuitBreaker,
    ConcurrencyGate,
    ModelStats,
    Quota,
    SmoothWeightedRoundRobin,
)

log = logging.getLogger(__name__)


@dataclass(frozen=True)
class GatewayResult(ChatResult):
    provider_name: str = ""
    attempts: int = 1
    fallback_used: bool = False
    qualified_id: str = ""
    # Sanitized per-attempt execution metadata (populated only when the
    # caller supplies a collector, e.g. Admin Playground inspector).
    attempt_history: tuple = ()


class ComboGateway(Maintenance):
    def __init__(
        self,
        providers,
        *,
        config=settings,
        adapters=None,
        session_factory=SessionLocal,
        combo_name="farmmate-auto",
    ):
        self.cfg = config
        self.combo_name = combo_name
        self.providers = {
            p.name: replace(p, max_concurrent=min(2, p.max_concurrent))
            if p.name in ("freeai", "gemini")
            or p.api_url.startswith("https://www.freeai.com/")
            or p.api_url.startswith("https://generativelanguage.googleapis.com/")
            else p
            for p in providers
            if p.enabled and p.api_key
        }
        self.adapters = (
            adapters
            if adapters is not None
            else {
                n: OpenAICompatibleAdapter(
                    p,
                    connect_timeout=config.AI_CONNECT_TIMEOUT,
                    max_connections=p.max_concurrent + 1,
                )
                for n, p in self.providers.items()
            }
        )
        self.sessions = session_factory
        self._gate = ConcurrencyGate(
            max_concurrent=config.AI_MAX_CONCURRENT_REQUESTS,
            max_queue=config.AI_MAX_QUEUE_SIZE,
            queue_timeout=config.AI_QUEUE_TIMEOUT,
        )
        self._provider_breakers = defaultdict(self.breaker)
        self.models = defaultdict(self.breaker)
        self.stats = defaultdict(ModelStats)
        self.quota = {n: Quota(p) for n, p in self.providers.items()}
        self.wrr = defaultdict(SmoothWeightedRoundRobin)
        self.aliases = {}
        self.suspended = set()
        self.removed = set()
        self.restored = set()
        self._cache = None
        self.version = 0
        self.cache_lock = asyncio.Lock()
        self.refresh_lock = asyncio.Lock()
        self.bench_lock = asyncio.Lock()
        self.last_refresh = {}
        self.tasks = set()
        self.calls = 0

    def breaker(self):
        return CircuitBreaker(
            failure_threshold=self.cfg.AI_FAILURE_THRESHOLD,
            cooldown_seconds=self.cfg.AI_MODEL_COOLDOWN,
        )

    async def _run_db(self, fn):
        def run():
            with self.sessions() as db:
                result = fn(db)
                db.commit()
                return result

        return await asyncio.to_thread(run)

    def _invalidate_members(self):
        self.version += 1
        self._cache = None

    async def _get_members(self, *, synthetic: bool = False):
        if synthetic:
            # Playground context: fresh candidate facts (no benchmark or
            # combo-link requirement); production cache is untouched.
            return await self._run_db(
                lambda db: repo.load_synthetic_candidates(db)
            )
        async with self.cache_lock:
            while self._cache is None or self.cache_until < time.monotonic():
                revision = self.version
                try:
                    rows = await self._run_db(
                        lambda db: repo.load_combo_members(db, self.combo_name)
                    )
                except Exception:  # noqa: BLE001 - fail closed without exposing DB errors
                    raise GatewayError("Registry unavailable") from None
                if revision != self.version:
                    continue
                self._cache = rows
                self.cache_until = time.monotonic() + 15
            return self._cache

    def alias(self, m, lang):
        alias = (
            self.aliases.get(m.qualified_id)
            or m.aliases.get(lang)
            or next((a for a in m.aliases.values() if a), None)
            or m.upstream_model_id
        )
        return m.provider_name + "::" + completion_model_id(m.destination, alias)

    def restore(self, key, state, breaker):
        if key in self.restored:
            return
        self.restored.add(key)
        remaining = state.get("recover_at", 0) - time.time()
        if remaining > 0:
            breaker.force_open(remaining)
        if key in self.quota:
            self.quota[key].blocked_until = max(
                self.quota[key].blocked_until, state.get("blocked_until", 0)
            )

    def choose(
        self, members, lang, tried, estimate, prompt_size, busy=None, *, synthetic=False
    ):
        groups = defaultdict(dict)
        weights = {}
        for m in members:
            name = m.provider_name
            p = self.providers.get(name)
            if (
                not p
                or p.api_url != m.destination
                or name not in self.adapters
                or name in self.suspended
                or m.qualified_id in self.removed
                # Privacy boundary: synthetic_only providers (e.g. Gemini
                # Free Tier) must never receive production farmer traffic,
                # regardless of approval flags. Benchmarks call invoke()
                # directly with synthetic prompts and are unaffected. The
                # synthetic Playground context (synthetic=True) is the only
                # generate-path context allowed to use them, and it only
                # ever sends sanitized synthetic test prompts.
                or (
                    not synthetic
                    and getattr(p, "inference_scope", "production") != "production"
                )
            ):
                continue
            if not model_has_free_evidence(
                p, m.upstream_model_id, m.state.get("free_evidence")
            ):
                continue
            if (m.context_limit and prompt_size >= m.context_limit) or (
                not synthetic and m.expires.get(lang, 0) <= time.time()
            ):
                continue
            key = self.alias(m, lang)
            if key in tried or m.qualified_id in tried:
                continue
            self.restore(name, m.provider_state, self._provider_breakers[name])
            self.restore(key, m.state, self.models[key])
            if (
                not self._provider_breakers[name].ready()
                or not self.models[key].ready()
            ):
                continue
            ps, ms = self.stats[name], self.stats[key]
            quota = self.quota[name]
            fraction = quota.remaining(prompt_size if quota.input_only else estimate)
            if fraction <= 0:
                continue
            if ps.inflight >= p.max_concurrent or ms.inflight >= p.model_concurrent:
                if busy is not None:
                    busy.add(name)
                continue
            weights[name] = ps.weight(
                base_weight=(0.25 + 0.75 * fraction) / (1 + ps.inflight),
                benchmark_confidence=1,
            )
            confidence = 1.0 if synthetic else 0.7 + 0.1 * len(m.languages)
            w = ms.weight(
                base_weight=max(0.01, m.scores.get(lang, 0.5)) / (1 + ms.inflight),
                benchmark_confidence=confidence,
            )
            groups[name][m.qualified_id] = (m, w)
        name = self.wrr[lang].pick(weights)
        if name:
            group = groups[name]
            selected = self.wrr[name, lang].pick({k: v[1] for k, v in group.items()})
            return group[selected][0]

    def options(self, p, limit, temp, timeout):
        return {
            "temperature": self.cfg.AI_TEMPERATURE if temp is None else temp,
            "max_tokens": limit,
            "timeout": timeout,
            "include_temperature": p.temperature_enabled
            and self.cfg.AI_TEMPERATURE_ENABLED,
            "max_tokens_field": p.token_field or self.cfg.AI_MAX_TOKENS_FIELD,
        }

    async def invoke(self, name, model, messages, limit, temp, timeout):
        try:
            async with asyncio.timeout(timeout):
                result = await self.adapters[name].chat(
                    model_id=model,
                    messages=messages,
                    **self.options(self.providers[name], limit, temp, timeout),
                )
                if result.refused:
                    raise GatewaySafetyRefusalError("Safety refusal")
                return result
        except TimeoutError:
            raise GatewayTimeoutError("Attempt expired") from None
        except TypeError, AttributeError, ValueError, OverflowError, RecursionError:
            raise GatewayInvalidResponseError("Malformed completion") from None

    async def generate(
        self,
        *,
        system_prompt,
        user_prompt,
        language=None,
        temperature=None,
        max_tokens=None,
        synthetic: bool = False,
        history: list[dict] | None = None,
        only_qualified_id: str | None = None,
        attempt_history: list[dict] | None = None,
    ):
        """Production path by default. ``synthetic=True`` is the separately
        authorized Admin Playground context: same routing/fallback engine,
        sanitized multi-turn history, no benchmark requirement, and
        ``synthetic_only`` providers permitted (prompts are synthetic test
        prompts only). Production callers never set these flags."""
        start = time.monotonic()
        deadline = start + min(self.cfg.AI_REQUEST_TIMEOUT, self.cfg.AI_TOTAL_TIMEOUT)
        lang = {"English": "en", "Telugu": "te", "Hindi": "hi"}.get(
            language, language or detect_language(user_prompt)
        )
        event = {
            "request_id": uuid4().hex,
            "combo_name": self.combo_name,
            "attempt_number": 0,
        }
        try:
            async with asyncio.timeout_at(deadline):
                await self._gate.acquire(deadline)
                try:
                    event["queue_duration_ms"] = round(
                        (time.monotonic() - start) * 1000, 1
                    )
                    safe_system, safe_user = sanitize_outbound(system_prompt, user_prompt)
                    if history:
                        messages = [{"role": "system", "content": safe_system}] + [
                            {
                                "role": h["role"],
                                "content": sanitize_outbound("", h["content"])[1],
                            }
                            for h in history
                        ]
                    else:
                        messages = [
                            {"role": "system", "content": safe_system},
                            {"role": "user", "content": safe_user},
                        ]
                    return await self.execute(
                        messages,
                        lang,
                        max_tokens or self.cfg.AI_MAX_TOKENS,
                        temperature,
                        start,
                        deadline,
                        event,
                        synthetic=synthetic,
                        only_qualified_id=only_qualified_id,
                        attempt_history=attempt_history,
                    )
                finally:
                    self._gate.release()
        except (TimeoutError, GatewayError) as exc:
            error = (
                exc
                if isinstance(exc, GatewayError)
                else GatewayTimeoutError("Deadline expired")
            )
            log.warning(
                json.dumps(
                    {
                        **event,
                        "error_category": error.category,
                        "request_duration_ms": round(
                            (time.monotonic() - start) * 1000, 1
                        ),
                    }
                )
            )
            raise error from None

    async def execute(
        self,
        messages,
        lang,
        limit,
        temp,
        start,
        deadline,
        event,
        *,
        synthetic: bool = False,
        only_qualified_id: str | None = None,
        attempt_history: list[dict] | None = None,
    ):
        tried = set()
        prompt_size = sum(len(m["content"].encode()) for m in messages) + 32
        last = GatewayNoEligibleModelsError("No eligible model")
        queue_deadline = min(deadline, start + self.cfg.AI_QUEUE_TIMEOUT)
        for attempt in range(1, self.cfg.AI_MAX_ATTEMPTS + 1):
            while True:
                rows = await self._get_members(synthetic=synthetic)
                if only_qualified_id:
                    rows = [r for r in rows if r.qualified_id == only_qualified_id]
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise GatewayTimeoutError("Insufficient time")
                changed = self._gate.capacity_changed
                busy = set()
                m = self.choose(
                    rows, lang, tried, prompt_size + limit, prompt_size, busy,
                    synthetic=synthetic,
                )
                if m or not busy or attempt > 1:
                    break
                await self._gate.wait_for_provider(changed, queue_deadline)
            if not m:
                break
            name = m.provider_name
            key = self.alias(m, lang)
            tried.update((m.qualified_id, key))
            ps, ms = self.stats[name], self.stats[key]
            pb, mb = self._provider_breakers[name], self.models[key]
            pb.allow_request()
            mb.allow_request()
            ps.inflight += 1
            ms.inflight += 1
            quota = self.quota[name]
            reservation = quota.reserve(prompt_size if quota.input_only else prompt_size + limit)
            began = time.monotonic()
            if attempt == 1:
                event["queue_duration_ms"] = round((began - start) * 1000, 1)
            result = error = None
            try:
                result = await self.invoke(
                    name,
                    m.upstream_model_id,
                    messages,
                    min(
                        limit,
                        m.output_limit or limit,
                        (m.context_limit or prompt_size + limit) - prompt_size,
                    ),
                    temp,
                    min(remaining, self.cfg.AI_ATTEMPT_TIMEOUT),
                )
                quota.record_usage(reservation, result)
                if result.returned_model:
                    self.aliases[m.qualified_id] = result.returned_model
                    self.stats.setdefault(self.alias(m, lang), ms)
                    self.models.setdefault(self.alias(m, lang), mb)
                for stats, breaker in ((ps, pb), (ms, mb)):
                    stats.record_success(
                        result.latency_ms, result.returned_model, time.monotonic()
                    )
                    if breaker.state != breaker.OPEN:
                        breaker.record_success()
            except GatewayError as exc:
                last = error = exc
                self.fail(name, key, m.qualified_id, exc)
            finally:
                ps.inflight -= 1
                ms.inflight -= 1
                pb.cancel_probe()
                mb.cancel_probe()
                self._gate.notify_capacity()
            elapsed = round((time.monotonic() - began) * 1000, 1)
            usage = {
                field: getattr(result, field, None)
                for field in (
                    "returned_model",
                    "finish_reason",
                    "prompt_tokens",
                    "completion_tokens",
                    "reasoning_tokens",
                    "reported_cost",
                )
            }
            usage["completion_model_id"] = completion_model_id(
                m.destination, m.upstream_model_id
            )
            event.update(
                provider_name=name,
                requested_model=m.upstream_model_id,
                qualified_id=m.qualified_id,
                attempt_number=attempt,
                request_duration_ms=round((time.monotonic() - start) * 1000, 1),
                provider_duration_ms=elapsed,
                http_status=error.status_code if error else 200,
                error_category=error.category if error else None,
                fallback_used=attempt > 1,
                circuit_state=[pb.state, mb.state],
                upstream_error=error.upstream if error else None,
                **usage,
            )
            log.info(json.dumps(event))
            if attempt_history is not None:
                attempt_history.append(
                    {
                        "attempt_number": attempt,
                        "provider_name": name,
                        "qualified_id": m.qualified_id,
                        "requested_model": m.upstream_model_id,
                        "completion_model_id": usage["completion_model_id"],
                        "returned_model": usage["returned_model"],
                        "finish_reason": usage["finish_reason"],
                        "prompt_tokens": usage["prompt_tokens"],
                        "completion_tokens": usage["completion_tokens"],
                        "reasoning_tokens": usage["reasoning_tokens"],
                        "provider_duration_ms": elapsed,
                        "http_status": error.status_code if error else 200,
                        "error_category": error.category if error else None,
                        "fallback_used": attempt > 1,
                    }
                )
            await self.persist(
                m, key, lang, error, elapsed, usage,
                source="playground" if synthetic else "runtime",
            )
            if result:
                return GatewayResult(
                    **{
                        **vars(result),
                        "requested_model": m.upstream_model_id,
                        "completion_model_id": usage["completion_model_id"],
                    },
                    provider_name=name,
                    attempts=attempt,
                    fallback_used=attempt > 1,
                    qualified_id=m.qualified_id,
                    attempt_history=tuple(attempt_history or ()),
                )
            if error.category in (
                "invalid_request",
                "safety_refusal",
                "payment_required",
            ):
                break
        raise last

    def fail(self, name, key, qid, error):
        category = error.category
        if category in ("safety_refusal", "invalid_request"):
            return
        pb, mb = self._provider_breakers[name], self.models[key]
        self.stats[key].record_failure()
        if category == "rate_limit":
            delay = error.retry_after or self.cfg.AI_MODEL_COOLDOWN
            self.quota[name].blocked_until = max(
                self.quota[name].blocked_until, time.time() + delay
            )
            pb.force_open(delay)
        elif category in ("authentication", "payment_required"):
            self.suspended.add(name)
            pb.force_open(self.cfg.AI_MODEL_COOLDOWN)
        elif category == "model_not_found" or category in AVAILABILITY_HOLDS:
            self.removed.add(qid)
        elif self.cfg.AI_CIRCUIT_BREAKER_ENABLED:
            mb.record_failure()
            if category in ("server", "connection", "timeout"):
                self.stats[name].record_failure()
                pb.record_failure()

    def health(self, name, key):
        def state(b):
            return {
                "observed_at": time.time(),
                "circuit": b.state,
                "recover_at": time.time()
                + max(0, b.current_cooldown - time.monotonic() + b.opened_at)
                if b.opened_at
                else 0,
            }

        q = self.quota[name]
        return {
            **state(self._provider_breakers[name]),
            "blocked_until": q.blocked_until,
            "rpm": q.cfg.rpm,
            "tpm": q.cfg.tpm,
            "rpd": q.cfg.rpd,
        }, state(self.models[key])

    async def persist(self, m, key, lang, error, elapsed, usage, *, source="runtime"):
        category = error.category if error else None
        provider_state, model_state = self.health(m.provider_name, key)

        def save(db):
            p = db.get(repo.AIProvider, m.provider_id, with_for_update=True)
            model = db.get(repo.AIModel, m.model_id, with_for_update=True)
            repo.update_health(p, model, provider_state, model_state)
            if category in ("authentication", "payment_required"):
                repo.suspend_provider(db, p.name, error_category=category)
                p.approved = False
            if error:
                repo.record_model_error(model, error)
            if not error:
                model.last_verified_at = repo.utcnow()
            model.model_metadata = {
                **(model.model_metadata or {}),
                "last_usage": usage,
            }
            repo.record_metric(
                db,
                model_id=model.id,
                provider_id=p.id,
                language=lang,
                success=not error,
                latency_ms=elapsed,
                error_category=category,
                source=source,
            )
            if (
                category in ("authentication", "payment_required", "model_not_found")
                or category in AVAILABILITY_HOLDS
            ):
                repo.sync(db, self.combo_name)

        try:
            await self._run_db(save)
        except Exception:  # noqa: BLE001 - never replay a completion on telemetry failure
            log.warning("ai_gateway metric unavailable")
        if category in AVAILABILITY_HOLDS:
            self._invalidate_members()
        if category == "model_not_found" and self.cfg.AI_AUTO_DISCOVERY:
            self.schedule(m.provider_name)

    def reset_provider_circuit(self, name):
        """Clear all in-process recovery blocks for one provider on operator request."""
        self.suspended.discard(name)
        prefix = name + "::"
        for k, b in [(name, self._provider_breakers[name]), *self.models.items()]:
            if k == name or k.startswith(prefix):
                b.reset()
        if name in self.quota:
            self.quota[name].blocked_until = 0.0
        self.restored.difference_update(
            {k for k in self.restored if k == name or k.startswith(prefix)}
        )
        self.removed.difference_update(
            {k for k in self.removed if k.startswith(prefix)}
        )
        self._invalidate_members()

    async def check_connectivity(self, name: str, timeout: float = 5.0) -> dict:
        """Bounded, read-only reachability probe for one configured provider.

        Uses GET /models with the configured bearer credential only. It never
        sends farmer information, creates completions, changes approvals,
        verifies free-tier status or mutates model inventory.
        """
        adapter = self.adapters.get(name)
        if adapter is None:
            return {"status": "unconfigured", "error_category": "credentials_or_disabled"}
        bounded = max(1.0, min(timeout, 10.0))
        try:
            async with asyncio.timeout(bounded):
                await adapter.list_models(timeout=bounded)
            return {"status": "reachable", "error_category": None}
        except (
            GatewayError,
            TimeoutError,
            ValueError,
            TypeError,
            RecursionError,
        ) as exc:
            return {
                "status": "unreachable",
                "error_category": getattr(exc, "category", "connection"),
                "retry_after": getattr(exc, "retry_after", None),
            }

    def snapshot(self):
        return {
            "active_requests": self._gate.active,
            "queue_depth": self._gate.queued,
            "benchmark_calls_today": self.calls,
            "providers": {
                n: {
                    "circuit": self._provider_breakers[n].state,
                    "active": self.stats[n].inflight,
                    "rpm": q.cfg.rpm,
                    "tpm": q.cfg.tpm,
                    "rpd": q.cfg.rpd,
                    "used_today": q.daily,
                    "blocked_until": q.blocked_until,
                }
                for n, q in self.quota.items()
            },
            "stats": {k: vars(s).copy() for k, s in self.stats.items()},
        }

    async def reload_configuration(self) -> dict:
        """Securely re-read numbered provider env vars and rebuild adapters.

        Authorized only through the audited Admin Portal reload action.
        DB approval flags remain authoritative; no credentials are logged or
        returned. Newly configured or changed providers are marked due for
        metadata-only discovery on the next initialize/discover cycle.
        """
        import os

        from app.core.config import _parse_numbered_providers

        env = dict(os.environ)
        # Outside test environments, re-read the .env file fresh so edits made
        # after startup (new key/base URL/provider block) take effect without a
        # process restart. File values win for AI_PROVIDER_* and stale preloaded
        # entries absent from the file are dropped. In test/testing, os.environ
        # (set by conftest/monkeypatch) remains authoritative.
        if env.get("APP_ENV", "development") not in ("test", "testing"):
            from dotenv import dotenv_values

            from app.core.config import PLATFORM_ENV_KEYS

            # Platform-injected variables (present before dotenv preload)
            # always win over the local file; file values fill the rest and
            # stale preloaded entries absent from the file are dropped.
            platform = {
                k: env[k]
                for k in PLATFORM_ENV_KEYS
                if k.startswith("AI_PROVIDER_") and k in env
            }
            for key in [k for k in env if k.startswith("AI_PROVIDER_")]:
                env.pop(key, None)
            for key, value in dotenv_values(".env").items():
                if key.startswith("AI_PROVIDER_") and value is not None:
                    env[key] = value
            env.update(platform)
        providers, warnings = _parse_numbered_providers(env)
        if warnings and getattr(self.cfg, "is_production", False):
            raise ValueError("Incomplete enabled provider configuration")
        active = [
            replace(p, max_concurrent=min(2, p.max_concurrent))
            if p.name in ("freeai", "gemini")
            or p.api_url.startswith("https://www.freeai.com/")
            or p.api_url.startswith("https://generativelanguage.googleapis.com/")
            else p
            for p in providers
            if p.enabled and p.api_key
        ]
        previous = self.providers
        names = {p.name for p in active}
        by_name = {p.name: p for p in active}
        changed = sorted(
            name
            for name in set(previous) | names
            if name not in previous
            or name not in by_name
            or previous[name].api_url != by_name[name].api_url
            or previous[name].discovery_enabled != by_name[name].discovery_enabled
            or getattr(previous[name], "inference_scope", "production")
            != getattr(by_name[name], "inference_scope", "production")
            or (previous[name].api_key.get_secret_value() if previous[name].api_key else None)
            != (by_name[name].api_key.get_secret_value() if by_name[name].api_key else None)
        )
        old_adapters = {
            name: adapter
            for name, adapter in self.adapters.items()
            if name not in names
            or name in changed
        }
        self.providers = {p.name: p for p in active}
        self.adapters = {
            p.name: OpenAICompatibleAdapter(
                p,
                connect_timeout=getattr(self.cfg, "AI_CONNECT_TIMEOUT", 5.0),
                max_connections=p.max_concurrent + 1,
            )
            for p in active
        }
        self.quota = {n: Quota(p) for n, p in self.providers.items()}
        self._provider_breakers = defaultdict(self.breaker)
        self.models = defaultdict(self.breaker)
        self.stats = defaultdict(ModelStats)
        self.suspended.clear()
        self.removed.clear()
        self.restored.clear()
        self.last_refresh.clear()
        self._invalidate_members()
        await asyncio.gather(
            *(a.aclose() for a in old_adapters.values()), return_exceptions=True
        )
        log.info("ai_gateway configuration reloaded providers=%s", sorted(names))
        return {"providers": sorted(names), "changed": changed, "warnings": list(warnings)}

    async def aclose(self):
        pending = list(self.tasks)
        for t in pending:
            t.cancel()
        await asyncio.gather(*pending, return_exceptions=True)
        await asyncio.gather(
            *(a.aclose() for a in self.adapters.values()), return_exceptions=True
        )
        self._invalidate_members()


_gateway = None


def get_gateway():
    global _gateway
    if _gateway is None:
        _gateway = ComboGateway(settings.ai_providers)
    return _gateway
