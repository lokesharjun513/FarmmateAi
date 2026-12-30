"""Universal adapter: URL normalization, discovery shapes, chat parsing,
error taxonomy, UTF-8, credential isolation. All upstream is mocked."""

import json

import httpx
import pytest
from pydantic import SecretStr

from app.core.config import AIProviderConfig
from app.modules.ai_gateway.adapter import (
    OpenAICompatibleAdapter,
    build_chat_url,
    build_models_url,
    completion_model_id,
)
from app.modules.ai_gateway.errors import (
    GatewayAuthenticationError,
    GatewayConnectionError,
    GatewayEmptyResponseError,
    GatewayInvalidRequestError,
    GatewayInvalidResponseError,
    GatewayModelNotFoundError,
    GatewayRateLimitError,
    GatewayServerError,
)


def cfg(name="p1", url="https://p1.example/v1", key="secret-p1-key", **over):
    return AIProviderConfig(
        number=1, name=name, api_url=url, api_key=SecretStr(key), **over
    )


def adapter_with(handler, **kw):
    transport = httpx.MockTransport(handler)
    return OpenAICompatibleAdapter(cfg(**kw), transport=transport)


@pytest.mark.parametrize(
    "base,expected",
    [
        ("https://x.example/v1", "https://x.example/v1/chat/completions"),
        ("https://x.example/v1/", "https://x.example/v1/chat/completions"),
        ("https://x.example/v1/models", "https://x.example/v1/chat/completions"),
        (
            "https://x.example/v1/chat/completions",
            "https://x.example/v1/chat/completions",
        ),
        (
            "https://generativelanguage.googleapis.com/v1beta/openai/",
            "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions",
        ),
    ],
)
def test_chat_url_normalization(base, expected):
    assert build_chat_url(base) == expected


@pytest.mark.parametrize(
    "base,expected",
    [
        ("https://x.example/v1", "https://x.example/v1/models"),
        ("https://x.example/v1/", "https://x.example/v1/models"),
        ("https://x.example/v1/chat/completions", "https://x.example/v1/models"),
        ("https://x.example/v1/models", "https://x.example/v1/models"),
    ],
)
def test_models_url_normalization(base, expected):
    assert build_models_url(base) == expected


@pytest.mark.parametrize(
    ("name", "base", "discovered", "expected"),
    [
        (
            "gemini",
            "https://generativelanguage.googleapis.com/v1beta/openai/",
            "models/gemini-example",
            "gemini-example",
        ),
        (
            "google",
            "https://generativelanguage.googleapis.com/v1beta/openai",
            "gemini-example",
            "gemini-example",
        ),
        (
            "freeai",
            "https://freeai.example/v1",
            "cheaperinference/beam-contributor",
            "cheaperinference/beam-contributor",
        ),
        (
            "gemini",
            "https://future.example/v1",
            "models/vendor-model",
            "models/vendor-model",
        ),
    ],
)
async def test_model_identifier_normalization_at_completion_boundary(
    name, base, discovered, expected
):
    def handler(request):
        assert str(request.url) == build_chat_url(base)
        if request.url.host == "generativelanguage.googleapis.com":
            assert request.url.path == "/v1beta/openai/chat/completions"
        assert json.loads(request.content)["model"] == expected
        return httpx.Response(
            200,
            json={
                "model": "models/actual-returned",
                "choices": [{"message": {"content": "Synthetic answer"}}],
            },
        )

    adapter = adapter_with(handler, name=name, url=base)
    try:
        result = await adapter.chat(model_id=discovered, messages=[])
        assert result.requested_model == discovered
        assert result.completion_model_id == expected
        assert result.returned_model == "models/actual-returned"
        assert completion_model_id(base, expected) == expected
    finally:
        await adapter.aclose()


async def test_gemini_virtual_model_cannot_be_submitted_via_prefix():
    def handler(_request):
        pytest.fail("A virtual model ID must never reach the transport")

    adapter = adapter_with(
        handler, url="https://generativelanguage.googleapis.com/v1beta/openai"
    )
    with pytest.raises(GatewayInvalidRequestError):
        await adapter.chat(model_id="models/farmmate-auto", messages=[])


@pytest.mark.parametrize(
    ("status", "code", "message", "category", "suggestion"),
    [
        (
            404,
            "NOT_FOUND",
            "This model is no longer available to new users. Please use models/gemini-next.",
            "account_restricted",
            "models/gemini-next",
        ),
        (410, "NOT_FOUND", "This model has been retired.", "retired", None),
        (404, "NOT_FOUND", "Unknown model.", "model_not_found", None),
        (429, "RESOURCE_EXHAUSTED", "Quota exhausted.", "rate_limit", None),
        (503, "UNAVAILABLE", "Try later.", "server", None),
        (401, "UNAUTHENTICATED", "Invalid API key.", "authentication", None),
    ],
)
async def test_sanitized_upstream_error_evidence(
    status, code, message, category, suggestion
):
    adapter = adapter_with(
        lambda request: httpx.Response(
            status,
            headers={"x-request-id": "req-12345678"},
            json=[
                {
                    "error": {
                        "code": status,
                        "status": code,
                        "message": message + " secret-p1-key private user text",
                    }
                }
            ],
        ),
        url="https://generativelanguage.googleapis.com/v1beta/openai",
    )
    try:
        with pytest.raises(RuntimeError) as raised:
            await adapter.chat(model_id="models/gemini-example", messages=[])
        error = raised.value
        assert error.category == category
        assert error.upstream["http_status"] == status
        assert error.upstream["provider_status"] == code
        assert error.upstream["request_id"] == "req-12345678"
        assert error.upstream["timestamp"]
        assert error.upstream.get("suggested_model") == suggestion
        assert "secret-p1-key" not in str(error.upstream)
        assert "private user text" not in str(error.upstream)
    finally:
        await adapter.aclose()


@pytest.mark.asyncio
async def test_list_models_openai_shape():
    def handler(request):
        assert request.url.path == "/v1/models"
        assert request.headers["authorization"] == "Bearer secret-p1-key"
        return httpx.Response(
            200,
            json={
                "data": [
                    {"id": "model-a", "context_length": 128000},
                    {"id": "embed-x"},
                ]
            },
        )

    adapter = adapter_with(handler)
    models = await adapter.list_models()
    assert [m.upstream_id for m in models] == ["model-a", "embed-x"]
    assert models[0].context_length == 128000


@pytest.mark.asyncio
async def test_list_models_gemini_shape_and_pagination():
    calls = []

    def handler(request):
        calls.append(request.url.params.get("pageToken"))
        if not request.url.params.get("pageToken"):
            return httpx.Response(
                200,
                json={
                    "models": [
                        {
                            "name": "models/gemini-x",
                            "supportedGenerationMethods": ["generateContent"],
                        },
                        {
                            "name": "models/veo-video",
                            "supportedGenerationMethods": ["predict"],
                        },
                    ],
                    "nextPageToken": "tok2",
                },
            )
        return httpx.Response(
            200,
            json={
                "models": [{"name": "models/gemini-y"}],
            },
        )

    adapter = adapter_with(handler)
    models = await adapter.list_models()
    assert [m.upstream_id for m in models] == [
        "models/gemini-x", "models/veo-video", "models/gemini-y"
    ]
    assert models[1].capabilities["category"] == "video"
    assert models[1].capabilities["is_text_generation"] is False
    assert calls == [None, "tok2"]


@pytest.mark.asyncio
async def test_chat_success_parses_usage_and_returned_model():
    def handler(request):
        payload = json.loads(request.content)
        assert payload["model"] == "model-a"
        assert payload["max_tokens"] == 2500
        return httpx.Response(
            200,
            json={
                "model": "actual-returned-model",
                "choices": [
                    {
                        "finish_reason": "stop",
                        "message": {
                            "role": "assistant",
                            "content": "రైతు సోదరుడా, వరి బాగుంది.",
                        },
                    }
                ],
                "usage": {
                    "prompt_tokens": 12,
                    "completion_tokens": 30,
                    "completion_tokens_details": {"reasoning_tokens": 9},
                },
            },
        )

    adapter = adapter_with(handler)
    result = await adapter.chat(
        model_id="model-a",
        messages=[{"role": "user", "content": "hi"}],
        temperature=0.2,
        max_tokens=2500,
        timeout=5,
    )
    assert result.returned_model == "actual-returned-model"
    assert result.prompt_tokens == 12
    assert result.reasoning_tokens == 9
    assert "వరి" in result.text  # UTF-8 preserved


@pytest.mark.asyncio
async def test_chat_max_completion_tokens_field_and_no_temperature():
    seen = {}

    def handler(request):
        seen.update(json.loads(request.content))
        return httpx.Response(200, json={"choices": [{"message": {"content": "ok"}}]})

    adapter = adapter_with(handler)
    await adapter.chat(
        model_id="m",
        messages=[],
        temperature=0.2,
        max_tokens=100,
        timeout=5,
        include_temperature=False,
        max_tokens_field="max_completion_tokens",
    )
    assert seen["max_completion_tokens"] == 100
    assert "temperature" not in seen
    assert "max_tokens" not in seen


@pytest.mark.asyncio
async def test_chat_content_parts_and_empty_detection():
    def handler(request):
        return httpx.Response(
            200,
            json={
                "choices": [
                    {
                        "finish_reason": "length",
                        "message": {
                            "content": "",
                            "reasoning_content": "thinking only",
                        },
                    }
                ]
            },
        )

    adapter = adapter_with(handler)
    with pytest.raises(GatewayEmptyResponseError):
        await adapter.chat(model_id="m", messages=[], timeout=5)


@pytest.mark.parametrize(
    "status,exc_type",
    [
        (401, GatewayAuthenticationError),
        (403, GatewayAuthenticationError),
        (404, GatewayModelNotFoundError),
        (400, GatewayInvalidRequestError),
        (429, GatewayRateLimitError),
        (500, GatewayServerError),
        (502, GatewayServerError),
        (504, GatewayServerError),
        (503, GatewayServerError),
    ],
)
@pytest.mark.asyncio
async def test_chat_error_taxonomy(status, exc_type):
    def handler(request):
        headers = {"Retry-After": "7"} if status == 429 else {}
        return httpx.Response(status, json={"error": "boom"}, headers=headers)

    adapter = adapter_with(handler)
    with pytest.raises(exc_type) as info:
        await adapter.chat(model_id="m", messages=[], timeout=5)
    assert "secret-p1-key" not in str(info.value)
    if status == 429:
        assert info.value.retry_after == 7


@pytest.mark.asyncio
async def test_connection_error_classified():
    def handler(request):
        raise httpx.ConnectError("refused", request=request)

    adapter = adapter_with(handler)
    with pytest.raises(GatewayConnectionError):
        await adapter.chat(model_id="m", messages=[], timeout=5)


@pytest.mark.asyncio
async def test_redirects_not_followed():
    calls = []

    def handler(request):
        calls.append(str(request.url))
        return httpx.Response(302, headers={"Location": "https://evil.example/steal"})

    adapter = adapter_with(handler)
    with pytest.raises(GatewayInvalidResponseError):
        await adapter.chat(model_id="m", messages=[], timeout=5)
    # Exactly one request, to the configured host only: the redirect
    # target (which would receive the bearer token) is never called.
    assert len(calls) == 1
    assert "evil.example" not in calls[0]


@pytest.mark.asyncio
async def test_key_never_sent_to_other_provider():
    seen_hosts = []

    def handler(request):
        seen_hosts.append((str(request.url.host), request.headers.get("authorization")))
        return httpx.Response(200, json={"data": []})

    other = OpenAICompatibleAdapter(
        cfg(name="p2", url="https://p2.example/v1", key="secret-p2-key"),
        transport=httpx.MockTransport(handler),
    )
    await other.list_models()
    assert seen_hosts == [("p2.example", "Bearer secret-p2-key")]


@pytest.mark.parametrize(
    "body",
    [
        {},
        {"data": [{}]},
        {"data": [], "has_more": True},
        {"data": [{"id": "a"}], "total": 2},
        {"data": [{"id": "farmmate-auto"}]},
    ],
)
async def test_incomplete_inventory_fails(body):
    adapter = adapter_with(lambda request: httpx.Response(200, json=body))
    with pytest.raises(GatewayInvalidResponseError):
        await adapter.list_models()


async def test_openai_cursor_preserves_identity():
    def page(request):
        if request.url.params.get("after") == "one":
            return httpx.Response(
                200, json={"data": [{"id": "two"}], "has_more": False}
            )
        return httpx.Response(200, json={"data": [{"id": "one"}], "has_more": True})

    assert [m.upstream_id for m in await adapter_with(page).list_models()] == [
        "one",
        "two",
    ]
