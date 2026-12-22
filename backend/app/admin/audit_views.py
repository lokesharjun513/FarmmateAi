"""Read-only administrative audit log page."""

from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from sqlalchemy.orm import Session

from app.admin.auth import require_permission
from app.admin.repositories import AdminAuditRepository
from app.admin.schemas import parse_audit_list_params
from app.admin.templating import render
from app.database.session import get_db

router = APIRouter()

OUTCOMES = ("SUCCESS", "FAILURE", "DENIED")


@router.get("/audit")
def audit_list(
    request: Request,
    principal=Depends(require_permission("audit.view")),
    db: Session = Depends(get_db),
):
    params = parse_audit_list_params(request.query_params)
    repository = AdminAuditRepository(db)
    total = repository.count(params)
    pages = max((total + params.page_size - 1) // params.page_size, 1)
    params.page = min(params.page, pages)
    entries = repository.list(params)

    return render(
        request,
        "audit/list.html",
        active_nav="audit",
        params=params,
        entries=entries,
        total=total,
        pages=pages,
        actions=repository.distinct_actions(),
        outcomes=OUTCOMES,
    )
