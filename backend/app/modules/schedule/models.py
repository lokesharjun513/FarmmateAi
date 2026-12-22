"""Models for cross-entity crop schedule operations.

This module coordinates the existing crop season, crop stage and
activity lifecycles. It does not own a second task system.
"""

import uuid

from sqlalchemy import (
    JSON,
    ForeignKey,
    Index,
    String,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base
from app.shared.mixins import TimestampMixin


class ScheduleOperation(Base, TimestampMixin):
    """
    Idempotency record for an applied schedule mutation.

    The client generates ``idempotency_key`` once per logical operation
    (including offline replays). Replaying the same key by the same
    farmer returns the stored result instead of applying the change
    twice.
    """

    __tablename__ = "schedule_operations"

    __table_args__ = (
        UniqueConstraint(
            "farmer_id",
            "idempotency_key",
            name="uq_schedule_operation_farmer_key",
        ),
        Index(
            "ix_schedule_operation_crop_created",
            "crop_season_id",
            "created_at",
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

    crop_season_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("crop_seasons.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    operation_type: Mapped[str] = mapped_column(
        String(40),
        nullable=False,
    )

    idempotency_key: Mapped[str] = mapped_column(
        String(64),
        nullable=False,
    )

    # SHA-256 of the canonical request payload. A replay with the same
    # key but different content is rejected instead of returning a
    # misleading result.
    request_hash: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    result_summary: Mapped[dict | None] = mapped_column(
        JSON,
        nullable=True,
    )
