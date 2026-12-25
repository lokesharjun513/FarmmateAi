"""universal AI gateway persistence

Revision ID: e9f0a1b2c3d4
Revises: b3c4d5e6f7a8
Create Date: 2026-12-24 00:00:00.000000

Additive gateway registry, benchmark, metrics and combo tables. No API
keys, prompts, responses or authorization headers are stored. PostgreSQL
tables are protected from Supabase API roles with RLS deny policies.
"""

from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "e9f0a1b2c3d4"
down_revision: Union[str, Sequence[str], None] = "b3c4d5e6f7a8"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

_UUID = postgresql.UUID(as_uuid=True)
_TABLES = [
    "ai_providers",
    "ai_models",
    "ai_combos",
    "ai_combo_models",
    "ai_model_metrics",
    "ai_model_benchmarks",
]


def _harden() -> None:
    if op.get_bind().dialect.name != "postgresql":
        return
    for table in _TABLES:
        op.execute(f"REVOKE ALL ON TABLE {table} FROM PUBLIC;")
        op.execute(
            f"""
            DO $$
            BEGIN
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    REVOKE ALL ON TABLE {table} FROM anon;
                    ALTER TABLE {table} ENABLE ROW LEVEL SECURITY;
                    DROP POLICY IF EXISTS deny_all_anon_{table} ON {table};
                    CREATE POLICY deny_all_anon_{table} ON {table}
                        FOR ALL TO anon USING (false) WITH CHECK (false);
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    REVOKE ALL ON TABLE {table} FROM authenticated;
                    ALTER TABLE {table} ENABLE ROW LEVEL SECURITY;
                    DROP POLICY IF EXISTS deny_all_authenticated_{table} ON {table};
                    CREATE POLICY deny_all_authenticated_{table} ON {table}
                        FOR ALL TO authenticated USING (false) WITH CHECK (false);
                END IF;
                IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
                    REVOKE ALL ON TABLE {table} FROM service_role;
                END IF;
            END $$;
            """
        )


def upgrade() -> None:
    op.create_table(
        "ai_providers",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("provider_number", sa.Integer(), nullable=False),
        sa.Column("name", sa.String(length=48), nullable=False),
        sa.Column("api_url", sa.String(length=2048), nullable=False),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("approved", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column(
            "free_tier_verified",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
        sa.Column(
            "discovery_status",
            sa.String(length=20),
            nullable=False,
            server_default="PENDING",
        ),
        sa.Column(
            "health_status",
            sa.String(length=20),
            nullable=False,
            server_default="UNKNOWN",
        ),
        sa.Column("last_error_code", sa.String(length=80), nullable=True),
        sa.Column("last_discovery_attempt_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_discovery_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("next_refresh_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("provider_metadata", sa.JSON(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.UniqueConstraint("name", name="uq_ai_providers_name"),
        sa.UniqueConstraint("provider_number", name="uq_ai_providers_number"),
        sa.CheckConstraint(
            "discovery_status IN ('PENDING', 'RUNNING', 'SUCCEEDED', 'FAILED')",
            name="ck_ai_providers_discovery_status",
        ),
        sa.CheckConstraint(
            "health_status IN ('UNKNOWN', 'HEALTHY', 'DEGRADED', 'OPEN')",
            name="ck_ai_providers_health_status",
        ),
    )
    op.create_index("ix_ai_providers_enabled", "ai_providers", ["enabled"])
    op.create_index("ix_ai_providers_next_refresh", "ai_providers", ["next_refresh_at"])

    op.create_table(
        "ai_models",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "provider_id",
            _UUID,
            sa.ForeignKey("ai_providers.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("upstream_model_id", sa.String(length=255), nullable=False),
        sa.Column("qualified_id", sa.String(length=320), nullable=False),
        sa.Column("display_name", sa.String(length=255), nullable=True),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("active", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column(
            "is_text_generation",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
        sa.Column(
            "free_tier_verified",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
        sa.Column(
            "paid_or_unknown_cost",
            sa.Boolean(),
            nullable=False,
            server_default=sa.true(),
        ),
        sa.Column("context_length", sa.Integer(), nullable=True),
        sa.Column("max_output_tokens", sa.Integer(), nullable=True),
        sa.Column("capabilities", sa.JSON(), nullable=True),
        sa.Column("model_metadata", sa.JSON(), nullable=True),
        sa.Column("last_seen_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("first_seen_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_verified_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.UniqueConstraint(
            "provider_id", "upstream_model_id", name="uq_ai_models_provider_upstream"
        ),
        sa.UniqueConstraint("qualified_id", name="uq_ai_models_qualified_id"),
    )
    op.create_index(
        "ix_ai_models_provider_active", "ai_models", ["provider_id", "active"]
    )
    op.create_index(
        "ix_ai_models_provider_enabled", "ai_models", ["provider_id", "enabled"]
    )

    op.create_table(
        "ai_combos",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column("name", sa.String(length=80), nullable=False),
        sa.Column("description", sa.Text(), nullable=True),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("is_virtual", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.UniqueConstraint("name", name="uq_ai_combos_name"),
    )

    op.create_table(
        "ai_combo_models",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "combo_id",
            _UUID,
            sa.ForeignKey("ai_combos.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "model_id",
            _UUID,
            sa.ForeignKey("ai_models.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("enabled", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("weight", sa.Float(), nullable=False, server_default="1.0"),
        sa.Column("languages", sa.JSON(), nullable=True),
        sa.Column("last_selected_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("metadata_json", sa.JSON(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.UniqueConstraint(
            "combo_id", "model_id", name="uq_ai_combo_models_combo_model"
        ),
    )
    op.create_index(
        "ix_ai_combo_models_combo_enabled", "ai_combo_models", ["combo_id", "enabled"]
    )

    op.create_table(
        "ai_model_metrics",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "model_id",
            _UUID,
            sa.ForeignKey("ai_models.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "provider_id",
            _UUID,
            sa.ForeignKey("ai_providers.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("recorded_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("language", sa.String(length=8), nullable=False, server_default="en"),
        sa.Column("success", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("latency_ms", sa.Float(), nullable=True),
        sa.Column("error_category", sa.String(length=40), nullable=True),
        sa.Column(
            "source", sa.String(length=24), nullable=False, server_default="runtime"
        ),
    )
    op.create_index(
        "ix_ai_model_metrics_model_recorded",
        "ai_model_metrics",
        ["model_id", "recorded_at"],
    )
    op.create_index("ix_ai_model_metrics_recorded", "ai_model_metrics", ["recorded_at"])

    op.create_table(
        "ai_model_benchmarks",
        sa.Column("id", _UUID, primary_key=True, nullable=False),
        sa.Column(
            "model_id",
            _UUID,
            sa.ForeignKey("ai_models.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("language", sa.String(length=8), nullable=False),
        sa.Column("success", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column(
            "output_non_empty",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
        sa.Column("refusal", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("latency_ms", sa.Float(), nullable=True),
        sa.Column(
            "protocol_compatible",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
        sa.Column("ran_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("error_category", sa.String(length=40), nullable=True),
        sa.Column("evidence", sa.JSON(), nullable=True),
    )
    op.create_index(
        "ix_ai_model_benchmarks_model_lang",
        "ai_model_benchmarks",
        ["model_id", "language"],
    )
    op.create_index(
        "ix_ai_model_benchmarks_expires", "ai_model_benchmarks", ["expires_at"]
    )

    _harden()


def downgrade() -> None:
    op.drop_index("ix_ai_model_benchmarks_expires", table_name="ai_model_benchmarks")
    op.drop_index("ix_ai_model_benchmarks_model_lang", table_name="ai_model_benchmarks")
    op.drop_table("ai_model_benchmarks")

    op.drop_index("ix_ai_model_metrics_recorded", table_name="ai_model_metrics")
    op.drop_index(
        "ix_ai_model_metrics_model_recorded", table_name="ai_model_metrics"
    )
    op.drop_table("ai_model_metrics")

    op.drop_index("ix_ai_combo_models_combo_enabled", table_name="ai_combo_models")
    op.drop_table("ai_combo_models")

    op.drop_table("ai_combos")

    op.drop_index("ix_ai_models_provider_enabled", table_name="ai_models")
    op.drop_index("ix_ai_models_provider_active", table_name="ai_models")
    op.drop_table("ai_models")

    op.drop_index("ix_ai_providers_next_refresh", table_name="ai_providers")
    op.drop_index("ix_ai_providers_enabled", table_name="ai_providers")
    op.drop_table("ai_providers")
