"""Discovery reconciliation + automatic bounded benchmarking."""

import json
from dataclasses import replace

import httpx
import pytest
from sqlalchemy import select

from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.adapter import DiscoveredModel, OpenAICompatibleAdapter
from app.modules.ai_gateway.benchmark import benchmark_messages
from app.modules.ai_gateway.eligibility import detect_language
from app.modules.ai_gateway.errors import (
    GatewayAccountRestrictedError,
    GatewayModelRetiredError,
    GatewayServerError,
)
from app.modules.ai_gateway.models import AIModel, AIProvider
from app.modules.ai_gateway.tests.helpers import (
    FakeAdapter,
    chat_ok,
    make_config,
    make_gateway,
    make_session_factory,
    provider_cfg,
    seed_model,
)

GOOGLE_OPENAI_BASE = "https://generativelanguage.googleapis.com/v1beta/openai"


@pytest.fixture
def session_factory():
    factory = make_session_factory()
    yield factory
    factory.engine.dispose()
    from pathlib import Path

    Path(factory.db_path).unlink(missing_ok=True)


def multilingual_handler(mid, msgs, kw):
    prompt_language = detect_language(msgs[-1]["content"])
    texts = {
        "en": "Nitrogen deficiency is a likely cause; check leaf colour today.",
        "te": "నత్రజని లోపం ఒక కారణం కావచ్చు; ఈ రోజే ఆకు రంగును పరీక్షించండి.",
        "hi": "नाइट्रोजन की कमी एक कारण हो सकती है; आज ही पत्तियों का रंग जांचें।",
    }
    return chat_ok(texts[prompt_language])


async def test_gemini_inventory_prefix_changes_keep_existing_registry_records(
    session_factory,
):
    original = "models/gemini-test"
    cfg = replace(
        provider_cfg(name="gemini"),
        api_url=GOOGLE_OPENAI_BASE,
        free_models=("gemini-test",),
    )
    seed_model(session_factory, cfg, [original], benchmarks={original: {"en": True}})
    freeai = provider_cfg(2, "freeai")
    freeai_id = "cheaperinference/beam-contributor"
    seed_model(
        session_factory, freeai, [freeai_id], benchmarks={freeai_id: {"en": True}}
    )
    adapter = FakeAdapter("gemini")
    gateway = make_gateway(
        [cfg, freeai],
        {"gemini": adapter, "freeai": FakeAdapter("freeai")},
        session_factory,
        make_config(AI_AUTO_BENCHMARK=False),
    )
    await gateway._sync_combo()
    qualified = f"gemini::{original}"
    with session_factory() as db:
        model = db.scalar(select(AIModel).where(AIModel.qualified_id == qualified))
        model_id = model.id
        link_id = db.scalar(
            select(repo.AIComboModel.id).where(repo.AIComboModel.model_id == model_id)
        )
        repo.record_metric(
            db,
            model_id=model_id,
            provider_id=model.provider_id,
            language="en",
            success=True,
            latency_ms=100,
            error_category=None,
        )
        db.commit()
        metric_id = db.scalar(select(repo.AIModelMetric.id))
        benchmark_id = db.scalar(
            select(repo.AIModelBenchmark.id).where(
                repo.AIModelBenchmark.model_id == model_id
            )
        )

    for inventory in [("gemini-test",), ("gemini-test", original), (original,)]:
        adapter.models = [DiscoveredModel(mid, free_evidence=True) for mid in inventory]
        result = await gateway.discover(only="gemini")
        assert result["providers"]["gemini"]["added"] == 0
        assert {m.qualified_id for m in await gateway._get_members()} == {
            qualified,
            f"freeai::{freeai_id}",
        }

    with session_factory() as db:
        assert len(db.scalars(select(AIModel)).all()) == 2
        assert db.get(AIModel, model_id).upstream_model_id == original
        assert db.get(repo.AIComboModel, link_id).enabled
        assert db.get(repo.AIModelMetric, metric_id).model_id == model_id
        assert db.get(repo.AIModelBenchmark, benchmark_id).model_id == model_id

    adapter.models = [
        DiscoveredModel("gemini-test", free_evidence=True),
        DiscoveredModel(original, free_evidence=False),
    ]
    await gateway.discover(only="gemini")
    assert [m.qualified_id for m in await gateway._get_members()] == [
        f"freeai::{freeai_id}"
    ]


@pytest.mark.parametrize("status", [200, 404])
async def test_gemini_benchmark_and_combo_use_normalized_payload(
    session_factory, status
):
    original = "models/gemini-test"
    cfg = replace(
        provider_cfg(name="gemini"),
        api_url=GOOGLE_OPENAI_BASE,
        free_models=("gemini-test",),
    )
    freeai = provider_cfg(2, "freeai")
    freeai_id = "cheaperinference/beam-contributor"
    seed_model(
        session_factory,
        freeai,
        [freeai_id],
        benchmarks={freeai_id: dict.fromkeys(("en", "te", "hi"), True)},
    )
    calls = []

    def respond(request):
        if request.method == "GET":
            return httpx.Response(200, json={"data": [{"id": original}]})
        assert request.url.path == "/v1beta/openai/chat/completions"
        body = json.loads(request.content)
        assert body["model"] == "gemini-test"
        calls.append(body)
        if status == 404:
            return httpx.Response(
                404, json={"error": {"message": "private provider error"}}
            )
        reply = multilingual_handler(body["model"], body["messages"], {})
        return httpx.Response(
            200,
            json={
                "model": "gemini-served",
                "choices": [
                    {"message": {"content": reply.text}, "finish_reason": "stop"},
                ],
            },
        )

    adapter = OpenAICompatibleAdapter(cfg, transport=httpx.MockTransport(respond))
    gateway = make_gateway(
        [cfg, freeai],
        {"gemini": adapter, "freeai": FakeAdapter("freeai")},
        session_factory,
    )
    try:
        discovery = await gateway.discover(only="gemini")
        assert discovery["providers"]["gemini"]["status"] == "succeeded"
        benchmark = await gateway.run_benchmarks()
        assert benchmark == (
            {"ran": 3, "passed": 3} if status == 200 else {"ran": 1, "passed": 0}
        )
        assert len(calls) == benchmark["ran"]
        qualified = f"gemini::{original}"
        with session_factory() as db:
            model = db.scalar(select(AIModel).where(AIModel.qualified_id == qualified))
            assert model.active == (status == 200)
            evidence = repo.latest(db, [model.id])[model.id]["en"]
            assert evidence.evidence["requested_model"] == original
            assert evidence.evidence["completion_model_id"] == "gemini-test"
            assert evidence.evidence["qualified_id"] == qualified
            assert evidence.error_category == (
                None if status == 200 else "model_not_found"
            )
            assert "private provider error" not in str(evidence.evidence)

        members = {m.qualified_id for m in await gateway._get_members()}
        assert f"freeai::{freeai_id}" in members
        assert (qualified in members) == (status == 200)
        if status == 200:
            outcomes = [
                await gateway.generate(
                    system_prompt="Synthetic", user_prompt="soil", language="en"
                )
                for _ in range(4)
            ]
            result = next(o for o in outcomes if o.provider_name == "gemini")
            assert result.requested_model == original
            assert result.completion_model_id == "gemini-test"
            assert result.qualified_id == qualified
            assert result.returned_model == "gemini-served"
    finally:
        await gateway.aclose()


@pytest.mark.parametrize(
    "error_type", [GatewayAccountRestrictedError, GatewayModelRetiredError]
)
async def test_refresh_cannot_release_account_or_retirement_holds(
    session_factory, error_type
):
    original, replacement = "models/gemini-test", "models/gemini-next"
    cfg = replace(provider_cfg(name="gemini"), api_url=GOOGLE_OPENAI_BASE)
    freeai = provider_cfg(2, "freeai")
    freeai_id = "cheaperinference/beam-contributor"
    seed_model(session_factory, cfg, [original], benchmarks={original: {"en": True}})
    seed_model(
        session_factory, freeai, [freeai_id], benchmarks={freeai_id: {"en": True}}
    )
    adapters = {
        "gemini": FakeAdapter(
            "gemini",
            models=[
                DiscoveredModel("gemini-test", free_evidence=True),
                DiscoveredModel(replacement, free_evidence=True),
            ],
        ),
        "freeai": FakeAdapter("freeai"),
    }
    gateway = make_gateway(
        [cfg, freeai], adapters, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    error = error_type("unavailable")
    error.upstream = {"suggested_model": replacement}
    with session_factory() as db:
        held = db.scalar(
            select(AIModel).where(AIModel.qualified_id == f"gemini::{original}")
        )
        repo.record_model_error(held, error)
        db.commit()
    await gateway.discover(only="gemini")
    with session_factory() as db:
        models = db.scalars(select(AIModel)).all()
        held = next(m for m in models if m.qualified_id == f"gemini::{original}")
        assert held.active
        assert repo.availability_status(held, held.provider, {}) == error.category
        assert repo.replacement_candidate(held, models)[1].startswith(
            "eligible for testing"
        )
        assert [
            m.upstream_model_id for m in repo.models_needing_benchmark(db, "gemini")
        ] == [replacement]
    restarted = make_gateway([cfg, freeai], adapters, session_factory)
    assert [m.qualified_id for m in await restarted._get_members()] == [
        f"freeai::{freeai_id}"
    ]
    assert not adapters["gemini"].chat_calls


async def test_discovery_registers_benchmarks_and_builds_combo(session_factory):
    cfg = provider_cfg()
    adapter = FakeAdapter(
        "p1",
        handler=multilingual_handler,
        models=[
            DiscoveredModel(upstream_id="good-chat", free_evidence=True),
            DiscoveredModel(upstream_id="text-embedding-3"),
        ],
    )
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory,
        config=make_config(AI_AUTO_BENCHMARK=True),
    )
    report = await gateway.discover(force=True)

    assert report["providers"]["p1"]["status"] == "succeeded"
    with session_factory() as db:
        provider = db.scalar(select(AIProvider).where(AIProvider.name == "p1"))
        assert provider.discovery_status == "SUCCEEDED"
        rows = {r.upstream_model_id: r for r in db.scalars(select(AIModel)).all()}
        assert rows["good-chat"].qualified_id == "p1::good-chat"
        assert rows["good-chat"].is_text_generation is True
        assert rows["text-embedding-3"].is_text_generation is False

    members = await gateway._run_db(lambda db: repo.load_combo_members(db))
    assert [m.upstream_model_id for m in members] == ["good-chat"]
    assert set(members[0].languages) == {"en", "te", "hi"}


async def test_discovery_benchmark_language_mismatch_not_eligible(session_factory):
    cfg = provider_cfg()

    def always_english(mid, msgs, kw):
        return chat_ok("Check the soil for nitrogen deficiency and inspect the leaves.")

    adapter = FakeAdapter(
        "p1",
        handler=always_english,
        models=[DiscoveredModel(upstream_id="en-only", free_evidence=True)],
    )
    gateway = make_gateway(
        [cfg], {"p1": adapter}, session_factory,
        config=make_config(AI_AUTO_BENCHMARK=True),
    )
    await gateway.discover(force=True)

    members = await gateway._run_db(lambda db: repo.load_combo_members(db))
    assert [m.upstream_model_id for m in members] == ["en-only"]
    assert members[0].languages == ["en"]


async def test_failed_discovery_preserves_existing_registry(session_factory):
    cfg = provider_cfg()
    adapter = FakeAdapter(
        "p1",
        handler=multilingual_handler,
        models=[DiscoveredModel(upstream_id="good-chat")],
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway.discover(force=True)

    adapter.list_error = GatewayServerError("down", status_code=503)
    adapter.models = []
    report = await gateway.discover(force=True)
    assert report["providers"]["p1"]["status"] == "failed"

    with session_factory() as db:
        row = db.scalar(select(AIModel).where(AIModel.upstream_model_id == "good-chat"))
        assert row.active is True  # registry retained


async def test_removed_model_deactivated_on_next_discovery(session_factory):
    cfg = provider_cfg()
    adapter = FakeAdapter(
        "p1",
        handler=multilingual_handler,
        models=[DiscoveredModel(upstream_id="good-chat")],
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    await gateway.discover(force=True)

    adapter.models = [DiscoveredModel(upstream_id="new-chat")]
    await gateway.discover(force=True)

    with session_factory() as db:
        rows = {r.upstream_model_id: r for r in db.scalars(select(AIModel)).all()}
        assert rows["good-chat"].active is False
        assert rows["new-chat"].active is True


async def test_unapproved_provider_discovers_metadata_without_inference(session_factory):
    cfg = provider_cfg(approved=False, free=True)
    adapter = FakeAdapter(
        "p1",
        handler=multilingual_handler,
        models=[DiscoveredModel(upstream_id="good-chat", free_evidence=True)],
    )
    gateway = make_gateway([cfg], {"p1": adapter}, session_factory)
    result = await gateway.discover(force=True)
    assert result["providers"]["p1"]["status"] == "succeeded"
    assert result["providers"]["p1"]["added"] == 1

    members = await gateway._run_db(lambda db: repo.load_combo_members(db))
    assert members == []
    # Benchmarking requires approval: upstream chat must not be called
    # for benchmarking an unapproved provider's models.
    assert adapter.chat_calls == []


async def test_benchmark_budget_caps_models_per_run(session_factory):
    cfg = provider_cfg()
    models = [
        DiscoveredModel(upstream_id=f"m{i}", free_evidence=True) for i in range(6)
    ]
    adapter = FakeAdapter("p1", handler=multilingual_handler, models=models)
    gateway = make_gateway(
        [cfg],
        {"p1": adapter},
        session_factory,
        config=make_config(AI_AUTO_BENCHMARK=False, AI_BENCHMARK_MAX_MODELS_PER_RUN=2),
    )
    await gateway.discover(force=True)
    result = await gateway.run_benchmarks()
    # 2 models x 3 languages, not all 6 models.
    assert result["ran"] == 6


def test_benchmark_prompts_cover_supported_languages():
    for language in ("en", "te", "hi"):
        messages = benchmark_messages(language)
        assert detect_language(messages[-1]["content"]) == language


async def test_third_provider_restart_and_material_changes(session_factory):
    cfg = provider_cfg(9, "third")
    adapter = FakeAdapter(
        "third",
        handler=multilingual_handler,
        models=[DiscoveredModel("new", free_evidence=True)],
    )
    gw = make_gateway(
        [cfg], {"third": adapter}, session_factory,
        config=make_config(AI_AUTO_BENCHMARK=True),
    )
    await gw.discover()
    second = make_gateway(
        [cfg], {"third": adapter}, session_factory, make_config(AI_AUTO_BENCHMARK=False)
    )
    for lang in ("English", "Telugu", "Hindi"):
        from app.modules.ai_gateway.benchmark import benchmark_messages

        prompt = benchmark_messages(
            {"English": "en", "Telugu": "te", "Hindi": "hi"}[lang]
        )[-1]["content"]
        result = await second.generate(
            system_prompt="s", user_prompt=prompt, language=lang
        )
        assert result.provider_name == "third"
        assert (
            detect_language(result.text)
            == {"English": "en", "Telugu": "te", "Hindi": "hi"}[lang]
        )
    adapter.models = [DiscoveredModel("new", free_evidence=True, context_length=20000)]
    await second.discover(force=True)
    assert not await second._get_members()


async def test_restart_does_not_reuse_approval_for_changed_url_or_removed_allowlist(
    session_factory,
):
    from dataclasses import replace

    from app.modules.ai_gateway.errors import GatewayNoEligibleModelsError

    cfg = replace(provider_cfg(), free_models=("sample",))
    adapter = FakeAdapter(
        "p1", handler=multilingual_handler, models=[DiscoveredModel("sample")]
    )
    first = make_gateway(
        [cfg], {"p1": adapter}, session_factory,
        config=make_config(AI_AUTO_BENCHMARK=True),
    )
    await first.discover()
    assert len(adapter.chat_calls) == 3
    for changed in (
        replace(cfg, free_models=()),
        replace(cfg, api_url="https://new.example/v1"),
    ):
        restarted = make_gateway([changed], {"p1": adapter}, session_factory)
        with pytest.raises(GatewayNoEligibleModelsError):
            await restarted.generate(system_prompt="s", user_prompt="soil")
        await restarted.discover()
    assert len(adapter.chat_calls) == 3
    with session_factory() as db:
        assert not db.scalar(select(AIProvider)).approved
