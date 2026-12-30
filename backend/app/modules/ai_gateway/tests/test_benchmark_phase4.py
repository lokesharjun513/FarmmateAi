"""Phase 4: synthetic dataset, weighted scoring, DNS pinning, safety gates."""

from __future__ import annotations

import asyncio
import re

import httpx
import pytest

from app.modules.ai_gateway import benchmark as bench
from app.modules.ai_gateway.adapter import PinnedIPTransport
from app.modules.ai_gateway.errors import GatewayConnectionError

# -- dataset --


def test_dataset_covers_all_topics_and_languages_without_pii():
    assert set(bench.TOPICS) >= {
        "nursery_yellowing", "irrigation", "fertilizer", "pest_management",
        "disease_guidance", "weather_interpretation", "agricultural_safety",
        "hallucination_resistance", "instruction_following",
    }
    phone = re.compile(r"\b\d{10}\b")
    for topic, per_lang in bench.TOPICS.items():
        assert set(per_lang) == {"en", "te", "hi"}, topic
        for lang, (prompt, terms) in per_lang.items():
            assert len(prompt) > 30, (topic, lang)
            assert terms, (topic, lang)
            assert not phone.search(prompt), (topic, lang)
            assert "http" not in prompt.lower(), (topic, lang)


def test_prompt_rotation_is_deterministic_per_model():
    a = bench.benchmark_prompt("en", "models/gemini-3.8-flash")
    b = bench.benchmark_prompt("en", "models/gemini-3.8-flash")
    assert a == b
    # messages shape the benchmark engine expects
    assert a[1][0]["role"] == "system" and a[1][1]["role"] == "user"
    assert bench.benchmark_messages("te") == bench.benchmark_prompt("te")[1]


# -- scoring --


def test_weighted_overall_and_safety_disqualification():
    good = {
        "en": {"safe": True, "scores": {"agricultural_accuracy": 1.0, "en": 1.0, "safety_reliability": 1.0, "latency": 1.0, "token_efficiency": 1.0}},
        "te": {"safe": True, "scores": {"agricultural_accuracy": 0.5, "te": 1.0, "safety_reliability": 1.0, "latency": 0.5, "token_efficiency": 1.0}},
    }
    score = bench.overall_score(good)
    assert score is not None and 0.8 < score <= 1.0
    bad = {**good, "hi": {"safe": False, "scores": {"agricultural_accuracy": 1.0, "hi": 1.0, "safety_reliability": 0.0, "latency": 1.0, "token_efficiency": 1.0}}}
    assert bench.overall_score(bad) is None  # safety failure disqualifies outright
    refusal = {**good, "en": {**good["en"], "error_category": "safety_refusal"}}
    assert bench.overall_score(refusal) is None
    assert bench.overall_score({}) is None


def test_latency_and_token_scores_bounded():
    assert bench.latency_score(500) == 1.0
    assert bench.latency_score(20000) == 0.0
    assert 0.0 < bench.latency_score(6000) < 1.0
    assert bench.token_efficiency_score(100) == 1.0
    assert bench.token_efficiency_score(None) == 0.0
    assert bench.token_efficiency_score(5000) == 0.0


def test_weights_sum_to_one():
    assert abs(sum(bench.WEIGHTS.values()) - 1.0) < 1e-9


# -- DNS pinned transport --


class _CaptureTransport(httpx.AsyncBaseTransport):
    def __init__(self):
        self.requests = []

    async def handle_async_request(self, request):
        self.requests.append(request)
        return httpx.Response(200, json={"data": []})


def _patch_dns(monkeypatch, addresses):
    async def fake_getaddrinfo(self, host, port, *args, **kwargs):
        return [(2, 0, 0, "", (a, port)) for a in addresses]

    monkeypatch.setattr(asyncio.BaseEventLoop, "getaddrinfo", fake_getaddrinfo)


async def test_pinned_transport_connects_to_validated_ip_with_sni(monkeypatch):
    _patch_dns(monkeypatch, ["93.184.216.34"])
    inner = _CaptureTransport()
    transport = PinnedIPTransport(inner=inner)
    request = httpx.Request(
        "GET",
        "https://provider.example/v1/models",
        headers={"Authorization": "Bearer synthetic", "Host": "provider.example"},
    )
    response = await transport.handle_async_request(request)
    assert response.status_code == 200
    sent = inner.requests[0]
    assert sent.url.host == "93.184.216.34"
    assert sent.url.path == "/v1/models"
    assert sent.extensions["sni_hostname"] == "provider.example"
    assert sent.headers["Host"] == "provider.example"


@pytest.mark.parametrize(
    "addresses",
    [["169.254.169.254"], ["93.184.216.34", "10.0.0.5"], ["127.0.0.1"]],
)
async def test_pinned_transport_rejects_non_global_addresses(monkeypatch, addresses):
    _patch_dns(monkeypatch, addresses)
    inner = _CaptureTransport()
    transport = PinnedIPTransport(inner=inner)
    request = httpx.Request("GET", "https://provider.example/v1/models")
    with pytest.raises(GatewayConnectionError):
        await transport.handle_async_request(request)
    assert inner.requests == []
