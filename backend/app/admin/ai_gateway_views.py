"""AI Gateway monitoring and controlled operations.

Read access requires ``ai_gateway.view``; every state-changing action
requires ``ai_gateway.manage`` plus the portal CSRF token and writes
an audit row in the same transaction. API keys are never displayed or
editable here - provider credentials live only in environment
configuration.
"""

from __future__ import annotations

# FastAPI inspects dependency defaults at route registration.
# ruff: noqa: B008
import os
import re
import time
from datetime import datetime

from fastapi import APIRouter, BackgroundTasks, Depends, Request
from fastapi.responses import RedirectResponse
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.admin import audit
from app.admin.auth import require_permission, verify_csrf
from app.admin.templating import render
from app.core.config import settings
from app.database.session import get_db
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.benchmark import overall_score as benchmark_overall_score
from app.modules.ai_gateway.models import (
    AIModel,
    AIModelBenchmark,
    AIModelMetric,
    AIProvider,
)

router = APIRouter()

_last_discovery_requested_at = float("-inf")
_last_benchmark_requested_at = float("-inf")
_last_connectivity_requested_at = float("-inf")
_last_reload_requested_at = float("-inf")

_ERROR_EXPLANATIONS = {
    "not_approved": "Approval and free-tier verification are required before discovery or routing.",
    "authentication": "Provider rejected the configured credentials; approval was revoked.",
    "payment_required": "Provider reported payment or nonzero cost; approval was revoked.",
    "rate_limit": "Provider rate limited requests; a temporary cooldown is active.",
    "timeout": "The last provider attempt timed out.",
    "connection": "The last provider attempt could not connect.",
    "server": "The provider returned a server error on the last attempt.",
    "model_not_found": "A discovered model was not found; rediscovery was scheduled.",
    "registry": "The registry transaction failed; no upstream details are exposed.",
    "invalid_response": "The provider returned an unexpected response.",
    "invalid_request": "The provider rejected the request format.",
}


def _gateway():
    from app.modules.ai_gateway.service import get_gateway

    return get_gateway()


def _redirect(notice: str) -> RedirectResponse:
    return RedirectResponse(
        f"{settings.ADMIN_BASE_PATH}/ai-gateway?notice={notice}", status_code=303
    )


def _audit(db, request, principal, action, target_type, target_id, fields=None):
    audit.record_audit(
        db,
        action=action,
        admin_user_id=principal.admin_user.id,
        admin_email=principal.admin_user.email,
        target_entity_type=target_type,
        target_entity_id=target_id,
        outcome=audit.OUTCOME_SUCCESS,
        request_id=getattr(request.state, "request_id", None),
        changed_fields=fields,
    )


def _explain(code: str | None) -> str | None:
    if not code:
        return None
    return _ERROR_EXPLANATIONS.get(code, "A provider attempt failed; details are redacted.")


def _credential_status() -> dict[str, dict]:
    """Report credential presence by provider name without exposing values."""
    out = {
        p.name: {"status": "configured", "missing": []}
        for p in settings.ai_providers
    }
    for var in settings.ai_provider_warnings:
        m = re.match(r"^AI_PROVIDER_(\d+)_(URL|API_URL|KEY|API_KEY)$", str(var))
        if not m:
            continue
        number, field = m.group(1), m.group(2)
        name = (os.getenv(f"AI_PROVIDER_{number}_NAME") or "").strip().lower()
        key = name or f"provider-{number}"
        entry = out.setdefault(key, {"status": "missing", "missing": []})
        entry["status"] = "missing"
        if field not in entry["missing"]:
            entry["missing"].append(field)
    return out


def _enrich_providers(providers, runtime, credentials, db):
    cfg_by_name = {p.name: p for p in settings.ai_providers}
    suspended = getattr(_gateway(), "suspended", set())
    rows = []
    for p in providers:
        name = p["name"]
        cred = credentials.get(name, {"status": "unconfigured", "missing": []})
        cfg = cfg_by_name.get(name)
        live = runtime["providers"].get(name, {})
        row = db.scalar(select(AIProvider).where(AIProvider.name == name))
        metadata = (row.provider_metadata or {}) if row else {}
        reasons = []
        if not p["enabled"]:
            reasons.append("Provider is disabled in configuration.")
        if cred["status"] != "configured":
            reasons.append("Credential or endpoint configuration is missing.")
        if not p["approved"]:
            reasons.append("Commercial-use approval is not granted.")
        if not p["free_tier_verified"]:
            reasons.append("Free-tier verification is not confirmed.")
        if p["models_total"] == 0:
            reasons.append("No discovered models in inventory.")
        rows.append(
            {
                **p,
                "credential_status": cred["status"],
                "missing_fields": cred["missing"],
                "configured_quotas": {
                    "rpm": getattr(cfg, "rpm", None),
                    "tpm": getattr(cfg, "tpm", None),
                    "rpd": getattr(cfg, "rpd", None),
                },
                "runtime": {
                    "circuit": live.get("circuit", "UNKNOWN"),
                    "active": live.get("active", 0),
                    "blocked_until": live.get("blocked_until", 0.0),
                    "used_today": live.get("used_today", 0),
                    "suspended": name in suspended,
                },
                "blocked_reason": metadata.get("blocked_reason"),
                "discovery_error": p.get("last_error_code"),
                "discovery_authorized": p.get("discovery_authorized", False),
                "discovery_enabled": getattr(cfg, "discovery_enabled", True),
                "discovery_explanation": _explain(p.get("last_error_code"))
                or (
                    "Discovery paused by configuration (DISCOVERY_ENABLED=false)."
                    if not getattr(cfg, "discovery_enabled", True)
                    else (
                        "Metadata discovery succeeded; inventory reflects the provider response. Production routing still requires approval, free-tier verification and synthetic checks."
                        if p.get("discovery_status") == "SUCCEEDED"
                        else "Metadata discovery queued or not yet completed for this provider."
                    )
                ),
                "health_explanation": _explain(p.get("last_error_code"))
                if p.get("last_error_code") in ("authentication", "payment_required")
                else (
                    "No connectivity or completion attempt has been observed."
                    if p.get("health_status") == "UNKNOWN"
                    else None
                ),
                "eligibility_reasons": reasons,
            }
        )
    return rows


def _routing_summary(combo_name, members, providers, models, runtime):
    reasons = []
    if not providers:
        reasons.append("No provider rows are registered in the gateway inventory.")
    if not any(p["approved"] and p["free_tier_verified"] for p in providers):
        reasons.append(
            "Approve a provider and confirm free-tier verification before production routing."
        )
    if not models:
        reasons.append(
            "Model inventory is empty; configure a provider and check metadata discovery status."
        )
    if not members and not reasons:
        reasons.append(
            "No model has unexpired passing synthetic checks for all three languages."
        )
    return {
        "virtual_model": combo_name,
        "active_members": len(members),
        "reasons": reasons,
        "fallback_policy": (
            "Bounded adaptive round-robin across eligible providers and models; "
            "at most three attempts within one monotonic request deadline. "
            "Safety refusals, invalid requests and payment errors stop fallback."
        ),
        "restrictions": [
            "Free-only routing is enforced; paid usage is unsupported.",
            "Local-first responses remain active; external AI is never auto-approved.",
            "Synthetic checks are quality screening, not agronomic validation.",
        ],
        "active_requests": runtime["active_requests"],
        "queued_requests": runtime["queue_depth"],
    }


def _recent_activity(db, models, evidence):
    """Actual sanitized operational events only; never fabricated history."""
    events: list[dict] = []
    for model in models:
        for lang, b in evidence.get(model.id, {}).items():
            events.append(
                {
                    "at": b.ran_at,
                    "kind": "benchmark",
                    "label": f"Synthetic check · {model.qualified_id} ({lang})",
                    "detail": (
                        "Passed"
                        if b.success
                        else _explain(b.error_category) or "Failed"
                    ),
                    "ok": bool(b.success),
                }
            )
    recent_metrics = db.scalars(
        select(AIModelMetric)
        .order_by(AIModelMetric.recorded_at.desc())
        .limit(8)
    ).all()
    model_names = {m.id: m.qualified_id for m in models}
    for metric in recent_metrics:
        events.append(
            {
                "at": metric.recorded_at,
                "kind": metric.source or "runtime",
                "label": f"{metric.source or 'runtime'} · {model_names.get(metric.model_id, 'model')}",
                "detail": (
                    "Succeeded"
                    if metric.success
                    else _explain(metric.error_category) or "Failed"
                ),
                "ok": bool(metric.success),
            }
        )
    recent_audit = db.scalars(
        select(audit.AdminAuditLog)
        .where(audit.AdminAuditLog.action.like("ai_gateway.%"))
        .order_by(audit.AdminAuditLog.created_at.desc())
        .limit(8)
    ).all()
    for row in recent_audit:
        events.append(
            {
                "at": row.created_at,
                "kind": "admin",
                "label": audit.ACTION_LABELS.get(row.action, row.action),
                "detail": f"Operator · {row.outcome}",
                "ok": row.outcome == audit.OUTCOME_SUCCESS,
            }
        )

    def _sort_key(item):
        at = item["at"]
        if at is None:
            return datetime.min
        return at if at.tzinfo is not None else at.replace(tzinfo=repo.UTC)

    events.sort(key=_sort_key, reverse=True)
    return events[:12]


@router.get("/ai-gateway")
async def ai_gateway_overview(
    request: Request,
    principal=Depends(require_permission("ai_gateway.view")),
    db: Session = Depends(get_db),
):
    gateway = _gateway()
    runtime = gateway.snapshot()
    models = db.scalars(select(AIModel).order_by(AIModel.qualified_id)).all()
    evidence = repo.latest(db, [m.id for m in models])
    providers = _enrich_providers(
        repo.provider_stats(db), runtime, _credential_status(), db
    )
    members = repo.member_stats(db, settings.AI_GATEWAY_COMBO_NAME)
    last_discovery = max(
        (p["last_discovery_at"] for p in providers if p.get("last_discovery_at")),
        default=None,
    )
    return render(
        request,
        "ai_gateway.html",
        active_nav="ai_gateway",
        models=models,
        evidence=evidence,
        availability={
            m.id: repo.availability_status(
                m,
                m.provider,
                evidence.get(m.id, {}),
                stale_after_hours=settings.AI_MODEL_REFRESH_HOURS * 2,
            )
            for m in models
        },
        replacements={m.id: repo.replacement_candidate(m, models) for m in models},
        benchmark_overall={
            m.id: benchmark_overall_score(
                {
                    lang: {
                        **(b.evidence or {}),
                        "error_category": b.error_category,
                    }
                    for lang, b in evidence.get(m.id, {}).items()
                }
            )
            for m in models
        },
        providers=providers,
        members=members,
        runtime=runtime,
        config_warnings=settings.ai_provider_warnings,
        combo_name=settings.AI_GATEWAY_COMBO_NAME,
        can_manage=principal.can("ai_gateway.manage"),
        routing=_routing_summary(
            settings.AI_GATEWAY_COMBO_NAME, members, providers, models, runtime
        ),
        activity=_recent_activity(db, models, evidence),
        last_discovery_at=last_discovery,
        last_updated_at=repo.utcnow(),
        benchmark_limits={
            "max_models_per_run": settings.AI_BENCHMARK_MAX_MODELS_PER_RUN,
            "max_daily_calls": settings.AI_BENCHMARK_MAX_DAILY_CALLS,
            "calls_today": runtime["benchmark_calls_today"],
            "synthetic_only": True,
            "benchmark_interval_hours": settings.AI_BENCHMARK_INTERVAL_HOURS,
        },
        refresh_min_interval=settings.AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS,
        now_timestamp=time.time(),
    )


@router.post("/ai-gateway/discovery")
async def ai_gateway_discovery_refresh(
    request: Request,
    background: BackgroundTasks,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    global _last_discovery_requested_at
    now = time.monotonic()
    min_interval = settings.AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS
    if now - _last_discovery_requested_at < min_interval:
        return _redirect("ai_gateway_cooldown")
    _last_discovery_requested_at = now
    _audit(
        db,
        request,
        principal,
        audit.AI_GATEWAY_DISCOVERY_REFRESHED,
        "ai_gateway",
        settings.AI_GATEWAY_COMBO_NAME,
    )
    db.commit()
    gateway = _gateway()
    background.add_task(gateway.discover, force=True)
    return _redirect("ai_gateway_discovery_queued")


@router.post("/ai-gateway/providers/reload")
async def ai_gateway_providers_reload(
    request: Request,
    background: BackgroundTasks,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    global _last_reload_requested_at
    now = time.monotonic()
    min_interval = settings.AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS
    if now - _last_reload_requested_at < min_interval:
        return _redirect("ai_gateway_cooldown")
    _last_reload_requested_at = now
    gateway = _gateway()
    try:
        summary = await gateway.reload_configuration()
    except ValueError:
        return _redirect("ai_gateway_reload_failed")
    _audit(
        db,
        request,
        principal,
        audit.AI_GATEWAY_CONFIGURATION_RELOADED,
        "ai_gateway",
        settings.AI_GATEWAY_COMBO_NAME,
        {"providers": summary["providers"], "changed": summary["changed"]},
    )
    db.commit()
    background.add_task(gateway.discover, due_only=False)
    return _redirect("ai_gateway_reload_queued")


@router.post("/ai-gateway/benchmark")
async def ai_gateway_benchmark_run(
    request: Request,
    background: BackgroundTasks,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    global _last_benchmark_requested_at
    if (
        time.monotonic() - _last_benchmark_requested_at
        < settings.AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS
    ):
        return _redirect("ai_gateway_cooldown")
    _last_benchmark_requested_at = time.monotonic()
    _audit(
        db,
        request,
        principal,
        audit.AI_GATEWAY_BENCHMARK_RUN,
        "ai_gateway",
        settings.AI_GATEWAY_COMBO_NAME,
    )
    db.commit()
    gateway = _gateway()
    background.add_task(gateway.run_benchmarks)
    return _redirect("ai_gateway_benchmark_queued")


@router.post("/ai-gateway/models/toggle")
async def ai_gateway_model_toggle(
    request: Request,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    form = request.state.form
    qualified_id = str(form.get("qualified_id") or "")
    enabled = str(form.get("enabled") or "") == "true"
    if qualified_id and repo.set_model_enabled(db, qualified_id, enabled):
        repo.sync(db, settings.AI_GATEWAY_COMBO_NAME)
        _audit(
            db,
            request,
            principal,
            audit.AI_GATEWAY_MODEL_TOGGLED,
            "ai_model",
            str(
                db.scalar(
                    select(AIModel.id).where(AIModel.qualified_id == qualified_id)
                )
            ),
            {"enabled": enabled},
        )
        db.commit()
        _gateway()._invalidate_members()
    return _redirect("ai_gateway_model_updated")


@router.post("/ai-gateway/providers/approval")
async def ai_gateway_provider_approval(
    request: Request,
    background: BackgroundTasks,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    form = request.state.form
    provider_name = str(form.get("provider_name") or "")
    approved = form.get("approved") == "on"
    free_verified = form.get("free_tier_verified") == "on"
    if provider_name and repo.set_provider_approved(
        db, provider_name, approved=approved, free_tier_verified=free_verified
    ):
        provider = db.scalar(select(AIProvider).where(AIProvider.name == provider_name))
        cleared_suspension = False
        if (
            approved
            and free_verified
            and provider is not None
            and provider.last_error_code in ("authentication", "payment_required")
        ):
            provider.last_error_code = None
            provider.health_status = "UNKNOWN"
            provider.provider_metadata = {
                **(provider.provider_metadata or {}),
                "blocked_reason": None,
            }
            cleared_suspension = True
        repo.sync(db, settings.AI_GATEWAY_COMBO_NAME)
        _audit(
            db,
            request,
            principal,
            audit.AI_GATEWAY_PROVIDER_APPROVAL_CHANGED,
            "ai_provider",
            provider_name,
            {
                "approved": approved,
                "free_tier_verified": free_verified,
                "suspension_cleared": cleared_suspension,
            },
        )
        db.commit()
        gateway = _gateway()
        if cleared_suspension:
            gateway.reset_provider_circuit(provider_name)
            background.add_task(gateway.discover, force=True)
        gateway._invalidate_members()
    return _redirect("ai_gateway_provider_updated")


@router.post("/ai-gateway/providers/reset-circuit")
async def ai_gateway_provider_reset(
    request: Request,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    form = request.state.form
    provider_name = str(form.get("provider_name") or "")
    provider = db.scalar(select(AIProvider).where(AIProvider.name == provider_name))
    if provider is not None:
        provider.health_status = "UNKNOWN"
        provider.last_error_code = None
        metadata = dict(provider.provider_metadata or {})
        metadata.pop("blocked_until", None)
        metadata.pop("recover_at", None)
        metadata["blocked_reason"] = None
        provider.provider_metadata = metadata
        repo.sync(db, settings.AI_GATEWAY_COMBO_NAME)
        _audit(
            db,
            request,
            principal,
            audit.AI_GATEWAY_CIRCUIT_RESET,
            "ai_provider",
            provider_name,
        )
        db.commit()
        _gateway().reset_provider_circuit(provider_name)
    return _redirect("ai_gateway_circuit_reset")


@router.post("/ai-gateway/providers/check")
async def ai_gateway_provider_connectivity_check(
    request: Request,
    principal=Depends(require_permission("ai_gateway.manage")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    """Read-only bounded reachability probe; never sends farmer data or changes approvals."""
    global _last_connectivity_requested_at
    now = time.monotonic()
    if now - _last_connectivity_requested_at < settings.AI_GATEWAY_ADMIN_REFRESH_MIN_INTERVAL_SECONDS:
        return _redirect("ai_gateway_connectivity_cooldown")
    _last_connectivity_requested_at = now
    form = request.state.form
    provider_name = str(form.get("provider_name") or "")
    gateway = _gateway()
    result = await gateway.check_connectivity(provider_name)
    provider = db.scalar(select(AIProvider).where(AIProvider.name == provider_name))
    if provider is not None:
        if result["status"] == "reachable":
            provider.health_status = "HEALTHY"
            provider.last_error_code = None
        elif result["status"] == "unreachable":
            provider.health_status = "DEGRADED"
            provider.last_error_code = result.get("error_category")
        repo.sync(db, settings.AI_GATEWAY_COMBO_NAME)
    _audit(
        db,
        request,
        principal,
        audit.AI_GATEWAY_PROVIDER_CONNECTIVITY_CHECKED,
        "ai_provider",
        provider_name,
        {
            "status": result["status"],
            "error_category": result.get("error_category"),
            "inventory_changed": False,
            "approval_changed": False,
        },
    )
    db.commit()
    if result["status"] == "reachable":
        return _redirect("ai_gateway_connectivity_ok")
    if result["status"] == "unconfigured":
        return _redirect("ai_gateway_connectivity_unconfigured")
    return _redirect("ai_gateway_connectivity_failed")
