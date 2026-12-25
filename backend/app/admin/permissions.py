"""Role-based access control for the administration portal.

Permissions are explicit identifiers stored in the database and
attached to roles. Every administrative route resolves its required
permission server-side through :func:`app.admin.auth.require_permission`
- hiding a button in a template is never treated as authorization.
"""

from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.admin.models import (
    AdminPermission,
    AdminRole,
    AdminRolePermission,
    AdminUser,
    AdminUserRole,
)

SUPER_ADMIN_ROLE_NAME = "Super Admin"

# Permission catalog for Version 1. New permissions can be added here
# and are seeded idempotently; unknown codes are never granted.
PERMISSIONS: dict[str, str] = {
    "dashboard.view": "View the administration dashboard.",
    "users.view": "View farmer users and their details.",
    "users.create": "Create farmer users.",
    "users.update": "Edit farmer user identity fields.",
    "users.disable": "Administratively suspend farmer accounts.",
    "users.enable": "Lift an administrative suspension.",
    "users.delete": "Permanently delete farmer accounts.",
    "users.export": "Export filtered user records as CSV.",
    "users.reset_password": "Initiate the password-recovery flow.",
    "users.resend_verification": "Resend the email verification code.",
    "users.revoke_sessions": "Revoke all existing farmer JWTs.",
    "audit.view": "Read the administrative audit log.",
    "admins.manage": "Manage administrator accounts and roles.",
    "ai_gateway.view": "View AI gateway providers, models and health.",
    "ai_gateway.manage": "Refresh discovery, benchmark and toggle AI gateway eligibility.",
}

ALL_PERMISSIONS = tuple(PERMISSIONS)


def ensure_rbac_seed(db: Session) -> AdminRole:
    """Create missing permissions and the Super Admin role.

    Idempotent. Does not commit; the caller owns the transaction.
    """
    existing = {
        permission.code: permission
        for permission in db.scalars(select(AdminPermission)).all()
    }

    for code, description in PERMISSIONS.items():
        permission = existing.get(code)
        if permission is None:
            permission = AdminPermission(code=code, description=description)
            db.add(permission)
            db.flush()
            existing[code] = permission
        elif permission.description != description:
            permission.description = description

    role = db.scalar(
        select(AdminRole).where(AdminRole.name == SUPER_ADMIN_ROLE_NAME)
    )
    if role is None:
        role = AdminRole(
            name=SUPER_ADMIN_ROLE_NAME,
            description="Unrestricted administration of the FarmMate AI portal.",
            is_system=True,
        )
        db.add(role)
        db.flush()

    assigned = {
        row.permission_id
        for row in db.scalars(
            select(AdminRolePermission).where(
                AdminRolePermission.role_id == role.id
            )
        ).all()
    }
    for permission in existing.values():
        if permission.id not in assigned:
            db.add(
                AdminRolePermission(
                    role_id=role.id,
                    permission_id=permission.id,
                )
            )

    db.flush()
    return role


def permissions_for_admin(db: Session, admin_user: AdminUser) -> set[str]:
    """Resolve the effective permission set for an administrator."""
    statement = (
        select(AdminPermission.code)
        .join(
            AdminRolePermission,
            AdminRolePermission.permission_id == AdminPermission.id,
        )
        .join(
            AdminRole,
            AdminRole.id == AdminRolePermission.role_id,
        )
        .join(
            AdminUserRole,
            AdminUserRole.role_id == AdminRole.id,
        )
        .where(AdminUserRole.admin_user_id == admin_user.id)
    )
    return set(db.scalars(statement).all())
