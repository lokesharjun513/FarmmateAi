"""add partial index for active Ask FM session lookups

Revision ID: a1b2c3d4e5f6
Revises: e5f6a7b8c9d0
Create Date: 2026-12-21 00:00:00.000000

The dashboard Ask FM indicator and the chat session bootstrap both run:

    SELECT ... FROM ask_fm_sessions
    WHERE farmer_id = :farmer_id
      AND status = 'ACTIVE'
      AND expires_at > now()
    ORDER BY last_activity_at DESC
    LIMIT 1

Expired sessions remain stored, so a farmer's history can grow while only
one row is ever active. A partial index restricted to ACTIVE sessions
keeps expired rows out of the index and provides the sort order directly.

Additive and reversible; no table or privilege changes.
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "a1b2c3d4e5f6"
down_revision: Union[str, Sequence[str], None] = "e5f6a7b8c9d0"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

INDEX_NAME = "ix_ask_fm_sessions_active_farmer_activity"


def upgrade() -> None:
    op.create_index(
        INDEX_NAME,
        "ask_fm_sessions",
        ["farmer_id", sa.text("last_activity_at DESC")],
        unique=False,
        postgresql_where=sa.text("status = 'ACTIVE'"),
    )


def downgrade() -> None:
    op.drop_index(INDEX_NAME, table_name="ask_fm_sessions")
