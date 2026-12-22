"""dynamic crop schedule and activity lifecycle

Revision ID: e7a1c9d2b4f6
Revises: d0e1f2a3b4c5
Create Date: 2026-12-19 00:00:00.000000

P3.17/P3.18 additive schema:

- crop_seasons.schedule_revision for optimistic schedule concurrency
- crop_stages.planned_start_date / planned_end_date overrides
- activities.actual_start_date, skip_reason, skip_reason_note
- activity_events append-only audit history
- schedule_operations idempotent mutation replay

All new columns are nullable or have a safe server default, so existing
rows are preserved. No data is rewritten or deleted.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision: str = "e7a1c9d2b4f6"
down_revision: Union[str, Sequence[str], None] = "d0e1f2a3b4c5"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


SKIP_REASON_VALUES = (
    "RAIN_OR_WEATHER",
    "NOT_REQUIRED",
    "RESOURCES_UNAVAILABLE",
    "LABOUR_UNAVAILABLE",
    "MISSED_WINDOW",
    "OTHER",
)

EVENT_TYPE_VALUES = (
    "CREATED",
    "RESCHEDULED",
    "STARTED",
    "COMPLETED",
    "SKIPPED",
    "RESTORED",
    "REOPENED",
    "CORRECTED",
)

CHANGE_METHOD_VALUES = ("MANUAL", "AI", "SYSTEM")


def _enum_postgres(name: str, values: tuple[str, ...]) -> postgresql.ENUM:
    return postgresql.ENUM(*values, name=name, create_type=False)


def upgrade() -> None:
    bind = op.get_bind()
    is_postgres = bind.dialect.name == "postgresql"

    skip_reason = _enum_postgres("activity_skip_reason", SKIP_REASON_VALUES)
    event_type = _enum_postgres("activity_event_type", EVENT_TYPE_VALUES)
    change_method = _enum_postgres(
        "activity_change_method", CHANGE_METHOD_VALUES
    )

    if is_postgres:
        skip_reason.create(bind, checkfirst=True)
        event_type.create(bind, checkfirst=True)
        change_method.create(bind, checkfirst=True)

    # --------------------------------------------------------
    # CROP SEASON REVISION
    # --------------------------------------------------------
    op.add_column(
        "crop_seasons",
        sa.Column(
            "schedule_revision",
            sa.Integer(),
            nullable=False,
            server_default="0",
        ),
    )

    # --------------------------------------------------------
    # CROP STAGE PLANNED DATE OVERRIDES
    # --------------------------------------------------------
    op.add_column(
        "crop_stages",
        sa.Column("planned_start_date", sa.Date(), nullable=True),
    )
    op.add_column(
        "crop_stages",
        sa.Column("planned_end_date", sa.Date(), nullable=True),
    )

    # --------------------------------------------------------
    # ACTIVITY LIFECYCLE FIELDS
    # --------------------------------------------------------
    op.add_column(
        "activities",
        sa.Column("actual_start_date", sa.Date(), nullable=True),
    )
    op.add_column(
        "activities",
        sa.Column("skip_reason", skip_reason, nullable=True),
    )
    op.add_column(
        "activities",
        sa.Column("skip_reason_note", sa.Text(), nullable=True),
    )

    op.create_index(
        "ix_activity_crop_status_scheduled",
        "activities",
        ["crop_season_id", "status", "scheduled_date"],
        unique=False,
    )

    # --------------------------------------------------------
    # ACTIVITY EVENTS (append-only audit trail)
    # --------------------------------------------------------
    op.create_table(
        "activity_events",
        sa.Column(
            "id", postgresql.UUID(as_uuid=True), primary_key=True
        ),
        sa.Column(
            "activity_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("activities.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "crop_season_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("crop_seasons.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "actor_farmer_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("farmers.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column("event_type", event_type, nullable=False),
        sa.Column(
            "change_method",
            change_method,
            nullable=False,
        ),
        sa.Column("previous_status", sa.String(length=20), nullable=True),
        sa.Column("new_status", sa.String(length=20), nullable=True),
        sa.Column("previous_scheduled_date", sa.Date(), nullable=True),
        sa.Column("new_scheduled_date", sa.Date(), nullable=True),
        sa.Column("previous_completed_date", sa.Date(), nullable=True),
        sa.Column("new_completed_date", sa.Date(), nullable=True),
        sa.Column("skip_reason", sa.String(length=30), nullable=True),
        sa.Column("schedule_revision", sa.Integer(), nullable=True),
        sa.Column("note", sa.Text(), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=True
        ),
    )
    op.create_index(
        "ix_activity_event_activity_created",
        "activity_events",
        ["activity_id", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_activity_event_crop_created",
        "activity_events",
        ["crop_season_id", "created_at"],
        unique=False,
    )
    op.create_index(
        "ix_activity_events_activity_id",
        "activity_events",
        ["activity_id"],
        unique=False,
    )
    op.create_index(
        "ix_activity_events_crop_season_id",
        "activity_events",
        ["crop_season_id"],
        unique=False,
    )

    # --------------------------------------------------------
    # SCHEDULE OPERATIONS (idempotent mutation replay)
    # --------------------------------------------------------
    op.create_table(
        "schedule_operations",
        sa.Column(
            "id", postgresql.UUID(as_uuid=True), primary_key=True
        ),
        sa.Column(
            "farmer_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("farmers.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "crop_season_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("crop_seasons.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "operation_type", sa.String(length=40), nullable=False
        ),
        sa.Column(
            "idempotency_key", sa.String(length=64), nullable=False
        ),
        sa.Column("request_hash", sa.String(length=64), nullable=True),
        sa.Column("result_summary", sa.JSON(), nullable=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.UniqueConstraint(
            "farmer_id",
            "idempotency_key",
            name="uq_schedule_operation_farmer_key",
        ),
    )
    op.create_index(
        "ix_schedule_operations_farmer_id",
        "schedule_operations",
        ["farmer_id"],
        unique=False,
    )
    op.create_index(
        "ix_schedule_operations_crop_season_id",
        "schedule_operations",
        ["crop_season_id"],
        unique=False,
    )
    op.create_index(
        "ix_schedule_operation_crop_created",
        "schedule_operations",
        ["crop_season_id", "created_at"],
        unique=False,
    )


def downgrade() -> None:
    bind = op.get_bind()
    is_postgres = bind.dialect.name == "postgresql"

    op.drop_index(
        "ix_schedule_operation_crop_created",
        table_name="schedule_operations",
    )
    op.drop_index(
        "ix_schedule_operations_crop_season_id",
        table_name="schedule_operations",
    )
    op.drop_index(
        "ix_schedule_operations_farmer_id",
        table_name="schedule_operations",
    )
    op.drop_table("schedule_operations")

    op.drop_index(
        "ix_activity_events_crop_season_id",
        table_name="activity_events",
    )
    op.drop_index(
        "ix_activity_events_activity_id",
        table_name="activity_events",
    )
    op.drop_index(
        "ix_activity_event_crop_created",
        table_name="activity_events",
    )
    op.drop_index(
        "ix_activity_event_activity_created",
        table_name="activity_events",
    )
    op.drop_table("activity_events")

    op.drop_index(
        "ix_activity_crop_status_scheduled",
        table_name="activities",
    )
    op.drop_column("activities", "skip_reason_note")
    op.drop_column("activities", "skip_reason")
    op.drop_column("activities", "actual_start_date")

    op.drop_column("crop_stages", "planned_end_date")
    op.drop_column("crop_stages", "planned_start_date")

    op.drop_column("crop_seasons", "schedule_revision")

    if is_postgres:
        op.execute("DROP TYPE IF EXISTS activity_change_method")
        op.execute("DROP TYPE IF EXISTS activity_event_type")
        op.execute("DROP TYPE IF EXISTS activity_skip_reason")
