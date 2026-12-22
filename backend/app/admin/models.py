"""Database models for the FarmMate AI administration portal.

Administrator identities are entirely separate from farmer ``User``
accounts: an administrator can never authenticate against the farmer
API and a farmer JWT is never accepted by the admin portal.

Schema overview::

    admin_users ──< admin_user_roles >── admin_roles
                                            │
                                     admin_role_permissions
                                            │
                                    admin_permissions

    admin_users ──< admin_sessions
    admin_users ──< admin_audit_logs      (append-only, no editing UI)
    admin_login_attempts                 (brute-force protection)

All timestamps are stored as UTC.
"""

from __future__ import annotations

import uuid
from datetime import datetime, timezone

from sqlalchemy import (
    BigInteger,
    Boolean,
    DateTime,
    ForeignKey,
    Index,
    JSON,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database.base import Base
from app.shared.mixins import TimestampMixin


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


# ============================================================
# ADMINISTRATOR IDENTITY
# ============================================================


class AdminUser(Base, TimestampMixin):
    """A database-backed administrator account."""

    __tablename__ = "admin_users"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    full_name: Mapped[str] = mapped_column(
        String(100),
        nullable=False,
    )

    # Always stored lowercase; lookups normalize the same way.
    email: Mapped[str] = mapped_column(
        String(255),
        unique=True,
        nullable=False,
        index=True,
    )

    password_hash: Mapped[str] = mapped_column(
        String(255),
        nullable=False,
    )

    is_active: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
        index=True,
    )

    last_login_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # Changing an administrator password revokes every existing
    # admin session created before this timestamp.
    password_changed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # --------------------------------------------------------
    # TOTP multi-factor authentication (opt-in)
    #
    # The secret is AES-GCM encrypted with a key derived from
    # ADMIN_SESSION_SECRET; it is never stored in clear text.
    # totp_last_used_step enforces single use of every code
    # (replay protection). MFA only becomes mandatory for a
    # login once totp_confirmed_at is set.
    # --------------------------------------------------------
    totp_secret_encrypted: Mapped[str | None] = mapped_column(
        Text,
        nullable=True,
    )

    totp_confirmed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    totp_last_used_step: Mapped[int | None] = mapped_column(
        BigInteger,
        nullable=True,
    )

    recovery_codes: Mapped[list["AdminRecoveryCode"]] = relationship(
        back_populates="admin_user",
        cascade="all, delete-orphan",
        passive_deletes=True,
    )

    roles: Mapped[list["AdminRole"]] = relationship(
        secondary="admin_user_roles",
        back_populates="users",
        lazy="selectin",
    )

    sessions: Mapped[list["AdminSession"]] = relationship(
        back_populates="admin_user",
        cascade="all, delete-orphan",
        passive_deletes=True,
    )


class AdminRole(Base, TimestampMixin):
    __tablename__ = "admin_roles"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    name: Mapped[str] = mapped_column(
        String(64),
        unique=True,
        nullable=False,
    )

    description: Mapped[str | None] = mapped_column(
        String(255),
        nullable=True,
    )

    # System roles cannot be renamed/removed through future UIs.
    is_system: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        nullable=False,
    )

    users: Mapped[list[AdminUser]] = relationship(
        secondary="admin_user_roles",
        back_populates="roles",
    )

    permissions: Mapped[list["AdminPermission"]] = relationship(
        secondary="admin_role_permissions",
        lazy="selectin",
    )


class AdminPermission(Base, TimestampMixin):
    __tablename__ = "admin_permissions"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    code: Mapped[str] = mapped_column(
        String(64),
        unique=True,
        nullable=False,
        index=True,
    )

    description: Mapped[str | None] = mapped_column(
        String(255),
        nullable=True,
    )


class AdminUserRole(Base):
    __tablename__ = "admin_user_roles"

    admin_user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("admin_users.id", ondelete="CASCADE"),
        primary_key=True,
    )

    role_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("admin_roles.id", ondelete="CASCADE"),
        primary_key=True,
    )


class AdminRolePermission(Base):
    __tablename__ = "admin_role_permissions"

    role_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("admin_roles.id", ondelete="CASCADE"),
        primary_key=True,
    )

    permission_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("admin_permissions.id", ondelete="CASCADE"),
        primary_key=True,
    )


# ============================================================
# ADMINISTRATOR SESSIONS
# ============================================================


class AdminSession(Base):
    """Database-backed, revocable administrator session.

    Only a keyed hash of the session token is stored. The raw token
    exists exclusively in the HttpOnly cookie.
    """

    __tablename__ = "admin_sessions"

    __table_args__ = (
        Index("ix_admin_sessions_user_revoked", "admin_user_id", "revoked_at"),
        Index("ix_admin_sessions_expires", "expires_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    admin_user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("admin_users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    token_hash: Mapped[str] = mapped_column(
        String(64),
        unique=True,
        nullable=False,
        index=True,
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
    )

    last_seen_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
    )

    expires_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
    )

    revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # Set after a successful password re-entry; gates destructive
    # actions such as permanent account deletion.
    reauthenticated_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # Network metadata is hashed, never stored in clear text.
    ip_hash: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    user_agent: Mapped[str | None] = mapped_column(
        String(255),
        nullable=True,
    )

    admin_user: Mapped[AdminUser] = relationship(
        back_populates="sessions",
    )


# ============================================================
# MFA RECOVERY CODES
# ============================================================


class AdminRecoveryCode(Base):
    """Single-use MFA recovery code.

    Only a keyed HMAC-SHA256 hash of the normalized code is stored.
    ``used_at`` is set atomically when a code is redeemed so a code can
    never be used twice, even under concurrent requests.
    """

    __tablename__ = "admin_recovery_codes"

    __table_args__ = (
        UniqueConstraint(
            "admin_user_id",
            "code_hash",
            name="uq_admin_recovery_codes_admin_hash",
        ),
        Index(
            "ix_admin_recovery_codes_admin_used",
            "admin_user_id",
            "used_at",
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    admin_user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("admin_users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    code_hash: Mapped[str] = mapped_column(
        String(64),
        nullable=False,
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
    )

    used_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    used_ip_hash: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    admin_user: Mapped[AdminUser] = relationship(
        back_populates="recovery_codes",
    )


# ============================================================
# AUDIT LOG (append-only)
# ============================================================


class AdminAuditLog(Base):
    """Append-only record of administrative activity.

    ``target_entity_id`` deliberately has no foreign key: audit history
    must survive deletion of the entity it refers to.
    """

    __tablename__ = "admin_audit_logs"

    __table_args__ = (
        Index("ix_admin_audit_action_created", "action", "created_at"),
        Index("ix_admin_audit_target", "target_entity_type", "target_entity_id"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    # No FK: audit rows survive administrator/user deletion.
    admin_user_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        nullable=True,
    )

    # Snapshot so the record stays readable after the admin is removed.
    admin_email: Mapped[str | None] = mapped_column(
        String(255),
        nullable=True,
    )

    action: Mapped[str] = mapped_column(
        String(64),
        nullable=False,
        index=True,
    )

    target_entity_type: Mapped[str | None] = mapped_column(
        String(32),
        nullable=True,
    )

    target_entity_id: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    # SUCCESS | FAILURE | DENIED
    outcome: Mapped[str] = mapped_column(
        String(16),
        nullable=False,
        default="SUCCESS",
    )

    reason: Mapped[str | None] = mapped_column(
        Text,
        nullable=True,
    )

    request_id: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    # Field *names* and safe flags only - never values, passwords,
    # hashes, OTPs or tokens.
    changed_fields: Mapped[dict | None] = mapped_column(
        JSON,
        nullable=True,
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
        index=True,
    )


# ============================================================
# LOGIN RATE LIMITING
# ============================================================


class AdminLoginAttempt(Base):
    """Failed/successful login attempts used for brute-force limits.

    The email and IP are keyed hashes so a database leak does not
    reveal which administrators were targeted.
    """

    __tablename__ = "admin_login_attempts"

    __table_args__ = (
        Index("ix_admin_login_attempts_email_time", "email_hash", "attempted_at"),
        Index("ix_admin_login_attempts_ip_time", "ip_hash", "attempted_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    email_hash: Mapped[str] = mapped_column(
        String(64),
        nullable=False,
    )

    ip_hash: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    attempted_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=_utcnow,
        nullable=False,
    )

    succeeded: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        nullable=False,
    )


__all__ = (
    "AdminAuditLog",
    "AdminLoginAttempt",
    "AdminPermission",
    "AdminRole",
    "AdminRolePermission",
    "AdminSession",
    "AdminUser",
    "AdminUserRole",
)
