"""notification preferences and activity reminder linkage

Revision ID: f4a8b2c6d9e1
Revises: e7a1c9d2b4f6
Create Date: 2026-12-20 00:00:00.000000

P4.8 notifications:

- notification_preferences (one row per farmer, safe defaults)
- notifications.activity_id (actionable notifications, SET NULL)
- notification_outbox.source_activity_id / source_activity_date
  (reminder reconciliation + delivery-time validation)

Additive only. Existing notifications and outbox rows keep NULL links and
are unaffected.
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision: str = "f4a8b2c6d9e1"
down_revision: Union[str, Sequence[str], None] = "e7a1c9d2b4f6"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # --------------------------------------------------------
    # PREFERENCES
    # --------------------------------------------------------
    op.create_table(
        "notification_preferences",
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
            "morning_briefing_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "morning_briefing_hour",
            sa.Integer(),
            nullable=False,
            server_default="6",
        ),
        sa.Column(
            "evening_summary_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("false"),
        ),
        sa.Column(
            "evening_summary_hour",
            sa.Integer(),
            nullable=False,
            server_default="18",
        ),
        sa.Column(
            "activity_reminders_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "advance_reminder_days",
            sa.Integer(),
            nullable=False,
            server_default="1",
        ),
        sa.Column(
            "default_reminder_hour",
            sa.Integer(),
            nullable=False,
            server_default="6",
        ),
        sa.Column(
            "default_reminder_minute",
            sa.Integer(),
            nullable=False,
            server_default="0",
        ),
        sa.Column(
            "crop_stage_alerts_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "overdue_alerts_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "weather_alerts_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "ai_recommendations_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "harvest_reminders_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "quiet_hours_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "quiet_hours_start_hour",
            sa.Integer(),
            nullable=False,
            server_default="21",
        ),
        sa.Column(
            "quiet_hours_end_hour",
            sa.Integer(),
            nullable=False,
            server_default="5",
        ),
        sa.Column(
            "sound_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "vibration_enabled",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("true"),
        ),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.Column(
            "updated_at", sa.DateTime(timezone=True), nullable=True
        ),
        sa.UniqueConstraint(
            "farmer_id", name="uq_notification_preference_farmer"
        ),
        sa.CheckConstraint(
            "morning_briefing_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_morning_hour",
        ),
        sa.CheckConstraint(
            "evening_summary_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_evening_hour",
        ),
        sa.CheckConstraint(
            "default_reminder_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_reminder_hour",
        ),
        sa.CheckConstraint(
            "default_reminder_minute BETWEEN 0 AND 59",
            name="ck_notification_pref_reminder_minute",
        ),
        sa.CheckConstraint(
            "advance_reminder_days BETWEEN 0 AND 14",
            name="ck_notification_pref_advance_days",
        ),
        sa.CheckConstraint(
            "quiet_hours_start_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_quiet_start",
        ),
        sa.CheckConstraint(
            "quiet_hours_end_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_quiet_end",
        ),
    )
    op.create_index(
        "ix_notification_preferences_farmer_id",
        "notification_preferences",
        ["farmer_id"],
        unique=False,
    )

    # --------------------------------------------------------
    # NOTIFICATION -> ACTIVITY
    # --------------------------------------------------------
    op.add_column(
        "notifications",
        sa.Column(
            "activity_id",
            postgresql.UUID(as_uuid=True),
            nullable=True,
        ),
    )
    op.create_foreign_key(
        "fk_notification_activity",
        "notifications",
        "activities",
        ["activity_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_index(
        "ix_notifications_activity_id",
        "notifications",
        ["activity_id"],
        unique=False,
    )

    # --------------------------------------------------------
    # OUTBOX -> ACTIVITY
    # --------------------------------------------------------
    op.add_column(
        "notification_outbox",
        sa.Column(
            "source_activity_id",
            postgresql.UUID(as_uuid=True),
            nullable=True,
        ),
    )
    op.add_column(
        "notification_outbox",
        sa.Column("source_activity_date", sa.Date(), nullable=True),
    )
    op.create_foreign_key(
        "fk_outbox_source_activity",
        "notification_outbox",
        "activities",
        ["source_activity_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_index(
        "ix_notification_outbox_source_activity_id",
        "notification_outbox",
        ["source_activity_id"],
        unique=False,
    )

    # --------------------------------------------------------
    # ACTIVITY REMINDER TIME OVERRIDE
    # --------------------------------------------------------
    op.add_column(
        "activities",
        sa.Column("reminder_hour", sa.Integer(), nullable=True),
    )
    op.add_column(
        "activities",
        sa.Column("reminder_minute", sa.Integer(), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("activities", "reminder_minute")
    op.drop_column("activities", "reminder_hour")

    op.drop_index(
        "ix_notification_outbox_source_activity_id",
        table_name="notification_outbox",
    )
    op.drop_constraint(
        "fk_outbox_source_activity",
        "notification_outbox",
        type_="foreignkey",
    )
    op.drop_column("notification_outbox", "source_activity_date")
    op.drop_column("notification_outbox", "source_activity_id")

    op.drop_index(
        "ix_notifications_activity_id",
        table_name="notifications",
    )
    op.drop_constraint(
        "fk_notification_activity",
        "notifications",
        type_="foreignkey",
    )
    op.drop_column("notifications", "activity_id")

    op.drop_index(
        "ix_notification_preferences_farmer_id",
        table_name="notification_preferences",
    )
    op.drop_table("notification_preferences")
