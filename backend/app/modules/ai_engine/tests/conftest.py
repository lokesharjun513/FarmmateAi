from pathlib import Path

import httpx
import pytest

from app.modules.ai_gateway.adapter import OpenAICompatibleAdapter
from app.modules.ai_gateway.tests.helpers import (
    make_gateway,
    make_session_factory,
    provider_cfg,
    seed_model,
)


@pytest.fixture
async def upstream(monkeypatch):
    requests = []
    replies = []

    def respond(request):
        requests.append(request)
        reply = replies.pop(0)
        if isinstance(reply, Exception):
            raise reply
        return reply

    cfg = provider_cfg(key="fixture-only-api-key")
    factory = make_session_factory()
    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway([cfg], {cfg.name: adapter}, factory)
    try:
        seed_model(factory, cfg, ["farm-chat"], benchmarks={"farm-chat": {"en": True}})
        await gateway._sync_combo()
        monkeypatch.setattr(
            "app.modules.ai_gateway.service.get_gateway", lambda: gateway
        )
        yield requests, replies, gateway
    finally:
        await gateway.aclose()
        factory.engine.dispose()
        Path(factory.db_path).unlink(missing_ok=True)
