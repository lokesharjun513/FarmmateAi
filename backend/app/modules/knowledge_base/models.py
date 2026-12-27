"""Agricultural knowledge base models for Hybrid Intelligence V1."""

import uuid
from datetime import datetime

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    Enum as SqlEnum,
    ForeignKey,
    Index,
    String,
    Text,
    func,
)
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import (
    Mapped,
    mapped_column,
    relationship,
)

from app.database.base import Base
from app.shared.mixins import TimestampMixin


class KnowledgeSource(Base, TimestampMixin):
    """Trusted source of agricultural knowledge (ICAR, universities, govt depts, etc.)."""

    __tablename__ = "knowledge_sources"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )
    name: Mapped[str] = mapped_column(String(length=255), nullable=False)
    organization: Mapped[str] = mapped_column(String(length=255), nullable=False)
    url: Mapped[str] = mapped_column(String(length=2048), nullable=False)
    verification_status: Mapped[str] = mapped_column(
        String(length=40), nullable=False
    )

    articles: Mapped[list["KnowledgeArticle"]] = relationship(
        "KnowledgeArticle",
        back_populates="source",
    )


class KnowledgeCategory(Base):
    """Topic category for agricultural knowledge articles."""

    __tablename__ = "knowledge_categories"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )
    name: Mapped[str] = mapped_column(String(length=255), nullable=False)
    slug: Mapped[str] = mapped_column(String(length=255), nullable=False)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    articles: Mapped[list["KnowledgeArticle"]] = relationship(
        "KnowledgeArticle",
        back_populates="category",
    )


class KnowledgeArticle(Base, TimestampMixin):
    """A verified agricultural knowledge article."""

    __tablename__ = "knowledge_articles"

    __table_args__ = (
        Index("ix_knowledge_articles_category_id", "category_id"),
        Index("ix_knowledge_articles_source_id", "source_id"),
        Index("ix_knowledge_articles_language", "language"),
        Index("ix_knowledge_articles_crop", "crop"),
        Index("ix_knowledge_articles_topic", "topic"),
        Index(
            "ix_knowledge_articles_verification_status", "verification_status"
        ),
        Index("ix_knowledge_articles_is_draft", "is_draft"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )
    category_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("knowledge_categories.id", ondelete="CASCADE"),
        nullable=False,
    )
    source_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("knowledge_sources.id", ondelete="SET NULL"),
        nullable=True,
    )
    title: Mapped[str] = mapped_column(String(length=500), nullable=False)
    content: Mapped[str] = mapped_column(Text, nullable=False)
    crop: Mapped[str] = mapped_column(String(length=100), nullable=False)
    variety: Mapped[str | None] = mapped_column(String(length=100), nullable=True)
    growth_stage: Mapped[str | None] = mapped_column(
        String(length=100), nullable=True
    )
    topic: Mapped[str] = mapped_column(String(length=255), nullable=False)
    region: Mapped[str | None] = mapped_column(String(length=100), nullable=True)
    language: Mapped[str] = mapped_column(String(length=10), nullable=False)
    source_url: Mapped[str | None] = mapped_column(
        String(length=2048), nullable=True
    )
    publication_date: Mapped[Date | None] = mapped_column(Date, nullable=True)
    last_review_date: Mapped[Date | None] = mapped_column(Date, nullable=True)
    verification_status: Mapped[str] = mapped_column(
        String(length=40), nullable=False
    )
    version: Mapped[str] = mapped_column(
        String(length=32), nullable=False, server_default="1"
    )
    is_draft: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default="true"
    )

    category: Mapped["KnowledgeCategory"] = relationship(
        "KnowledgeCategory", back_populates="articles"
    )
    source: Mapped["KnowledgeSource | None"] = relationship(
        "KnowledgeSource", back_populates="articles"
    )
    translations: Mapped[list["KnowledgeTranslation"]] = relationship(
        "KnowledgeTranslation",
        back_populates="article",
        cascade="all, delete-orphan",
    )
    review_history: Mapped[list["KnowledgeReviewHistory"]] = relationship(
        "KnowledgeReviewHistory",
        back_populates="article",
        cascade="all, delete-orphan",
    )


class KnowledgeTranslation(Base, TimestampMixin):
    """Translated title/content for a knowledge article."""

    __tablename__ = "knowledge_translations"

    __table_args__ = (
        Index("ix_knowledge_translations_article_id", "article_id"),
        Index("ix_knowledge_translations_language", "language"),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )
    article_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("knowledge_articles.id", ondelete="CASCADE"),
        nullable=False,
    )
    language: Mapped[str] = mapped_column(String(length=10), nullable=False)
    title: Mapped[str] = mapped_column(String(length=500), nullable=False)
    content: Mapped[str] = mapped_column(Text, nullable=False)
    is_verified: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default="false"
    )

    article: Mapped["KnowledgeArticle"] = relationship(
        "KnowledgeArticle", back_populates="translations"
    )


class KnowledgeReviewHistory(Base):
    """Review history for knowledge article verification."""

    __tablename__ = "knowledge_review_history"

    __table_args__ = (
        Index(
            "ix_knowledge_review_history_article_id", "article_id"
        ),
    )

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4,
    )
    article_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("knowledge_articles.id", ondelete="CASCADE"),
        nullable=False,
    )
    reviewer_id: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), nullable=True
    )
    review_date: Mapped[Date] = mapped_column(Date, nullable=False)
    verification_status: Mapped[str] = mapped_column(
        String(length=40), nullable=False
    )
    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    article: Mapped["KnowledgeArticle"] = relationship(
        "KnowledgeArticle", back_populates="review_history"
    )
