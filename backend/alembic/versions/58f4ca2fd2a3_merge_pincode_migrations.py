"""merge_pincode_migrations

Revision ID: 58f4ca2fd2a3
Revises: 52a1b3c4d6e7, edb03dd6ee2d
Create Date: 2026-12-04 20:09:54.990545

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '58f4ca2fd2a3'
down_revision: Union[str, Sequence[str], None] = ('52a1b3c4d6e7', 'edb03dd6ee2d')
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    pass


def downgrade() -> None:
    """Downgrade schema."""
    pass
