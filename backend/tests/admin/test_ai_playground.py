"""AI Playground: page, synthetic execution via real gateway path, inspector."""

from __future__ import annotations

import json
from types import SimpleNamespace

import pytest
from sqlalchemy import select

import app.admin.ai_playground_views as pg
from app.admin import audit
from app.admin.models import AdminAuditLog
from app.modules.ai_gateway.errors import (
    GatewayAuthenticationError,
    GatewayNoEligibleModelsError,
    GatewayServerError,
)
from app.modules.ai_gateway.models import AIModel, AIProvider
from app.modules.ai_gateway.tests.helpers import provider_cfg, seed_model


def _result(**over):
    base = {
        "text": "Synthetic answer about soil nitrogen.",
        "requested_model": "good-chat",
        "returned_model": "good-chat-actual",
        "finish_reason": "stop",
        "refused": False,
        "prompt_tokens": 11,
        "completion_tokens": 22,
        "reasoning_tokens": None,
        "reported_cost": 0.0,
        "latency_ms": 42.0,
        "provider_name": "p1",
        "attempts": 1,
        "fallback_used": False,
        "qualified_id": "p1::good-chat",
        "attempt_history": (),
    }
    base.update(over)
    return SimpleNamespace(**base)


class FakeGateway:
    def __init__(self, cfg):
        self.providers = {cfg.name: cfg}
        self.calls: list[dict] = []
        self.result = _result()
        self.error = None
        self.attempts_to_record: list[dict] = []

    async def generate(self, **kwargs):
        self.calls.append(kwargs)
        history = kwargs.get("attempt_history")
        if history is not None:
            history.extend(self.attempts_to_record)
        if self.error is not None:
            raise self.error
        return self.result

    async def discover(self, **kwargs):
        self.calls.append({"discover": kwargs})
        return {"providers": {}}


def _seed(db, session_factory=None, *, approved=True, free=True, paid=False):
    cfg = provider_cfg(approved=approved, free=free)
    # seed_model commits via its own sessions; callers pass the admin db
    # fixture session_factory equivalent through the gateway helpers by
    # using a dedicated session factory bound to the same engine.
    factory = session_factory
    seed_model(factory, cfg, ["good-chat", "text-embedding-3"], benchmarks={})
    if paid:
        with factory() as s:
            row = s.scalar(select(AIModel).where(AIModel.upstream_model_id == "good-chat"))
            row.free_tier_verified = False
            row.paid_or_unknown_cost = True
            s.commit()
    return cfg


@pytest.fixture
def seeded(db, session_factory):
    return _seed(db, session_factory)


def _chat(client, csrf_from_page, *, model="farmmate-auto", messages=None, **extra):
    csrf = csrf_from_page("/admin/ai-playground")
    data = {
        "csrf_token": csrf,
        "model": model,
        "language": "en",
        "messages_json": json.dumps(
            messages or [{"role": "user", "content": "Why are leaves yellow?"}]
        ),
    }
    data.update(extra)
    return client.post("/admin/ai-playground/chat", data=data)


def test_playground_page_lists_all_models_grouped_with_default(
    client, db, seeded, super_admin, login
):
    login("super@example.com")
    response = client.get("/admin/ai-playground")
    assert response.status_code == 200
    assert "AI Playground" in response.text
    assert "Synthetic tests only" in response.text
    assert "farmmate-auto (automatic routing)" in response.text
    assert "p1::good-chat" in response.text
    assert "text-embedding-3" in response.text
    assert "Request Inspector" in response.text
    assert "Refresh Models" in response.text


def test_playground_requires_view_permission(client, db, seeded, make_admin, login):
    make_admin(email="viewer@example.com", permissions=["ai_gateway.view"], role_name="pg-viewer")
    login("viewer@example.com")
    assert client.get("/admin/ai-playground").status_code == 200
    # Execution requires manage: viewer POST is forbidden.
    import app.admin.ai_playground_views as views

    orig = views._gateway
    views._gateway = lambda: FakeGateway(seeded)
    try:
        from tests.admin.conftest import extract_csrf

        page = client.get("/admin/ai-playground")
        csrf = extract_csrf(page.text)
        response = client.post(
            "/admin/ai-playground/chat",
            data={
                "csrf_token": csrf,
                "model": "farmmate-auto",
                "language": "en",
                "messages_json": json.dumps([{"role": "user", "content": "hi?"}]),
            },
        )
        assert response.status_code == 403
    finally:
        views._gateway = orig


def test_playground_auto_chat_inspector_and_audit(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    fake.attempts_to_record = [{
        "attempt_number": 1, "provider_name": "p1", "qualified_id": "p1::good-chat",
        "requested_model": "good-chat", "completion_model_id": "good-chat",
        "returned_model": "good-chat-actual", "finish_reason": "stop",
        "prompt_tokens": 11, "completion_tokens": 22, "reasoning_tokens": None,
        "provider_duration_ms": 42.0, "http_status": 200,
        "error_category": None, "fallback_used": False,
    }]
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    response = _chat(client, csrf_from_page)
    assert response.status_code == 200
    payload = response.json()
    assert payload["assistant_text"] == "Synthetic answer about soil nitrogen."
    inspector = payload["inspector"]
    assert inspector["requested_model"] == "farmmate-auto"
    assert inspector["routing_mode"] == "automatic"
    assert inspector["selected_provider"] == "p1"
    assert inspector["gateway_requested_model_id"] == "good-chat"
    assert inspector["provider_reported_model_id"] == "good-chat-actual"
    assert inspector["actual_resolved_model_id"] == "good-chat-actual"
    assert inspector["input_tokens"] == 11
    assert inspector["output_tokens"] == 22
    assert inspector["total_tokens"] == 33
    assert inspector["time_to_first_token_ms"] is None
    assert inspector["http_status"] == 200
    assert inspector["local_fallback_status"] == "not_used"
    assert inspector["pricing_evidence"] == "free"
    assert isinstance(inspector["total_latency_ms"], float)
    # Real gateway synthetic context was used.
    assert fake.calls[0]["synthetic"] is True
    assert fake.calls[0]["history"][0]["role"] == "user"
    # Audit metadata only: no prompt text persisted.
    rows = db.scalars(
        select(AdminAuditLog).where(
            AdminAuditLog.action == audit.AI_GATEWAY_PLAYGROUND_EXECUTED
        )
    ).all()
    assert len(rows) == 1
    assert "Why are leaves yellow?" not in json.dumps(rows[0].changed_fields or {})
    # History endpoint: metadata only, separate from prompts.
    history = client.get("/admin/ai-playground/history").json()
    assert history["stats"]["total"] >= 1
    assert "content" not in json.dumps(history["entries"])


def test_playground_manual_selection_and_paid_rejection(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    ok = _chat(client, csrf_from_page, model="p1::good-chat")
    assert ok.status_code == 200
    assert fake.calls[-1]["only_qualified_id"] == "p1::good-chat"
    assert ok.json()["inspector"]["routing_mode"] == "manual"

    with _factory(db)() as s:
        row = s.scalar(select(AIModel).where(AIModel.upstream_model_id == "good-chat"))
        row.free_tier_verified = False
        row.paid_or_unknown_cost = True
        s.commit()
    calls_before = len(fake.calls)
    rejected = _chat(client, csrf_from_page, model="p1::good-chat")
    assert rejected.status_code == 422
    assert rejected.json()["error"]["category"] == "not_eligible"
    assert len(fake.calls) == calls_before  # never executed


def _factory(db):
    from sqlalchemy.orm import sessionmaker

    return sessionmaker(bind=db.get_bind(), expire_on_commit=False, autoflush=False)


def test_playground_fallback_attempt_history_on_error(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    fake.error = GatewayServerError("down", status_code=503)
    fake.attempts_to_record = [
        {
            "attempt_number": 1, "provider_name": "p1", "qualified_id": "p1::good-chat",
            "requested_model": "good-chat", "completion_model_id": "good-chat",
            "returned_model": None, "finish_reason": None,
            "prompt_tokens": None, "completion_tokens": None, "reasoning_tokens": None,
            "provider_duration_ms": 5.0, "http_status": 503,
            "error_category": "server", "fallback_used": False,
        }
    ]
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    response = _chat(client, csrf_from_page)
    assert response.status_code == 503
    inspector = response.json()["inspector"]
    assert inspector["error_category"] == "server"
    assert inspector["fallback_reason"] == "server"
    assert inspector["attempt_number"] == 1
    assert inspector["total_tokens"] is None
    assert inspector["actual_resolved_model_id"] == "good-chat"


def test_playground_stream_events_and_csrf(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    csrf = csrf_from_page("/admin/ai-playground")
    bad = client.post(
        "/admin/ai-playground/chat",
        data={
            "model": "farmmate-auto",
            "language": "en",
            "messages_json": json.dumps([{"role": "user", "content": "hi?"}]),
        },
    )
    assert bad.status_code == 400  # missing CSRF token
    streamed = client.post(
        "/admin/ai-playground/chat/stream",
        data={
            "csrf_token": csrf,
            "model": "farmmate-auto",
            "language": "te",
            "messages_json": json.dumps([{"role": "user", "content": "hi?"}]),
        },
    )
    assert streamed.status_code == 200
    assert "text/event-stream" in streamed.headers["content-type"]
    assert "event: started" in streamed.text
    assert "event: result" in streamed.text
    assert fake.calls[-1]["language"] == "te"


def test_playground_invalid_messages_rejected(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    response = _chat(
        client, csrf_from_page, messages=[{"role": "system", "content": "x"}]
    )
    assert response.status_code == 400
    assert fake.calls == []


def test_render_markdown_html_is_sanitized():
    html = pg.render_markdown_html(
        "# Title\n\n**bold** and *italic*\n\n- one\n  - nested\n\n"
        "| Crop | Action |\n|---|---|\n| Paddy | Irrigate |\n\n"
        "```python\nprint('x')\n```\n\n> note\n\n---\n\n"
        "తెలుగు మరియు हिन्दी पाठ\n"
    )
    for needle in [
        "<h1>", "<strong>", "<em>", "<li>", "<table>", "<pre>", "<code",
        "<blockquote>", "<hr", "తెలుగు", "हिन्दी",
    ]:
        assert needle in html, needle

    evil = pg.render_markdown_html(
        "<script>alert(1)</script><img src=x onerror=alert(1)>\n\n"
        "[click](javascript:alert(1)) and [ok](https://example.com)\n\n"
        "<iframe src='https://evil.example'></iframe>"
    )
    assert "<script" not in evil.lower()
    import re as _re

    assert not any("onerror" in tag.lower() for tag in _re.findall(r"<[^>]+>", evil))
    assert "<img" not in evil.lower()
    assert "<iframe" not in evil.lower()
    assert not any("javascript:" in tag.lower() for tag in _re.findall(r"<[^>]+>", evil))
    assert "alert(1)" in evil  # raw HTML is escaped to inert text, not executed


def test_playground_payload_includes_sanitized_html_and_bounded_history(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    fake.result = _result(
        text="# Soil\n\n| Nutrient | Level |\n|---|---|\n| Nitrogen | Low |\n\n<script>alert(1)</script>"
    )
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    response = _chat(client, csrf_from_page)
    assert response.status_code == 200
    html = response.json()["assistant_html"]
    assert "<h1>" in html and "<table>" in html
    assert "<script" not in html.lower()

    # Server-side conversation bound: >20 messages rejected before execution.
    calls = len(fake.calls)
    response = _chat(
        client, csrf_from_page,
        messages=[{"role": "user", "content": f"msg {i}?"} for i in range(21)],
    )
    assert response.status_code == 400
    assert len(fake.calls) == calls

    # In-memory history is bounded and metadata-only.
    for i in range(60):
        pg._record_history({
            "request_id": f"r{i}", "timestamp": "t", "requested_model": "m",
            "routing_mode": "automatic", "provider_name": "p1",
            "resolved_model_id": "m", "status": "succeeded",
            "error_category": None, "latency_ms": 1.0, "attempts": 1,
        })
    assert len(pg._history) == pg._HISTORY_MAX


def test_playground_refresh_models_requires_manage(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    fake = FakeGateway(seeded)
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    csrf = csrf_from_page("/admin/ai-playground")
    response = client.post(
        "/admin/ai-playground/refresh",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert "notice=ai_gateway_discovery_queued" in response.headers["location"]
    assert fake.calls and fake.calls[-1].get("discover") == {"force": True}


def test_playground_error_messages_are_actionable(
    client, db, seeded, super_admin, login, csrf_from_page, monkeypatch
):
    # Provider exists but is neither approved nor free-tier verified:
    # the diagnosis must say so (and never fall back to a generic text).
    with _factory(db)() as s:
        provider = s.scalar(select(AIProvider).where(AIProvider.name == "p1"))
        provider.approved = False
        provider.free_tier_verified = False
        s.commit()
    fake = FakeGateway(seeded)
    fake.error = GatewayNoEligibleModelsError("No eligible model")
    monkeypatch.setattr(pg, "_gateway", lambda: fake)
    login("super@example.com")
    response = _chat(client, csrf_from_page)
    assert response.status_code == 422
    error = response.json()["error"]
    assert error["category"] == "no_eligible_models"
    assert "No synthetic candidates" in error["message"]
    assert "approved" in error["message"]
    assert "free-tier verified" in error["message"]
    assert any("Refresh Models" in step for step in error["recovery_steps"])
    assert "could not complete this request. See the inspector" not in error["message"]

    # Authentication failures name the provider and the .env correction.
    fake.error = GatewayAuthenticationError("HTTP 401", status_code=401)
    fake.attempts_to_record = [{
        "attempt_number": 1, "provider_name": "p1", "qualified_id": "p1::good-chat",
        "requested_model": "good-chat", "completion_model_id": "good-chat",
        "returned_model": None, "finish_reason": None,
        "prompt_tokens": None, "completion_tokens": None, "reasoning_tokens": None,
        "provider_duration_ms": 5.0, "http_status": 401,
        "error_category": "authentication", "fallback_used": False,
    }]
    response = _chat(client, csrf_from_page)
    assert response.status_code == 401
    error = response.json()["error"]
    assert "rejected the configured credentials" in error["message"]
    assert "'p1'" in error["message"]
    assert any("Reload providers" in step for step in error["recovery_steps"])
