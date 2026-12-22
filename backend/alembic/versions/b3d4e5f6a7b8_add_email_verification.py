"""Add email verification fields and challenges table

Revision ID: b3d4e5f6a7b8
Revises: a7c3e9f1b2d4
Create Date: 2026-12-09 00:00:00.000000

Adds email verification support:

- ``users.is_email_verified``: whether the user's email has been verified
  via OTP. NULL for legacy accounts created before mandatory verification.
- ``users.email_verified_at``: timestamp when email was verified.
- ``email_verification_challenges``: OTP challenges for email verification
  during registration. Keyed by user_id (user is created inactive before
  verification). Single-use, time-bound, with attempt limits and resend
  cooldown — same security model as password_reset_challenges.

Existing accounts are NOT marked as verified. They retain the ability to
log in during the transition period (is_email_verified = NULL).
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = "b3d4e5f6a7b8"
down_revision: Union[str, Sequence[str], None] = "a7c3e9f1b2d4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    # --- Add email verification columns to users table ---
    op.add_column(
        "users",
        sa.Column(
            "is_email_verified",
            sa.Boolean(),
            nullable=True,
            index=True,
        ),
    )
    op.add_column(
        "users",
        sa.Column(
            "email_verified_at",
            sa.DateTime(timezone=True),
            nullable=True,
        ),
    )

    # --- Create email_verification_challenges table ---
    op.create_table(
        "email_verification_challenges",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("otp_hash", sa.String(length=64), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column(
            "verification_attempts",
            sa.Integer(),
            nullable=False,
            server_default=sa.text("0"),
        ),
        sa.Column(
            "max_attempts",
            sa.Integer(),
            nullable=False,
            server_default=sa.text("5"),
        ),
        sa.Column("resend_cooldown_until", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "is_consumed",
            sa.Integer(),
            nullable=False,
            server_default=sa.text("0"),
        ),
        sa.Column(
            "is_revoked",
            sa.Integer(),
            nullable=False,
            server_default=sa.text("0"),
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "user_id", name="uq_email_verification_challenges_user_id"
        ),
    )
    op.create_index(
        op.f("ix_email_verification_challenges_user_id"),
        "email_verification_challenges",
        ["user_id"],
        unique=False,
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index(
        op.f("ix_email_verification_challenges_user_id"),
        table_name="email_verification_challenges",
    )
    op.drop_table("email_verification_challenges")
    op.drop_column("users", "email_verified_at")
    op.drop_column("users", "is_email_verified")
