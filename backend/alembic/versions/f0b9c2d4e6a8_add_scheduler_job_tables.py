"""add persistent scheduler tables (Phase 05/06)

Revision ID: f0b9c2d4e6a8
Revises: 2caccd8121c9
Create Date: 2026-12-07 09:30:00.000000

Adds the PostgreSQL-backed persistent scheduler store:

- ``scheduled_jobs``: one row per recurring schedule (farm-local daily
  jobs + the global UTC maintenance job).
- ``scheduled_job_executions``: one row per run, with leases, worker
  identity, fencing tokens, bounded retries and idempotency keys.

The farm FK cascades so deleting a farm removes its schedules and
their execution history. ``farm_id`` is nullable for global jobs.
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "f0b9c2d4e6a8"
down_revision: Union[str, Sequence[str], None] = "2caccd8121c9"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "scheduled_jobs",
        sa.Column("id", postgresql.UUID(as_uuid=True), primary_key=True),
        sa.Column(
            "farm_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("farms.id", ondelete="CASCADE"),
            nullable=True,
        ),
        sa.Column("job_type", sa.String(length=40), nullable=False),
        sa.Column(
            "status",
            sa.String(length=20),
            nullable=False,
            server_default="ACTIVE",
        ),
        sa.Column("timezone_id", sa.String(length=64), nullable=True),
        sa.Column("local_hour", sa.Integer(), nullable=False),
        sa.Column("local_minute", sa.Integer(), nullable=False),
        sa.Column(
            "next_run_at",
            sa.DateTime(timezone=True),
            nullable=False,
        ),
        sa.Column(
            "recurrence",
            sa.String(length=20),
            nullable=False,
            server_default="DAILY",
        ),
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
        sa.UniqueConstraint(
            "farm_id",
            "job_type",
            name="uq_scheduled_jobs_farm_type",
        ),
        sa.CheckConstraint(
            "status IN ('ACTIVE', 'PAUSED', 'DISABLED')",
            name="ck_scheduled_jobs_status",
        ),
        sa.CheckConstraint(
            "job_type IN ("
            "'WEATHER_REFRESH', "
            "'CROP_ACTIVITY_EVALUATION', "
            "'DAILY_AI_ADVISORY', "
            "'GLOBAL_EXPIRED_SESSION_CLEANUP')",
            name="ck_scheduled_jobs_type",
        ),
        sa.CheckConstraint(
            "local_hour BETWEEN 0 AND 23 "
            "AND local_minute BETWEEN 0 AND 59",
            name="ck_scheduled_jobs_local_time",
        ),
    )
    op.create_index(
        "ix_scheduled_jobs_next_run",
        "scheduled_jobs",
        ["next_run_at"],
    )
    op.create_index(
        "ix_scheduled_jobs_farm",
        "scheduled_jobs",
        ["farm_id"],
    )

    op.create_table(
        "scheduled_job_executions",
        sa.Column("id", postgresql.UUID(as_uuid=True), primary_key=True),
        sa.Column(
            "job_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("scheduled_jobs.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("job_type", sa.String(length=40), nullable=False),
        sa.Column(
            "farm_id",
            postgresql.UUID(as_uuid=True),
            nullable=True,
        ),
        sa.Column(
            "scheduled_for",
            sa.DateTime(timezone=True),
            nullable=False,
        ),
        sa.Column(
            "idempotency_key",
            sa.String(length=200),
            nullable=False,
            unique=True,
        ),
        sa.Column(
            "status",
            sa.String(length=20),
            nullable=False,
            server_default="PENDING",
        ),
        sa.Column(
            "attempts",
            sa.Integer(),
            nullable=False,
            server_default="0",
        ),
        sa.Column(
            "max_attempts",
            sa.Integer(),
            nullable=False,
            server_default="4",
        ),
        sa.Column("claimed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("lease_expires_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("worker_id", sa.String(length=80), nullable=True),
        sa.Column(
            "claim_token",
            postgresql.UUID(as_uuid=True),
            nullable=True,
        ),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("finished_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("error_message", sa.Text(), nullable=True),
        sa.Column("retry_at", sa.DateTime(timezone=True), nullable=True),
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
            "'PENDING', 'RUNNING', 'SUCCEEDED', 'RETRY_PENDING', "
            "'FAILED', 'SKIPPED', 'CANCELLED')",
            name="ck_scheduled_job_executions_status",
        ),
        sa.CheckConstraint(
            "attempts >= 0",
            name="ck_scheduled_job_executions_attempts",
        ),
    )
    op.create_index(
        "ix_scheduled_job_executions_status_retry",
        "scheduled_job_executions",
        ["status", "retry_at"],
    )
    op.create_index(
        "ix_scheduled_job_executions_job",
        "scheduled_job_executions",
        ["job_id", "scheduled_for"],
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_index(
        "ix_scheduled_job_executions_job",
        table_name="scheduled_job_executions",
    )
    op.drop_index(
        "ix_scheduled_job_executions_status_retry",
        table_name="scheduled_job_executions",
    )
    op.drop_table("scheduled_job_executions")
    op.drop_index("ix_scheduled_jobs_farm", table_name="scheduled_jobs")
    op.drop_index("ix_scheduled_jobs_next_run", table_name="scheduled_jobs")
    op.drop_table("scheduled_jobs")
