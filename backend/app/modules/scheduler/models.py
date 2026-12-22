"""
Persistent scheduler models (Phase 05/06).

PostgreSQL-backed job store. PostgreSQL is the source of truth for
schedule definitions and execution history; the in-process dispatcher
only polls it. APScheduler is not used for agricultural job state.

Design notes
------------
- ``scheduled_jobs`` holds one row per recurring schedule. Farm jobs
  carry ``farm_id`` (unique per farm + job type); global maintenance
  jobs have ``farm_id`` NULL and run on UTC wall-clock time.
- ``scheduled_job_executions`` records every run. ``job_type`` and
  ``farm_id`` are denormalized onto the execution so the dispatcher can
  dispatch and report without joining back to the schedule.
- ``idempotency_key`` is unique: ``{job_type}:{farm_id}:{local_date}``
  for farm jobs, ``{job_type}:{utc_date}`` for global jobs. It makes
  generation idempotent even when two workers race.
"""

from __future__ import annotations

import uuid
from datetime import datetime
from enum import Enum

from sqlalchemy import (
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.database.base import Base
from app.shared.mixins import TimestampMixin


# ============================================================
# ENUMS (stored as constrained strings, not PG enum types)
# ============================================================


class JobType(str, Enum):
    WEATHER_REFRESH = "WEATHER_REFRESH"
    CROP_ACTIVITY_EVALUATION = "CROP_ACTIVITY_EVALUATION"
    DAILY_AI_ADVISORY = "DAILY_AI_ADVISORY"
    GLOBAL_EXPIRED_SESSION_CLEANUP = "GLOBAL_EXPIRED_SESSION_CLEANUP"


class JobStatus(str, Enum):
    ACTIVE = "ACTIVE"
    PAUSED = "PAUSED"  # e.g. farm timezone unresolved
    DISABLED = "DISABLED"


class ExecutionStatus(str, Enum):
    PENDING = "PENDING"
    RUNNING = "RUNNING"
    SUCCEEDED = "SUCCEEDED"
    RETRY_PENDING = "RETRY_PENDING"
    FAILED = "FAILED"
    SKIPPED = "SKIPPED"
    CANCELLED = "CANCELLED"


# ============================================================
# SCHEDULED JOBS
# ============================================================


class ScheduledJob(Base, TimestampMixin):

    __tablename__ = "scheduled_jobs"

    __table_args__ = (
        UniqueConstraint(
            "farm_id",
            "job_type",
            name="uq_scheduled_jobs_farm_type",
        ),
        CheckConstraint(
            "status IN ('ACTIVE', 'PAUSED', 'DISABLED')",
            name="ck_scheduled_jobs_status",
        ),
        CheckConstraint(
            "job_type IN ("
            "'WEATHER_REFRESH', "
            "'CROP_ACTIVITY_EVALUATION', "
            "'DAILY_AI_ADVISORY', "
            "'GLOBAL_EXPIRED_SESSION_CLEANUP')",
            name="ck_scheduled_jobs_type",
        ),
        CheckConstraint(
            "local_hour BETWEEN 0 AND 23 "
            "AND local_minute BETWEEN 0 AND 59",
            name="ck_scheduled_jobs_local_time",
        ),
        Index(
            "ix_scheduled_jobs_next_run",
            "next_run_at",
        ),
        Index(
            "ix_scheduled_jobs_farm",
            "farm_id",
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    # NULL for global/UTC maintenance jobs; FK cascade removes a
    # farm's schedules when the farm is deleted.
    farm_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("farms.id", ondelete="CASCADE"),
        nullable=True,
    )

    job_type: Mapped[str] = mapped_column(
        String(40),
        nullable=False,
    )

    status: Mapped[str] = mapped_column(
        String(20),
        default=JobStatus.ACTIVE.value,
        server_default=JobStatus.ACTIVE.value,
        nullable=False,
    )

    # IANA identifier; NULL means UTC (global jobs).
    timezone_id: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    local_hour: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
    )

    local_minute: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
    )

    # Next UTC instant this schedule is due (source of truth for
    # dispatch). Always stored as an aware UTC datetime.
    next_run_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
    )

    recurrence: Mapped[str] = mapped_column(
        String(20),
        default="DAILY",
        server_default="DAILY",
        nullable=False,
    )


# ============================================================
# SCHEDULED JOB EXECUTIONS
# ============================================================


class ScheduledJobExecution(Base, TimestampMixin):

    __tablename__ = "scheduled_job_executions"

    __table_args__ = (
        CheckConstraint(
            "status IN ("
            "'PENDING', 'RUNNING', 'SUCCEEDED', 'RETRY_PENDING', "
            "'FAILED', 'SKIPPED', 'CANCELLED')",
            name="ck_scheduled_job_executions_status",
        ),
        CheckConstraint(
            "attempts >= 0",
            name="ck_scheduled_job_executions_attempts",
        ),
        Index(
            "ix_scheduled_job_executions_status_retry",
            "status",
            "retry_at",
        ),
        Index(
            "ix_scheduled_job_executions_job",
            "job_id",
            "scheduled_for",
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )

    job_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("scheduled_jobs.id", ondelete="CASCADE"),
        nullable=False,
    )

    # Denormalized copies for dispatch/metrics (see module docstring).
    job_type: Mapped[str] = mapped_column(
        String(40),
        nullable=False,
    )

    farm_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        nullable=True,
    )

    # UTC instant the run was scheduled for.
    scheduled_for: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
    )

    idempotency_key: Mapped[str] = mapped_column(
        String(200),
        nullable=False,
        unique=True,
    )

    status: Mapped[str] = mapped_column(
        String(20),
        default=ExecutionStatus.PENDING.value,
        server_default=ExecutionStatus.PENDING.value,
        nullable=False,
    )

    attempts: Mapped[int] = mapped_column(
        Integer,
        default=0,
        server_default="0",
        nullable=False,
    )

    max_attempts: Mapped[int] = mapped_column(
        Integer,
        default=4,
        server_default="4",
        nullable=False,
    )

    # ---- lease / fencing --------------------------------------
    claimed_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    lease_expires_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    worker_id: Mapped[str | None] = mapped_column(
        String(80),
        nullable=True,
    )

    # Fencing token: only the worker holding this token may finalize
    # the execution. Stale workers whose lease was reclaimed get a
    # rejected finalize.
    claim_token: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        nullable=True,
    )

    started_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    finished_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    error_message: Mapped[str | None] = mapped_column(
        Text,
        nullable=True,
    )

    # When a retry becomes eligible for claiming.
    retry_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
