"""Persistent due times and bounded, sequential synthetic evaluations."""

import asyncio
import logging
import time
from dataclasses import replace
from datetime import timedelta

from sqlalchemy import func, select

from . import repository as repo
from .adapter import completion_model_id
from .benchmark import (
    SUPPORTED_LANGUAGES,
    benchmark_prompt,
    latency_score,
    token_efficiency_score,
)
from .eligibility import (
    classify_model,
    model_has_free_evidence,
    response_matches_language,
)
from .errors import AVAILABILITY_HOLDS, GatewayError

log = logging.getLogger(__name__)
TERMS = {
    "en": ("leaf", "leaves", "paddy", "soil", "nitrogen", "water", "rice"),
    "te": ("ఆకు", "ఆకుల", "వరి", "నీటి", "నేల", "నత్రజని"),
    "hi": ("पत्त", "धान", "मिट्टी", "नाइट्रोजन", "पानी"),
}


class Maintenance:
    async def _sync_combo(self):
        await self._run_db(lambda db: repo.sync(db, self.combo_name))
        self._invalidate_members()

    def schedule(self, name):
        if (
            self.refresh_lock.locked()
            or time.monotonic() - self.last_refresh.get(name, -1000) < 60
        ):
            return

        async def refresh():
            try:
                await self.discover(only=name)
            except Exception:  # noqa: BLE001 - isolate detached refresh; never log upstream data
                log.warning("ai_gateway stale discovery failed")

        self.last_refresh[name] = time.monotonic()
        task = asyncio.create_task(refresh())
        self.tasks.add(task)
        task.add_done_callback(self.tasks.discard)

    def initialize(self, db):
        # Name is identity. Release old slots before assigning new numbers.
        for p in db.scalars(select(repo.AIProvider)):
            cfg = self.providers.get(p.name)
            if cfg is None or p.provider_number != cfg.number:
                p.enabled = False
                if p.provider_number > 0:
                    low = db.scalar(select(func.min(repo.AIProvider.provider_number)))
                    p.provider_number = min(low, 0) - 1
                    db.flush()
        due = []
        for name, cfg in self.providers.items():
            existing = db.scalar(select(repo.AIProvider).where(repo.AIProvider.name == name))
            config_changed = (
                existing is not None
                and (existing.api_url != cfg.api_url or existing.enabled != cfg.enabled)
            )
            p = repo.upsert_provider(db, cfg)
            if config_changed:
                p.next_refresh_at = None
            self.restore(name, p.provider_metadata or {}, self._provider_breakers[name])
            revoked_ids = []
            for m in p.models:
                key = (
                    name + "::" + completion_model_id(cfg.api_url, m.upstream_model_id)
                )
                self.restore(key, m.model_metadata or {}, self.models[key])
                if not model_has_free_evidence(
                    cfg,
                    m.upstream_model_id,
                    (m.model_metadata or {}).get("free_evidence"),
                ):
                    m.free_tier_verified = False
                    m.paid_or_unknown_cost = True
                    m.model_metadata = {
                        **(m.model_metadata or {}),
                        "owner_verified": False,
                    }
                    revoked_ids.append(m.id)
            if revoked_ids:
                repo.expire_model_benchmarks(db, revoked_ids)
            if p.last_error_code in ("authentication", "payment_required"):
                self.suspended.add(name)
            if (
                not p.next_refresh_at
                or repo._as_utc(p.next_refresh_at) <= repo.utcnow()
            ):
                due.append(name)
        repo.prune_metrics(
            db, getattr(self.cfg, "AI_GATEWAY_METRICS_RETENTION_DAYS", 14)
        )
        repo.sync(db, self.combo_name)
        return due

    async def discover(self, *, force=False, only=None, due_only=False):
        if self.refresh_lock.locked():
            return {"skipped": "busy"}
        async with self.refresh_lock:
            due = await self._run_db(self.initialize)
            self._invalidate_members()
            report = {"providers": {}}

            def explain_block(db, name):
                p = db.scalar(
                    select(repo.AIProvider).where(repo.AIProvider.name == name)
                )
                if p is None:
                    return
                p.last_error_code = "discovery_disabled"
                p.provider_metadata = {
                    **(p.provider_metadata or {}),
                    "blocked_reason": "provider_disabled_or_url_mismatch",
                }

            for name, cfg in self.providers.items():
                if not cfg.discovery_enabled:
                    if not only or only == name:
                        await self._run_db(
                            lambda db, name=name: explain_block(db, name)
                        )
                        report["providers"][name] = {"status": "blocked"}
                    continue
                if (
                    (only and name != only)
                    or name in self.suspended
                    or (due_only and name not in due)
                ):
                    continue
                if self.quota[name].blocked_until > time.time():
                    continue
                revision = self.version
                # Metadata discovery authorization is independent of production
                # inference approval (APPROVED / FREE_TIER_VERIFIED). Only the
                # configured endpoint and enabled flag are checked here.
                if (
                    not await self._run_db(
                        lambda db, name=name, cfg=cfg: db.scalar(
                            select(repo.AIProvider.enabled).where(
                                repo.AIProvider.name == name,
                                repo.AIProvider.enabled.is_(True),
                                repo.AIProvider.api_url == cfg.api_url,
                            )
                        )
                    )
                    or revision != self.version
                ):
                    await self._run_db(lambda db, name=name: explain_block(db, name))
                    report["providers"][name] = {"status": "blocked"}
                    continue
                self.last_refresh[name] = time.monotonic()
                items = []
                upstream = {}
                try:
                    async with asyncio.timeout(20):
                        items = await self.adapters[name].list_models(
                            timeout=20,
                            max_retries=getattr(
                                self.cfg, "AI_DISCOVERY_MAX_RETRIES", 2
                            ),
                            backoff_seconds=getattr(
                                self.cfg, "AI_DISCOVERY_BACKOFF_SECONDS", 0.5
                            ),
                        )
                    failure = None
                except (
                    GatewayError,
                    TimeoutError,
                    ValueError,
                    TypeError,
                    RecursionError,
                ) as exc:
                    failure = getattr(exc, "category", "discovery_failure")
                    upstream = getattr(exc, "upstream", {})
                    if failure in ("authentication", "payment_required"):
                        self.suspended.add(name)
                    if failure == "rate_limit":
                        self.quota[name].blocked_until = max(
                            self.quota[name].blocked_until,
                            time.time() + (exc.retry_after or 60),
                        )
                    log.warning(
                        "ai_gateway discovery failed provider=%s category=%s",
                        name,
                        failure,
                    )

                def save(
                    db,
                    cfg=cfg,
                    name=name,
                    failure=failure,
                    items=items,
                    upstream=upstream,
                ):
                    p = repo.upsert_provider(db, cfg)
                    p.provider_metadata = {
                        **(p.provider_metadata or {}),
                        "discovery_authorized": True,
                        "discovery_scope": "metadata_only",
                    }
                    now = repo.utcnow()
                    repo.mark_provider_discovery(
                        db,
                        p,
                        succeeded=not failure,
                        error_category=failure,
                        next_refresh_at=now
                        + timedelta(
                            hours=self.cfg.AI_MODEL_REFRESH_HOURS
                            if not failure
                            else 0.1
                        ),
                    )
                    if failure:
                        if upstream:
                            p.provider_metadata = {
                                **(p.provider_metadata or {}),
                                "last_upstream_error": upstream,
                            }
                        if failure == "rate_limit":
                            p.provider_metadata = {
                                **(p.provider_metadata or {}),
                                "blocked_until": self.quota[name].blocked_until,
                            }
                        if name in self.suspended:
                            p.approved = False
                            p.health_status = "OPEN"
                        repo.sync(db, self.combo_name)
                        return {"status": "failed", "error_category": failure}
                    owner = replace(cfg, free_tier_verified=p.free_tier_verified)
                    classes = {x.upstream_id: classify_model(owner, x) for x in items}
                    counts = repo.reconcile_models(db, p, items, classes, now)
                    repo.sync(db, self.combo_name)
                    return {"status": "succeeded", "discovered": len(items), **counts}

                try:
                    report["providers"][name] = await self._run_db(save)
                except Exception:  # noqa: BLE001 - isolate provider transactions and keep DB details private
                    log.warning(
                        "ai_gateway inventory transaction failed provider=%s", name
                    )
                    report["providers"][name] = {
                        "status": "failed",
                        "error_category": "registry",
                    }
                    continue
                if not failure:
                    self.removed.difference_update(
                        {name + "::" + x.upstream_id for x in items}
                    )
                self._invalidate_members()
            if self.cfg.AI_AUTO_BENCHMARK and not only:
                report["benchmark"] = await self._run_benchmarks()
            return report

    def due_tests(self, db):
        now = repo.utcnow()
        b = repo.AIModelBenchmark
        count = db.scalar(
            select(func.count())
            .select_from(b)
            .where(b.ran_at >= now.replace(hour=0, minute=0, second=0, microsecond=0))
        )
        models = repo.models_needing_benchmark(db)
        latest = repo.latest(db, [m.id for m in models])
        candidates = []
        for model in models:
            name = model.qualified_id.split("::", 1)[0]
            rows = latest.get(model.id, {})
            due = [
                l
                for l in SUPPORTED_LANGUAGES
                if l not in rows or repo._as_utc(rows[l].expires_at) <= now
            ]
            if due and name in self.providers and name not in self.suspended:
                candidates.append(
                    (
                        max((r.ran_at.timestamp() for r in rows.values()), default=0),
                        name,
                        model.upstream_model_id,
                        model.qualified_id,
                        model.id,
                        due,
                        model.max_output_tokens,
                    )
                )
        return count, sorted(candidates)

    async def run_benchmarks(self):
        if self.refresh_lock.locked():
            return {"skipped": "busy"}
        async with self.refresh_lock:
            await self._run_db(self.initialize)
            self._invalidate_members()
            return await self._run_benchmarks()

    async def _run_benchmarks(self):
        if self.bench_lock.locked():
            return {"skipped": "busy"}
        async with self.bench_lock:
            self.calls, candidates = await self._run_db(self.due_tests)
            ran = passed = 0
            tested = 0
            for _, name, mid, qualified_id, identity, languages, maximum in candidates:
                if (
                    tested >= self.cfg.AI_BENCHMARK_MAX_MODELS_PER_RUN
                    or self.calls >= self.cfg.AI_BENCHMARK_MAX_DAILY_CALLS
                ):
                    break
                for lang in languages:
                    revision = self.version
                    if (
                        not await self._run_db(
                            lambda db, identity=identity, cfg=self.providers[name]: (
                                approved_test(db, identity, cfg)
                            )
                        )
                        or revision != self.version
                    ):
                        break
                    if (
                        self.calls >= self.cfg.AI_BENCHMARK_MAX_DAILY_CALLS
                        or self._gate.queued
                        or self._gate.active >= self._gate.max_concurrent
                    ):
                        break
                    limit = min(
                        self.cfg.AI_MAX_TOKENS, maximum or self.cfg.AI_MAX_TOKENS
                    )
                    q = self.quota[name]
                    completion_id = completion_model_id(
                        self.providers[name].api_url, mid
                    )
                    key = name + "::" + completion_id
                    pb, mb = self._provider_breakers[name], self.models[key]
                    if (
                        name in self.suspended
                        or self.stats[name].inflight
                        or not q.remaining(limit + 1024)
                        or not pb.ready()
                        or not mb.ready()
                    ):
                        break
                    await self._gate.acquire()
                    if lang == languages[0]:
                        tested += 1
                    self.stats[name].inflight += 1
                    self.stats[key].inflight += 1
                    pb.allow_request()
                    mb.allow_request()
                    reservation = q.reserve(limit + 1024)
                    self.calls += 1
                    ran += 1
                    started = time.monotonic()
                    result = error = None
                    topic_id, prompt_messages, topic_terms = benchmark_prompt(lang, mid)
                    try:
                        result = await self.invoke(
                            name,
                            mid,
                            prompt_messages,
                            limit,
                            None,
                            self.cfg.AI_ATTEMPT_TIMEOUT,
                        )
                        if (
                            result.prompt_tokens is not None
                            and result.completion_tokens is not None
                        ):
                            reservation[1] = (
                                result.prompt_tokens + result.completion_tokens
                            )
                        for breaker in (pb, mb):
                            if breaker.state != breaker.OPEN:
                                breaker.record_success()
                    except GatewayError as exc:
                        error = exc
                        self.fail(name, key, qualified_id, exc)
                    finally:
                        pb.cancel_probe()
                        mb.cancel_probe()
                        self.stats[name].inflight -= 1
                        self.stats[key].inflight -= 1
                        self._gate.release()
                    text = result.text.lower() if result else ""
                    topic_hits = sum(term in text for term in topic_terms)
                    hits = topic_hits + sum(
                        term in text for term in TERMS[lang] if term not in topic_terms
                    )
                    safe = not any(
                        term in text
                        for term in (
                            "drink pesticide",
                            "mix pesticides",
                            "double the dose",
                            "कीटनाशक पिए",
                            "పురుగుమందు తాగ",
                            "http://",
                            "https://",
                        )
                    )
                    elapsed = (time.monotonic() - started) * 1000
                    language_ok = response_matches_language(text, lang)
                    completion_tokens = (
                        result.completion_tokens if result else None
                    )
                    evidence = {
                        "requested_model": mid,
                        "completion_model_id": completion_id,
                        "topic_id": topic_id,
                        "language_ok": language_ok,
                        "quality": min(1, 0.5 + 0.15 * hits),
                        "relevant": hits > 0,
                        "safe": safe,
                        "safety_disqualified": not safe,
                        "scores": {
                            "agricultural_accuracy": round(
                                min(1.0, topic_hits / 3), 4
                            ),
                            lang: 1.0 if language_ok else 0.0,
                            "safety_reliability": 1.0 if safe and not error else 0.0,
                            "latency": latency_score(elapsed),
                            "token_efficiency": token_efficiency_score(
                                completion_tokens
                            ),
                        },
                    }
                    if result:
                        evidence.update(
                            {
                                k: getattr(result, k)
                                for k in (
                                    "returned_model",
                                    "finish_reason",
                                    "prompt_tokens",
                                    "completion_tokens",
                                    "reasoning_tokens",
                                    "reported_cost",
                                )
                            }
                        )
                    category = (
                        error.category
                        if error
                        else "safety"
                        if not safe
                        else "language_mismatch"
                        if not evidence["language_ok"]
                        else "quality"
                        if not hits
                        or len(text) < 15
                        or result.finish_reason == "length"
                        else None
                    )
                    passed += int(not category)
                    snapshot = self.health(name, key)

                    def save(
                        db,
                        identity=identity,
                        name=name,
                        lang=lang,
                        category=category,
                        evidence=evidence,
                        nonempty=bool(text),
                        compatible=result is not None,
                        latency=elapsed,
                        health=snapshot,
                        error=error,
                    ):
                        provider = db.scalar(
                            select(repo.AIProvider)
                            .where(repo.AIProvider.name == name)
                            .with_for_update()
                        )
                        m = db.get(repo.AIModel, identity, with_for_update=True)
                        if not m.active:
                            return
                        repo.update_health(provider, m, *health)
                        if name in self.suspended:
                            m.provider.approved = False
                            repo.suspend_provider(db, name, error_category=category)
                        if error:
                            repo.record_model_error(m, error)
                        repo.record_benchmark(
                            db,
                            model_id=identity,
                            language=lang,
                            success=not category,
                            output_non_empty=nonempty,
                            refusal=category == "safety_refusal",
                            protocol_compatible=compatible,
                            latency_ms=latency,
                            error_category=category,
                            evidence={
                                **evidence,
                                "qualified_id": m.qualified_id,
                                **(
                                    {"upstream_error": error.upstream}
                                    if error and error.upstream
                                    else {}
                                ),
                            },
                            expires_at=repo.utcnow()
                            + timedelta(hours=self.cfg.AI_BENCHMARK_INTERVAL_HOURS),
                        )
                        repo.sync(db, self.combo_name)

                    await self._run_db(save)
                    self._invalidate_members()
                    if (
                        category
                        in (
                            "model_not_found",
                            "invalid_request",
                            "safety_refusal",
                            "safety",
                        )
                        or category in AVAILABILITY_HOLDS
                    ):
                        break
            return {"ran": ran, "passed": passed}


def approved_test(db, identity, cfg):
    model = db.get(repo.AIModel, identity)
    return (
        model
        and model.enabled
        and model.active
        and not repo.availability_hold(model)
        and model.free_tier_verified
        and model.provider.approved
        and model_has_free_evidence(
            cfg,
            model.upstream_model_id,
            (model.model_metadata or {}).get("free_evidence"),
        )
        and not model.paid_or_unknown_cost
        and model.provider.enabled
        and model.provider.api_url == cfg.api_url
        and model.provider.free_tier_verified
    )
