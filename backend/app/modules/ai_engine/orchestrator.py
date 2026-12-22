from app.modules.ai_engine.providers.ai_provider import (
    AIProvider,
    AIProviderError,
)
from app.shared.exceptions import ValidationError


class AIOrchestrator:

    def __init__(self):
        self.provider = AIProvider()

    async def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float = 0.2,
        max_tokens: int = 500,
    ) -> str:

        try:

            return await self.provider.generate(
                system_prompt=system_prompt,
                user_prompt=user_prompt,
                temperature=temperature,
                max_tokens=max_tokens,
            )

        except AIProviderError:
            # Let AI provider errors (timeouts, HTTP errors, connection failures,
            # invalid JSON, empty responses) bubble up to the exception handler.
            # That handler maps AIProviderError -> HTTP 502.
            raise

        except Exception as exc:
            # Only truly unexpected errors become ValidationError (400).
            raise ValidationError(
                "Unable to generate AI response at the moment. Please try again."
            ) from exc