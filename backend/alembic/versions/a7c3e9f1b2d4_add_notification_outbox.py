"""add notification outbox table (Phase 07)

Revision ID: a7c3e9f1b2d4
Revises: f0b9c2d4e6a8
Create Date: 2026-12-07

Adds the PostgreSQL-backed transactional notification outbox:

- ``notification_outbox``: one row per durable push-delivery record.
  The business notification and the outbox row are written in the same
  transaction; FCM delivery happens afterwards, never inside a DB
  transaction. Claims are atomic (``FOR UPDATE SKIP LOCKED``), fenced
  by claim tokens, with bounded retries and unique idempotency keys so
  scheduler retries never send the same logical notification twice.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "a7c3e9f1b2d4"
down_revision: Union[str, Sequence[str], None] = "f0b9c2d4e6a8"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "notification_outbox",
        sa.Column("id", postgresql.UUID(as_uuid=True), primary_key=True),
        sa.Column(
            "notification_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("notifications.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "farmer_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("farmers.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "farm_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("farms.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "crop_season_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("crop_seasons.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column("notification_type", sa.String(length=50), nullable=False),
        sa.Column(
            "idempotency_key",
            sa.String(length=255),
            nullable=False,
            unique=True,
        ),
        sa.Column(
            "accepted_fids",
            sa.JSON(),
            nullable=True,
        ),
        sa.Column(
            "scheduled_delivery_at",
            sa.DateTime(timezone=True),
            nullable=False,
        ),
        sa.Column(
            "farm_local_scheduled_date",
            sa.Date(),
            nullable=False,
        ),
        sa.Column("farm_timezone", sa.String(length=100), nullable=False),
        sa.Column(
            "status",
            sa.String(length=20),
            nullable=False,
            server_default="PENDING",
        ),
        sa.Column(
            "attempt_count",
            sa.Integer(),
            nullable=False,
            server_default="0",
        ),
        sa.Column("next_retry_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("claimed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("lease_expires_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("claim_token", postgresql.UUID(as_uuid=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("failure_info", sa.Text(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.CheckConstraint(
            "status IN ("
            "'PENDING', 'PROCESSING', 'ACCEPTED', 'RETRY_PENDING', "
            "'FAILED', 'CANCELLED')",
            name="ck_notification_outbox_status",
        ),
        sa.CheckConstraint(
            "attempt_count >= 0",
            name="ck_notification_outbox_attempts",
        ),
    )
    op.create_index(
        "ix_notification_outbox_status_retry",
        "notification_outbox",
        ["status", "next_retry_at"],
    )
    op.create_index(
        "ix_notification_outbox_scheduled",
        "notification_outbox",
        ["scheduled_delivery_at"],
    )
    op.create_index(
        "ix_notification_outbox_farm",
        "notification_outbox",
        ["farm_id"],
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index(
        "ix_notification_outbox_farm",
        table_name="notification_outbox",
    )
    op.drop_index(
        "ix_notification_outbox_scheduled",
        table_name="notification_outbox",
    )
    op.drop_index(
        "ix_notification_outbox_status_retry",
        table_name="notification_outbox",
    )
    op.drop_table("notification_outbox")
