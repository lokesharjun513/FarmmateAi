"""add import lock table for atomic LGD seeding

Revision ID: 2b3e6e9199f2
Revises: d852620295ec
Create Date: 2026-12-05 00:00:00.000000

Adds a lightweight advisory-lock table used by the staging-table import
mechanism in seed_lgd_pincodes.py.  One row with id=1 acts as a
file-based mutex: INSERT ... ON CONFLICT DO UPDATE checks pid to detect
a stale lock held by a crashed process.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "2b3e6e9199f2"
down_revision: Union[str, Sequence[str], None] = "d852620295ec"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "lgd_import_lock",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("pid", sa.Integer(), nullable=False),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("hostname", sa.String(255), nullable=False),
        sa.PrimaryKeyConstraint("id", name="pk_lgd_import_lock"),
    )


def downgrade() -> None:
    op.drop_table("lgd_import_lock")
