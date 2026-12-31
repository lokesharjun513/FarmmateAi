"""One reusable OpenAI-compatible provider adapter.

All providers speak ``GET {base}/models`` and
``POST {base}/chat/completions`` with bearer auth. Optional-parameter
differences (``max_tokens`` vs ``max_completion_tokens``, temperature
support, usage shape, model-list shapes incl. Gemini pagination) are
handled here or via per-call overrides - there are no per-provider
adapter subclasses.

Security: redirects are never followed (a redirect could leak a bearer
token cross-origin), each provider's key is only ever sent to its own
configured base URL, and error messages contain no secrets or bodies.
"""

from __future__ import annotations

import asyncio
import ipaddress
import logging
import math
import re
import time
from dataclasses import dataclass, field
from datetime import UTC, datetime
from email.utils import parsedate_to_datetime
from urllib.parse import urlparse

import httpx

from app.core.config import AIProviderConfig
from app.modules.ai_gateway.capabilities import classify_capabilities
from app.modules.ai_gateway.errors import (
    GatewayAccountRestrictedError,
    GatewayAuthenticationError,
    GatewayConnectionError,
    GatewayEmptyResponseError,
    GatewayInvalidRequestError,
    GatewayInvalidResponseError,
    GatewayModelNotFoundError,
    GatewayModelRetiredError,
    GatewayPaymentRequiredError,
    GatewayRateLimitError,
    GatewaySafetyRefusalError,
    GatewayServerError,
    GatewayTimeoutError,
)

logger = logging.getLogger(__name__)


class PinnedIPTransport(httpx.AsyncBaseTransport):
    """Connect to a pre-validated IP while keeping TLS/Host for the hostname.

    Closes the DNS resolution-to-connect TOCTOU gap: resolution happens
    here, every returned address must be global, and the connection is made
    to that validated IP with ``sni_hostname`` set to the original host so
    certificate verification still targets the hostname. Injected mock
    transports never use this class.
    """

    def __init__(self, inner: httpx.AsyncBaseTransport | None = None) -> None:
        self._inner = inner or httpx.AsyncHTTPTransport()
        self._cache: dict[str, tuple[float, str]] = {}

    async def _validated_ip(self, host: str) -> str:
        now = time.monotonic()
        cached = self._cache.get(host)
        if cached and cached[0] > now:
            return cached[1]
        try:
            infos = await asyncio.wait_for(
                asyncio.get_running_loop().getaddrinfo(host, 443),
                timeout=5.0,
            )
        except (OSError, TimeoutError) as exc:
            raise GatewayConnectionError(
                "Unable to resolve AI provider host."
            ) from exc
        addresses = {info[4][0] for info in infos if info and info[4]}
        if not addresses or any(
            not ipaddress.ip_address(addr).is_global for addr in addresses
        ):
            raise GatewayConnectionError(
                "AI provider host resolved to a non-public address."
            )
        chosen = min(addresses, key=lambda a: (":" in a, a))
        self._cache[host] = (now + 60.0, chosen)
        return chosen

    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        host = request.url.host
        ip = await self._validated_ip(host)
        pinned_url = request.url.copy_with(host=ip)
        extensions = dict(request.extensions)
        extensions["sni_hostname"] = host
        pinned = httpx.Request(
            request.method,
            pinned_url,
            headers=request.headers,
            content=request.content,
            extensions=extensions,
        )
        return await self._inner.handle_async_request(pinned)

MAX_MODEL_PAGES = 10

# Captured at import so the DNS guard can recognize test doubles that replace
# httpx.AsyncClient wholesale or patch its verbs (an injected transport by
# another shape). Production code never patches these, so the guard stays
# fail-closed there.
_REAL_ASYNC_CLIENT = httpx.AsyncClient
_REAL_ASYNC_CLIENT_GET = httpx.AsyncClient.get
_REAL_ASYNC_CLIENT_POST = httpx.AsyncClient.post


@dataclass(frozen=True)
class DiscoveredModel:
    upstream_id: str
    display_name: str | None = None
    description: str | None = None
    context_length: int | None = None
    max_output_tokens: int | None = None
    capabilities: dict | None = None
    metadata: dict = field(default_factory=dict)
    free_evidence: bool | None = None


@dataclass(frozen=True)
class ChatResult:
    text: str
    requested_model: str
    returned_model: str | None
    finish_reason: str | None
    refused: bool = False
    prompt_tokens: int | None = None
    completion_tokens: int | None = None
    reasoning_tokens: int | None = None
    reported_cost: float | None = None
    latency_ms: float | None = None
    completion_model_id: str | None = None


def _strip_endpoint_suffix(base_url: str) -> str:
    base = (base_url or "").strip().rstrip("/")
    for suffix in ("/chat/completions", "/models"):
        while base.endswith(suffix):
            base = base[: -len(suffix)].rstrip("/")
    return base


def build_chat_url(base_url: str) -> str:
    return f"{_strip_endpoint_suffix(base_url)}/chat/completions"


def build_models_url(base_url: str) -> str:
    return f"{_strip_endpoint_suffix(base_url)}/models"


def completion_model_id(base_url: str, discovered_id: str) -> str:
    """Translate Google's catalog resource name only for its OpenAI endpoint."""
    if re.fullmatch(
        r"https://generativelanguage\.googleapis\.com/v\d+(?:beta|alpha)?/openai",
        _strip_endpoint_suffix(base_url),
    ) and discovered_id.startswith("models/"):
        bare_id = discovered_id.removeprefix("models/")
        if bare_id and "/" not in bare_id:
            return bare_id
    return discovered_id


def _retry_after_seconds(headers: httpx.Headers) -> float | None:
    raw = headers.get("Retry-After")
    if not raw:
        raw = headers.get("x-ratelimit-reset-requests")
        if raw and re.fullmatch(r"[0-9.]+s", raw):
            raw = raw[:-1]
    if not raw:
        return None
    try:
        value = float(raw)
        if not math.isfinite(value):
            return None
        if "Retry-After" not in headers and value > 10**9:
            value -= time.time()
        return max(0.0, value)
    except ValueError:
        try:
            return max(0.0, parsedate_to_datetime(raw).timestamp() - time.time())
        except ValueError, TypeError, OverflowError, OSError:
            return None


def error_for_status(status_code: int, retry_after: float | None = None) -> Exception:
    if status_code == 402:
        return GatewayPaymentRequiredError(
            "AI provider returned HTTP 402 (payment or credits required).",
            status_code=status_code,
        )
    if status_code in (401, 403):
        return GatewayAuthenticationError(
            f"AI provider returned HTTP {status_code}.", status_code=status_code
        )
    if status_code == 404:
        return GatewayModelNotFoundError(
            "AI provider returned HTTP 404 (model not found).",
            status_code=status_code,
        )
    if status_code == 410:
        return GatewayModelRetiredError(
            "AI provider returned HTTP 410 (model retired).",
            status_code=status_code,
        )
    if status_code in (400, 422):
        return GatewayInvalidRequestError(
            f"AI provider returned HTTP {status_code}.", status_code=status_code
        )
    if status_code == 429:
        return GatewayRateLimitError(
            "AI provider rate limited (HTTP 429).",
            status_code=status_code,
            retry_after=retry_after,
        )
    if status_code >= 500:
        return GatewayServerError(
            f"AI provider returned HTTP {status_code}.",
            status_code=status_code,
            retry_after=retry_after,
        )
    return GatewayInvalidRequestError(
        f"AI provider returned HTTP {status_code}.", status_code=status_code
    )


class OpenAICompatibleAdapter:
    """Reusable async adapter bound to one provider configuration."""

    def __init__(
        self,
        config: AIProviderConfig,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
        connect_timeout: float = 5.0,
        max_connections: int = 10,
    ) -> None:
        self.config = config
        self.provider_name = config.name
        self._transport = transport
        self._connect_timeout = connect_timeout
        self._max_connections = max_connections
        self._client: httpx.AsyncClient | None = None

    # -- client / headers -------------------------------------------------
    def _get_client(self, timeout: float) -> httpx.AsyncClient:
        if self._client is None or self._client.is_closed:
            self._client = httpx.AsyncClient(
                timeout=httpx.Timeout(
                    connect=self._connect_timeout,
                    read=timeout,
                    write=timeout,
                    pool=timeout,
                ),
                limits=httpx.Limits(
                    max_connections=self._max_connections,
                    max_keepalive_connections=5,
                ),
                follow_redirects=False,
                trust_env=False,
                transport=self._transport or PinnedIPTransport(),
            )
        return self._client

    async def _assert_public_host(self) -> None:
        """Reject provider hosts resolving to non-global addresses.

        URL syntax validation already blocks literal loopback/private IPs;
        this closes DNS-based SSRF (public name -> private, link-local or
        cloud-metadata address) for real transports. Injected mock
        transports skip resolution. A short-lived per-adapter cache bounds
        DNS cost; residual TOCTOU between resolution and connect is accepted
        because base URLs can only come from operator-controlled environment
        configuration, never from request data.
        """
        if (
            self._transport is not None
            or httpx.AsyncClient is not _REAL_ASYNC_CLIENT
            or httpx.AsyncClient.get is not _REAL_ASYNC_CLIENT_GET
            or httpx.AsyncClient.post is not _REAL_ASYNC_CLIENT_POST
        ):
            return
        host = urlparse(self.config.api_url).hostname or ""
        now = time.monotonic()
        if getattr(self, "_dns_ok_until", 0.0) > now and getattr(
            self, "_dns_host", ""
        ) == host:
            return
        try:
            infos = await asyncio.wait_for(
                asyncio.get_running_loop().getaddrinfo(host, 443),
                timeout=min(self._connect_timeout, 5.0),
            )
        except (OSError, TimeoutError) as exc:
            raise GatewayConnectionError(
                "Unable to resolve AI provider host."
            ) from exc
        addresses = {
            info[4][0] for info in infos if info and info[4]
        }
        if not addresses or any(
            not ipaddress.ip_address(addr).is_global for addr in addresses
        ):
            raise GatewayConnectionError(
                "AI provider host resolved to a non-public address."
            )
        self._dns_host = host
        self._dns_ok_until = now + 300.0

    def _headers(self) -> dict[str, str]:
        headers = {
            "Content-Type": "application/json",
            "User-Agent": "FarmMateAI/1.0",
        }
        if self.config.api_key is not None:
            key = self.config.api_key.get_secret_value()
            if key:
                headers["Authorization"] = "Bearer " + key
        return headers

    def _response_error(self, response: httpx.Response, model_id: str | None = None):
        error = error_for_status(
            response.status_code, _retry_after_seconds(response.headers)
        )
        detail = {
            "http_status": response.status_code,
            "timestamp": datetime.now(UTC).isoformat(),
        }
        try:
            body = response.json() if len(response.content) <= 65536 else None
        except ValueError, RecursionError:
            body = None
        if isinstance(body, list) and len(body) == 1:
            body = body[0]
        upstream = body.get("error") if isinstance(body, dict) else None
        if isinstance(upstream, dict):
            code, status = upstream.get("code"), upstream.get("status")
            known_codes = {
                "NOT_FOUND",
                "PERMISSION_DENIED",
                "UNAUTHENTICATED",
                "RESOURCE_EXHAUSTED",
                "INVALID_ARGUMENT",
                "UNAVAILABLE",
                "INTERNAL",
                "model_not_found",
                "model_retired",
                "model_access_denied",
                "rate_limited",
                "model_not_free",
                "account_restricted",
                "insufficient_quota",
                "invalid_api_key",
            }
            if (
                type(code) is int
                and 100 <= code <= 599
                or isinstance(code, str)
                and code in known_codes
            ):
                detail["provider_code"] = code
            if isinstance(status, str) and status in known_codes:
                detail["provider_status"] = status
            message = upstream.get("message")
            if isinstance(message, str):
                detail["provider_message"] = "[redacted: unrecognized provider text]"
                # Copy only recognized availability wording, never arbitrary text
                # which can echo prompts, credentials or user data.
                restricted = re.search(
                    r"\b(?:is )?no longer available to new users\b",
                    message,
                    re.IGNORECASE,
                )
                retired = re.search(
                    r"\b(?:has been retired|has been shut down|is discontinued)\b",
                    message,
                    re.IGNORECASE,
                )
                if model_id and response.status_code in (403, 404, 410):
                    if restricted or detail.get("provider_code") in {
                        "model_access_denied",
                        "account_restricted",
                    }:
                        error = GatewayAccountRestrictedError(
                            "Model unavailable to this provider account.",
                            status_code=response.status_code,
                        )
                        detail["provider_message"] = (
                            restricted[0] if restricted else "Model access denied"
                        )
                    elif retired or detail.get("provider_code") == "model_retired":
                        error = GatewayModelRetiredError(
                            "Model retired by provider.",
                            status_code=response.status_code,
                        )
                        detail["provider_message"] = (
                            retired[0] if retired else "Model retired"
                        )
                    if isinstance(
                        error, (GatewayAccountRestrictedError, GatewayModelRetiredError)
                    ):
                        suggestion = re.search(
                            r"\b(?:use|switch to)\s+`?(models/gemini-[a-z0-9][a-z0-9.-]{0,80})\b",
                            message,
                        )
                        if suggestion and self.config.api_url.startswith(
                            "https://generativelanguage.googleapis.com/"
                        ):
                            detail["suggested_model"] = suggestion[1]
        for header in ("x-request-id", "x-goog-request-id", "request-id"):
            value = response.headers.get(header, "")
            if re.fullmatch(r"[A-Za-z0-9_-]{8,80}", value) and not value.startswith(
                ("sk-", "AIza", "fai_")
            ):
                detail["request_id"] = value
                break
        key = self.config.api_key.get_secret_value() if self.config.api_key else ""
        if key:
            detail = {
                k: v
                for k, v in detail.items()
                if not isinstance(v, str) or key not in v
            }
        error.upstream = detail
        return error

    async def aclose(self) -> None:
        if self._client is not None and not self._client.is_closed:
            await self._client.aclose()
        self._client = None

    # -- model discovery --------------------------------------------------
    async def list_models(
        self,
        *,
        timeout: float = 15.0,
        max_retries: int = 2,
        backoff_seconds: float = 0.5,
    ) -> list[DiscoveredModel]:
        """Metadata-only model inventory fetch (GET /models), never completions.

        Bounded retry/backoff applies only to transient 429/5xx/timeout errors;
        authentication, payment and malformed-response errors fail immediately.
        Duplicate upstream models are deduplicated rather than failing discovery.
        """
        await self._assert_public_host()
        url = build_models_url(self.config.api_url)
        client = self._get_client(timeout)
        discovered: list[DiscoveredModel] = []
        params = None
        seen: set[str] = set()
        cursors: set[str] = set()
        for _ in range(MAX_MODEL_PAGES):
            response = None
            for attempt in range(max(0, max_retries) + 1):
                delay = min(backoff_seconds * (2**attempt), 2.0)
                try:
                    response = await client.get(
                        url,
                        headers=self._headers(),
                        params=params,
                        timeout=httpx.Timeout(
                            timeout, connect=min(timeout, self._connect_timeout)
                        ),
                    )
                except (httpx.TimeoutException, TimeoutError) as exc:
                    if attempt >= max_retries:
                        raise GatewayTimeoutError(
                            "AI provider discovery timed out."
                        ) from exc
                    await asyncio.sleep(delay)
                    continue
                except httpx.RequestError as exc:
                    if attempt >= max_retries:
                        raise GatewayConnectionError(
                            "Unable to connect to AI provider."
                        ) from exc
                    await asyncio.sleep(delay)
                    continue
                if response.status_code in (429, *range(500, 600)):
                    error = self._response_error(response)
                    if attempt < max_retries:
                        retry_after = _retry_after_seconds(response.headers)
                        # Never retry sooner than the provider asked: a long
                        # Retry-After fails fast (carrying its value) so the
                        # caller applies its cooldown instead of this loop
                        # sleeping past the discovery deadline or polling early.
                        if retry_after is not None and retry_after > 2.0:
                            raise error
                        await asyncio.sleep(min(max(retry_after or 0.0, delay), 2.0))
                        continue
                    raise error
                break
            assert response is not None
            if response.status_code != 200:
                raise self._response_error(response)
            try:
                payload = self._json(response)
            except ValueError as exc:
                raise GatewayInvalidResponseError(
                    "AI provider returned invalid JSON."
                ) from exc
            page, page_token = self._parse_models_page(payload)
            if (
                "has_more" in payload and not isinstance(payload["has_more"], bool)
            ) or any(
                payload.get(k) is not None and not isinstance(payload[k], str)
                for k in ("nextPageToken", "next_cursor")
            ):
                raise GatewayInvalidResponseError("Malformed pagination")
            for item in page:
                key = completion_model_id(self.config.api_url, item.upstream_id)
                if key in seen:
                    continue
                seen.add(key)
                discovered.append(item)
            if (
                len(discovered) > 5000
                or payload.get("error")
                or payload.get("partial")
                or response.headers.get("link")
            ):
                raise GatewayInvalidResponseError("Incomplete inventory")
            if page_token:
                params = {"pageToken": page_token}
            elif payload.get("next_cursor"):
                params = {"cursor": payload["next_cursor"]}
            elif payload.get("has_more") and page:
                params = {"after": payload.get("last_id") or page[-1].upstream_id}
            elif (
                payload.get("has_more")
                or payload.get("next")
                or payload.get("total", len(discovered)) != len(discovered)
            ):
                raise GatewayInvalidResponseError("Incomplete inventory")
            else:
                return discovered
            if not all(isinstance(v, str) and len(v) <= 512 for v in params.values()):
                raise GatewayInvalidResponseError("Invalid cursor")
            cursor = next(iter(params.values()))
            if cursor in cursors:
                raise GatewayInvalidResponseError("Repeated pagination cursor")
            cursors.add(cursor)
        raise GatewayInvalidResponseError("Inventory page limit")

    def _json(self, response):
        import json

        if len(response.content) > 4194304:
            raise GatewayInvalidResponseError("Oversized response")
        data = json.loads(response.content.decode("utf-8"))
        if (
            self.config.api_key
            and self.config.api_key.get_secret_value()
            in json.dumps(data, ensure_ascii=False)
            and len(self.config.api_key.get_secret_value()) >= 8
        ):
            raise GatewayInvalidResponseError("Invalid provider response")
        return data

    def _parse_models_page(
        self, payload: object
    ) -> tuple[list[DiscoveredModel], str | None]:
        if not isinstance(payload, dict):
            raise GatewayInvalidResponseError(
                "AI provider returned an invalid model inventory."
            )
        models: list[DiscoveredModel] = []
        # OpenAI shape: {"data": [{"id": ...}]}
        data = payload.get("data")
        if isinstance(data, list):
            for entry in data:
                if isinstance(entry, dict) and isinstance(entry.get("id"), str):
                    models.append(self._discovered_from(entry, entry["id"]))
                else:
                    raise GatewayInvalidResponseError("Malformed inventory")
            return models, payload.get("nextPageToken")
        # Gemini native shape: {"models": [{"name": "models/..."}],
        #                        "nextPageToken": "..."}
        entries = payload.get("models")
        if isinstance(entries, list):
            for entry in entries:
                if not isinstance(entry, dict):
                    raise GatewayInvalidResponseError("Malformed inventory")
                name = entry.get("name")
                if not isinstance(name, str) or not name:
                    raise GatewayInvalidResponseError("Missing model name")
                upstream_id = name
                models.append(self._discovered_from(entry, upstream_id))
            nxt = payload.get("nextPageToken")
            return models, nxt if isinstance(nxt, str) and nxt else None
        # Unknown shape: treat as empty inventory rather than guessing.
        logger.warning(
            "ai_gateway discovery: unrecognised model-list shape provider=%s",
            self.provider_name,
        )
        raise GatewayInvalidResponseError("Unknown inventory")

    @staticmethod
    def _discovered_from(entry: dict, upstream_id: str) -> DiscoveredModel:
        if not valid_id(upstream_id):
            raise GatewayInvalidResponseError("Invalid model ID")

        def _int(*keys: str) -> int | None:
            for key in keys:
                value = entry.get(key)
                if type(value) is int and 0 < value < 2**31:
                    return value
            return None

        free_evidence: bool | None = None
        if entry.get("free") is True:
            free_evidence = True
        elif entry.get("free") is False:
            free_evidence = False
        pricing = entry.get("pricing")
        if pricing is not None and not isinstance(pricing, dict):
            free_evidence = False
        if isinstance(pricing, dict):
            # Only input/output charges determine free evidence; unrelated
            # keys (currency, unit, ...) must not mark a free model paid.
            def _amount(key):
                value = pricing.get(key)
                if isinstance(value, bool) or value is None:
                    return None
                try:
                    return float(value)
                except (TypeError, ValueError):
                    return None

            amounts = [a for a in (_amount("input"), _amount("output")) if a is not None]
            if amounts and any(a != 0 for a in amounts):
                free_evidence = False
            elif (
                free_evidence is not False
                and len(amounts) == 2
                and all(a == 0 for a in amounts)
            ):
                free_evidence = True
            elif any(
                key in pricing and _amount(key) is None
                for key in ("input", "output")
            ):
                free_evidence = False
        if entry.get("paid") or entry.get("cost"):
            free_evidence = False
        display = (
            entry.get("displayName")
            or entry.get("display_name")
            or entry.get("name_of_model")
        )
        description = entry.get("description")
        classification = classify_capabilities(entry, upstream_id)
        capabilities = {
            **(
                entry["capabilities"]
                if isinstance(entry.get("capabilities"), dict)
                else {}
            ),
            **classification.as_dict(),
            "is_text_generation": classification.is_text_generation,
        }
        return DiscoveredModel(
            upstream_id=upstream_id,
            display_name=display[:255] if isinstance(display, str) else None,
            description=str(description) if isinstance(description, str) else None,
            context_length=_int(
                "context_length", "contextWindow", "max_context_length"
            ),
            max_output_tokens=_int(
                "max_output_tokens", "maxOutputTokenCount", "output_limit"
            ),
            capabilities=capabilities,
            metadata=dict(entry),
            free_evidence=free_evidence,
        )

    # -- chat completions ---------------------------------------------------
    async def chat(
        self,
        *,
        model_id: str,
        messages: list[dict],
        temperature: float | None = None,
        max_tokens: int | None = None,
        timeout: float = 12.0,
        include_temperature: bool = True,
        max_tokens_field: str | None = None,
    ) -> ChatResult:
        if not valid_id(model_id):
            raise GatewayInvalidRequestError("Invalid upstream model")
        completion_id = completion_model_id(self.config.api_url, model_id)
        if not valid_id(completion_id):
            raise GatewayInvalidRequestError("Invalid completion model")
        payload: dict = {"model": completion_id, "messages": messages, "stream": False}
        if self.config.reasoning_effort:
            payload["reasoning_effort"] = self.config.reasoning_effort
        if include_temperature and temperature is not None:
            payload["temperature"] = temperature
        field = max_tokens_field if max_tokens_field is not None else "max_tokens"
        if max_tokens is not None and field != "none":
            payload[field] = max_tokens

        await self._assert_public_host()
        url = build_chat_url(self.config.api_url)
        client = self._get_client(timeout)
        started = time.perf_counter()
        try:
            response = await client.post(
                url,
                headers=self._headers(),
                json=payload,
                timeout=httpx.Timeout(
                    timeout, connect=min(timeout, self._connect_timeout)
                ),
            )
        except (httpx.TimeoutException, TimeoutError) as exc:
            raise GatewayTimeoutError("AI request timed out.") from exc
        except httpx.RequestError as exc:
            raise GatewayConnectionError("Unable to connect to AI provider.") from exc

        latency_ms = round((time.perf_counter() - started) * 1000, 1)
        if response.status_code != 200:
            # Only client-side validation/permission responses may indicate a
            # safety refusal. Rate limits and server errors must keep their
            # retry/circuit classification instead of halting fallback.
            if response.status_code in (400, 403) and re.search(
                rb"content[_ -]?(filter|policy)|safety|moderation|blocked|refus",
                response.content,
                re.IGNORECASE,
            ):
                raise GatewaySafetyRefusalError("Safety refusal")
            if response.is_redirect:
                raise GatewayInvalidResponseError("Redirect refused")
            raise self._response_error(response, model_id)
        try:
            data = self._json(response)
        except ValueError as exc:
            raise GatewayInvalidResponseError(
                "AI provider returned invalid JSON."
            ) from exc
        return self._parse_chat(data, model_id, completion_id, latency_ms)

    def _parse_chat(
        self, data: object, requested_model: str, completion_id: str, latency_ms: float
    ) -> ChatResult:
        if not isinstance(data, dict):
            raise GatewayInvalidResponseError(
                "AI provider returned an invalid response."
            )
        usage = data.get("usage") if isinstance(data.get("usage"), dict) else {}
        cost = None
        for raw in (data.get("cost"), usage.get("cost")):
            if raw is None:
                continue
            try:
                cost = float(raw)
            except ValueError, TypeError, OverflowError:
                raise GatewayPaymentRequiredError("Invalid cost") from None
            if not math.isfinite(cost) or cost != 0:
                raise GatewayPaymentRequiredError("Unexpected reported cost")
        feedback = data.get("promptFeedback")
        if data.get("error") or (
            isinstance(feedback, dict) and feedback.get("blockReason")
        ):
            raise GatewaySafetyRefusalError("Provider blocked completion")
        choices = data.get("choices")
        if (
            not isinstance(choices, list)
            or not choices
            or not isinstance(choices[0], dict)
        ):
            raise GatewayInvalidResponseError(
                "AI provider returned an invalid response."
            )
        first = choices[0]
        if str(first.get("finish_reason")).lower() in (
            "content_filter",
            "safety",
            "blocked",
            "refusal",
        ):
            raise GatewaySafetyRefusalError("Safety refusal")
        message = first.get("message")
        if not isinstance(message, dict):
            raise GatewayInvalidResponseError(
                "AI provider returned an invalid response."
            )

        finish_reason = (
            first.get("finish_reason")
            if isinstance(first.get("finish_reason"), str)
            else None
        )
        refusal_text = (
            message.get("refusal") if isinstance(message.get("refusal"), str) else None
        )
        refused = finish_reason == "content_filter" or bool(refusal_text)
        text = refusal_text.strip() if refusal_text else self._extract_content(message)

        prompt_tokens = _usage_int(usage, "prompt_tokens", "input_tokens")
        completion_tokens = _usage_int(usage, "completion_tokens", "output_tokens")
        reasoning_tokens = _usage_int(usage, "reasoning_tokens")
        if reasoning_tokens is None:
            details = usage.get("completion_tokens_details")
            if isinstance(details, dict):
                reasoning_tokens = _usage_int(details, "reasoning_tokens")
        returned = data.get("model") if isinstance(data.get("model"), str) else None
        if returned and not valid_id(returned):
            raise GatewayInvalidResponseError("Invalid returned identity")
        if finish_reason and finish_reason not in (
            "stop",
            "length",
            "end_turn",
            "completed",
            "STOP",
        ):
            raise GatewayInvalidResponseError("Unsupported finish reason")
        text = re.sub(r"(?is)<think>.*?(?:</think>|$)", "", text).strip()
        if "\ufffd" in text or re.search(r"[\ud800-\udfff]", text):
            raise GatewayInvalidResponseError("Invalid text encoding")

        if not refused and not text:
            raise GatewayEmptyResponseError(
                "AI returned an empty response without visible content."
            )
        return ChatResult(
            text=text,
            requested_model=requested_model,
            returned_model=returned,
            finish_reason=finish_reason,
            refused=refused,
            prompt_tokens=prompt_tokens,
            completion_tokens=completion_tokens,
            reasoning_tokens=reasoning_tokens,
            reported_cost=float(cost) if isinstance(cost, (int, float)) else None,
            latency_ms=latency_ms,
            completion_model_id=completion_id,
        )

    @staticmethod
    def _extract_content(message: dict) -> str:
        content = message.get("content")
        if isinstance(content, str):
            return content.strip()
        if isinstance(content, list):
            parts: list[str] = []
            for part in content:
                if (
                    isinstance(part, dict)
                    and part.get("type", "text") in ("text", "output_text")
                    and isinstance(part.get("text"), str)
                ):
                    parts.append(part["text"])
            return "".join(parts).strip()
        return ""


def valid_id(value):
    return (
        isinstance(value, str)
        and value != "farmmate-auto"
        and re.fullmatch(r"[A-Za-z0-9_.:/@+-]{1,255}", value)
    )


def _usage_int(mapping: dict, *keys: str) -> int | None:
    for key in keys:
        value = mapping.get(key)
        if isinstance(value, int) and value >= 0:
            return value
    return None
