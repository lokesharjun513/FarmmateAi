"""Add password_changed_at to users table

Revision ID: c4d5e6f6a7b8
Revises: b3d4e5f6a7b8
Create Date: 2026-12-09 00:00:00.000000

Adds password_changed_at column to users table for server-side JWT
invalidation after password reset.

When a user's password is changed (via password reset flow),
password_changed_at is set to the current UTC timestamp. Any access
token issued before that timestamp is considered invalid and will be
rejected by get_current_user().

Existing accounts created before this migration have password_changed_at
= NULL, which means all previously issued tokens remain valid (backward
compatible).
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = "c4d5e6f6a7b8"
down_revision: Union[str, Sequence[str], None] = "b3d4e5f6a7b8"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "users",
        sa.Column(
            "password_changed_at",
            sa.DateTime(timezone=True),
            nullable=True,
            comment="UTC timestamp when the password was last changed. "
            "Access tokens issued before this timestamp are invalidated.",
        ),
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("users", "password_changed_at")
