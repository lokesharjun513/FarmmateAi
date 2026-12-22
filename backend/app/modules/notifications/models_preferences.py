"""Farmer notification preferences.

One row per farmer. Missing rows fall back to the defaults in
``app.modules.notifications.reminders`` so existing accounts keep working
without a data migration.
"""

import uuid

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    ForeignKey,
    Integer,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base
from app.shared.mixins import TimestampMixin


class NotificationPreference(Base, TimestampMixin):

    __tablename__ = "notification_preferences"

    __table_args__ = (
        UniqueConstraint(
            "farmer_id",
            name="uq_notification_preference_farmer",
        ),
        CheckConstraint(
            "morning_briefing_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_morning_hour",
        ),
        CheckConstraint(
            "evening_summary_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_evening_hour",
        ),
        CheckConstraint(
            "default_reminder_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_reminder_hour",
        ),
        CheckConstraint(
            "default_reminder_minute BETWEEN 0 AND 59",
            name="ck_notification_pref_reminder_minute",
        ),
        CheckConstraint(
            "advance_reminder_days BETWEEN 0 AND 14",
            name="ck_notification_pref_advance_days",
        ),
        CheckConstraint(
            "quiet_hours_start_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_quiet_start",
        ),
        CheckConstraint(
            "quiet_hours_end_hour BETWEEN 0 AND 23",
            name="ck_notification_pref_quiet_end",
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    farmer_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("farmers.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    # --------------------------------------------------------
    # Daily summaries
    # --------------------------------------------------------

    morning_briefing_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    morning_briefing_hour: Mapped[int] = mapped_column(
        Integer,
        default=6,
        server_default="6",
        nullable=False,
    )

    evening_summary_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        server_default="false",
        nullable=False,
    )

    evening_summary_hour: Mapped[int] = mapped_column(
        Integer,
        default=18,
        server_default="18",
        nullable=False,
    )

    # --------------------------------------------------------
    # Activity reminders
    # --------------------------------------------------------

    activity_reminders_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    advance_reminder_days: Mapped[int] = mapped_column(
        Integer,
        default=1,
        server_default="1",
        nullable=False,
    )

    default_reminder_hour: Mapped[int] = mapped_column(
        Integer,
        default=6,
        server_default="6",
        nullable=False,
    )

    default_reminder_minute: Mapped[int] = mapped_column(
        Integer,
        default=0,
        server_default="0",
        nullable=False,
    )

    # --------------------------------------------------------
    # Agricultural alerts
    # --------------------------------------------------------

    crop_stage_alerts_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    overdue_alerts_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    weather_alerts_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    ai_recommendations_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    harvest_reminders_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    # --------------------------------------------------------
    # Delivery
    # --------------------------------------------------------

    quiet_hours_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    quiet_hours_start_hour: Mapped[int] = mapped_column(
        Integer,
        default=21,
        server_default="21",
        nullable=False,
    )

    quiet_hours_end_hour: Mapped[int] = mapped_column(
        Integer,
        default=5,
        server_default="5",
        nullable=False,
    )

    sound_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )

    vibration_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        server_default="true",
        nullable=False,
    )
