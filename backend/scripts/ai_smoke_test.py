"""AI gateway smoke test. Requires the migrated registry and owner approval.

Usage (from ``backend/``)::

    python scripts/ai_smoke_test.py

Uses the API configuration and may send multiple eligible upstream attempts
for one synthetic request. This writes gateway metrics.

It reports the provider hostname, model, whether a key is configured, the
HTTP status, duration, parsing result and a friendly failure reason.

It NEVER prints the API key, authorization headers, prompts or provider
response bodies.
"""

from __future__ import annotations

import asyncio
import sys
import time
from urllib.parse import urlparse

from app.core.config import settings
from app.modules.ai_engine.providers.ai_provider import (
    AIProvider,
    AIProviderAuthenticationError,
    AIProviderConnectionError,
    AIProviderError,
    AIProviderInvalidRequestError,
    AIProviderPaymentRequiredError,
    AIProviderRateLimitError,
    AIProviderTimeoutError,
)

SYSTEM_PROMPT = "You are a connectivity probe."
USER_PROMPT = "Reply with the single word OK."


def safe_hostname(url: str) -> str:
    """Provider hostname only - never the path, query or credentials."""

    try:
        parsed = urlparse(url)
    except ValueError:
        return "<invalid url>"

    return parsed.hostname or "<invalid url>"


def friendly_reason(error: BaseException) -> str:
    """Human-readable category. Never includes a provider body."""

    if isinstance(error, AIProviderPaymentRequiredError):
        return "The AI provider requires payment or credits."
    if isinstance(error, AIProviderAuthenticationError):
        return "The AI provider rejected the credentials."
    if isinstance(error, AIProviderInvalidRequestError):
        return (
            "The AI provider rejected the request. "
            "Check AI_API_URL and AI_MODEL."
        )
    if isinstance(error, AIProviderRateLimitError):
        return "The AI provider rate limited the request."
    if isinstance(error, AIProviderTimeoutError):
        return "The AI request timed out."
    if isinstance(error, AIProviderConnectionError):
        return "Could not connect to the AI provider."
    if isinstance(error, AIProviderError):
        text = str(error)
        if text.startswith("AI configuration is incomplete") or (
            "must be a full http" in text
        ):
            return (
                "AI configuration is invalid. Check AI_API_URL, "
                "AI_API_KEY and AI_MODEL."
            )
        return "The AI provider returned an error."

    return "Unexpected error."


def _print_header() -> None:
    if settings.AI_MODEL==settings.AI_GATEWAY_COMBO_NAME or not settings.AI_API_URL:
        print("Virtual model     : farmmate-auto")
        print("Enabled providers :",sum(p.enabled for p in settings.ai_providers))
        return
    api_key = settings.AI_API_KEY.get_secret_value().strip() if settings.AI_API_KEY else ""

    print("FarmMate AI provider smoke test")
    print("--------------------------------")
    print(f"Provider hostname : {safe_hostname(settings.AI_API_URL)}")
    print(f"Configured model  : {settings.AI_MODEL}")
    print(f"API key configured: {'Yes' if api_key else 'No'}")


async def run_smoke(provider: AIProvider) -> int:
    """Run one request; returns the process exit code."""

    _print_header()

    started = time.perf_counter()

    try:
        answer = await provider.generate(
            system_prompt=SYSTEM_PROMPT,
            user_prompt=USER_PROMPT,
            temperature=0,
        )
    except AIProviderError as error:
        duration = time.perf_counter() - started
        status = error.status_code

        if status is None:
            status = getattr(provider, "last_status_code", None)

        print(f"HTTP status       : {status if status is not None else 'no response'}")
        print(f"Response duration : {duration:.2f}s")
        print("Response parsing  : FAILED")
        print(f"Failure reason    : {friendly_reason(error)}")

        return 1
    except Exception:  # noqa: BLE001 - never print the raw exception body
        duration = time.perf_counter() - started

        print("HTTP status       : unknown")
        print(f"Response duration : {duration:.2f}s")
        print("Response parsing  : FAILED")
        print("Failure reason    : Unexpected error.")

        return 1

    duration = time.perf_counter() - started
    status = getattr(provider, "last_status_code", None)

    print(f"HTTP status       : {status if status is not None else '2xx (parsed)'}")
    print(f"Response duration : {duration:.2f}s")
    print(f"Response parsing  : OK ({len(answer)} characters)")
    print("Failure reason    : none")

    return 0


def main() -> int:
    return asyncio.run(run_smoke(AIProvider()))


if __name__ == "__main__":
    sys.exit(main())
