import asyncio
import logging
import time
from email.utils import parsedate_to_datetime

import httpx

from app.core.config import settings
from app.modules.ai_engine.providers.base import BaseAIProvider


logger = logging.getLogger(__name__)

# Only retry rejected or unsubmitted requests. Lost responses can be billable.
MAX_ATTEMPTS = 3
RETRYABLE_STATUS_CODES = frozenset({429})
BACKOFF_BASE_SECONDS = 0.5
MAX_RETRY_DELAY_SECONDS = 5.0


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


def _error_for_status(status_code: int) -> AIProviderError:
    if status_code == 402:
        return AIProviderPaymentRequiredError(
            "AI provider returned HTTP 402 (payment or credits required).",
            status_code=status_code,
        )

    if status_code in (401, 403):
        return AIProviderAuthenticationError(
            f"AI provider returned HTTP {status_code}.",
            status_code=status_code,
        )

    if status_code in (400, 404, 422):
        return AIProviderInvalidRequestError(
            f"AI provider returned HTTP {status_code}.",
            status_code=status_code,
        )

    if status_code == 429:
        return AIProviderRateLimitError(
            "AI provider rate limited (HTTP 429).",
            status_code=status_code,
        )

    if status_code >= 500:
        return AIProviderServerError(
            f"AI provider returned HTTP {status_code}.",
            status_code=status_code,
        )

    return AIProviderError(
        f"AI provider returned HTTP {status_code}.",
        status_code=status_code,
    )


def _retry_delay(attempt: int, retry_after: str | None = None) -> float:
    if retry_after:
        try:
            seconds = float(retry_after)
        except ValueError:
            try:
                seconds = parsedate_to_datetime(retry_after).timestamp() - time.time()
            except (ValueError, TypeError, OverflowError, OSError):
                seconds = 0.0
        if seconds > 0:
            return seconds

    return min(
        BACKOFF_BASE_SECONDS * (2**attempt),
        MAX_RETRY_DELAY_SECONDS,
    )


class AIProvider(BaseAIProvider):

    async def generate(
        self,
        *,
        system_prompt: str,
        user_prompt: str,
        temperature: float | None = None,
        max_tokens: int | None = None,
    ) -> str:

        # Last upstream HTTP status (None when no response was received).
        # Exposed for diagnostics/smoke tests only; never includes a body.
        self.last_status_code: int | None = None

        api_url, api_key, model = self._get_configuration()

        temperature = (
            settings.AI_TEMPERATURE
            if temperature is None
            else temperature
        )

        max_tokens = (
            settings.AI_MAX_TOKENS
            if max_tokens is None
            else max_tokens
        )

        payload = {
            "model": model,
            "messages": [
                {
                    "role": "system",
                    "content": system_prompt,
                },
                {
                    "role": "user",
                    "content": user_prompt,
                },
            ],
        }

        if settings.AI_TEMPERATURE_ENABLED:
            payload["temperature"] = temperature

        max_tokens_field = settings.AI_MAX_TOKENS_FIELD

        if max_tokens_field != "none":
            payload[max_tokens_field] = max_tokens

        headers = {
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "User-Agent": "FarmMateAI/1.0",
        }

        limits = httpx.Limits(
            max_connections=10,
            max_keepalive_connections=5,
        )

        t_provider = time.perf_counter()

        deadline = time.monotonic() + settings.AI_TOTAL_TIMEOUT

        for attempt in range(MAX_ATTEMPTS):

            remaining = deadline - time.monotonic()

            if remaining <= 0:
                logger.error(
                    "AI provider total deadline exceeded before attempt %d",
                    attempt + 1,
                )
                raise AIProviderTimeoutError(
                    "AI request timed out."
                )

            attempt_timeout = min(
                settings.AI_REQUEST_TIMEOUT,
                remaining,
            )

            try:

                async with asyncio.timeout(remaining):

                    async with httpx.AsyncClient(
                        timeout=attempt_timeout,
                        limits=limits,
                    ) as client:

                        response = await client.post(
                            api_url,
                            headers=headers,
                            json=payload,
                        )

                        self.last_status_code = response.status_code

                        response.raise_for_status()

                        data = response.json()

            except (httpx.TimeoutException, TimeoutError) as exc:

                delay = _retry_delay(attempt)

                if (
                    isinstance(exc, (httpx.ConnectTimeout, httpx.PoolTimeout))
                    and attempt < MAX_ATTEMPTS - 1
                    and time.monotonic() + delay < deadline
                ):
                    await asyncio.sleep(delay)
                    continue

                logger.error(
                    "AI provider timeout after %d attempt(s)",
                    attempt + 1,
                )

                raise AIProviderTimeoutError(
                    "AI request timed out."
                ) from exc

            except httpx.HTTPStatusError as exc:

                status_code = exc.response.status_code

                logger.error(
                    "AI provider returned HTTP %s (attempt %d/%d)",
                    status_code,
                    attempt + 1,
                    MAX_ATTEMPTS,
                )

                if (
                    status_code in RETRYABLE_STATUS_CODES
                    and attempt < MAX_ATTEMPTS - 1
                ):
                    delay = _retry_delay(
                        attempt,
                        exc.response.headers.get("Retry-After"),
                    )

                    if time.monotonic() + delay < deadline:
                        await asyncio.sleep(delay)
                        continue

                raise _error_for_status(status_code) from exc

            except httpx.RequestError as exc:

                delay = _retry_delay(attempt)

                if (
                    isinstance(exc, httpx.ConnectError)
                    and attempt < MAX_ATTEMPTS - 1
                    and time.monotonic() + delay < deadline
                ):
                    await asyncio.sleep(delay)
                    continue

                logger.error(
                    "AI provider connection failed after %d attempt(s)",
                    attempt + 1,
                )

                raise AIProviderConnectionError(
                    "Unable to connect to AI provider."
                ) from exc

            except ValueError as exc:

                raise AIProviderError(
                    "AI provider returned invalid JSON."
                ) from exc

            if not isinstance(data, dict):

                raise AIProviderError(
                    "AI provider returned an invalid response."
                )

            choices = data.get("choices")

            if not isinstance(choices, list) or not choices:

                raise AIProviderError(
                    "No AI response received."
                )

            first_choice = choices[0]

            if not isinstance(first_choice, dict):

                raise AIProviderError(
                    "AI provider returned an invalid response."
                )

            message = first_choice.get("message")

            if not isinstance(message, dict):

                raise AIProviderError(
                    "AI provider returned an invalid response."
                )

            content = self._extract_content(message)

            if isinstance(content, str) and content.strip():

                t_provider_ms = round(
                    (time.perf_counter() - t_provider) * 1000,
                    1,
                )
                logger.info(
                    "ai_provider performance: provider=%.1fms attempts=%d "
                    "model=%s",
                    t_provider_ms,
                    attempt + 1,
                    model,
                )
                return content.strip()

            # A completed generation may have consumed the entire token budget.
            break

        raise AIProviderError(
            "AI returned an empty response."
        )

    @staticmethod
    def _extract_content(message: dict) -> str:
        """Extract text from OpenAI-compatible string or parts content."""

        content = message.get("content")

        if isinstance(content, str):
            return content.strip()

        if isinstance(content, list):
            parts: list[str] = []

            for part in content:
                if not isinstance(part, dict):
                    continue

                text = part.get("text")

                if isinstance(text, str):
                    parts.append(text)

            return "".join(parts).strip()

        return ""

    @staticmethod
    def _get_configuration() -> tuple[str, str, str]:

        api_url = settings.AI_API_URL.strip()
        api_key = settings.AI_API_KEY.get_secret_value().strip()
        model = settings.AI_MODEL.strip()

        missing = [
            name
            for name, value in (
                ("AI_API_URL", api_url),
                ("AI_API_KEY", api_key),
                ("AI_MODEL", model),
            )
            if not value
        ]

        if missing:

            raise AIProviderError(
                "AI configuration is incomplete: "
                f"{', '.join(missing)}."
            )

        if not api_url.startswith(
            ("http://", "https://")
        ):

            raise AIProviderError(
                "AI_API_URL must be a full http(s) URL."
            )

        return (
            AIProvider._build_chat_completions_url(api_url),
            api_key,
            model,
        )

    @staticmethod
    def _build_chat_completions_url(api_url: str) -> str:

        base_url = api_url.rstrip("/")

        if base_url.endswith("/chat/completions"):
            return base_url

        return f"{base_url}/chat/completions"
