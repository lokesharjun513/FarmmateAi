"""Shared fakes/helpers for gateway tests. No live network, no real DB."""

from __future__ import annotations

import inspect
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

from pydantic import SecretStr
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session

import app.database.models  # noqa: F401 - register all tables
from app.core.config import AIProviderConfig
from app.database.base import Base
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.adapter import ChatResult, DiscoveredModel
from app.modules.ai_gateway.eligibility import classify_model


def make_config(**over):
    base = {
        "AI_FREE_ONLY": True,
        "AI_MAX_ATTEMPTS": 3,
        "AI_ATTEMPT_TIMEOUT": 12.0,
        "AI_TOTAL_TIMEOUT": 55.0,
        "AI_REQUEST_TIMEOUT": 30.0,
        "AI_FAILURE_THRESHOLD": 3,
        "AI_MODEL_COOLDOWN": 60.0,
        "AI_ROUTING_STRATEGY": "adaptive_round_robin",
        "AI_TEMPERATURE_ENABLED": True,
        "AI_MAX_TOKENS_FIELD": "max_tokens",
        "AI_TEMPERATURE": 0.2,
        "AI_MAX_TOKENS": 2500,
        "AI_MAX_CONCURRENT_REQUESTS": 10,
        "AI_MAX_QUEUE_SIZE": 50,
        "AI_QUEUE_TIMEOUT": 5.0,
        "AI_MODEL_REFRESH_HOURS": 6.0,
        "AI_BENCHMARK_INTERVAL_HOURS": 24.0,
        "AI_BENCHMARK_MAX_MODELS_PER_RUN": 5,
        "AI_BENCHMARK_MAX_DAILY_CALLS": 90,
        "AI_CIRCUIT_BREAKER_ENABLED": True,
        "AI_AUTO_BENCHMARK": False,
        "AI_AUTO_DISCOVERY": True,
    }
    base.update(over)
    return SimpleNamespace(**base)


def provider_cfg(
    number=1, name="p1", *, approved=True, free=True, enabled=True, key="k"
):
    return AIProviderConfig(
        number=number,
        name=name,
        api_url=f"https://{name}.example/v1",
        api_key=SecretStr(key),
        enabled=enabled,
        approved=approved,
        free_tier_verified=free,
        max_concurrent=10,
        model_concurrent=10,
    )


def chat_ok(text="Farm advice answer.", returned=None, **over):
    base = {
        "text": text,
        "requested_model": "m",
        "returned_model": returned,
        "finish_reason": "stop",
        "prompt_tokens": 10,
        "completion_tokens": 20,
        "reasoning_tokens": 0,
        "latency_ms": 42.0,
    }
    base.update(over)
    return ChatResult(**base)


class FakeAdapter:
    """Duck-typed provider adapter: handler(model_id, messages, kwargs)
    returns ChatResult or raises a GatewayError."""

    def __init__(self, name, handler=None, models=None, list_error=None):
        self.provider_name = name
        self.handler = handler or (lambda mid, msgs, kw: chat_ok())
        self.models = models or []
        self.list_error = list_error
        self.chat_calls: list[dict] = []

    async def chat(
        self,
        *,
        model_id,
        messages,
        temperature=None,
        max_tokens=None,
        timeout=12.0,
        include_temperature=True,
        max_tokens_field=None,
    ):
        kwargs = {
            "temperature": temperature,
            "max_tokens": max_tokens,
            "timeout": timeout,
            "include_temperature": include_temperature,
            "max_tokens_field": max_tokens_field,
        }
        self.chat_calls.append({"model_id": model_id, "messages": messages, **kwargs})
        if inspect.iscoroutinefunction(self.handler):
            return await self.handler(model_id, messages, kwargs)
        return self.handler(model_id, messages, kwargs)

    async def list_models(self, *, timeout=15.0, **_kw):
        if self.list_error is not None:
            raise self.list_error
        return list(self.models)

    async def aclose(self):
        return None


def make_session_factory():
    # File-backed DB with a real connection pool: the gateway calls the
    # repository from multiple threads (asyncio.to_thread), and a
    # single shared sqlite connection cannot serve concurrent sessions.
    # Production PostgreSQL uses QueuePool via app.database.session.
    import tempfile

    fd, path = tempfile.mkstemp(suffix=".sqlite3")
    import os

    os.close(fd)
    engine = create_engine(
        f"sqlite:///{path}",
        connect_args={"check_same_thread": False, "timeout": 30},
    )
    with engine.connect() as connection:
        connection.exec_driver_sql("PRAGMA journal_mode=WAL")
    Base.metadata.create_all(
        engine,
        tables=[t for t in Base.metadata.sorted_tables if t.name.startswith("ai_")],
    )

    def _factory():
        return Session(engine)

    _factory.engine = engine  # for assertions/cleanup
    _factory.db_path = path
    return _factory


def seed_model(
    session_factory,
    cfg: AIProviderConfig,
    upstream_ids: list[str],
    *,
    benchmarks: dict | None = None,
):
    """Insert provider + models + optional benchmark passes.

    benchmarks: {upstream_id: {"en": True, "te": False, ...}}
    Returns qualified ids.
    """
    benchmarks = benchmarks or {}
    now = datetime.now(UTC)
    expires = now + timedelta(hours=24)
    with session_factory() as db:
        provider = repo.upsert_provider(db, cfg)
        discovered = [
            DiscoveredModel(upstream_id=u, free_evidence=True) for u in upstream_ids
        ]
        classifications = {
            m.upstream_id: classify_model(cfg, m, free_only=True) for m in discovered
        }
        repo.reconcile_models(db, provider, discovered, classifications, now)
        db.commit()
        for upstream_id, per_lang in benchmarks.items():
            row = db.scalar(
                select(repo.AIModel).where(
                    repo.AIModel.provider_id == provider.id,
                    repo.AIModel.upstream_model_id == upstream_id,
                )
            )
            for language, ok in per_lang.items():
                repo.record_benchmark(
                    db,
                    model_id=row.id,
                    language=language,
                    success=ok,
                    output_non_empty=ok,
                    refusal=False,
                    latency_ms=50.0,
                    protocol_compatible=True,
                    error_category=None if ok else "benchmark_failed",
                    evidence={"requested_model": upstream_id},
                    expires_at=expires,
                )
        db.commit()
    return [f"{cfg.name}::{u}" for u in upstream_ids]


def make_gateway(providers, adapters, session_factory, config=None):
    from app.modules.ai_gateway.service import ComboGateway

    return ComboGateway(
        list(providers),
        config=config or make_config(),
        adapters=dict(adapters),
        session_factory=session_factory,
    )
