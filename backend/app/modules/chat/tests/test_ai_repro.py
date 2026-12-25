import asyncio
import pytest
from app.modules.ai_engine.providers.ai_provider import AIProvider, AIProviderError

# This test calls a live external AI provider endpoint.  It is excluded
# from the normal regression suite (see pyproject.toml / -m "not external")
# because it requires network access to a paid third-party service.
# Deterministic mocked coverage for the AI provider contract lives in
# app/modules/ai_engine/tests/test_ai_provider.py.
@pytest.mark.asyncio
@pytest.mark.external
async def test_ai_provider_call():
    provider = AIProvider()

    try:
        response = await provider.generate(
            system_prompt="You are a helpful assistant.",
            user_prompt="Hello",
        )
        assert response.strip()
    except AIProviderError as e:
        print(f"Caught AIProviderError: {e}")
        pytest.fail(f"AIProviderError: {e}")
    except Exception as e:
        pytest.fail(type(e).__name__)

if __name__ == "__main__":
    asyncio.run(test_ai_provider_call())
