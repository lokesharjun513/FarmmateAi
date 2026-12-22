import time
from types import SimpleNamespace

import httpx
import pytest
from pydantic import SecretStr

from app.modules.ai_engine.providers.ai_provider import (
    AIProvider,
    AIProviderAuthenticationError,
    AIProviderError,
    AIProviderInvalidRequestError,
    AIProviderPaymentRequiredError,
    AIProviderRateLimitError,
    AIProviderServerError,
    AIProviderTimeoutError,
)


@pytest.fixture
def provider():
    return AIProvider()


@pytest.fixture
def mock_settings(monkeypatch):

    async def _no_sleep(_seconds):
        return None

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.asyncio.sleep",
        _no_sleep,
    )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_API_URL",
        "https://ai.example.test/v1",
    )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_API_KEY",
        SecretStr("test-api-key"),
    )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_MODEL",
        "test-model",
    )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_TEMPERATURE",
        0.2,
    )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_MAX_TOKENS",
        500,
    )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_REQUEST_TIMEOUT",
        30.0,
    )


@pytest.mark.parametrize(
    ("api_url", "expected_url"),
    [
        (
            "https://ai.example.test/v1",
            "https://ai.example.test/v1/chat/completions",
        ),
        (
            "https://ai.example.test/v1/",
            "https://ai.example.test/v1/chat/completions",
        ),
        (
            "https://ai.example.test/v1/chat/completions",
            "https://ai.example.test/v1/chat/completions",
        ),
        (
            "https://ai.example.test/v1/chat/completions/",
            "https://ai.example.test/v1/chat/completions",
        ),
    ],
)
def test_build_chat_completions_url(
    api_url,
    expected_url,
):

    assert (
        AIProvider._build_chat_completions_url(api_url)
        == expected_url
    )


def test_build_chat_completions_url_never_adds_a_version_segment():

    # The configured base owns the version path (/v1 or otherwise).
    assert (
        AIProvider._build_chat_completions_url("https://ai.example.test")
        == "https://ai.example.test/chat/completions"
    )


class MockResponse:

    def __init__(
        self,
        data,
        status_code=200,
        headers=None,
    ):
        self._data = data
        self.status_code = status_code
        self.headers = headers or {}

    def raise_for_status(self):

        if self.status_code >= 400:

            request = httpx.Request(
                "POST",
                "https://ai.example.test/v1/chat/completions",
            )

            response = httpx.Response(
                self.status_code,
                request=request,
                headers=self.headers,
            )

            raise httpx.HTTPStatusError(
                "HTTP error",
                request=request,
                response=response,
            )

    def json(self):

        return self._data


class MockAsyncClient:

    def __init__(
        self,
        *args,
        **kwargs,
    ):

        self.args = args
        self.kwargs = kwargs

        self.post_called = False
        self.post_args = None
        self.post_kwargs = None

    async def __aenter__(self):

        return self

    async def __aexit__(
        self,
        exc_type,
        exc,
        traceback,
    ):

        return False

    async def post(
        self,
        *args,
        **kwargs,
    ):

        self.post_called = True
        self.post_args = args
        self.post_kwargs = kwargs

        return MockResponse(
            {
                "choices": [
                    {
                        "message": {
                            "content": " AI response "
                        }
                    }
                ]
            }
        )


@pytest.mark.asyncio
async def test_generate_success(
    monkeypatch,
    provider,
    mock_settings,
):

    mock_client = MockAsyncClient()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: mock_client,
    )

    result = await provider.generate(
        system_prompt="You are FarmMate AI.",
        user_prompt="Give advice for rice.",
    )

    assert result == "AI response"


@pytest.mark.asyncio
async def test_generate_sends_correct_request(
    monkeypatch,
    provider,
    mock_settings,
):

    mock_client = MockAsyncClient()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: mock_client,
    )

    await provider.generate(
        system_prompt="System prompt",
        user_prompt="User prompt",
    )

    assert mock_client.post_called is True

    assert mock_client.post_args == (
        "https://ai.example.test/v1/chat/completions",
    )

    assert mock_client.post_kwargs["headers"] == {
        "Authorization": "Bearer test-api-key",
        "Content-Type": "application/json",
        "User-Agent": "FarmMateAI/1.0",
    }

    assert mock_client.post_kwargs["json"] == {
        "model": "test-model",
        "messages": [
            {
                "role": "system",
                "content": "System prompt",
            },
            {
                "role": "user",
                "content": "User prompt",
            },
        ],
        "temperature": 0.2,
        "max_tokens": 500,
    }


@pytest.mark.asyncio
async def test_generate_uses_custom_temperature_and_max_tokens(
    monkeypatch,
    provider,
    mock_settings,
):

    mock_client = MockAsyncClient()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: mock_client,
    )

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
        temperature=0.7,
        max_tokens=1000,
    )

    payload = mock_client.post_kwargs["json"]

    assert payload["temperature"] == 0.7
    assert payload["max_tokens"] == 1000


@pytest.mark.asyncio
async def test_generate_uses_settings_when_parameters_are_none(
    monkeypatch,
    provider,
    mock_settings,
):

    mock_client = MockAsyncClient()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: mock_client,
    )

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
        temperature=None,
        max_tokens=None,
    )

    payload = mock_client.post_kwargs["json"]

    assert payload["temperature"] == 0.2
    assert payload["max_tokens"] == 500


@pytest.mark.asyncio
async def test_generate_fails_when_choices_are_missing(
    monkeypatch,
    provider,
    mock_settings,
):

    class EmptyChoicesClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            return MockResponse(
                {
                    "choices": []
                }
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: EmptyChoicesClient(),
    )

    with pytest.raises(
        RuntimeError,
        match="No AI response received.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_fails_when_message_is_missing(
    monkeypatch,
    provider,
    mock_settings,
):

    class MissingMessageClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            return MockResponse(
                {
                    "choices": [
                        {}
                    ]
                }
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: MissingMessageClient(),
    )

    with pytest.raises(
        AIProviderError,
        match="AI provider returned an invalid response.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_fails_when_content_is_empty(
    monkeypatch,
    provider,
    mock_settings,
):

    class EmptyContentClient(MockAsyncClient):

        def __init__(self, *args, **kwargs):
            super().__init__(*args, **kwargs)
            self.post_count = 0

        async def post(
            self,
            *args,
            **kwargs,
        ):

            self.post_count += 1

            return MockResponse(
                {
                    "choices": [
                        {
                            "message": {
                                "content": ""
                            }
                        }
                    ]
                }
            )

    client = EmptyContentClient()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: client,
    )

    with pytest.raises(
        RuntimeError,
        match="AI returned an empty response.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_count == 1


@pytest.mark.asyncio
async def test_generate_requires_explicit_resubmission_after_empty_response(
    monkeypatch,
    provider,
    mock_settings,
):

    class FlakyContentClient(MockAsyncClient):

        def __init__(self, *args, **kwargs):
            super().__init__(*args, **kwargs)
            self.post_count = 0

        async def post(
            self,
            *args,
            **kwargs,
        ):

            self.post_count += 1

            content = "" if self.post_count == 1 else "AI response"

            return MockResponse(
                {
                    "choices": [
                        {
                            "message": {
                                "content": content
                            }
                        }
                    ]
                }
            )

    client = FlakyContentClient()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: client,
    )

    with pytest.raises(RuntimeError, match="empty response"):
        await provider.generate(system_prompt="System", user_prompt="User")
    assert client.post_count == 1
    result = await provider.generate(system_prompt="System", user_prompt="User")
    assert result == "AI response"
    assert client.post_count == 2


@pytest.mark.asyncio
async def test_generate_timeout(
    monkeypatch,
    provider,
    mock_settings,
):

    class TimeoutClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            raise httpx.TimeoutException(
                "Request timed out."
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: TimeoutClient(),
    )

    with pytest.raises(
        RuntimeError,
        match="AI request timed out.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_http_error(
    monkeypatch,
    provider,
    mock_settings,
):

    class HTTPErrorClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            request = httpx.Request(
                "POST",
                "https://ai.example.test/v1/chat/completions",
            )

            response = httpx.Response(
                401,
                request=request,
            )

            raise httpx.HTTPStatusError(
                "Unauthorized",
                request=request,
                response=response,
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: HTTPErrorClient(),
    )

    with pytest.raises(
        RuntimeError,
        match="AI provider returned HTTP 401.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_request_error(
    monkeypatch,
    provider,
    mock_settings,
):

    class RequestErrorClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            request = httpx.Request(
                "POST",
                "https://ai.example.test/v1/chat/completions",
            )

            raise httpx.RequestError(
                "Connection failed",
                request=request,
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: RequestErrorClient(),
    )

    with pytest.raises(
        RuntimeError,
        match="Unable to connect to AI provider.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_invalid_json(
    monkeypatch,
    provider,
    mock_settings,
):

    class InvalidJSONClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            class InvalidJSONResponse(MockResponse):

                def json(self):

                    raise ValueError(
                        "Invalid JSON"
                    )

            return InvalidJSONResponse({})

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: InvalidJSONClient(),
    )

    with pytest.raises(
        RuntimeError,
        match="AI provider returned invalid JSON.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_rejects_non_object_response(
    monkeypatch,
    provider,
    mock_settings,
):

    class ListResponseClient(MockAsyncClient):

        async def post(
            self,
            *args,
            **kwargs,
        ):

            return MockResponse([])

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: ListResponseClient(),
    )

    with pytest.raises(
        AIProviderError,
        match="AI provider returned an invalid response.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_configures_http_client(
    monkeypatch,
    provider,
    mock_settings,
):

    captured = {}

    class InspectClient(MockAsyncClient):

        def __init__(
            self,
            *args,
            **kwargs,
        ):

            captured["kwargs"] = kwargs

        async def post(
            self,
            *args,
            **kwargs,
        ):

            return MockResponse(
                {
                    "choices": [
                        {
                            "message": {
                                "content": "Response"
                            }
                        }
                    ]
                }
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        InspectClient,
    )

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert captured["kwargs"]["timeout"] == 30.0

    limits = captured["kwargs"]["limits"]

    assert limits.max_connections == 10
    assert limits.max_keepalive_connections == 5


@pytest.mark.asyncio
async def test_generate_rejects_blank_configuration(
    provider,
    mock_settings,
    monkeypatch,
):

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_API_KEY",
        SecretStr("   "),
    )

    with pytest.raises(
        RuntimeError,
        match="AI configuration is incomplete: AI_API_KEY.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


@pytest.mark.asyncio
async def test_generate_rejects_invalid_api_url(
    provider,
    mock_settings,
    monkeypatch,
):

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_API_URL",
        "ai.example.test/v1/chat/completions",
    )

    with pytest.raises(
        RuntimeError,
        match="AI_API_URL must be a full http\\(s\\) URL.",
    ):

        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )


# ============================================================
# RETRY / ERROR TAXONOMY
# ============================================================


def _success_response(content="Recovered"):
    return MockResponse(
        {
            "choices": [
                {
                    "message": {
                        "content": content
                    }
                }
            ]
        }
    )


class SequenceClient(MockAsyncClient):

    def __init__(self, responses):
        super().__init__()
        self._responses = list(responses)
        self.post_count = 0

    async def post(self, *args, **kwargs):
        self.post_count += 1

        item = (
            self._responses.pop(0)
            if len(self._responses) > 1
            else self._responses[0]
        )

        if isinstance(item, Exception):
            raise item

        return item


def _install(monkeypatch, client):
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: client,
    )


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("status_code", "error_type"),
    [
        (400, AIProviderInvalidRequestError),
        (401, AIProviderAuthenticationError),
        (402, AIProviderPaymentRequiredError),
        (403, AIProviderAuthenticationError),
        (404, AIProviderInvalidRequestError),
    ],
)
async def test_permanent_status_codes_are_not_retried(
    monkeypatch,
    provider,
    mock_settings,
    status_code,
    error_type,
):
    client = SequenceClient([MockResponse({}, status_code=status_code)])
    _install(monkeypatch, client)

    with pytest.raises(error_type):
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_count == 1


@pytest.mark.asyncio
async def test_payment_required_is_reported_without_secrets(
    monkeypatch,
    provider,
    mock_settings,
):
    client = SequenceClient([MockResponse({}, status_code=402)])
    _install(monkeypatch, client)

    with pytest.raises(AIProviderPaymentRequiredError) as exc_info:
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert "402" in str(exc_info.value)
    assert "test-api-key" not in str(exc_info.value)


@pytest.mark.asyncio
async def test_ambiguous_5xx_requires_explicit_resubmission(
    monkeypatch,
    provider,
    mock_settings,
):
    client = SequenceClient(
        [
            MockResponse({}, status_code=500),
            MockResponse({}, status_code=502),
            _success_response(),
        ]
    )
    _install(monkeypatch, client)

    for expected_calls in (1, 2):
        with pytest.raises(AIProviderServerError):
            await provider.generate(system_prompt="System", user_prompt="User")
        assert client.post_count == expected_calls
    result = await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert result == "Recovered"
    assert client.post_count == 3


@pytest.mark.asyncio
async def test_rate_limit_is_retried_then_succeeds(
    monkeypatch,
    provider,
    mock_settings,
):
    client = SequenceClient(
        [
            MockResponse({}, status_code=429),
            _success_response("After limit"),
        ]
    )
    _install(monkeypatch, client)

    result = await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert result == "After limit"
    assert client.post_count == 2


@pytest.mark.asyncio
async def test_rate_limit_exhaustion_raises_rate_limit_error(
    monkeypatch,
    provider,
    mock_settings,
):
    client = SequenceClient([MockResponse({}, status_code=429)])
    _install(monkeypatch, client)

    with pytest.raises(AIProviderRateLimitError):
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_count == 3


@pytest.mark.asyncio
async def test_server_error_does_not_replay_generation(
    monkeypatch,
    provider,
    mock_settings,
):
    client = SequenceClient([MockResponse({}, status_code=503)])
    _install(monkeypatch, client)

    with pytest.raises(AIProviderServerError):
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_count == 1


@pytest.mark.asyncio
async def test_retry_after_header_controls_backoff(
    monkeypatch,
    provider,
    mock_settings,
):
    delays = []

    async def _record_sleep(seconds):
        delays.append(seconds)

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.asyncio.sleep",
        _record_sleep,
    )

    client = SequenceClient(
        [
            MockResponse(
                {},
                status_code=429,
                headers={"Retry-After": "2"},
            ),
            _success_response(),
        ]
    )
    _install(monkeypatch, client)

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert delays == [2.0]


@pytest.mark.asyncio
async def test_retry_after_beyond_deadline_never_retries_early(
    provider, mock_settings, monkeypatch
):
    client = SequenceClient(
        [MockResponse({}, status_code=429, headers={"Retry-After": "3600"})]
    )
    monkeypatch.setattr(httpx, "AsyncClient", lambda *args, **kwargs: client)
    with pytest.raises(AIProviderRateLimitError):
        await provider.generate(system_prompt="System", user_prompt="User")
    assert client.post_count == 1


@pytest.mark.asyncio
async def test_lost_response_never_replays_paid_request(
    provider, mock_settings, monkeypatch
):
    from app.modules.ai_engine.providers.ai_provider import AIProviderConnectionError

    client = SequenceClient([httpx.ReadError("connection lost"), _success_response()])
    monkeypatch.setattr(httpx, "AsyncClient", lambda *args, **kwargs: client)
    with pytest.raises(AIProviderConnectionError):
        await provider.generate(system_prompt="System", user_prompt="User")
    assert client.post_count == 1


@pytest.mark.asyncio
async def test_connection_error_is_retried_then_succeeds(
    monkeypatch,
    provider,
    mock_settings,
):
    request = httpx.Request(
        "POST",
        "https://ai.example.test/v1/chat/completions",
    )

    client = SequenceClient(
        [
            httpx.ConnectError("boom", request=request),
            _success_response("Connected"),
        ]
    )
    _install(monkeypatch, client)

    result = await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert result == "Connected"
    assert client.post_count == 2


@pytest.mark.asyncio
async def test_ambiguous_timeout_never_replays_generation(
    monkeypatch,
    provider,
    mock_settings,
):
    client = SequenceClient(
        [
            httpx.TimeoutException("slow"),
        ]
    )
    _install(monkeypatch, client)

    with pytest.raises(AIProviderTimeoutError):
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_count == 1


@pytest.mark.asyncio
async def test_invalid_json_is_not_retried(
    monkeypatch,
    provider,
    mock_settings,
):
    class InvalidJSONResponse(MockResponse):

        def json(self):
            raise ValueError("Invalid JSON")

    client = SequenceClient([InvalidJSONResponse({})])
    _install(monkeypatch, client)

    with pytest.raises(AIProviderError, match="invalid JSON"):
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_count == 1


@pytest.mark.asyncio
async def test_generate_accepts_parts_content(
    monkeypatch,
    provider,
    mock_settings,
):
    class PartsClient(MockAsyncClient):

        async def post(self, *args, **kwargs):
            return MockResponse(
                {
                    "choices": [
                        {
                            "message": {
                                "content": [
                                    {"type": "text", "text": "Hello "},
                                    {"type": "text", "text": "farmer"},
                                ]
                            }
                        }
                    ]
                }
            )

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: PartsClient(),
    )

    result = await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert result == "Hello farmer"


# ============================================================
# PROVIDER-SPECIFIC PARAMETERS + TOTAL DEADLINE
# ============================================================


@pytest.mark.asyncio
async def test_temperature_can_be_omitted(
    monkeypatch,
    provider,
    mock_settings,
):
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_TEMPERATURE_ENABLED",
        False,
    )

    client = MockAsyncClient()
    _install(monkeypatch, client)

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    assert "temperature" not in client.post_kwargs["json"]


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("field", "present", "absent"),
    [
        ("max_completion_tokens", "max_completion_tokens", "max_tokens"),
        ("none", None, "max_tokens"),
    ],
)
async def test_max_tokens_field_is_configurable(
    monkeypatch,
    provider,
    mock_settings,
    field,
    present,
    absent,
):
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_MAX_TOKENS_FIELD",
        field,
    )

    client = MockAsyncClient()
    _install(monkeypatch, client)

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    payload = client.post_kwargs["json"]

    if present is None:
        assert "max_tokens" not in payload
        assert "max_completion_tokens" not in payload
    else:
        assert present in payload
        assert absent not in payload


@pytest.mark.asyncio
async def test_attempt_timeout_is_capped_by_total_deadline(
    monkeypatch,
    provider,
    mock_settings,
):
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_TOTAL_TIMEOUT",
        55.0,
    )

    clock = iter([0.0, 50.0])
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.time",
        SimpleNamespace(
            monotonic=lambda: next(clock),
            perf_counter=time.perf_counter,
        ),
    )

    captured = {}

    class InspectTimeoutClient(MockAsyncClient):

        def __init__(self, *args, **kwargs):
            captured["timeout"] = kwargs["timeout"]

        async def post(self, *args, **kwargs):
            return _success_response()

    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        InspectTimeoutClient,
    )

    await provider.generate(
        system_prompt="System",
        user_prompt="User",
    )

    # 55 s total deadline, 50 s already elapsed -> 5 s left for the attempt.
    assert captured["timeout"] == 5.0


@pytest.mark.asyncio
async def test_exhausted_deadline_skips_the_request(
    monkeypatch,
    provider,
    mock_settings,
):
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_TOTAL_TIMEOUT",
        55.0,
    )

    clock = iter([0.0, 100.0])
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.time",
        SimpleNamespace(
            monotonic=lambda: next(clock),
            perf_counter=time.perf_counter,
        ),
    )

    client = MockAsyncClient()
    _install(monkeypatch, client)

    with pytest.raises(AIProviderTimeoutError):
        await provider.generate(
            system_prompt="System",
            user_prompt="User",
        )

    assert client.post_called is False
