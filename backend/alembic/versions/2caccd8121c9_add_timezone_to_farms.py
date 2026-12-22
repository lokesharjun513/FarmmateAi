"""add timezone to farms

Revision ID: 2caccd8121c9
Revises: 3c4d5e6f7g8h
Create Date: 2026-12-07 08:07:01.973581

Adds the farm's IANA timezone identifier.

The column is nullable on purpose:
  - Existing farms keep working unchanged (backward compatible).
  - No global default of UTC or Asia/Kolkata is applied.
  - Existing rows are filled by scripts/backfill_farm_timezones.py,
    which resolves the timezone from each farm's actual coordinates.

Only the farms.timezone column is touched by this revision; unrelated
schema drift detected by autogenerate is intentionally left alone.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = '2caccd8121c9'
down_revision: Union[str, Sequence[str], None] = '3c4d5e6f7g8h'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        'farms',
        sa.Column('timezone', sa.String(length=64), nullable=True),
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column('farms', 'timezone')
