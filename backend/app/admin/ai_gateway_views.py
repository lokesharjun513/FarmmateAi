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
import time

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
from app.modules.ai_gateway.models import AIModel, AIProvider

router = APIRouter()

_last_discovery_requested_at = float("-inf")
_last_benchmark_requested_at = float("-inf")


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


@router.get("/ai-gateway")
async def ai_gateway_overview(
    request: Request,
    principal=Depends(require_permission("ai_gateway.view")),
    db: Session = Depends(get_db),
):
    runtime = _gateway().snapshot()
    models = db.scalars(select(AIModel).order_by(AIModel.qualified_id)).all()
    evidence = repo.latest(db, [m.id for m in models])
    return render(
        request,
        "ai_gateway.html",
        active_nav="ai_gateway",
        models=models,
        evidence=evidence,
        availability={
            m.id: repo.availability_status(m, m.provider, evidence.get(m.id, {}))
            for m in models
        },
        replacements={m.id: repo.replacement_candidate(m, models) for m in models},
        providers=repo.provider_stats(db),
        members=repo.member_stats(db, settings.AI_GATEWAY_COMBO_NAME),
        runtime=runtime,
        config_warnings=settings.ai_provider_warnings,
        combo_name=settings.AI_GATEWAY_COMBO_NAME,
        can_manage=principal.can("ai_gateway.manage"),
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
        repo.sync(db, settings.AI_GATEWAY_COMBO_NAME)
        _audit(
            db,
            request,
            principal,
            audit.AI_GATEWAY_PROVIDER_APPROVAL_CHANGED,
            "ai_provider",
            provider_name,
            {"approved": approved, "free_tier_verified": free_verified},
        )
        db.commit()
        gateway = _gateway()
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
