"""Existing application contract backed exclusively by the Combo."""

from app.modules.ai_engine.providers.base import BaseAIProvider


class AIProviderError(RuntimeError):
    """Raised when the AI provider cannot return a usable response."""

    category = "provider"
    status_code: int | None = None

    def __init__(
        self,
        message: str,
        *,
        status_code: int | None = None,
    ) -> None:
        super().__init__(message)
        self.status_code = status_code


class AIProviderRateLimitError(AIProviderError):
    category = "rate_limit"


class AIProviderAuthenticationError(AIProviderError):
    category = "authentication"


class AIProviderPaymentRequiredError(AIProviderError):
    category = "payment_required"


class AIProviderInvalidRequestError(AIProviderError):
    category = "invalid_request"


class AIProviderServerError(AIProviderError):
    category = "server"


class AIProviderTimeoutError(AIProviderError):
    category = "timeout"


class AIProviderConnectionError(AIProviderError):
    category = "connection"


class AIProvider(BaseAIProvider):
    async def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float | None = None,
        max_tokens: int | None = None,
        language: str | None = None,
    ) -> str:

        # Last upstream HTTP status (None when no response was received).
        # Exposed for diagnostics/smoke tests only; never includes a body.
        self.last_status_code: int | None = None
        self.last_gateway_result = None

        from app.modules.ai_gateway.errors import (
            GatewayAuthenticationError,
            GatewayConnectionError,
            GatewayEmptyResponseError,
            GatewayError,
            GatewayInvalidRequestError,
            GatewayInvalidResponseError,
            GatewayPaymentRequiredError,
            GatewayQueueFullError,
            GatewayRateLimitError,
            GatewaySafetyRefusalError,
            GatewayServerError,
            GatewayTimeoutError,
        )
        from app.modules.ai_gateway.service import get_gateway

        try:
            result = await get_gateway().generate(
                system_prompt=system_prompt,
                user_prompt=user_prompt,
                temperature=temperature,
                max_tokens=max_tokens,
                language=language,
            )
        except GatewayRateLimitError as exc:
            raise AIProviderRateLimitError(
                "AI provider rate limited (HTTP 429).", status_code=429
            ) from exc
        except GatewayAuthenticationError as exc:
            raise AIProviderAuthenticationError(
                f"AI provider returned HTTP {exc.status_code or 401}.",
                status_code=exc.status_code,
            ) from exc
        except GatewayPaymentRequiredError as exc:
            raise AIProviderPaymentRequiredError(
                "AI provider returned HTTP 402 (payment or credits required).",
                status_code=402,
            ) from exc
        except GatewayServerError as exc:
            raise AIProviderServerError(
                "AI provider unavailable.", status_code=exc.status_code
            ) from exc
        except GatewayTimeoutError as exc:
            raise AIProviderTimeoutError("AI request timed out.") from exc
        except GatewayConnectionError as exc:
            raise AIProviderConnectionError(
                "Unable to connect to AI provider."
            ) from exc
        except GatewayInvalidRequestError as exc:
            raise AIProviderInvalidRequestError(
                f"AI provider returned HTTP {exc.status_code or 400}.",
                status_code=exc.status_code,
            ) from exc
        except GatewayEmptyResponseError as exc:
            raise AIProviderError("AI returned an empty response.") from exc
        except GatewayInvalidResponseError as exc:
            raise AIProviderError("AI provider returned an invalid response.") from exc
        except GatewaySafetyRefusalError as exc:
            raise AIProviderError("AI safety refusal.") from exc
        except GatewayQueueFullError as exc:
            raise AIProviderError(
                "AI service is temporarily unavailable. Please try again."
            ) from exc
        except GatewayError as exc:
            raise AIProviderError(
                "AI service is temporarily unavailable. Please try again."
            ) from exc

        self.last_gateway_result = result
        self.last_status_code = 200
        return result.text
