import uuid
from datetime import datetime
from typing import TYPE_CHECKING

from sqlalchemy import (
    Boolean,
    DateTime,
    String,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import (
    Mapped,
    mapped_column,
    relationship,
)

from app.database.base import Base
from app.shared.mixins import TimestampMixin


if TYPE_CHECKING:

    from app.modules.farmer.models import Farmer


# ============================================================
# USER
#
# Represents the authentication identity of a user.
#
# User
#   ↓
# Farmer Profile
#
# One user can have at most one farmer profile.
#
# Authentication-related information belongs here:
#
# - Name
# - Mobile
# - Email
# - Password hash
# - Account status
#
# Farming-specific information belongs to Farmer.
# ============================================================


class User(Base, TimestampMixin):

    __tablename__ = "users"

    # ========================================================
    # PRIMARY KEY
    # ========================================================

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    # ========================================================
    # BASIC INFORMATION
    # ========================================================

    full_name: Mapped[str] = mapped_column(
        String(100),
        nullable=False,
    )

    # ========================================================
    # MOBILE
    #
    # Used as a unique identity/contact field.
    #
    # The unique constraint ensures that two users cannot
    # register using the same mobile number.
    # ========================================================

    mobile: Mapped[str] = mapped_column(
        String(20),
        unique=True,
        nullable=False,
    )

    # ========================================================
    # EMAIL
    #
    # Email is unique so two users cannot register using
    # the same email address.
    # ========================================================

    email: Mapped[str] = mapped_column(
        String(255),
        unique=True,
        nullable=False,
    )

    # ========================================================
    # PASSWORD
    #
    # IMPORTANT:
    #
    # Never store the plain-text password.
    #
    # This column stores only the password hash.
    # ========================================================

    password_hash: Mapped[str] = mapped_column(
        String(255),
        nullable=False,
    )

    # ========================================================
    # ACCOUNT STATUS
    #
    # True:
    #     User can authenticate.
    #
    # False:
    #     User account is disabled.
    #
    # This is also checked by get_current_user().
    # ========================================================

    is_active: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
        index=True,
    )

    # ========================================================
    # EMAIL VERIFICATION
    #
    # False:
    #     Account created but email not yet verified.
    #     User cannot authenticate or access protected APIs.
    #
    # True:
    #     Email ownership verified via OTP. Account is active.
    #
    # Existing accounts created before mandatory verification
    # have is_email_verified = NULL (unknown status) and can
    # still log in during the transition period.
    # ========================================================

    is_email_verified: Mapped[bool | None] = mapped_column(
        Boolean,
        nullable=True,
        index=True,
    )

    email_verified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # ========================================================
    # PASSWORD CHANGE TRACKING
    # ========================================================
    # password_changed_at is used for JWT invalidation after password
    # reset. When a user's password is changed, this timestamp is
    # updated. Any JWT issued before this timestamp is considered
    # invalid and will be rejected by get_current_user().
    #
    # Existing accounts created before this feature have
    # password_changed_at = NULL, which means all previously issued
    # tokens remain valid (backward compatible).
    # ========================================================

    password_changed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # ========================================================
    # ADMINISTRATIVE SUSPENSION
    #
    # is_active is the account-lifecycle flag (unverified accounts
    # are created inactive by design). An administrative
    # suspension is tracked separately so unverified accounts are
    # never misclassified as administratively disabled.
    #
    # Suspended accounts cannot log in, cannot use existing
    # JWTs, and cannot re-activate themselves through email
    # verification or password recovery.
    # ========================================================

    is_suspended: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        server_default="false",
        nullable=False,
        index=True,
    )

    suspended_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    suspension_reason: Mapped[str | None] = mapped_column(
        String(255),
        nullable=True,
    )

    # Set when an administrator revokes all authentication
    # material. Access tokens issued before this instant are
    # rejected independently of password_changed_at.
    auth_revoked_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    # Set at the beginning of a permanent account deletion. Background
    # workers exclude deletion-pending accounts from claiming or
    # generating new work; the row disappears with the account.
    deletion_pending_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
        index=True,
    )

    # ========================================================
    # FARMER PROFILE
    #
    # One User
    #     ↓
    # Zero or One Farmer
    #
    # Farmer contains farming-specific information.
    #
    # User
    #   ├── full_name
    #   ├── mobile
    #   ├── email
    #   └── password_hash
    #
    # Farmer
    #   ├── preferred_language
    #   ├── experience_years
    #   ├── profile_completion
    #   └── onboarding information
    #
    # ========================================================

    farmer: Mapped["Farmer | None"] = relationship(
        "Farmer",
        back_populates="user",
        uselist=False,
        cascade="all, delete-orphan",
        single_parent=True,
    )