"""add farm client request id

Revision ID: b8c9d0e1f2a3
Revises: e2b3c4d5f6a7
Create Date: 2026-12-19 00:00:00.000000

Adds ``farms.client_request_id`` and a per-farmer partial unique index.
The client generates the id once per logical farm-creation submission, so
a retry after a lost response resolves to the already-created farm
instead of inserting a duplicate. Existing farms keep NULL and are
unaffected by the partial index.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

# revision identifiers, used by Alembic.
revision: str = "b8c9d0e1f2a3"
down_revision: Union[str, Sequence[str], None] = "e2b3c4d5f6a7"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


PARTIAL_WHERE = sa.text("client_request_id IS NOT NULL")


def upgrade() -> None:
    op.add_column(
        "farms",
        sa.Column(
            "client_request_id",
            sa.String(length=64),
            nullable=True,
        ),
    )
    op.create_index(
        "uq_farms_farmer_client_request",
        "farms",
        ["farmer_id", "client_request_id"],
        unique=True,
        postgresql_where=PARTIAL_WHERE,
        sqlite_where=PARTIAL_WHERE,
    )


def downgrade() -> None:
    op.drop_index(
        "uq_farms_farmer_client_request",
        table_name="farms",
    )
    op.drop_column("farms", "client_request_id")
