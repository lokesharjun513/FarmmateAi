"""add pincode_locations table

Revision ID: 52a1b3c4d6e7
Revises: 16ae5843f3ad
Create Date: 2026-12-03 12:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '52a1b3c4d6e7'
down_revision: Union[str, Sequence[str], None] = '16ae5843f3ad'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        'pincode_locations',
        sa.Column('id', sa.UUID(), nullable=False),
        sa.Column('pin_code', sa.String(length=6), nullable=False),
        sa.Column('state', sa.String(length=100), nullable=False),
        sa.Column('district', sa.String(length=100), nullable=False),
        sa.Column('mandal', sa.String(length=100), nullable=False),
        sa.Column('village', sa.String(length=200), nullable=False),
        sa.Column('state_code', sa.Integer(), nullable=False),
        sa.Column('district_code', sa.Integer(), nullable=False),
        sa.Column('subdistrict_code', sa.Integer(), nullable=False),
        sa.Column('village_code', sa.Integer(), nullable=False),
        sa.Column('source', sa.String(length=20), nullable=False),
        sa.Column('imported_at', sa.DateTime(), nullable=False),
        sa.PrimaryKeyConstraint('id'),
        sa.UniqueConstraint(
            'state_code', 'district_code', 'subdistrict_code', 'village_code',
            name='uq_pincode_location_lgd_keys'
        )
    )
    op.create_index('ix_pincode_locations_pin_code', 'pincode_locations', ['pin_code'])
    op.create_index('ix_pincode_locations_state', 'pincode_locations', ['state'])
    op.create_index('ix_pincode_locations_district', 'pincode_locations', ['district'])
    op.create_index('ix_pincode_locations_village', 'pincode_locations', ['village'])
    op.create_check_constraint(
        'ck_pincode_location_pin_code_valid',
        'pincode_locations',
        "length(pin_code) = 6 AND pin_code NOT LIKE '0%'"
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_table('pincode_locations')
