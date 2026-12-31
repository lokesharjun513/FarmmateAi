"""Synchronous persistence for the AI gateway registry.

Called from async code via ``asyncio.to_thread`` with short-lived
sessions; never held open across upstream HTTP calls. API keys are
never written here (configuration is env-sourced, registry stores
metadata only).
"""

from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from app.core.config import AIProviderConfig
from app.modules.ai_gateway.adapter import DiscoveredModel, completion_model_id
from app.modules.ai_gateway.eligibility import Classification
from app.modules.ai_gateway.errors import AVAILABILITY_HOLDS
from app.modules.ai_gateway.models import (
    AICombo,
    AIComboModel,
    AIModel,
    AIModelBenchmark,
    AIModelMetric,
    AIProvider,
)
from app.modules.ai_gateway.pricing_evidence import lookup_pricing_evidence

DEFAULT_COMBO_NAME = "farmmate-auto"


def utcnow() -> datetime:
    return datetime.now(UTC)


@dataclass
class ComboMember:
    model_id: object  # UUID
    provider_id: object
    provider_name: str
    upstream_model_id: str
    qualified_id: str
    weight: float
    languages: list[str] = field(default_factory=list)
    provider_approved: bool = False
    provider_free_tier_verified: bool = False
    # Latest benchmark outcome per language: True pass / False fail.
    benchmark_by_language: dict[str, bool] = field(default_factory=dict)
    expires: dict = field(default_factory=dict)
    aliases: dict = field(default_factory=dict)
    scores: dict = field(default_factory=dict)
    output_limit: int | None = None
    context_limit: int | None = None
    state: dict = field(default_factory=dict)
    provider_state: dict = field(default_factory=dict)
    destination: str = ""


# ---------------------------------------------------------------------------
# Providers
# ---------------------------------------------------------------------------


def upsert_provider(db: Session, cfg: AIProviderConfig) -> AIProvider:
    """Insert on first sighting. Env values seed the row; afterwards the
    DB (admin actions) is authoritative for approval flags, so refresh
    never silently reverts an operator decision."""
    provider = db.scalar(select(AIProvider).where(AIProvider.name == cfg.name))
    if provider is None:
        provider = AIProvider(
            provider_number=cfg.number,
            name=cfg.name,
            api_url=cfg.api_url,
            enabled=cfg.enabled,
            approved=cfg.approved,
            free_tier_verified=cfg.free_tier_verified,
        )
        db.add(provider)
        db.flush()
        return provider
    if provider.api_url != cfg.api_url:
        provider.approved = provider.free_tier_verified = False
        provider.provider_metadata = {}
        for m in provider.models:
            m.active = False
    provider.provider_number = cfg.number
    provider.api_url = cfg.api_url
    provider.enabled = cfg.enabled
    return provider


def mark_provider_discovery(
    db: Session,
    provider: AIProvider,
    *,
    succeeded: bool,
    next_refresh_at: datetime | None,
    error_category: str | None = None,
) -> None:
    now = utcnow()
    provider.last_discovery_attempt_at = now
    if succeeded:
        provider.discovery_status = "SUCCEEDED"
        provider.last_discovery_at = now
        if provider.health_status != "OPEN":
            provider.health_status = "HEALTHY"
            provider.last_error_code = None
    else:
        provider.discovery_status = "FAILED"
        provider.last_error_code = error_category
    provider.next_refresh_at = next_refresh_at


def suspend_provider(db: Session, provider_name: str, *, error_category: str) -> None:
    provider = db.scalar(select(AIProvider).where(AIProvider.name == provider_name))
    if provider is not None:
        provider.health_status = "OPEN"
        provider.last_error_code = error_category


# ---------------------------------------------------------------------------
# Models (inventory reconciliation)
# ---------------------------------------------------------------------------


def expire_model_benchmarks(
    db: Session, model_ids: list, now: datetime | None = None
) -> int:
    """Invalidate passing synthetic evidence when model facts change."""
    if not model_ids:
        return 0
    result = db.execute(
        update(AIModelBenchmark)
        .where(
            AIModelBenchmark.model_id.in_(model_ids),
            AIModelBenchmark.expires_at > (now or utcnow()),
        )
        .values(expires_at=now or utcnow())
    )
    return int(result.rowcount or 0)


def reconcile_models(
    db: Session,
    provider: AIProvider,
    discovered: list[DiscoveredModel],
    classifications: dict[str, Classification],
    now: datetime,
) -> dict[str, int]:
    """Atomic inventory reconciliation for one provider.

    Only called after a *complete successful* inventory fetch, so
    models absent from ``discovered`` are deactivated. Performance
    history (metrics/benchmarks) is preserved. Returns counts.
    """
    seen_ids: set[str] = set()
    db.execute(
        select(AIProvider.id).where(AIProvider.id == provider.id).with_for_update()
    )
    existing = db.scalars(
        select(AIModel)
        .where(AIModel.provider_id == provider.id)
        .order_by(AIModel.active.desc(), AIModel.first_seen_at, AIModel.id)
    ).all()
    by_completion = {}
    for row in sorted(existing, key=lambda model: not availability_hold(model)):
        by_completion.setdefault(
            completion_model_id(provider.api_url, row.upstream_model_id), row
        )
    inventory = defaultdict(list)
    for model in discovered:
        inventory[completion_model_id(provider.api_url, model.upstream_id)].append(
            model
        )

    added = updated = 0
    for completion_id, aliases in inventory.items():
        row = by_completion.get(completion_id)
        original = row.upstream_model_id if row else None
        model = min(
            aliases, key=lambda item: (item.upstream_id != original, item.upstream_id)
        )
        classes = [classifications.get(item.upstream_id) for item in aliases]
        is_text = all(cls and cls.is_text_generation for cls in classes)
        free_verified = all(cls and not cls.paid_or_unknown_cost for cls in classes)
        # Conflicting aliases must not let free metadata override explicit paid evidence.
        free_evidence = model.free_evidence
        if any(item.free_evidence is False for item in aliases):
            free_evidence = False
        elif any(item.free_evidence is None for item in aliases):
            free_evidence = None
        metadata = {
            "description": (model.description or "")[:2048],
            "free_evidence": free_evidence,
            "owner_verified": free_verified,
            "exclude_reason": next(
                (cls.exclude_reason for cls in classes if cls and cls.exclude_reason),
                None,
            ),
            "capability_category": next(
                (cls.capability_category for cls in classes if cls), "unknown"
            ),
            "capability_tags": list(
                next((cls.capability_tags for cls in classes if cls), ())
            ),
            "pricing_verdict": next(
                (cls.pricing_verdict for cls in classes if cls), None
            ),
            "pricing_source_url": next(
                (cls.pricing_source_url for cls in classes if cls), None
            ),
            "pricing_verified_on": next(
                (cls.pricing_verified_on for cls in classes if cls), None
            ),
            "pricing_expires_on": next(
                (cls.pricing_expires_on for cls in classes if cls), None
            ),
            "pricing_account_tier": next(
                (cls.pricing_account_tier for cls in classes if cls), None
            ),
            "status_reason": None,
        }
        capabilities = {
            **(model.capabilities or {}),
            "category": metadata["capability_category"],
            "tags": metadata["capability_tags"],
        }
        if row is None:
            row = AIModel(
                provider_id=provider.id,
                upstream_model_id=model.upstream_id,
                qualified_id=f"{provider.name}::{model.upstream_id}",
                first_seen_at=now,
            )
            db.add(row)
            added += 1
        else:
            updated += 1
            old = row.model_metadata or {}
            if (
                not row.active
                or row.capabilities != capabilities
                or row.context_length != model.context_length
                or row.max_output_tokens != model.max_output_tokens
                or any(
                    old.get(k) != metadata[k]
                    for k in (
                        "description", "free_evidence", "owner_verified",
                        "exclude_reason", "capability_category", "capability_tags",
                        "pricing_verdict", "pricing_source_url",
                        "pricing_verified_on", "pricing_expires_on",
                        "pricing_account_tier",
                    )
                )
            ):
                expire_model_benchmarks(db, [row.id], now)
                row.last_verified_at = None
        row.display_name = model.display_name
        row.context_length = model.context_length
        row.max_output_tokens = model.max_output_tokens
        row.capabilities = capabilities
        row.model_metadata = {**(row.model_metadata or {}), **metadata}
        row.is_text_generation = is_text
        row.free_tier_verified = free_verified
        row.paid_or_unknown_cost = not free_verified
        row.active = True
        row.last_seen_at = now
        seen_ids.add(row.qualified_id)
    deactivated = 0
    for row in existing:
        if row.qualified_id not in seen_ids and row.active:
            row.active = False
            row.model_metadata = {
                **(row.model_metadata or {}),
                "status_reason": "retired",
            }
            deactivated += 1
    db.flush()
    return {"added": added, "updated": updated, "deactivated": deactivated}


def deactivate_model(db: Session, qualified_id: str) -> None:
    row = db.scalar(select(AIModel).where(AIModel.qualified_id == qualified_id))
    if row is not None:
        row.active = False


def availability_hold(model):
    return (model.model_metadata or {}).get("availability") in AVAILABILITY_HOLDS


def record_model_error(model, error):
    state = dict(model.model_metadata or {})
    if error.upstream:
        state["last_upstream_error"] = error.upstream
    if error.category in AVAILABILITY_HOLDS:
        state["availability"] = error.category
        if suggestion := error.upstream.get("suggested_model"):
            state["suggested_model"] = suggestion
    elif error.category == "model_not_found":
        model.active = False
    model.model_metadata = state


def availability_status(
    model, provider, benchmarks, *, stale_after_hours: float = 12.0
):
    metadata = model.model_metadata or {}
    if availability_hold(model):
        return metadata["availability"]
    if not model.enabled:
        return "quarantined"
    provider_state = provider.provider_metadata or {}
    if not model.active:
        if metadata.get("status_reason") == "retired":
            return "retired"
        return "temporarily_unavailable"
    if max(
        metadata.get("recover_at", 0),
        provider_state.get("recover_at", 0),
        provider_state.get("blocked_until", 0),
    ) > utcnow().timestamp():
        return "temporarily_unavailable"
    last_seen = getattr(model, "last_seen_at", None)
    if last_seen is not None:
        seen = _as_utc(last_seen)
        if (utcnow() - seen).total_seconds() > stale_after_hours * 3600:
            return "stale"
    if not (
        model.is_text_generation
        and model.free_tier_verified
        and not model.paid_or_unknown_cost
        and provider.enabled
        and provider.approved
        and provider.free_tier_verified
    ):
        return "discovered"
    return "verified" if passing(benchmarks) else "eligible"


def replacement_candidate(model, inventory):
    """A suggestion is evidence only; present it with the target's normal gate results."""
    suggestion = (model.model_metadata or {}).get("suggested_model")
    if not suggestion:
        return None
    provider = model.provider
    canonical = completion_model_id(provider.api_url, suggestion)
    for candidate in inventory:
        if (
            candidate.provider_id == model.provider_id
            and candidate.active
            and completion_model_id(provider.api_url, candidate.upstream_model_id)
            == canonical
        ):
            if (
                not availability_hold(candidate)
                and candidate.enabled
                and candidate.is_text_generation
                and candidate.free_tier_verified
                and not candidate.paid_or_unknown_cost
                and provider.enabled
                and provider.approved
                and provider.free_tier_verified
            ):
                return suggestion, "eligible for testing; benchmark required"
            return suggestion, "present; eligibility checks not met"
    return suggestion, "not in current inventory"


def touch_model_verified(db: Session, qualified_id: str, now: datetime) -> None:
    row = db.scalar(select(AIModel).where(AIModel.qualified_id == qualified_id))
    if row is not None:
        row.last_verified_at = now


# ---------------------------------------------------------------------------
# Combo
# ---------------------------------------------------------------------------


def ensure_combo(db: Session, name: str = DEFAULT_COMBO_NAME) -> AICombo:
    combo = db.scalar(select(AICombo).where(AICombo.name == name))
    if combo is None:
        combo = AICombo(
            name=name,
            description="Dynamic combo of all eligible free-tier models.",
            enabled=True,
            is_virtual=True,
        )
        db.add(combo)
        db.flush()
    return combo


def sync_combo_membership(
    db: Session,
    combo: AICombo,
    eligible: dict[str, tuple[float, list[str]]],
) -> None:
    """``eligible`` maps qualified_id -> (weight, languages). Links not
    in the map are disabled; performance history rows are untouched."""
    models = (
        {
            row.qualified_id: row
            for row in db.scalars(
                select(AIModel).where(AIModel.qualified_id.in_(list(eligible)))
            ).all()
        }
        if eligible
        else {}
    )
    links = {
        link.model_id: link
        for link in db.scalars(
            select(AIComboModel).where(AIComboModel.combo_id == combo.id)
        ).all()
    }
    now = utcnow()
    for qualified_id, (weight, languages) in eligible.items():
        model = models.get(qualified_id)
        if model is None:
            continue
        link = links.get(model.id)
        if link is None:
            link = AIComboModel(combo_id=combo.id, model_id=model.id)
            db.add(link)
        elif link.enabled and link.weight == weight and link.languages == languages:
            continue
        link.enabled = True
        link.weight = weight
        link.languages = languages
        link.updated_at = now
    eligible_ids = {m.id for m in models.values()}
    for model_id, link in links.items():
        if model_id not in eligible_ids:
            link.enabled = False
    db.flush()


def set_model_enabled(db: Session, qualified_id: str, enabled: bool) -> bool:
    row = db.scalar(select(AIModel).where(AIModel.qualified_id == qualified_id))
    if row is None:
        return False
    row.enabled = enabled
    return True


def set_provider_approved(
    db: Session,
    provider_name: str,
    *,
    approved: bool,
    free_tier_verified: bool | None = None,
) -> bool:
    provider = db.scalar(select(AIProvider).where(AIProvider.name == provider_name))
    if provider is None:
        return False
    provider.approved = approved
    if free_tier_verified is not None:
        provider.free_tier_verified = free_tier_verified
    for model in provider.models:
        facts = model.model_metadata or {}
        # Registry verdicts are authoritative: paid/conflict vetoes metadata
        # claims; a current free verdict grants evidence even when the
        # provider's /models metadata carried no pricing (e.g. Gemini).
        evidence = lookup_pricing_evidence(
            provider.name, provider.api_url, model.upstream_model_id
        )
        if evidence is not None and evidence.verdict in ("paid", "conflict"):
            model.free_tier_verified = False
        elif evidence is not None and evidence.verdict == "free":
            model.free_tier_verified = bool(provider.free_tier_verified)
        else:
            model.free_tier_verified = bool(
                provider.free_tier_verified and facts.get("free_evidence") is True
            )
        model.paid_or_unknown_cost = not model.free_tier_verified
    return True


# ---------------------------------------------------------------------------
# Members / benchmarks / metrics
# ---------------------------------------------------------------------------


def _as_utc(value: datetime) -> datetime:
    return value if value.tzinfo is not None else value.replace(tzinfo=UTC)


def latest(db, model_ids):
    if not model_ids:
        return {}
    b = AIModelBenchmark
    ranked = (
        select(
            b.id,
            func.row_number()
            .over(partition_by=(b.model_id, b.language), order_by=b.ran_at.desc())
            .label("n"),
        )
        .where(b.model_id.in_(model_ids))
        .subquery()
    )
    result = {}
    for row in db.scalars(
        select(b).join(ranked, b.id == ranked.c.id).where(ranked.c.n == 1)
    ):
        result.setdefault(row.model_id, {})[row.language] = row
    return result


def passing(rows):
    return {
        lang: b
        for lang, b in rows.items()
        if b.success
        and b.protocol_compatible
        and b.output_non_empty
        and not b.refusal
        and _as_utc(b.expires_at) > utcnow()
    }


def score(b):
    ev = b.evidence or {}
    return round(
        (ev.get("quality", 1) * 1000)
        / (1000 + (b.latency_ms or 1000))
        / (1 + (ev.get("completion_tokens") or 0) / 2500),
        5,
    )


def load_combo_members(
    db: Session, combo_name: str = DEFAULT_COMBO_NAME
) -> list[ComboMember]:
    combo = db.scalar(select(AICombo).where(AICombo.name == combo_name))
    if combo is None or not combo.enabled:
        return []
    rows = db.execute(
        select(AIComboModel, AIModel, AIProvider)
        .join(AIModel, AIModel.id == AIComboModel.model_id)
        .join(AIProvider, AIProvider.id == AIModel.provider_id)
        .where(
            AIComboModel.combo_id == combo.id,
            AIComboModel.enabled.is_(True),
            AIModel.enabled.is_(True),
            AIModel.active.is_(True),
            AIModel.is_text_generation.is_(True),
            AIModel.free_tier_verified.is_(True),
            AIModel.paid_or_unknown_cost.is_(False),
            AIProvider.approved.is_(True),
            AIProvider.free_tier_verified.is_(True),
            AIProvider.enabled.is_(True),
        )
        .order_by(AIProvider.name, AIModel.upstream_model_id)
    ).all()
    benchmarks = latest(db, [m.id for _, m, _ in rows])
    members: list[ComboMember] = []
    for link, model, provider in rows:
        passed = passing(benchmarks.get(model.id, {}))
        if (
            availability_hold(model)
            or not passed
            or provider.last_error_code
            in (
                "authentication",
                "payment_required",
            )
        ):
            continue
        members.append(
            ComboMember(
                model_id=model.id,
                provider_id=provider.id,
                provider_name=provider.name,
                upstream_model_id=model.upstream_model_id,
                qualified_id=model.qualified_id,
                weight=float(link.weight or 1.0),
                languages=list(passed),
                provider_approved=bool(provider.approved),
                provider_free_tier_verified=bool(provider.free_tier_verified),
                benchmark_by_language={l: True for l in passed},
                expires={
                    l: _as_utc(b.expires_at).timestamp() for l, b in passed.items()
                },
                aliases={
                    l: (b.evidence or {}).get("returned_model")
                    for l, b in passed.items()
                },
                scores={l: score(b) for l, b in passed.items()},
                output_limit=model.max_output_tokens,
                context_limit=model.context_length,
                state=model.model_metadata or {},
                provider_state=provider.provider_metadata or {},
                destination=provider.api_url,
            )
        )
    return members


def load_synthetic_candidates(db: Session) -> list[ComboMember]:
    """ComboMember facts for the synthetic Playground execution context.

    Same authorization/pricing/capability gates as production combo
    membership (enabled provider, approved, free-tier verified, text
    model, verified free, not paid/unknown, no availability hold), but
    no combo link and no benchmark requirement: a manually requested
    synthetic test by an authorized administrator may run an otherwise
    eligible model without an automated benchmark. Production
    ``load_combo_members`` is unchanged and still requires passing
    benchmarks. Benchmark scores/expiries are attached when present.
    """
    rows = db.execute(
        select(AIModel, AIProvider)
        .join(AIProvider, AIProvider.id == AIModel.provider_id)
        .where(
            AIModel.enabled.is_(True),
            AIModel.active.is_(True),
            AIModel.is_text_generation.is_(True),
            AIModel.free_tier_verified.is_(True),
            AIModel.paid_or_unknown_cost.is_(False),
            AIProvider.approved.is_(True),
            AIProvider.free_tier_verified.is_(True),
            AIProvider.enabled.is_(True),
        )
        .order_by(AIProvider.name, AIModel.upstream_model_id)
    ).all()
    benchmarks = latest(db, [m.id for m, _p in rows])
    members: list[ComboMember] = []
    for model, provider in rows:
        if (
            availability_hold(model)
            or provider.last_error_code in ("authentication", "payment_required")
        ):
            continue
        passed = passing(benchmarks.get(model.id, {}))
        members.append(
            ComboMember(
                model_id=model.id,
                provider_id=provider.id,
                provider_name=provider.name,
                upstream_model_id=model.upstream_model_id,
                qualified_id=model.qualified_id,
                weight=1.0,
                languages=list(passed),
                provider_approved=True,
                provider_free_tier_verified=True,
                benchmark_by_language={l: True for l in passed},
                expires={
                    l: _as_utc(b.expires_at).timestamp() for l, b in passed.items()
                },
                aliases={
                    l: (b.evidence or {}).get("returned_model")
                    for l, b in passed.items()
                },
                scores={l: score(b) for l, b in passed.items()},
                output_limit=model.max_output_tokens,
                context_limit=model.context_length,
                state=model.model_metadata or {},
                provider_state=provider.provider_metadata or {},
                destination=provider.api_url,
            )
        )
    return members


def eligible_model_rows(db: Session) -> list[dict]:
    """All DB facts needed to recompute combo eligibility, as plain
    dicts safe to use after the session closes."""
    providers = {
        p.id: p
        for p in db.scalars(
            select(AIProvider).where(AIProvider.enabled.is_(True))
        ).all()
    }
    models = db.scalars(
        select(AIModel).where(AIModel.active.is_(True), AIModel.enabled.is_(True))
    ).all()
    benchmarks = latest(db, [m.id for m in models])
    rows: list[dict] = []
    for model in models:
        provider = providers.get(model.provider_id)
        if (
            availability_hold(model)
            or provider is None
            or provider.last_error_code
            in (
                "authentication",
                "payment_required",
            )
        ):
            continue
        passed = passing(benchmarks.get(model.id, {}))
        rows.append(
            {
                "qualified_id": model.qualified_id,
                "provider_name": provider.name,
                "provider_approved": bool(provider.approved),
                "provider_free_tier_verified": bool(provider.free_tier_verified),
                "is_text_generation": bool(model.is_text_generation),
                "model_free_tier_verified": bool(model.free_tier_verified),
                "paid_or_unknown_cost": bool(model.paid_or_unknown_cost),
                "benchmark_by_language": passed,
            }
        )
    return rows


def sync(db, name):
    db.flush()
    eligible = {}
    for r in eligible_model_rows(db):
        passed = r["benchmark_by_language"]
        if (
            passed
            and r["provider_approved"]
            and r["provider_free_tier_verified"]
            and r["is_text_generation"]
            and r["model_free_tier_verified"]
            and not r["paid_or_unknown_cost"]
        ):
            eligible[r["qualified_id"]] = (
                sum(map(score, passed.values())) / len(passed),
                sorted(passed),
            )
    sync_combo_membership(db, ensure_combo(db, name), eligible)


def models_needing_benchmark(
    db: Session, provider_name: str | None = None
) -> list[AIModel]:
    stmt = (
        select(AIModel)
        .join(AIProvider, AIProvider.id == AIModel.provider_id)
        .where(
            AIModel.active.is_(True),
            AIModel.enabled.is_(True),
            AIModel.is_text_generation.is_(True),
            AIProvider.enabled.is_(True),
            AIProvider.approved.is_(True),
            AIProvider.free_tier_verified.is_(True),
            AIModel.free_tier_verified.is_(True),
            AIModel.paid_or_unknown_cost.is_(False),
        )
    )
    if provider_name:
        stmt = stmt.where(AIProvider.name == provider_name)
    return [model for model in db.scalars(stmt) if not availability_hold(model)]


def record_benchmark(
    db: Session,
    *,
    model_id,
    language: str,
    success: bool,
    output_non_empty: bool,
    refusal: bool,
    latency_ms: float | None,
    protocol_compatible: bool,
    error_category: str | None,
    evidence: dict,
    expires_at: datetime,
) -> None:
    now = utcnow()
    db.add(
        AIModelBenchmark(
            model_id=model_id,
            language=language,
            success=success,
            output_non_empty=output_non_empty,
            refusal=refusal,
            latency_ms=latency_ms,
            protocol_compatible=protocol_compatible,
            ran_at=now,
            expires_at=expires_at,
            error_category=error_category,
            evidence=evidence,
        )
    )
    model = db.scalar(select(AIModel).where(AIModel.id == model_id))
    if model is not None and success:
        model.last_verified_at = now


def update_health(provider, model, provider_state, model_state):
    # Thread-pool writes can finish out of order. A late success must not
    # erase a newer rate-limit or circuit transition.
    previous = provider.provider_metadata or {}
    if provider_state["observed_at"] >= previous.get("observed_at", 0):
        provider.provider_metadata = {**previous, **provider_state}
        provider.health_status = (
            "OPEN" if provider_state["circuit"] == "OPEN" else "HEALTHY"
        )
    previous = model.model_metadata or {}
    if model_state["observed_at"] >= previous.get("observed_at", 0):
        model.model_metadata = {**previous, **model_state}


def record_metric(
    db: Session,
    *,
    model_id,
    provider_id,
    language: str,
    success: bool,
    latency_ms: float | None,
    error_category: str | None,
    source: str = "runtime",
) -> None:
    db.add(
        AIModelMetric(
            model_id=model_id,
            provider_id=provider_id,
            recorded_at=utcnow(),
            language=language,
            success=success,
            latency_ms=latency_ms,
            error_category=error_category,
            source=source,
        )
    )


def prune_metrics(db: Session, retention_days: int) -> int:
    cutoff = utcnow() - timedelta(days=retention_days)
    db.execute(delete(AIModelBenchmark).where(AIModelBenchmark.expires_at < cutoff))
    result = db.execute(delete(AIModelMetric).where(AIModelMetric.recorded_at < cutoff))
    return int(result.rowcount or 0)


def provider_stats(db: Session) -> list[dict]:
    """Aggregate view for admin monitoring (no secrets)."""
    providers = db.scalars(
        select(AIProvider).order_by(AIProvider.provider_number)
    ).all()
    out: list[dict] = []
    for provider in providers:
        model_total = db.scalar(
            select(func.count())
            .select_from(AIModel)
            .where(AIModel.provider_id == provider.id)
        )
        model_active = db.scalar(
            select(func.count())
            .select_from(AIModel)
            .where(AIModel.provider_id == provider.id, AIModel.active.is_(True))
        )
        out.append(
            {
                "name": provider.name,
                "number": provider.provider_number,
                "api_url_host": _host_of(provider.api_url),
                "enabled": provider.enabled,
                "approved": provider.approved,
                "free_tier_verified": provider.free_tier_verified,
                "discovery_status": provider.discovery_status,
                "health_status": provider.health_status,
                "last_error_code": provider.last_error_code,
                "last_discovery_at": provider.last_discovery_at,
                "next_refresh_at": provider.next_refresh_at,
                "models_total": int(model_total or 0),
                "models_active": int(model_active or 0),
                "discovery_authorized": bool(
                    (provider.provider_metadata or {}).get("discovery_authorized")
                ),
            }
        )
    return out


def member_stats(db: Session, combo_name: str = DEFAULT_COMBO_NAME) -> list[dict]:
    members = load_combo_members(db, combo_name)
    out: list[dict] = []
    for member in members:
        since = utcnow() - timedelta(days=7)
        rows = db.scalars(
            select(AIModelMetric)
            .where(
                AIModelMetric.model_id == member.model_id,
                AIModelMetric.recorded_at >= since,
            )
            .order_by(AIModelMetric.recorded_at.desc())
            .limit(500)
        ).all()
        total = len(rows)
        successes = sum(1 for r in rows if r.success)
        latencies = sorted(r.latency_ms for r in rows if r.latency_ms is not None)
        avg_latency = sum(latencies) / len(latencies) if latencies else None
        p95 = latencies[(95 * len(latencies) - 1) // 100] if latencies else None
        out.append(
            {
                "qualified_id": member.qualified_id,
                "provider": member.provider_name,
                "upstream_model_id": member.upstream_model_id,
                "weight": member.weight,
                "languages": member.languages,
                "benchmark_by_language": member.benchmark_by_language,
                "requests_7d": total,
                "success_rate_7d": (successes / total) if total else None,
                "avg_latency_ms": round(avg_latency, 1)
                if avg_latency is not None
                else None,
                "p95_latency_ms": round(p95, 1) if p95 is not None else None,
            }
        )
    return out


def _host_of(url: str) -> str:
    from urllib.parse import urlparse

    return (urlparse(url or "").hostname or "").lower()
