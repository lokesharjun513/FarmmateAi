"""deletion coordination guard

Revision ID: e2b3c4d5f6a7
Revises: d1a2b3c4d5e6
Create Date: 2026-12-19 00:00:00.000000

Adds ``users.deletion_pending_at``. The marker is committed before an
administrative account deletion proceeds; scheduler and notification
outbox claim queries exclude marked accounts, and the deletion takes an
exclusive PostgreSQL advisory lock that coordinates with in-flight claim
transactions. The column disappears with the deleted user row.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = "e2b3c4d5f6a7"
down_revision: Union[str, Sequence[str], None] = "d1a2b3c4d5e6"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column(
            "deletion_pending_at",
            sa.DateTime(timezone=True),
            nullable=True,
            comment="Set while an administrative account deletion is in "
            "progress; background workers exclude the account.",
        ),
    )
    op.create_index(
        "ix_users_deletion_pending_at",
        "users",
        ["deletion_pending_at"],
    )


def downgrade() -> None:
    op.drop_index("ix_users_deletion_pending_at", table_name="users")
    op.drop_column("users", "deletion_pending_at")
