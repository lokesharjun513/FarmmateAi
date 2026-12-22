"""add crop season client request id

Revision ID: d0e1f2a3b4c5
Revises: b8c9d0e1f2a3
Create Date: 2026-12-19 00:00:00.000000

Adds ``crop_seasons.client_request_id`` and a per-farm partial unique
index. The client generates the id once per logical crop-creation
submission, so a retry after a lost response resolves to the already
created crop season instead of a duplicate. Existing rows keep NULL and
are unaffected by the partial index.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = "d0e1f2a3b4c5"
down_revision: Union[str, Sequence[str], None] = "b8c9d0e1f2a3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


PARTIAL_WHERE = sa.text("client_request_id IS NOT NULL")


def upgrade() -> None:
    op.add_column(
        "crop_seasons",
        sa.Column(
            "client_request_id",
            sa.String(length=64),
            nullable=True,
        ),
    )
    op.create_index(
        "uq_crop_seasons_farm_client_request",
        "crop_seasons",
        ["farm_id", "client_request_id"],
        unique=True,
        postgresql_where=PARTIAL_WHERE,
        sqlite_where=PARTIAL_WHERE,
    )


def downgrade() -> None:
    op.drop_index(
        "uq_crop_seasons_farm_client_request",
        table_name="crop_seasons",
    )
    op.drop_column("crop_seasons", "client_request_id")
