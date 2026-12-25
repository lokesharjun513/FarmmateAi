"""Exercise the application facade through real selection and mocked HTTP."""

import json

import httpx
import pytest

from app.modules.ai_engine.providers import ai_provider as api


@pytest.mark.parametrize("temperature,limit", [(None, None), (0, 100), (0.7, 500)])
async def test_generate_pooled_requests(upstream, temperature, limit):
    requests, replies, gateway = upstream
    provider = api.AIProvider()
    for content in [" advice ", [{"type": "text", "text": "advice"}]]:
        replies.append(
            httpx.Response(200, json={"choices": [{"message": {"content": content}}]})
        )
        assert (
            await provider.generate(
                system_prompt="system",
                user_prompt="soil",
                temperature=temperature,
                max_tokens=limit,
            )
            == "advice"
        )
        request = requests[-1]
        assert request.url == "https://p1.example/v1/chat/completions"
        assert request.headers["Authorization"] == "Bearer fixture-only-api-key"
        assert json.loads(request.content) == {
            "model": "farm-chat",
            "stream": False,
            "messages": [
                {"role": "system", "content": "system"},
                {"role": "user", "content": "soil"},
            ],
            "temperature": 0.2 if temperature is None else temperature,
            "max_tokens": limit or 2500,
        }
        assert request.extensions["timeout"]["read"] <= gateway.cfg.AI_ATTEMPT_TIMEOUT
        assert provider.last_status_code == 200
        assert provider.last_gateway_result.attempts == 1
        if len(requests) == 1:
            client = gateway.adapters["p1"]._client
        else:
            assert client is gateway.adapters["p1"]._client
    await gateway.aclose()
    assert client.is_closed


@pytest.mark.parametrize(
    "status,error",
    [
        (400, api.AIProviderInvalidRequestError),
        (401, api.AIProviderAuthenticationError),
        (402, api.AIProviderPaymentRequiredError),
        (403, api.AIProviderAuthenticationError),
        (422, api.AIProviderInvalidRequestError),
        (429, api.AIProviderRateLimitError),
        (500, api.AIProviderServerError),
        (503, api.AIProviderServerError),
    ],
)
async def test_status_and_no_same_candidate_replay(upstream, status, error):
    requests, replies, gateway = upstream
    replies.append(
        httpx.Response(
            status, text="sensitive response", headers={"Retry-After": "120"}
        )
    )
    with pytest.raises(error) as caught:
        await api.AIProvider().generate(system_prompt="system", user_prompt="soil")
    assert caught.value.status_code == status
    assert "sensitive response" not in str(caught.value)
    assert len(requests) == 1
    if status in (401, 402, 403, 429):
        with pytest.raises(api.AIProviderError):
            await api.AIProvider().generate(system_prompt="system", user_prompt="soil")
        assert len(requests) == 1
        assert gateway.snapshot()["providers"]["p1"]["circuit"] == "OPEN"


@pytest.mark.parametrize(
    "reply,error",
    [
        (httpx.ReadTimeout("lost"), api.AIProviderTimeoutError),
        (httpx.ConnectError("offline"), api.AIProviderConnectionError),
        (httpx.Response(200, text="not JSON"), api.AIProviderError),
        (httpx.Response(200, json=[]), api.AIProviderError),
        (httpx.Response(200, json={}), api.AIProviderError),
        (httpx.Response(200, json={"choices": [{}]}), api.AIProviderError),
        (
            httpx.Response(200, json={"choices": [{"message": {"content": "  "}}]}),
            api.AIProviderError,
        ),
        (
            httpx.Response(200, json={"cost": 1, "usage": {"cost": 0}}),
            api.AIProviderPaymentRequiredError,
        ),
    ],
)
async def test_unusable_completion_is_never_replayed_to_same_model(
    upstream, reply, error
):
    requests, replies, _ = upstream
    replies.append(reply)
    with pytest.raises(error):
        await api.AIProvider().generate(system_prompt="system", user_prompt="soil")
    assert len(requests) == 1
