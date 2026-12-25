"""Tests for the agricultural knowledge base database schema.

Verifies that all knowledge base models are correctly registered with
the SQLAlchemy Base metadata and that tables have appropriate
constraints, indexes, and relationships.
"""

from datetime import date
from uuid import uuid4

import pytest
from sqlalchemy import inspect

from app.database.base import Base
from app.modules.knowledge_base.models import (
    KnowledgeArticle,
    KnowledgeCategory,
    KnowledgeReviewHistory,
    KnowledgeSource,
    KnowledgeTranslation,
)


# ---------------------------------------------------------------------------
# Model registration
# ---------------------------------------------------------------------------


def test_all_knowledge_models_registered():
    """All knowledge base models must be registered with Base.metadata."""
    table_names = set(Base.metadata.tables.keys())
    expected = {
        "knowledge_sources",
        "knowledge_categories",
        "knowledge_articles",
        "knowledge_translations",
        "knowledge_review_history",
    }
    missing = expected - table_names
    assert not missing, f"Missing tables: {missing}"


def test_knowledge_source_model_fields():
    """KnowledgeSource must have all required fields."""
    source = KnowledgeSource(
        id=uuid4(),
        name="ICAR Test Source",
        organization="Test Org",
        url="https://example.org/",
        verification_status="verified",
    )
    assert source.name == "ICAR Test Source"
    assert source.organization == "Test Org"
    assert str(source.url).startswith("https://")
    assert source.verification_status == "verified"


def test_knowledge_category_model_fields():
    """KnowledgeCategory must have all required fields."""
    category = KnowledgeCategory(
        id=uuid4(),
        name="Soil and Land Preparation",
        slug="soil-land-preparation",
        description="Soil preparation and land management.",
    )
    assert category.name == "Soil and Land Preparation"
    assert category.slug == "soil-land-preparation"
    assert category.description == "Soil preparation and land management."


def test_knowledge_article_model_fields():
    """KnowledgeArticle must have all required fields."""
    article = KnowledgeArticle(
        id=uuid4(),
        category_id=uuid4(),
        source_id=uuid4(),
        title="Test Article",
        content="Test content.",
        crop="Rice",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        source_url="https://icar.gov.in/",
        publication_date=date(2023, 6, 1),
        last_review_date=date(2024, 6, 1),
        verification_status="verified",
        version="1",
        is_draft=False,
    )
    assert article.crop == "Rice"
    assert article.topic == "Soil and Land Preparation"
    assert article.language == "en"
    assert article.verification_status == "verified"
    assert article.is_draft is False


def test_knowledge_translation_model_fields():
    """KnowledgeTranslation must have all required fields."""
    translation = KnowledgeTranslation(
        id=uuid4(),
        article_id=uuid4(),
        language="te",
        title="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21",
        content="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21 \u0c26\u0c41\u0c2a\u0c3e\u0c24\u0c4d\u0c2a\u0c41.",
        is_verified=False,
    )
    assert translation.language == "te"
    assert translation.is_verified is False


def test_knowledge_review_history_model_fields():
    """KnowledgeReviewHistory must have all required fields."""
    history = KnowledgeReviewHistory(
        id=uuid4(),
        article_id=uuid4(),
        reviewer_id=uuid4(),
        review_date=date(2024, 6, 1),
        verification_status="verified",
        notes="Reviewed by domain expert.",
    )
    assert history.review_date == date(2024, 6, 1)
    assert history.verification_status == "verified"
    assert history.notes == "Reviewed by domain expert."


# ---------------------------------------------------------------------------
# Indexes and constraints
# ---------------------------------------------------------------------------


def test_knowledge_articles_indexes_exist():
    """Knowledge articles table should have expected indexes."""
    inspector = inspect(Base.metadata.tables["knowledge_articles"])
    index_names = {idx.name for idx in inspector.indexes}
    expected_indexes = {
        "ix_knowledge_articles_category_id",
        "ix_knowledge_articles_source_id",
        "ix_knowledge_articles_language",
        "ix_knowledge_articles_crop",
        "ix_knowledge_articles_topic",
        "ix_knowledge_articles_verification_status",
        "ix_knowledge_articles_is_draft",
    }
    missing = expected_indexes - index_names
    assert not missing, f"Missing indexes on knowledge_articles: {missing}"


def test_knowledge_translations_indexes_exist():
    """Knowledge translations table should have expected indexes."""
    inspector = inspect(Base.metadata.tables["knowledge_translations"])
    index_names = {idx.name for idx in inspector.indexes}
    expected_indexes = {
        "ix_knowledge_translations_article_id",
        "ix_knowledge_translations_language",
    }
    missing = expected_indexes - index_names
    assert not missing, f"Missing indexes on knowledge_translations: {missing}"


def test_knowledge_review_history_indexes_exist():
    """Knowledge review history table should have expected indexes."""
    inspector = inspect(Base.metadata.tables["knowledge_review_history"])
    index_names = {idx.name for idx in inspector.indexes}
    expected_indexes = {
        "ix_knowledge_review_history_article_id",
    }
    missing = expected_indexes - index_names
    assert not missing, f"Missing indexes on knowledge_review_history: {missing}"


# ---------------------------------------------------------------------------
# Relationships
# ---------------------------------------------------------------------------


def test_article_has_source_relationship():
    """KnowledgeArticle should have a source relationship."""
    assert hasattr(KnowledgeArticle, "source")
    assert hasattr(KnowledgeSource, "articles")


def test_article_has_translations_relationship():
    """KnowledgeArticle should have a translations relationship."""
    assert hasattr(KnowledgeArticle, "translations")
    assert hasattr(KnowledgeTranslation, "article")


def test_article_has_review_history_relationship():
    """KnowledgeArticle should have a review_history relationship."""
    assert hasattr(KnowledgeArticle, "review_history")
    assert hasattr(KnowledgeReviewHistory, "article")


def test_category_has_articles_relationship():
    """KnowledgeCategory should have an articles relationship."""
    assert hasattr(KnowledgeCategory, "articles")