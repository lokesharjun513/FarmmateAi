import logging

import pytest
from pydantic import SecretStr

from app.modules.ai_engine.providers.ai_provider import AIProvider


class FakeResponse:
    status_code = 200

    def raise_for_status(self):
        pass

    def json(self):
        return {
            "choices": [
                {
                    "message": {
                        "content": "advice",
                    }
                }
            ]
        }


class FakeClient:
    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, tb):
        return False

    async def post(self, *args, **kwargs):
        return FakeResponse()


@pytest.mark.asyncio
async def test_ai_provider_logs_timing_without_prompt_content(
    monkeypatch,
    caplog,
):
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.httpx.AsyncClient",
        lambda *args, **kwargs: FakeClient(),
    )
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_API_URL",
        "https://ai.example.test/v1",
    )
    monkeypatch.setattr(
        "app.modules.ai_engine.providers.ai_provider.settings.AI_API_KEY",
        SecretStr("secret-api-key"),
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

    system_prompt = "SYSTEM-SECRET-PROMPT"
    user_prompt = "USER-SECRET-QUESTION"

    with caplog.at_level(
        logging.INFO,
        logger="app.modules.ai_engine.providers.ai_provider",
    ):
        answer = await AIProvider().generate(
            system_prompt=system_prompt,
            user_prompt=user_prompt,
        )

    assert answer == "advice"
    messages = "\n".join(record.getMessage() for record in caplog.records)
    assert "ai_provider performance:" in messages
    assert "provider=" in messages
    assert "attempts=1" in messages
    assert "model=test-model" in messages
    assert system_prompt not in messages
    assert user_prompt not in messages
    assert "secret-api-key" not in messages
    assert "advice" not in messages
