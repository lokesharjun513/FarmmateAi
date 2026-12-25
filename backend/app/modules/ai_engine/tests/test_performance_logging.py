import json
import logging

import httpx

from app.modules.ai_engine.providers.ai_provider import AIProvider


async def test_ai_provider_logs_timing_without_prompt_content(upstream, caplog):
    _, replies, _ = upstream
    replies.append(
        httpx.Response(
            200, json={"choices": [{"message": {"content": "private-answer"}}]}
        )
    )
    with caplog.at_level(logging.INFO, logger="app.modules.ai_gateway.service"):
        assert (
            await AIProvider().generate(
                system_prompt="private-system", user_prompt="private-farm"
            )
            == "private-answer"
        )
    (event,) = [
        json.loads(r.getMessage())
        for r in caplog.records
        if r.name == "app.modules.ai_gateway.service"
    ]
    assert event["provider_name"] == "p1"
    assert event["requested_model"] == "farm-chat"
    assert event["attempt_number"] == 1
    assert event["request_duration_ms"] >= event["provider_duration_ms"] >= 0
    for private in (
        "fixture-only-api-key",
        "private-system",
        "private-farm",
        "private-answer",
    ):
        assert private not in caplog.text
