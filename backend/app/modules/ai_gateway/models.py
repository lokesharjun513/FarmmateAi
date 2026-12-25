"""Persistence models for the FarmMate Universal AI Gateway.

Only provider/model metadata, benchmark results and sanitized runtime
metrics are stored. API keys, prompts, completions and authorization
headers are never persisted here.
"""

from __future__ import annotations

import uuid
from datetime import datetime

from sqlalchemy import (
    JSON,
    Boolean,
    CheckConstraint,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.database.base import Base
from app.shared.mixins import TimestampMixin


class AIProvider(Base, TimestampMixin):
    __tablename__ = "ai_providers"

    __table_args__ = (
        UniqueConstraint("name", name="uq_ai_providers_name"),
        UniqueConstraint("provider_number", name="uq_ai_providers_number"),
        CheckConstraint(
            "discovery_status IN ('PENDING', 'RUNNING', 'SUCCEEDED', 'FAILED')",
            name="ck_ai_providers_discovery_status",
        ),
        CheckConstraint(
            "health_status IN ('UNKNOWN', 'HEALTHY', 'DEGRADED', 'OPEN')",
            name="ck_ai_providers_health_status",
        ),
        Index("ix_ai_providers_enabled", "enabled"),
        Index("ix_ai_providers_next_refresh", "next_refresh_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    provider_number: Mapped[int] = mapped_column(Integer, nullable=False)
    name: Mapped[str] = mapped_column(String(48), nullable=False)
    api_url: Mapped[str] = mapped_column(String(2048), nullable=False)
    enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    approved: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    free_tier_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    discovery_status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="PENDING"
    )
    health_status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="UNKNOWN"
    )
    last_error_code: Mapped[str | None] = mapped_column(String(80), nullable=True)
    last_discovery_attempt_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    last_discovery_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    next_refresh_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    provider_metadata: Mapped[dict | None] = mapped_column(JSON, nullable=True)

    models: Mapped[list[AIModel]] = relationship(
        back_populates="provider", cascade="all, delete-orphan"
    )


class AIModel(Base, TimestampMixin):
    __tablename__ = "ai_models"

    __table_args__ = (
        UniqueConstraint(
            "provider_id", "upstream_model_id", name="uq_ai_models_provider_upstream"
        ),
        UniqueConstraint("qualified_id", name="uq_ai_models_qualified_id"),
        Index("ix_ai_models_provider_active", "provider_id", "active"),
        Index("ix_ai_models_provider_enabled", "provider_id", "enabled"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    provider_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("ai_providers.id", ondelete="CASCADE"),
        nullable=False,
    )
    upstream_model_id: Mapped[str] = mapped_column(String(255), nullable=False)
    qualified_id: Mapped[str] = mapped_column(String(320), nullable=False)
    display_name: Mapped[str | None] = mapped_column(String(255), nullable=True)
    enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    is_text_generation: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    free_tier_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    paid_or_unknown_cost: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=True
    )
    context_length: Mapped[int | None] = mapped_column(Integer, nullable=True)
    max_output_tokens: Mapped[int | None] = mapped_column(Integer, nullable=True)
    capabilities: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    model_metadata: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    last_seen_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # First inventory sighting; created_at is the row creation time and
    # is kept for parity with the TimestampMixin convention.
    first_seen_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # Last successful live verification (benchmark or runtime success).
    last_verified_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    provider: Mapped[AIProvider] = relationship(back_populates="models")
    combo_links: Mapped[list[AIComboModel]] = relationship(
        back_populates="model", cascade="all, delete-orphan"
    )
    benchmarks: Mapped[list[AIModelBenchmark]] = relationship(
        back_populates="model", cascade="all, delete-orphan"
    )
    metrics: Mapped[list[AIModelMetric]] = relationship(
        back_populates="model", cascade="all, delete-orphan"
    )


class AICombo(Base, TimestampMixin):
    __tablename__ = "ai_combos"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    name: Mapped[str] = mapped_column(String(80), nullable=False, unique=True)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    is_virtual: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)

    members: Mapped[list[AIComboModel]] = relationship(
        back_populates="combo", cascade="all, delete-orphan"
    )


class AIComboModel(Base, TimestampMixin):
    __tablename__ = "ai_combo_models"

    __table_args__ = (
        UniqueConstraint("combo_id", "model_id", name="uq_ai_combo_models_combo_model"),
        Index("ix_ai_combo_models_combo_enabled", "combo_id", "enabled"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    combo_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("ai_combos.id", ondelete="CASCADE"),
        nullable=False,
    )
    model_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("ai_models.id", ondelete="CASCADE"),
        nullable=False,
    )
    enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    weight: Mapped[float] = mapped_column(Float, nullable=False, default=1.0)
    languages: Mapped[list | None] = mapped_column(JSON, nullable=True)
    last_selected_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    metadata_json: Mapped[dict | None] = mapped_column(JSON, nullable=True)

    combo: Mapped[AICombo] = relationship(back_populates="members")
    model: Mapped[AIModel] = relationship(back_populates="combo_links")


class AIModelMetric(Base):
    __tablename__ = "ai_model_metrics"

    __table_args__ = (
        Index("ix_ai_model_metrics_model_recorded", "model_id", "recorded_at"),
        Index("ix_ai_model_metrics_recorded", "recorded_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    model_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("ai_models.id", ondelete="CASCADE"),
        nullable=False,
    )
    provider_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("ai_providers.id", ondelete="CASCADE"),
        nullable=False,
    )
    recorded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    language: Mapped[str] = mapped_column(String(8), nullable=False, default="en")
    success: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    latency_ms: Mapped[float | None] = mapped_column(Float, nullable=True)
    error_category: Mapped[str | None] = mapped_column(String(40), nullable=True)
    source: Mapped[str] = mapped_column(String(24), nullable=False, default="runtime")

    model: Mapped[AIModel] = relationship(back_populates="metrics")


class AIModelBenchmark(Base):
    __tablename__ = "ai_model_benchmarks"

    __table_args__ = (
        Index("ix_ai_model_benchmarks_model_lang", "model_id", "language"),
        Index("ix_ai_model_benchmarks_expires", "expires_at"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), primary_key=True, default=uuid.uuid4
    )
    model_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("ai_models.id", ondelete="CASCADE"),
        nullable=False,
    )
    language: Mapped[str] = mapped_column(String(8), nullable=False)
    success: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    output_non_empty: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    refusal: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    latency_ms: Mapped[float | None] = mapped_column(Float, nullable=True)
    protocol_compatible: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False
    )
    ran_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    expires_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    error_category: Mapped[str | None] = mapped_column(String(40), nullable=True)
    evidence: Mapped[dict | None] = mapped_column(JSON, nullable=True)

    model: Mapped[AIModel] = relationship(back_populates="benchmarks")
