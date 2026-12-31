"""Automatic provider metadata discovery with mocked providers (no live calls)."""

from __future__ import annotations

import asyncio
import json
from dataclasses import replace

import httpx
import pytest
from pydantic import SecretStr
from sqlalchemy import select

from app.core.config import AIProviderConfig, _validate_provider_url
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.adapter import DiscoveredModel, OpenAICompatibleAdapter
from app.modules.ai_gateway.errors import GatewayAuthenticationError
from app.modules.ai_gateway.models import AIComboModel, AIModel, AIProvider
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    make_config,
    make_gateway,
    make_session_factory,
)


@pytest.fixture
def session_factory():
    factory = make_session_factory()
    yield factory
    factory.engine.dispose()
    from pathlib import Path

    Path(factory.db_path).unlink(missing_ok=True)


def _unapproved(name="p1", number=1, url=None, discovery_enabled=True):
    return AIProviderConfig(
        number=number,
        name=name,
        api_url=url or f"https://{name}.example/v1",
        api_key=SecretStr("synthetic-test-key-1234567890"),
        enabled=True,
        approved=False,
        free_tier_verified=False,
        max_concurrent=10,
        model_concurrent=10,
        discovery_enabled=discovery_enabled,
    )


async def test_automatic_discovery_does_not_require_inference_approval(session_factory):
    cfg = _unapproved()
    models = [
        DiscoveredModel("chat-free", free_evidence=True),
        DiscoveredModel("chat-unknown", free_evidence=None),
    ]
    gateway = make_gateway(
        [cfg], {"p1": FakeAdapter("p1", models=models)}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    result = await gateway.discover()
    assert result["providers"]["p1"]["status"] == "succeeded"
    assert result["providers"]["p1"]["added"] == 2
    with session_factory() as db:
        provider = db.scalar(select(AIProvider).where(AIProvider.name == "p1"))
        assert provider.discovery_status == "SUCCEEDED"
        assert provider.approved is False
        assert provider.free_tier_verified is False
        assert provider.provider_metadata["discovery_scope"] == "metadata_only"
        assert len(db.scalars(select(AIModel)).all()) == 2
        assert db.scalar(select(AIComboModel)) is None


async def test_pagination_deduplication_capabilities_and_pricing(session_factory):
    cfg = _unapproved()
    pages = [
        {
            "data": [
                {"id": "chat-free", "pricing": {"input": "0", "output": "0"}},
                {"id": "imagen-4", "pricing": {"input": "0", "output": "0"}},
            ],
            "nextPageToken": "p2",
        },
        {
            "data": [
                {"id": "chat-free", "pricing": {"input": "0", "output": "0"}},
                {"id": "chat-paid", "pricing": {"input": "0.001", "output": "0.002"}},
            ],
            "nextPageToken": "p3",
        },
        {
            "data": [
                {"id": "chat-unknown"},
                {"id": "text-embedding-3-small"},
            ],
        },
    ]
    calls = []

    def respond(request: httpx.Request) -> httpx.Response:
        assert request.method == "GET"
        assert request.url.path == "/v1/models"
        assert request.headers["Authorization"] == "Bearer synthetic-test-key-1234567890"
        token = request.url.params.get("pageToken")
        calls.append(token)
        return httpx.Response(200, json=pages[{"p2": 1, "p3": 2}.get(token, 0)])

    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    result = await gateway.discover()
    assert calls == [None, "p2", "p3"]
    assert result["providers"]["p1"]["discovered"] == 5
    with session_factory() as db:
        by_id = {
            row.upstream_model_id: row for row in db.scalars(select(AIModel)).all()
        }
        assert set(by_id) == {
            "chat-free", "chat-paid", "chat-unknown", "imagen-4", "text-embedding-3-small"
        }
        assert by_id["chat-free"].model_metadata["free_evidence"] is True
        assert by_id["chat-paid"].model_metadata["free_evidence"] is False
        assert by_id["chat-unknown"].model_metadata["free_evidence"] is None
        assert by_id["imagen-4"].capabilities["category"] == "image_generation"
        assert by_id["imagen-4"].is_text_generation is False
        assert by_id["text-embedding-3-small"].capabilities["category"] == "embeddings"
        assert by_id["text-embedding-3-small"].is_text_generation is False
        assert by_id["chat-free"].capabilities["category"] == "text_generation"
        assert db.scalar(select(AIComboModel)) is None


async def test_gemini_native_inventory_keeps_all_models_and_classifies(session_factory):
    cfg = _unapproved(name="gemini", url="https://generativelanguage.googleapis.com/v1beta/openai")
    payload = {
        "models": [
            {
                "name": "models/gemini-3.5-flash-lite",
                "supportedGenerationMethods": ["generateContent"],
                "description": "Fast text model",
            },
            {
                "name": "models/imagen-4.0-generate",
                "supportedGenerationMethods": ["predict"],
                "description": "Image generation model",
            },
            {
                "name": "models/gemini-embedding-001",
                "supportedGenerationMethods": ["embedContent"],
            },
        ]
    }

    def respond(request: httpx.Request) -> httpx.Response:
        assert request.url.path == "/v1beta/openai/models"
        return httpx.Response(200, json=payload)

    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway(
        [cfg], {"gemini": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    result = await gateway.discover()
    assert result["providers"]["gemini"]["discovered"] == 3
    with session_factory() as db:
        by_id = {
            row.upstream_model_id: row for row in db.scalars(select(AIModel)).all()
        }
        assert set(by_id) == {
            "models/gemini-3.5-flash-lite",
            "models/imagen-4.0-generate",
            "models/gemini-embedding-001",
        }
        assert by_id["models/gemini-3.5-flash-lite"].is_text_generation is True
        assert by_id["models/imagen-4.0-generate"].is_text_generation is False
        assert by_id["models/gemini-embedding-001"].is_text_generation is False
        assert by_id["models/gemini-3.5-flash-lite"].model_metadata["free_evidence"] is None


async def test_retired_models_and_failure_preserves_previous_inventory(session_factory):
    cfg = _unapproved()
    adapter = FakeAdapter(
        "p1", models=[DiscoveredModel("m1", free_evidence=True), DiscoveredModel("m2", free_evidence=True)]
    )
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    await gateway.discover()
    adapter.models = [DiscoveredModel("m1", free_evidence=True)]
    result = await gateway.discover()
    assert result["providers"]["p1"]["deactivated"] == 1
    with session_factory() as db:
        retired = db.scalar(select(AIModel).where(AIModel.upstream_model_id == "m2"))
        assert retired.active is False
        assert retired.model_metadata["status_reason"] == "retired"
        assert (
            repo.availability_status(retired, retired.provider, {}, stale_after_hours=12)
            == "retired"
        )

    adapter.list_error = GatewayAuthenticationError("HTTP 401", status_code=401)
    failed = await gateway.discover()
    assert failed["providers"]["p1"]["status"] == "failed"
    with session_factory() as db:
        assert len(db.scalars(select(AIModel).where(AIModel.active.is_(True))).all()) == 1
        provider = db.scalar(select(AIProvider))
        assert provider.discovery_status == "FAILED"
        assert provider.last_error_code == "authentication"


async def test_pricing_ignores_non_charge_keys(session_factory):
    cfg = _unapproved()
    models = await OpenAICompatibleAdapter(
        cfg,
        transport=httpx.MockTransport(
            lambda req: httpx.Response(
                200,
                json={
                    "data": [
                        {
                            "id": "chat-free",
                            "pricing": {
                                "input": "0.00",
                                "output": 0,
                                "currency": "USD",
                                "unit": "1M tokens",
                            },
                        },
                        {"id": "chat-paid", "pricing": {"input": "0.001", "currency": "USD"}},
                    ]
                },
            )
        ),
    ).list_models()
    by_id = {m.upstream_id: m.free_evidence for m in models}
    assert by_id == {"chat-free": True, "chat-paid": False}


async def test_reload_rereads_edited_env_file_outside_testing(session_factory, monkeypatch, tmp_path):
    cfg = _unapproved()
    gateway = make_gateway(
        [cfg], {"p1": FakeAdapter("p1")}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    (tmp_path / ".env").write_text(
        "AI_PROVIDER_1_NAME=p9\n"
        "AI_PROVIDER_1_URL=https://p9.example/v1\n"
        "AI_PROVIDER_1_KEY=synthetic-file-key-1234567890\n"
        "AI_PROVIDER_1_ENABLED=true\n",
        encoding="utf-8",
    )
    monkeypatch.chdir(tmp_path)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("AI_PROVIDER_1_NAME", "stale-name-from-startup")
    summary = await gateway.reload_configuration()
    assert summary["providers"] == ["p9"]
    assert "synthetic-file-key" not in json.dumps(summary)


@pytest.mark.parametrize(
    "sequence,expected_status",
    [
        ([httpx.Response(429, headers={"Retry-After": "0"}), httpx.Response(200, json={"data": [{"id": "m1"}]})], "succeeded"),
        ([httpx.Response(503), httpx.Response(502), httpx.Response(200, json={"data": [{"id": "m1"}]})], "succeeded"),
        ([httpx.Response(401)], "failed"),
    ],
)
async def test_bounded_retries_backoff_and_auth_failure(
    session_factory, sequence, expected_status
):
    cfg = _unapproved()
    attempts = []

    def respond(request: httpx.Request) -> httpx.Response:
        attempts.append(request)
        return sequence[min(len(attempts) - 1, len(sequence) - 1)]

    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    result = await gateway.discover()
    assert result["providers"]["p1"]["status"] == expected_status
    assert len(attempts) == len(sequence)
    assert all(req.method == "GET" for req in attempts)


async def test_timeout_and_recovery(session_factory):
    cfg = _unapproved()
    attempts = []

    def respond(request: httpx.Request) -> httpx.Response:
        attempts.append(1)
        if len(attempts) == 1:
            raise httpx.ReadTimeout("timeout")
        return httpx.Response(200, json={"data": [{"id": "m1"}]})

    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    config = make_config(AI_AUTO_BENCHMARK=False, AI_DISCOVERY_MAX_RETRIES=1, AI_DISCOVERY_BACKOFF_SECONDS=0)
    gateway.cfg = config
    result = await gateway.discover()
    assert result["providers"]["p1"]["status"] == "succeeded"
    assert len(attempts) == 2


async def test_concurrent_discovery_protection(session_factory):
    cfg = _unapproved()
    calls = []

    class SlowAdapter(FakeAdapter):
        async def list_models(self, *, timeout=15.0, **kw):
            calls.append(1)
            await asyncio.sleep(0.15)
            return [DiscoveredModel("m1", free_evidence=True)]

    gateway = make_gateway(
        [cfg], {"p1": SlowAdapter("p1")}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    first, second = await asyncio.gather(gateway.discover(), gateway.discover())
    assert len(calls) == 1
    assert first.get("skipped") == "busy" or second.get("skipped") == "busy"


async def test_startup_due_and_secure_config_reload(session_factory, monkeypatch):
    cfg = _unapproved()
    adapter = FakeAdapter("p1", models=[DiscoveredModel("m1", free_evidence=True)])
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    due = await gateway._run_db(gateway.initialize)
    assert "p1" in due

    monkeypatch.setenv("AI_PROVIDER_1_NAME", "p1")
    monkeypatch.setenv("AI_PROVIDER_1_URL", "https://p1.example/v1")
    monkeypatch.setenv("AI_PROVIDER_1_KEY", "synthetic-test-key-1234567890")
    monkeypatch.setenv("AI_PROVIDER_1_ENABLED", "true")
    monkeypatch.setenv("AI_PROVIDER_2_NAME", "p2")
    monkeypatch.setenv("AI_PROVIDER_2_URL", "https://p2.example/v1")
    monkeypatch.setenv("AI_PROVIDER_2_KEY", "synthetic-test-key-0987654321")
    monkeypatch.setenv("AI_PROVIDER_2_ENABLED", "true")
    for key in list(__import__("os").environ):
        if key.startswith("AI_PROVIDER_") and key not in {
            "AI_PROVIDER_1_NAME", "AI_PROVIDER_1_URL", "AI_PROVIDER_1_KEY",
            "AI_PROVIDER_1_ENABLED", "AI_PROVIDER_2_NAME", "AI_PROVIDER_2_URL",
            "AI_PROVIDER_2_KEY", "AI_PROVIDER_2_ENABLED",
        }:
            monkeypatch.delenv(key)
    summary = await gateway.reload_configuration()
    assert summary["providers"] == ["p1", "p2"]
    assert summary["changed"] == ["p2"]
    assert "synthetic-test-key" not in json.dumps(summary)
    gateway.adapters["p1"] = FakeAdapter("p1", models=[DiscoveredModel("m1")])
    gateway.adapters["p2"] = FakeAdapter("p2", models=[DiscoveredModel("p2-model")])
    result = await gateway.discover()
    assert result["providers"]["p2"]["status"] == "succeeded"
    with session_factory() as db:
        assert {
            m.upstream_model_id for m in db.scalars(select(AIModel)).all()
        } == {"m1", "p2-model"}


async def test_no_redirect_credential_leak_and_ssrf_validation(session_factory):
    cfg = _unapproved()
    attempts = []

    def respond(request: httpx.Request) -> httpx.Response:
        attempts.append(request)
        return httpx.Response(302, headers={"Location": "https://attacker.example/models"})

    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    result = await gateway.discover()
    assert result["providers"]["p1"]["status"] == "failed"
    assert len(attempts) == 1
    assert adapter._get_client(5).follow_redirects is False
    for bad in (
        "http://p1.example/v1",
        "https://localhost/v1",
        "https://127.0.0.1/v1",
        "https://internal.local/v1",
        "https://user:pw@p1.example/v1",
    ):
        with pytest.raises(ValueError):
            _validate_provider_url(bad, field_name="URL")


async def test_discovery_disabled_and_production_gates_intact(session_factory):
    cfg = replace(_unapproved(), discovery_enabled=False)
    adapter = FakeAdapter("p1", models=[DiscoveredModel("m1", free_evidence=True)])
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    result = await gateway.discover()
    assert result["providers"]["p1"] == {"status": "blocked"}
    with session_factory() as db:
        assert db.scalar(select(AIModel)) is None

    enabled = _unapproved()
    enabled_adapter = FakeAdapter(
        "p1", models=[DiscoveredModel("m1", free_evidence=True)]
    )
    gateway = make_gateway(
        [enabled], {"p1": enabled_adapter}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    await gateway.discover()
    assert await gateway._get_members() == []
    # Switching on approval alone still does not route without free-tier verification.
    approved = replace(enabled, approved=True)
    approved_gateway = make_gateway(
        [approved], {"p1": enabled_adapter}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    await approved_gateway.discover()
    assert await approved_gateway._get_members() == []


@pytest.mark.parametrize(
    "address",
    ["10.0.0.5", "127.0.0.1", "169.254.169.254", "192.168.1.1", "::1"],
)
async def test_public_host_guard_blocks_private_dns_results(address, monkeypatch):
    from app.modules.ai_gateway.errors import GatewayConnectionError

    async def fake_getaddrinfo(self, host, port, *args, **kwargs):
        family = 10 if ":" in address else 2
        return [(family, 0, 0, "", (address, port))]

    monkeypatch.setattr(asyncio.BaseEventLoop, "getaddrinfo", fake_getaddrinfo)
    adapter = OpenAICompatibleAdapter(_unapproved())
    with pytest.raises(GatewayConnectionError):
        await adapter._assert_public_host()


async def test_pricing_edge_cases_fail_closed():
    entries = [
        {"id": "negative", "pricing": {"input": "-1", "output": "0"}},
        {"id": "incomplete", "pricing": {"input": "0"}},
        {"id": "malformed", "pricing": {"input": "free", "output": "0"}},
        {"id": "conflict", "free": True, "pricing": {"input": "0.5", "output": "0"}},
        {"id": "bool-price", "pricing": {"input": True, "output": "0"}},
    ]
    models = await OpenAICompatibleAdapter(
        _unapproved(),
        transport=httpx.MockTransport(
            lambda req: httpx.Response(200, json={"data": entries})
        ),
    ).list_models()
    by_id = {m.upstream_id: m.free_evidence for m in models}
    assert by_id["negative"] is False
    assert by_id["incomplete"] is None
    assert by_id["malformed"] is False
    assert by_id["conflict"] is False
    assert by_id["bool-price"] is False


async def test_reload_platform_env_wins_over_local_file(session_factory, monkeypatch, tmp_path):
    import app.core.config as config_mod

    cfg = _unapproved()
    gateway = make_gateway(
        [cfg], {"p1": FakeAdapter("p1")}, session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    (tmp_path / ".env").write_text(
        "AI_PROVIDER_1_NAME=file-name\n"
        "AI_PROVIDER_1_URL=https://file.example/v1\n"
        "AI_PROVIDER_1_KEY=synthetic-file-key-1234567890\n"
        "AI_PROVIDER_1_ENABLED=true\n",
        encoding="utf-8",
    )
    monkeypatch.chdir(tmp_path)
    monkeypatch.setenv("APP_ENV", "development")
    monkeypatch.setenv("AI_PROVIDER_1_NAME", "platform-name")
    monkeypatch.setattr(
        config_mod, "PLATFORM_ENV_KEYS", frozenset({"AI_PROVIDER_1_NAME"})
    )
    summary = await gateway.reload_configuration()
    assert summary["providers"] == ["platform-name"]


def test_provider_detected_from_url_and_key_only():
    from app.core.config import Settings, _parse_numbered_providers

    assert Settings.model_fields["AI_AUTO_BENCHMARK"].default is False
    providers, warnings = _parse_numbered_providers(
        {
            "AI_PROVIDER_1_URL": "https://generativelanguage.googleapis.com/v1beta/openai/",
            "AI_PROVIDER_1_KEY": "synthetic-gemini-key",
            "AI_PROVIDER_2_URL": "https://www.freeai.com/v1",
            "AI_PROVIDER_2_KEY": "synthetic-freeai-key",
            "AI_PROVIDER_3_URL": "https://models.example.net/v1",
            "AI_PROVIDER_3_KEY": "synthetic-other-key",
        }
    )
    assert warnings == ()
    assert [p.name for p in providers] == ["gemini", "freeai", "models"]
    # No manual model IDs or quotas are needed for discovery.
    assert all(
        p.free_models == () and p.rpm is None and p.tpm is None and p.rpd is None
        for p in providers
    )


async def test_new_provider_discovers_all_without_benchmark_or_quotas(session_factory):
    """URL+key-only provider: every paged model is inventoried/classified,
    no chat/benchmark call is made, and paid/unknown models never route."""
    cfg = _unapproved(name="gemini", url="https://generativelanguage.googleapis.com/v1beta/openai")
    requests = []

    def respond(request: httpx.Request) -> httpx.Response:
        requests.append(request)
        assert request.method == "GET"
        if request.url.params.get("pageToken") == "p2":
            return httpx.Response(
                200,
                json={
                    "data": [
                        {"id": "models/gemini-4-carbon"},
                        {"id": "models/gemini-unknown-x", "pricing": {"input": "0", "output": "0"}},
                    ]
                },
            )
        return httpx.Response(
            200,
            json={
                "data": [
                    {"id": "models/gemini-3.8-flash"},
                    {"id": "models/text-embedding-004"},
                ],
                "nextPageToken": "p2",
            },
        )

    adapter_ = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway([cfg], {"gemini": adapter_}, session_factory)  # defaults: no auto-benchmark
    result = await gateway.discover()
    assert result["providers"]["gemini"]["status"] == "succeeded"
    assert result["providers"]["gemini"]["discovered"] == 4
    assert all(req.url.path.endswith("/models") for req in requests)
    assert "benchmark" not in result
    with session_factory() as db:
        by_id = {r.upstream_model_id: r for r in db.scalars(select(AIModel)).all()}
        assert set(by_id) == {
            "models/gemini-3.8-flash",
            "models/gemini-4-carbon",
            "models/gemini-unknown-x",
            "models/text-embedding-004",
        }
        # Existing pricing evidence registry classification (fail-closed).
        assert by_id["models/gemini-3.8-flash"].model_metadata["pricing_verdict"] == "free"
        assert by_id["models/gemini-4-carbon"].model_metadata["pricing_verdict"] == "paid"
        assert by_id["models/gemini-4-carbon"].paid_or_unknown_cost is True
        assert by_id["models/text-embedding-004"].is_text_generation is False
    assert await gateway._get_members() == []  # nothing approved/verified/benched


async def test_long_retry_after_is_respected_not_retried_early(session_factory):
    cfg = _unapproved()
    attempts = []

    def respond(request: httpx.Request) -> httpx.Response:
        attempts.append(request)
        return httpx.Response(429, headers={"Retry-After": "30"})

    adapter_ = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway([cfg], {"p1": adapter_}, session_factory, make_config())
    result = await gateway.discover()
    assert result["providers"]["p1"]["status"] == "failed"
    assert result["providers"]["p1"]["error_category"] == "rate_limit"
    assert len(attempts) == 1  # did not poll again before Retry-After
    blocked_until = gateway.quota["p1"].blocked_until
    assert blocked_until > 1e9  # cooldown recorded from Retry-After
    again = await gateway.discover()
    assert again["providers"] == {}  # still in cooldown, no upstream call
    assert len(attempts) == 1
