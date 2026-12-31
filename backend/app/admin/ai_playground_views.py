"""AI Playground: manually test the real gateway from the Admin Portal.

Execution always goes through ``ComboGateway.generate(synthetic=True)`` —
the same routing/fallback/quota/circuit-breaker engine as production —
with a separately authorized synthetic context: sanitized synthetic test
prompts only, no benchmark requirement, ``synthetic_only`` providers
permitted, production farmer-data authorization unchanged. Playground
requests are tracked separately (in-memory bounded history + audit rows
with metadata only; prompts/responses are never persisted here) and
gateway metrics are recorded with source ``playground``.
"""

from __future__ import annotations

# FastAPI inspects dependency defaults at route registration.
# ruff: noqa: B008
import asyncio
import json
import re
import time
from collections import deque
from datetime import UTC, datetime
from uuid import uuid4

import nh3
from fastapi import APIRouter, BackgroundTasks, Depends, Request
from fastapi.responses import JSONResponse, RedirectResponse, StreamingResponse
from markdown_it import MarkdownIt
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.admin import audit
from app.admin.auth import require_permission, verify_csrf
from app.admin.templating import render
from app.core.config import settings
from app.database.session import get_db
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.errors import GatewayError
from app.modules.ai_gateway.models import AIModel, AIProvider
from app.modules.ai_gateway.pricing_evidence import lookup_pricing_evidence

router = APIRouter()

_HISTORY_MAX = 50
_MAX_MESSAGES = 20
_MAX_CONTENT_CHARS = 4000
_MAX_TOTAL_CHARS = 20000
_MAX_SYSTEM_CHARS = 2000
_LANGUAGES = ("en", "te", "hi")

# Assistant Markdown: CommonMark + tables, raw HTML escaped at parse time,
# then nh3 sanitization as defense in depth (no script/style/img/iframe,
# no event handlers, only http/https/mailto link targets).
_MARKDOWN = MarkdownIt("commonmark", {"html": False, "linkify": True})
_MARKDOWN.enable(["table", "strikethrough"])
_SANITIZE_TAGS = {
    "a", "blockquote", "br", "code", "em", "h1", "h2", "h3", "h4", "h5", "h6",
    "hr", "li", "ol", "p", "pre", "s", "strong", "table", "tbody", "td", "th",
    "thead", "tr", "ul",
}
_SANITIZE_ATTRS = {
    "a": {"href", "title"},
    "code": {"class"},
    "td": {"align"},
    "th": {"align"},
}


def render_markdown_html(text: str) -> str:
    """Render assistant Markdown to sanitized HTML for the Playground."""
    rendered = _MARKDOWN.render(text or "")
    return nh3.clean(
        rendered,
        tags=_SANITIZE_TAGS,
        attributes=_SANITIZE_ATTRS,
        link_rel="noopener noreferrer",
        url_schemes={"http", "https", "mailto"},
    )

# Metadata-only, in-memory, bounded. Never stores prompts or responses.
_history: deque[dict] = deque(maxlen=_HISTORY_MAX)
_counters = {"total": 0, "succeeded": 0, "failed": 0}
_last_refresh_at = float("-inf")


def _gateway():
    from app.modules.ai_gateway.service import get_gateway

    return get_gateway()


def _redirect(notice: str) -> RedirectResponse:
    return RedirectResponse(
        f"{settings.ADMIN_BASE_PATH}/ai-playground?notice={notice}", status_code=303
    )


def _pricing_label(provider: AIProvider, model: AIModel) -> str:
    """free | paid | unknown | conflict | expired — registry authoritative."""
    evidence = lookup_pricing_evidence(
        provider.name, provider.api_url, model.upstream_model_id
    )
    if evidence is not None:
        return evidence.verdict
    facts = model.model_metadata or {}
    if facts.get("free_evidence") is True:
        return "free"
    if facts.get("free_evidence") is False:
        return "paid"
    return "unknown"


def _eligibility(model: AIModel, provider: AIProvider) -> tuple[bool, list[str]]:
    """Playground (synthetic) executability; reasons are display-safe text."""
    reasons: list[str] = []
    facts = model.model_metadata or {}
    if not model.active:
        reasons.append("Retired or inactive in inventory")
    if not model.enabled:
        reasons.append("Disabled by operator")
    if repo.availability_hold(model):
        reasons.append("Provider reported the model unavailable")
    if not model.is_text_generation:
        reasons.append(
            "Unsupported capability: "
            + str(facts.get("exclude_reason") or "non-text model")
        )
    if not provider.enabled:
        reasons.append("Provider disabled in configuration")
    if not provider.approved:
        reasons.append("Provider not approved")
    if not provider.free_tier_verified:
        reasons.append("Provider free tier not verified")
    pricing = _pricing_label(provider, model)
    if pricing in ("paid", "conflict"):
        reasons.append(f"Pricing evidence: {pricing} (free-only policy)")
    elif not model.free_tier_verified or model.paid_or_unknown_cost:
        reasons.append("Paid or unknown cost (free-only policy)")
    return not reasons, reasons


def _inventory(db: Session) -> list[dict]:
    models = db.scalars(
        select(AIModel).order_by(AIModel.qualified_id)
    ).all()
    evidence = repo.latest(db, [m.id for m in models])
    inventory = []
    for model in models:
        provider = model.provider
        executable, reasons = _eligibility(model, provider)
        inventory.append(
            {
                "model": model,
                "provider_name": provider.name,
                "capability": (model.capabilities or {}).get("category", "unknown"),
                "pricing": _pricing_label(provider, model),
                "availability": repo.availability_status(
                    model,
                    provider,
                    evidence.get(model.id, {}),
                    stale_after_hours=settings.AI_MODEL_REFRESH_HOURS * 2,
                ),
                "executable": executable,
                "reasons": reasons,
                "exclude_reason": (model.model_metadata or {}).get("exclude_reason"),
            }
        )
    return inventory


def _diagnose(db: Session) -> dict:
    """Counts behind a no-eligible failure, from the persisted registry.

    Explains *why* the synthetic candidate set is empty in provider/model
    terms only — never credential values, prompts or raw upstream text.
    """
    providers = db.scalars(select(AIProvider)).all()
    inventory = _inventory(db)
    approved_free = [
        p.name
        for p in providers
        if p.enabled and p.approved and p.free_tier_verified
    ]
    return {
        "providers_total": len(providers),
        "providers_approved_free": approved_free,
        "models_total": len(inventory),
        "executable_models": sum(1 for e in inventory if e["executable"]),
        "text_models": sum(
            1 for e in inventory if e["model"].is_text_generation
        ),
    }


def _error_guidance(
    category: str,
    *,
    provider_name: str | None = None,
    retry_after: float | None = None,
    diagnosis: dict | None = None,
    reasons: list[str] | None = None,
) -> tuple[str, list[str]]:
    """Sanitized explanation + recovery steps for a Playground failure."""
    who = f"Provider '{provider_name}'" if provider_name else "The provider"
    if category == "no_eligible_models":
        d = diagnosis or {}
        if not d.get("providers_total"):
            return (
                (
                    "No synthetic candidates: no providers or models are in the "
                    "gateway registry yet, so no provider was contacted."
                ),
                [
                    "Add AI_PROVIDER_<n>_URL and AI_PROVIDER_<n>_KEY to .env (NAME is auto-detected from the URL host).",
                    "In AI Gateway, use Reload providers, then Refresh Models to populate the inventory.",
                    "Approve the provider and confirm Free verified, refresh again, then retry here.",
                ],
            )
        if not d.get("providers_approved_free"):
            return (
                (
                    "No synthetic candidates: "
                    f"{d.get('providers_total')} provider(s) and {d.get('models_total')} "
                    "model(s) are in the registry, but no provider is both approved "
                    "and free-tier verified, so every model is blocked before any "
                    "provider call (free-only policy). Benchmarking is not required."
                ),
                [
                    "Open AI Gateway and approve the intended provider, confirming Free verified (an explicit owner decision; never automatic).",
                    "Click Refresh Models so free/paid/unknown classifications and free-tier flags are recomputed.",
                    "Return to the Playground and retry — a registry-free or pricing-verified free text model will then be executable.",
                ],
            )
        return (
            (
                "No synthetic candidates: an approved, free-tier-verified provider "
                f"exists, but 0 of {d.get('models_total')} discovered models pass "
                "the text-capability and free-only pricing gates."
            ),
            [
                "Check the model selector flags: paid, unknown-cost, retired and non-text models are visible but not executable.",
                "Refresh Models to pick up current provider pricing/capabilities, then retry.",
                "If a model should be free, verify its pricing evidence; unknown-cost models stay blocked by design.",
            ],
        )
    if category == "not_eligible":
        steps = [
            "Choose a model marked Executable in the selector, or fix the blocking reason listed for this model.",
        ]
        for reason in reasons or []:
            if "not approved" in reason:
                steps.append("Approve this provider in AI Gateway (explicit owner action).")
            elif "free tier not verified" in reason:
                steps.append("Confirm Free verified for this provider in AI Gateway, then Refresh Models.")
            elif "Pricing evidence: paid" in reason or "Paid or unknown cost" in reason:
                steps.append("Paid/unknown-cost models are blocked by free-only policy and cannot be executed here.")
            elif "Retired" in reason:
                steps.append("Refresh Models; retired models are removed from execution.")
        return (
            "This model is not eligible for Playground execution: "
            + ("; ".join(reasons) if reasons else "eligibility gates failed")
            + ". No provider was contacted.",
            steps,
        )
    if category == "model_not_found":
        return (
            "The selected model is not in the discovered inventory.",
            ["Refresh Models to rediscover the provider inventory, then select the model again."],
        )
    if category == "authentication":
        return (
            f"{who} rejected the configured credentials (HTTP 401/403).",
            [
                "Check this provider's API key and base URL in .env (keys are never shown in the portal).",
                "Use Reload providers in AI Gateway after correcting .env, then retry.",
                "Run the connectivity check on the AI Gateway page to confirm reachability before retrying.",
            ],
        )
    if category == "payment_required":
        return (
            f"{who} reported payment is required or a nonzero cost; free-only policy blocks this.",
            [
                "Confirm the provider project has no billing/paid tier spillover for this model.",
                "Pick a model whose pricing evidence is free, then retry.",
            ],
        )
    if category == "rate_limit":
        wait = (
            f" Wait about {int(retry_after)}s (provider Retry-After) or until the cooldown expires."
            if retry_after
            else " Wait for the provider cooldown to expire, then retry."
        )
        return (
            f"{who} rate-limited the request (HTTP 429). The gateway recorded a cooldown and will not poll early." + wait,
            ["Retry after the cooldown; automatic routing may fall back to another eligible provider."],
        )
    if category in ("account_restricted", "retired"):
        return (
            f"{who} reports this model is unavailable for this account or retired.",
            ["Refresh Models and select a currently available model."],
        )
    if category in ("timeout", "connection"):
        return (
            f"Could not reach {who} in time (network/timeout).",
            [
                "Check the provider base URL in .env and run the AI Gateway connectivity check.",
                "Retry shortly; circuit breakers will skip this provider while it is unhealthy.",
            ],
        )
    if category == "server":
        return (
            f"{who} returned a server error (HTTP 5xx).",
            [
                "Retry shortly, or let automatic routing fall back to another eligible provider.",
                "Check provider status via the AI Gateway connectivity check.",
            ],
        )
    if category == "safety_refusal":
        return (
            "The provider refused this synthetic prompt on safety grounds.",
            ["Rephrase the synthetic test prompt or try another model."],
        )
    if category in ("queue_timeout", "queue_full"):
        return (
            "The gateway is busy and the request queued too long.",
            ["Wait a moment and retry."],
        )
    if category == "invalid_request":
        return (
            f"{who} rejected the request format (HTTP 400/422).",
            [
                "Lower max output tokens or simplify the prompt, then retry.",
                "If it persists for every model on this provider, check its OpenAI-compatible endpoint URL in .env.",
            ],
        )
    return (
        f"The gateway could not complete this request ({category}).",
        ["See the inspector attempt history, then retry or adjust the settings above."],
    )


def _stats() -> dict:
    return dict(_counters)


def _record_history(entry: dict) -> None:
    _history.append(entry)
    _counters["total"] += 1
    _counters["succeeded" if entry["status"] == "succeeded" else "failed"] += 1


@router.get("/ai-playground")
async def ai_playground_page(
    request: Request,
    principal=Depends(require_permission("ai_gateway.view")),
    db: Session = Depends(get_db),
):
    inventory = _inventory(db)
    grouped: dict[str, list[dict]] = {}
    for entry in inventory:
        grouped.setdefault(entry["provider_name"], []).append(entry)
    return render(
        request,
        "ai_playground.html",
        active_nav="ai_playground",
        grouped=grouped,
        inventory=inventory,
        default_model=settings.AI_MODEL or settings.AI_GATEWAY_COMBO_NAME,
        combo_name=settings.AI_GATEWAY_COMBO_NAME,
        can_manage=principal.can("ai_gateway.manage"),
        languages=_LANGUAGES,
        max_tokens_cap=settings.AI_MAX_TOKENS,
        default_temperature=settings.AI_TEMPERATURE,
        history=list(reversed(_history)),
        stats=_stats(),
        now_timestamp=time.time(),
    )


@router.get("/ai-playground/history")
async def ai_playground_history(
    principal=Depends(require_permission("ai_gateway.view")),
):
    return JSONResponse({"entries": list(reversed(_history)), "stats": _stats()})


def _parse_messages(raw: str) -> tuple[list[dict] | None, str | None]:
    try:
        data = json.loads(raw)
    except (ValueError, TypeError):
        return None, "invalid_messages"
    if not isinstance(data, list) or not data or len(data) > _MAX_MESSAGES:
        return None, "invalid_messages"
    messages = []
    total = 0
    for item in data:
        if not isinstance(item, dict):
            return None, "invalid_messages"
        role = item.get("role")
        content = item.get("content")
        if role not in ("user", "assistant") or not isinstance(content, str):
            return None, "invalid_messages"
        content = content.strip()
        if not content or len(content) > _MAX_CONTENT_CHARS:
            return None, "invalid_messages"
        total += len(content)
        messages.append({"role": role, "content": content})
    if total > _MAX_TOTAL_CHARS or messages[-1]["role"] != "user":
        return None, "invalid_messages"
    return messages, None


def _inspector(
    *,
    request_id: str,
    requested_label: str,
    routing_mode: str,
    attempts: list[dict],
    result=None,
    error: GatewayError | None = None,
    total_latency_ms: float,
    timestamp: str,
) -> dict:
    final = attempts[-1] if attempts else {}
    provider_name = (
        getattr(result, "provider_name", None) or final.get("provider_name")
    )
    requested_model = final.get("requested_model") or (
        result.requested_model if result else None
    )
    reported = getattr(result, "returned_model", None) or final.get("returned_model")
    fallback_reason = next(
        (a["error_category"] for a in attempts if a.get("error_category")), None
    )
    prompt_tokens = (
        result.prompt_tokens if result else final.get("prompt_tokens")
    )
    completion_tokens = (
        result.completion_tokens if result else final.get("completion_tokens")
    )
    total_tokens = (
        prompt_tokens + completion_tokens
        if isinstance(prompt_tokens, int) and isinstance(completion_tokens, int)
        else None
    )
    pricing = "unknown"
    gateway = _gateway()
    provider_cfg = gateway.providers.get(provider_name or "")
    if provider_cfg is not None and requested_model:
        evidence = lookup_pricing_evidence(
            provider_name, provider_cfg.api_url, requested_model
        )
        if evidence is not None:
            pricing = evidence.verdict
        elif attempts:
            pricing = (
                "free"
                if attempts[-1].get("error_category") is None and result
                else pricing
            )
            # Final verified models are free-evidence gated by the gateway;
            # only claim "free" when execution actually succeeded.
            if not result:
                pricing = "unknown"
    if routing_mode == "manual":
        selection_reason = (
            f"Manually selected {final.get('qualified_id') or requested_label}; "
            "eligibility verified before execution."
        )
    elif final.get("qualified_id"):
        selection_reason = (
            f"{settings.AI_GATEWAY_COMBO_NAME} weighted routing selected "
            f"{final['qualified_id']} (attempt {final.get('attempt_number')})."
        )
    else:
        selection_reason = "No eligible model was selected."
    return {
        "request_id": request_id,
        "requested_model": requested_label,
        "routing_mode": routing_mode,
        "selection_reason": selection_reason,
        "selected_provider": provider_name,
        "actual_resolved_model_id": reported or requested_model,
        "provider_reported_model_id": reported,
        "gateway_requested_model_id": requested_model,
        "qualified_id": getattr(result, "qualified_id", None)
        or final.get("qualified_id"),
        "attempt_number": len(attempts) if attempts else 0,
        "attempt_history": attempts,
        "fallback_reason": fallback_reason,
        "fallback_used": bool(getattr(result, "fallback_used", False)),
        "total_latency_ms": round(total_latency_ms, 1),
        # The gateway issues non-streaming requests (stream=false), so
        # time-to-first-token is not measurable and is reported unknown.
        "time_to_first_token_ms": None,
        "input_tokens": prompt_tokens,
        "output_tokens": completion_tokens,
        "total_tokens": total_tokens,
        "http_status": 200 if result else (error.status_code if error else None),
        "error_category": error.category if error else None,
        "pricing_evidence": pricing,
        "request_timestamp": timestamp,
        "local_fallback_status": "not_used",
        "streaming_supported": False,
    }


async def _execute_playground(
    db: Session,
    principal,
    request: Request,
    *,
    selector: str,
    messages: list[dict],
    language: str,
    system_prompt: str,
    temperature: float | None,
    max_tokens: int | None,
) -> tuple[int, dict]:
    gateway = _gateway()
    request_id = uuid4().hex
    timestamp = datetime.now(UTC).isoformat()
    manual = selector != settings.AI_GATEWAY_COMBO_NAME
    routing_mode = "manual" if manual else "automatic"
    attempts: list[dict] = []
    started = time.monotonic()

    def finish(status_code: int, payload: dict, *, ok: bool, error_category=None):
        entry = {
            "request_id": request_id,
            "timestamp": timestamp,
            "requested_model": selector,
            "routing_mode": routing_mode,
            "provider_name": payload.get("inspector", {}).get("selected_provider"),
            "resolved_model_id": payload.get("inspector", {}).get(
                "actual_resolved_model_id"
            ),
            "status": "succeeded" if ok else "failed",
            "error_category": error_category,
            "latency_ms": payload.get("inspector", {}).get("total_latency_ms"),
            "attempts": len(attempts),
        }
        _record_history(entry)
        audit.record_audit(
            db,
            action=audit.AI_GATEWAY_PLAYGROUND_EXECUTED,
            admin_user_id=principal.admin_user.id,
            admin_email=principal.admin_user.email,
            target_entity_type="ai_playground",
            target_entity_id=selector,
            outcome=audit.OUTCOME_SUCCESS if ok else audit.OUTCOME_FAILURE,
            request_id=getattr(request.state, "request_id", None),
            changed_fields={
                "routing_mode": routing_mode,
                "provider_name": entry["provider_name"],
                "resolved_model_id": entry["resolved_model_id"],
                "status": entry["status"],
                "error_category": error_category,
                "attempts": entry["attempts"],
            },
        )
        db.commit()
        return status_code, payload

    if manual:
        row = db.scalar(
            select(AIModel).where(AIModel.qualified_id == selector)
        )
        if row is None:
            message, steps = _error_guidance("model_not_found")
            payload = {
                "error": {
                    "category": "model_not_found",
                    "message": message,
                    "recovery_steps": steps,
                },
                "inspector": _inspector(
                    request_id=request_id, requested_label=selector,
                    routing_mode=routing_mode, attempts=[],
                    total_latency_ms=(time.monotonic() - started) * 1000,
                    timestamp=timestamp,
                ),
            }
            return finish(404, payload, ok=False, error_category="model_not_found")
        executable, reasons = _eligibility(row, row.provider)
        if not executable:
            message, steps = _error_guidance("not_eligible", reasons=reasons)
            payload = {
                "error": {
                    "category": "not_eligible",
                    "message": message,
                    "recovery_steps": steps,
                    "reasons": reasons,
                },
                "inspector": _inspector(
                    request_id=request_id, requested_label=selector,
                    routing_mode=routing_mode, attempts=[],
                    total_latency_ms=(time.monotonic() - started) * 1000,
                    timestamp=timestamp,
                ),
            }
            return finish(422, payload, ok=False, error_category="not_eligible")

    try:
        result = await gateway.generate(
            system_prompt=system_prompt or "You are a helpful farming assistant. Answer the synthetic test question.",
            user_prompt=messages[-1]["content"],
            language=language,
            temperature=temperature,
            max_tokens=max_tokens,
            synthetic=True,
            history=messages,
            only_qualified_id=selector if manual else None,
            attempt_history=attempts,
        )
    except GatewayError as exc:
        message, steps = _error_guidance(
            exc.category,
            provider_name=attempts[-1]["provider_name"] if attempts else None,
            retry_after=getattr(exc, "retry_after", None),
            diagnosis=_diagnose(db) if exc.category == "no_eligible_models" else None,
        )
        payload = {
            "error": {
                "category": exc.category,
                "message": message,
                "recovery_steps": steps,
            },
            "inspector": _inspector(
                request_id=request_id, requested_label=selector,
                routing_mode=routing_mode, attempts=attempts, error=exc,
                total_latency_ms=(time.monotonic() - started) * 1000,
                timestamp=timestamp,
            ),
        }
        status = 422 if exc.category == "no_eligible_models" else (exc.status_code or 502)
        return finish(status, payload, ok=False, error_category=exc.category)
    except TimeoutError:
        err = GatewayError("Playground request timed out.")
        message, steps = _error_guidance(
            "timeout",
            provider_name=attempts[-1]["provider_name"] if attempts else None,
        )
        payload = {
            "error": {
                "category": "timeout",
                "message": message,
                "recovery_steps": steps,
            },
            "inspector": _inspector(
                request_id=request_id, requested_label=selector,
                routing_mode=routing_mode, attempts=attempts, error=err,
                total_latency_ms=(time.monotonic() - started) * 1000,
                timestamp=timestamp,
            ),
        }
        return finish(504, payload, ok=False, error_category="timeout")

    payload = {
        "assistant_text": result.text,
        "assistant_html": render_markdown_html(result.text),
        "inspector": _inspector(
            request_id=request_id, requested_label=selector,
            routing_mode=routing_mode, attempts=attempts, result=result,
            total_latency_ms=(time.monotonic() - started) * 1000,
            timestamp=timestamp,
        ),
    }
    return finish(200, payload, ok=True)


def _parse_form(form) -> dict | None:
    messages, error = _parse_messages(str(form.get("messages_json") or ""))
    if error:
        return None
    language = str(form.get("language") or "en")
    if language not in _LANGUAGES:
        return None
    selector = str(form.get("model") or settings.AI_GATEWAY_COMBO_NAME).strip()
    if not selector or len(selector) > 255 or not re.fullmatch(r"[A-Za-z0-9_.:/@+\-]+", selector):
        return None
    system_prompt = str(form.get("system_prompt") or "")
    if len(system_prompt) > _MAX_SYSTEM_CHARS:
        return None
    raw_temp = str(form.get("temperature") or "").strip()
    try:
        temperature = float(raw_temp) if raw_temp else None
    except ValueError:
        return None
    if temperature is not None and not (0.0 <= temperature <= 2.0):
        return None
    raw_tokens = str(form.get("max_tokens") or "").strip()
    try:
        max_tokens = int(raw_tokens) if raw_tokens else None
    except ValueError:
        return None
    if max_tokens is not None and not (1 <= max_tokens <= settings.AI_MAX_TOKENS):
        return None
    return {
        "selector": selector,
        "messages": messages,
        "language": language,
        "system_prompt": system_prompt,
        "temperature": temperature,
        "max_tokens": max_tokens,
    }


@router.post("/ai-playground/chat")
async def ai_playground_chat(
    request: Request,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    parsed = _parse_form(request.state.form)
    if parsed is None:
        return JSONResponse(
            {"error": {"category": "invalid_request", "message": "Invalid Playground request."}},
            status_code=400,
        )
    status, payload = await _execute_playground(db, principal, request, **parsed)
    return JSONResponse(payload, status_code=status)


@router.post("/ai-playground/chat/stream")
async def ai_playground_chat_stream(
    request: Request,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    parsed = _parse_form(request.state.form)
    if parsed is None:
        return JSONResponse(
            {"error": {"category": "invalid_request", "message": "Invalid Playground request."}},
            status_code=400,
        )

    async def events():
        yield event("started", {"status": "started"})
        task = asyncio.create_task(
            _execute_playground(db, principal, request, **parsed)
        )
        try:
            while not task.done():
                if await request.is_disconnected():
                    task.cancel()
                    yield event("cancelled", {"status": "cancelled"})
                    return
                done, _ = await asyncio.wait({task}, timeout=1.0)
                if not done:
                    yield event("waiting", {"status": "waiting"})
        except asyncio.CancelledError:
            task.cancel()
            raise
        status, payload = task.result()
        yield event("result", {"status": status, **payload})

    def event(name: str, data: dict) -> str:
        return f"event: {name}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"

    return StreamingResponse(
        events(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@router.post("/ai-playground/refresh")
async def ai_playground_refresh(
    request: Request,
    background: BackgroundTasks,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    global _last_refresh_at
    now = time.monotonic()
    if now - _last_refresh_at < settings.AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS:
        return _redirect("ai_gateway_cooldown")
    _last_refresh_at = now
    audit.record_audit(
        db,
        action=audit.AI_GATEWAY_DISCOVERY_REFRESHED,
        admin_user_id=principal.admin_user.id,
        admin_email=principal.admin_user.email,
        target_entity_type="ai_gateway",
        target_entity_id=settings.AI_GATEWAY_COMBO_NAME,
        request_id=getattr(request.state, "request_id", None),
    )
    db.commit()
    background.add_task(_gateway().discover, force=True)
    return _redirect("ai_gateway_discovery_queued")
