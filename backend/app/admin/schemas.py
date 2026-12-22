"""Typed request/context objects for the administration portal."""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date

from pydantic import BaseModel, EmailStr, Field, field_validator

from app.admin.models import AdminSession, AdminUser

_MOBILE_RE = re.compile(r"^\d{10}$")


class AdminPrincipal:
    """Authenticated administrator attached to one request."""

    def __init__(
        self,
        *,
        admin_user: AdminUser,
        session: AdminSession,
        permissions: set[str],
        raw_session_token: str,
        csrf_token: str,
    ) -> None:
        self.admin_user = admin_user
        self.session = session
        self.permissions = permissions
        self.raw_session_token = raw_session_token
        self.csrf_token = csrf_token

    def can(self, permission: str) -> bool:
        return permission in self.permissions


# ============================================================
# FORM MODELS
# ============================================================


def _clean_name(value: str) -> str:
    value = " ".join(value.strip().split())
    if len(value) < 3:
        raise ValueError("Full name must be at least 3 characters.")
    if len(value) > 100:
        raise ValueError("Full name must be at most 100 characters.")
    return value


def _clean_mobile(value: str) -> str:
    value = value.strip()
    if not _MOBILE_RE.match(value):
        raise ValueError("Mobile number must be exactly 10 digits.")
    return value


class UserCreateForm(BaseModel):
    """Identity fields for administrator-provisioned accounts.

    No password is accepted from the administrator: the account is
    created with an unguessable, never-revealed password and the user
    receives a single-use password-setup code through the existing
    password-reset mechanism.
    """

    full_name: str
    email: EmailStr
    mobile: str
    send_setup_email: bool = True

    @field_validator("full_name")
    @classmethod
    def _name(cls, value: str) -> str:
        return _clean_name(value)

    @field_validator("mobile")
    @classmethod
    def _mobile(cls, value: str) -> str:
        return _clean_mobile(value)

    @field_validator("email")
    @classmethod
    def _normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class UserUpdateForm(BaseModel):
    full_name: str
    email: EmailStr
    mobile: str

    @field_validator("full_name")
    @classmethod
    def _name(cls, value: str) -> str:
        return _clean_name(value)

    @field_validator("mobile")
    @classmethod
    def _mobile(cls, value: str) -> str:
        return _clean_mobile(value)

    @field_validator("email")
    @classmethod
    def _normalize_email(cls, value: EmailStr) -> str:
        return str(value).strip().lower()


class ReasonForm(BaseModel):
    reason: str = Field(min_length=3, max_length=255)

    @field_validator("reason")
    @classmethod
    def _clean(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("A reason is required.")
        return value


class DeletionForm(ReasonForm):
    confirmation: str = Field(min_length=1, max_length=255)
    password: str = Field(min_length=1, max_length=128)


# ============================================================
# USER LIST QUERY
# ============================================================


PAGE_SIZES = (10, 25, 50, 100)

SORTABLE_USER_COLUMNS = {
    "full_name": "Full name",
    "email": "Email",
    "mobile": "Mobile",
    "created_at": "Registration date",
    "updated_at": "Last updated",
    "is_email_verified": "Email verification",
    "account_status": "Account status",
}

ACCOUNT_STATUS_FILTERS = {
    "enabled": "Enabled",
    "suspended": "Suspended",
    "inactive": "Inactive (unverified / lifecycle)",
}

VERIFICATION_FILTERS = {
    "verified": "Verified",
    "unverified": "Unverified",
    "legacy": "Legacy (unknown)",
}

ONBOARDING_FILTERS = {
    "completed": "Onboarding completed",
    "pending": "Onboarding not completed",
    "no_profile": "No farmer profile",
}


@dataclass
class UserListParams:
    q: str = ""
    verification: str = ""
    account_status: str = ""
    onboarding: str = ""
    created_from: date | None = None
    created_to: date | None = None
    sort: str = "created_at"
    direction: str = "desc"
    page: int = 1
    page_size: int = 25

    def as_query(self, **overrides) -> dict[str, str]:
        """Serialize back into query parameters for links/forms."""
        values = {
            "q": self.q,
            "verification": self.verification,
            "account_status": self.account_status,
            "onboarding": self.onboarding,
            "created_from": self.created_from.isoformat() if self.created_from else "",
            "created_to": self.created_to.isoformat() if self.created_to else "",
            "sort": self.sort,
            "direction": self.direction,
            "page": str(self.page),
            "page_size": str(self.page_size),
        }
        values.update({key: str(value) for key, value in overrides.items()})
        return {key: value for key, value in values.items() if value not in ("", None)}


def _parse_date(value: str | None) -> date | None:
    if not value:
        return None
    try:
        return date.fromisoformat(value)
    except ValueError:
        return None


def parse_user_list_params(values) -> UserListParams:
    """Lenient parsing: invalid values fall back to safe defaults."""
    sort = (values.get("sort") or "created_at").strip()
    if sort not in SORTABLE_USER_COLUMNS:
        sort = "created_at"

    direction = (values.get("direction") or "desc").strip().lower()
    if direction not in ("asc", "desc"):
        direction = "desc"

    try:
        page = max(int(values.get("page") or 1), 1)
    except (TypeError, ValueError):
        page = 1

    try:
        page_size = int(values.get("page_size") or 25)
    except (TypeError, ValueError):
        page_size = 25
    if page_size not in PAGE_SIZES:
        page_size = 25

    verification = (values.get("verification") or "").strip()
    if verification not in VERIFICATION_FILTERS:
        verification = ""

    account_status = (values.get("account_status") or "").strip()
    if account_status not in ACCOUNT_STATUS_FILTERS:
        account_status = ""

    onboarding = (values.get("onboarding") or "").strip()
    if onboarding not in ONBOARDING_FILTERS:
        onboarding = ""

    created_from = _parse_date(values.get("created_from"))
    created_to = _parse_date(values.get("created_to"))
    if created_from and created_to and created_from > created_to:
        created_from, created_to = created_to, created_from

    q = (values.get("q") or "").strip()[:100]

    return UserListParams(
        q=q,
        verification=verification,
        account_status=account_status,
        onboarding=onboarding,
        created_from=created_from,
        created_to=created_to,
        sort=sort,
        direction=direction,
        page=page,
        page_size=page_size,
    )


# ============================================================
# AUDIT QUERY
# ============================================================


@dataclass
class AuditListParams:
    q: str = ""
    action: str = ""
    outcome: str = ""
    created_from: date | None = None
    created_to: date | None = None
    page: int = 1
    page_size: int = 25

    def as_query(self, **overrides) -> dict[str, str]:
        values = {
            "q": self.q,
            "action": self.action,
            "outcome": self.outcome,
            "created_from": self.created_from.isoformat() if self.created_from else "",
            "created_to": self.created_to.isoformat() if self.created_to else "",
            "page": str(self.page),
            "page_size": str(self.page_size),
        }
        values.update({key: str(value) for key, value in overrides.items()})
        return {key: value for key, value in values.items() if value not in ("", None)}


def parse_audit_list_params(values) -> AuditListParams:
    try:
        page = max(int(values.get("page") or 1), 1)
    except (TypeError, ValueError):
        page = 1
    try:
        page_size = int(values.get("page_size") or 25)
    except (TypeError, ValueError):
        page_size = 25
    if page_size not in PAGE_SIZES:
        page_size = 25

    return AuditListParams(
        q=(values.get("q") or "").strip()[:100],
        action=(values.get("action") or "").strip()[:64],
        outcome=(values.get("outcome") or "").strip().upper()[:16],
        created_from=_parse_date(values.get("created_from")),
        created_to=_parse_date(values.get("created_to")),
        page=page,
        page_size=page_size,
    )


# ============================================================
# DISPLAY HELPERS
# ============================================================


def account_status_label(user) -> str:
    if user.is_suspended:
        return "Suspended"
    if user.is_active:
        return "Enabled"
    return "Inactive"


def verification_label(user) -> str:
    if user.is_email_verified is True:
        return "Verified"
    if user.is_email_verified is False:
        return "Unverified"
    return "Legacy"


def onboarding_label(farmer) -> str:
    if farmer is None:
        return "No profile"
    return "Completed" if farmer.onboarding_completed else "Pending"
