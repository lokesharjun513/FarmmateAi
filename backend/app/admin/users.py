"""Farmer-user administration pages and actions."""

from __future__ import annotations

import csv
import io
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, Request
from fastapi.responses import RedirectResponse, StreamingResponse
from pydantic import ValidationError
from sqlalchemy.orm import Session

from app.admin import audit
from app.admin.auth import (
    require_permission,
    verify_csrf,
)
from app.admin.exceptions import AdminNotFound
from app.admin.repositories import (
    AdminAuditRepository,
    UserQueryRepository,
    normalize_uuid,
)
from app.admin.schemas import (
    DeletionForm,
    ReasonForm,
    UserCreateForm,
    UserUpdateForm,
    account_status_label,
    onboarding_label,
    parse_user_list_params,
    verification_label,
)
from app.admin.security import csv_safe_cell
from app.admin.services import (
    ServiceError,
    create_user,
    delete_user,
    enable_user,
    initiate_password_recovery,
    resend_verification_email,
    revoke_user_sessions,
    suspend_user,
    update_user,
)
from app.admin.templating import render
from app.admin.timeutils import format_reporting, to_reporting, utcnow
from app.core.config import settings
from app.database.session import get_db
from app.modules.identity.models import User

router = APIRouter()


def _request_id(request: Request) -> str | None:
    return getattr(request.state, "request_id", None)


def _parse_user_id(user_id: str) -> UUID:
    parsed = normalize_uuid(user_id)
    if parsed is None:
        raise AdminNotFound()
    return parsed


def _load_user_or_404(db: Session, user_id: str) -> User:
    user = UserQueryRepository(db).get_user(_parse_user_id(user_id))
    if user is None:
        raise AdminNotFound()
    return user


def _form_errors(exc: ValidationError) -> list[str]:
    messages: list[str] = []
    for error in exc.errors():
        message = str(error.get("msg", "Invalid value."))
        message = message.removeprefix("Value error, ")
        if message not in messages:
            messages.append(message)
    return messages or ["Please check the submitted values."]


def _redirect_to_user(user_id: UUID, notice: str) -> RedirectResponse:
    return RedirectResponse(
        f"{settings.ADMIN_BASE_PATH}/users/{user_id}?notice={notice}",
        status_code=303,
    )


# ============================================================
# LIST
# ============================================================


@router.get("/users")
def users_list(
    request: Request,
    principal=Depends(require_permission("users.view")),
    db: Session = Depends(get_db),
):
    params = parse_user_list_params(request.query_params)
    repository = UserQueryRepository(db)
    total = repository.count(params)
    pages = max((total + params.page_size - 1) // params.page_size, 1)
    params.page = min(params.page, pages)
    users = repository.list(params)

    farmers = {
        user.id: repository.get_farmer(user.id) for user in users
    }

    return render(
        request,
        "users/list.html",
        active_nav="users",
        params=params,
        users=users,
        farmers=farmers,
        total=total,
        pages=pages,
    )


# ============================================================
# CSV EXPORT (declared before /users/{user_id})
# ============================================================


@router.get("/users/export.csv")
def users_export(
    request: Request,
    principal=Depends(require_permission("users.export")),
    db: Session = Depends(get_db),
):
    params = parse_user_list_params(request.query_params)
    repository = UserQueryRepository(db)
    total = repository.count(params)

    audit.record_audit(
        db,
        action=audit.USERS_EXPORTED,
        admin_user_id=principal.admin_user.id,
        admin_email=principal.admin_user.email,
        target_entity_type="user_export",
        request_id=_request_id(request),
        changed_fields={
            "matching_rows": total,
            "row_limit": 50_000,
            "filters": [
                name
                for name, value in {
                    "search": params.q,
                    "verification": params.verification,
                    "account_status": params.account_status,
                    "onboarding": params.onboarding,
                    "created_from": params.created_from,
                    "created_to": params.created_to,
                }.items()
                if value
            ],
        },
    )
    db.commit()

    filename = (
        "farmmate-users-"
        + to_reporting(utcnow()).strftime("%Y%m%d-%H%M%S")
        + ".csv"
    )

    header = [
        "user_id",
        "full_name",
        "email",
        "mobile",
        "email_verification",
        "account_status",
        "onboarding",
        "registered_at",
        "updated_at",
    ]

    def generate():
        buffer = io.StringIO()
        writer = csv.writer(buffer)
        writer.writerow(header)

        for user, farmer in repository.export_rows(params):
            writer.writerow(
                [
                    csv_safe_cell(user.id),
                    csv_safe_cell(user.full_name),
                    csv_safe_cell(user.email),
                    csv_safe_cell(user.mobile),
                    csv_safe_cell(verification_label(user)),
                    csv_safe_cell(account_status_label(user)),
                    csv_safe_cell(onboarding_label(farmer)),
                    csv_safe_cell(format_reporting(user.created_at)),
                    csv_safe_cell(format_reporting(user.updated_at)),
                ]
            )
            if buffer.tell() >= 8192:
                yield buffer.getvalue()
                buffer.seek(0)
                buffer.truncate(0)

        if buffer.tell():
            yield buffer.getvalue()

    return StreamingResponse(
        generate(),
        media_type="text/csv; charset=utf-8",
        headers={
            "Content-Disposition": f'attachment; filename="{filename}"',
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff",
            "X-Matching-Rows": str(total),
            "X-Row-Limit": "50000",
        },
    )


# ============================================================
# CREATE
# ============================================================


@router.get("/users/new")
def user_create_page(
    request: Request,
    principal=Depends(require_permission("users.create")),
):
    return render(
        request,
        "users/form.html",
        active_nav="users",
        mode="create",
        user=None,
        values={},
        errors=[],
    )


@router.post("/users/new")
async def user_create_submit(
    request: Request,
    principal=Depends(require_permission("users.create")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    form = request.state.form
    values = {
        "full_name": str(form.get("full_name") or ""),
        "email": str(form.get("email") or ""),
        "mobile": str(form.get("mobile") or ""),
        "send_setup_email": form.get("send_setup_email") == "on",
    }

    try:
        payload = UserCreateForm(
            full_name=values["full_name"],
            email=values["email"],
            mobile=values["mobile"],
            send_setup_email=values["send_setup_email"],
        )
    except ValidationError as exc:
        return render(
            request,
            "users/form.html",
            status_code=400,
            active_nav="users",
            mode="create",
            user=None,
            values=values,
            errors=_form_errors(exc),
        )

    try:
        result = create_user(
            db,
            admin=principal.admin_user,
            full_name=payload.full_name,
            email=payload.email,
            mobile=payload.mobile,
            send_setup_email=payload.send_setup_email,
            request_id=_request_id(request),
        )
    except ServiceError as exc:
        return render(
            request,
            "users/form.html",
            status_code=400,
            active_nav="users",
            mode="create",
            user=None,
            values=values,
            errors=[exc.message],
        )

    return _redirect_to_user(result.user.id, "user_created")


# ============================================================
# DETAIL
# ============================================================


@router.get("/users/{user_id}")
def user_detail(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.view")),
    db: Session = Depends(get_db),
):
    repository = UserQueryRepository(db)
    user = _load_user_or_404(db, user_id)
    farmer = repository.get_farmer(user.id)
    counts = repository.dependency_counts(user)

    recent_activity = (
        AdminAuditRepository(db).for_target(str(user.id), limit=10)
        if principal.can("audit.view")
        else []
    )

    return render(
        request,
        "users/detail.html",
        active_nav="users",
        user=user,
        farmer=farmer,
        counts=counts,
        recent_activity=recent_activity,
        now=utcnow(),
    )


# ============================================================
# EDIT
# ============================================================


@router.get("/users/{user_id}/edit")
def user_edit_page(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.update")),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    return render(
        request,
        "users/form.html",
        active_nav="users",
        mode="edit",
        user=user,
        values={
            "full_name": user.full_name,
            "email": user.email,
            "mobile": user.mobile,
        },
        errors=[],
    )


@router.post("/users/{user_id}/edit")
async def user_edit_submit(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.update")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    form = request.state.form
    values = {
        "full_name": str(form.get("full_name") or ""),
        "email": str(form.get("email") or ""),
        "mobile": str(form.get("mobile") or ""),
    }

    try:
        payload = UserUpdateForm(**values)
    except ValidationError as exc:
        return render(
            request,
            "users/form.html",
            status_code=400,
            active_nav="users",
            mode="edit",
            user=user,
            values=values,
            errors=_form_errors(exc),
        )

    try:
        result = update_user(
            db,
            admin=principal.admin_user,
            user_id=user.id,
            full_name=payload.full_name,
            email=payload.email,
            mobile=payload.mobile,
            request_id=_request_id(request),
        )
    except ServiceError as exc:
        if exc.code == "not_found":
            raise AdminNotFound()
        return render(
            request,
            "users/form.html",
            status_code=400,
            active_nav="users",
            mode="edit",
            user=user,
            values=values,
            errors=[exc.message],
        )

    return _redirect_to_user(result.user.id, "user_updated")


# ============================================================
# SUSPEND / ENABLE
# ============================================================


@router.get("/users/{user_id}/suspend")
def user_suspend_page(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.disable")),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    return render(
        request,
        "users/reason_confirm.html",
        active_nav="users",
        user=user,
        action="suspend",
        title="Suspend account",
        description=(
            "Suspension immediately revokes existing tokens, removes push "
            "devices and blocks sign-in, verification and password recovery. "
            "User data is preserved."
        ),
        submit_label="Suspend account",
        danger=True,
    )


@router.post("/users/{user_id}/suspend")
async def user_suspend_submit(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.disable")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    form = request.state.form
    try:
        payload = ReasonForm(reason=str(form.get("reason") or ""))
    except ValidationError as exc:
        return render(
            request,
            "users/reason_confirm.html",
            status_code=400,
            active_nav="users",
            user=user,
            action="suspend",
            title="Suspend account",
            description="Suspension immediately revokes existing tokens.",
            submit_label="Suspend account",
            danger=True,
            errors=_form_errors(exc),
            reason=str(form.get("reason") or ""),
        )

    result = suspend_user(
        db,
        admin=principal.admin_user,
        user_id=user.id,
        reason=payload.reason,
        request_id=_request_id(request),
    )
    return _redirect_to_user(
        user.id, "already_suspended" if "already" in result.message else "user_suspended"
    )


@router.get("/users/{user_id}/enable")
def user_enable_page(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.enable")),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    return render(
        request,
        "users/reason_confirm.html",
        active_nav="users",
        user=user,
        action="enable",
        title="Lift suspension",
        description=(
            "The suspension is removed, but previously revoked tokens stay "
            "invalid and the user must sign in again. Email verification "
            "status is not changed."
        ),
        submit_label="Lift suspension",
        danger=False,
    )


@router.post("/users/{user_id}/enable")
async def user_enable_submit(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.enable")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    form = request.state.form
    try:
        payload = ReasonForm(reason=str(form.get("reason") or ""))
    except ValidationError as exc:
        return render(
            request,
            "users/reason_confirm.html",
            status_code=400,
            active_nav="users",
            user=user,
            action="enable",
            title="Lift suspension",
            description="Previously revoked tokens stay invalid.",
            submit_label="Lift suspension",
            danger=False,
            errors=_form_errors(exc),
            reason=str(form.get("reason") or ""),
        )

    result = enable_user(
        db,
        admin=principal.admin_user,
        user_id=user.id,
        reason=payload.reason,
        request_id=_request_id(request),
    )
    return _redirect_to_user(
        user.id, "not_suspended" if "not suspended" in result.message else "user_enabled"
    )


# ============================================================
# IDENTITY CONTROLS
# ============================================================


@router.post("/users/{user_id}/reset-password")
async def user_reset_password(
    request: Request,
    user_id: str,
    background_tasks: BackgroundTasks,
    principal=Depends(require_permission("users.reset_password")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    result = initiate_password_recovery(
        db,
        admin=principal.admin_user,
        user_id=user.id,
        background_tasks=background_tasks,
        request_id=_request_id(request),
    )
    return _redirect_to_user(
        user.id, "password_recovery" if result.ok else "no_email"
    )


@router.post("/users/{user_id}/resend-verification")
async def user_resend_verification(
    request: Request,
    user_id: str,
    background_tasks: BackgroundTasks,
    principal=Depends(require_permission("users.resend_verification")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    result = resend_verification_email(
        db,
        admin=principal.admin_user,
        user_id=user.id,
        background_tasks=background_tasks,
        request_id=_request_id(request),
    )
    if result.ok:
        notice = "verification_resent"
    elif "already verified" in result.message:
        notice = "already_verified"
    elif "cooling down" in result.message:
        notice = "cooldown"
    else:
        notice = "no_email"
    return _redirect_to_user(user.id, notice)


@router.post("/users/{user_id}/revoke-sessions")
async def user_revoke_sessions(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.revoke_sessions")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    user = _load_user_or_404(db, user_id)
    revoke_user_sessions(
        db,
        admin=principal.admin_user,
        user_id=user.id,
        request_id=_request_id(request),
    )
    return _redirect_to_user(user.id, "sessions_revoked")


# ============================================================
# DELETE
# ============================================================


@router.get("/users/{user_id}/delete")
def user_delete_page(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.delete")),
    db: Session = Depends(get_db),
):
    from app.admin.services import deletion_blockers

    repository = UserQueryRepository(db)
    user = _load_user_or_404(db, user_id)
    counts = repository.dependency_counts(user)
    blockers = deletion_blockers(db, user)

    return render(
        request,
        "users/delete.html",
        active_nav="users",
        user=user,
        counts=counts,
        blockers=blockers,
        errors=[],
        reason="",
        confirmation="",
    )


@router.post("/users/{user_id}/delete")
async def user_delete_submit(
    request: Request,
    user_id: str,
    principal=Depends(require_permission("users.delete")),
    _csrf=Depends(verify_csrf),
    db: Session = Depends(get_db),
):
    from app.admin.services import deletion_blockers

    repository = UserQueryRepository(db)
    user = _load_user_or_404(db, user_id)
    form = request.state.form
    reason_value = str(form.get("reason") or "")
    confirmation = str(form.get("confirmation") or "")

    counts = repository.dependency_counts(user)
    blockers = deletion_blockers(db, user)

    try:
        payload = DeletionForm(
            reason=reason_value,
            confirmation=confirmation,
            password=str(form.get("password") or ""),
        )
    except ValidationError as exc:
        return render(
            request,
            "users/delete.html",
            status_code=400,
            active_nav="users",
            user=user,
            counts=counts,
            blockers=blockers,
            errors=_form_errors(exc),
            reason=reason_value,
            confirmation=confirmation,
        )

    try:
        delete_user(
            db,
            admin=principal.admin_user,
            session_row=principal.session,
            user_id=user.id,
            reason=payload.reason,
            confirmation=payload.confirmation,
            password=payload.password,
            request_id=_request_id(request),
        )
    except ServiceError as exc:
        return render(
            request,
            "users/delete.html",
            status_code=400,
            active_nav="users",
            user=user,
            counts=counts,
            blockers=blockers,
            errors=[exc.message],
            reason=reason_value,
            confirmation=confirmation,
        )

    return RedirectResponse(
        f"{settings.ADMIN_BASE_PATH}/users?notice=user_deleted",
        status_code=303,
    )
