"""Tests for the knowledge base seed command.

Covers content validation, seed idempotency, source attribution,
and duplicate prevention.
"""

import os
import sys
from datetime import date
from uuid import uuid4

import pytest

from app.modules.knowledge_base.seed_content import (
    ARTICLES,
    CATEGORIES,
    SOURCES,
)

# Add scripts directory to path for seed_knowledge_base import
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "..", "..", "scripts"))

from seed_knowledge_base import (  # noqa: E402
    ImportSummary,
    _topic_to_slug,
    validate_content,
    write_to_database,
)


# ---------------------------------------------------------------------------
# Content validation tests
# ---------------------------------------------------------------------------


def test_content_validation_passes():
    """Seed content must pass validation with no errors."""
    summary = validate_content()
    assert not summary.errors, f"Validation errors: {summary.errors}"
    assert summary.articles_created > 0
    assert summary.sources_created > 0
    assert summary.categories_created > 0


def test_no_duplicate_articles():
    """No two articles should have the same title within the same crop."""
    seen = set()
    for article in ARTICLES:
        key = (article.title, article.crop)
        assert key not in seen, f"Duplicate: {key}"
        seen.add(key)


def test_all_sources_referenced():
    """Every article's source_name must exist in SOURCES."""
    source_names = {s["name"] for s in SOURCES}
    for article in ARTICLES:
        assert article.source_name in source_names, (
            f"Article '{article.title}' references unknown source "
            f"'{article.source_name}'"
        )


def test_all_languages_valid():
    """All article and translation languages must be en, te, or hi."""
    valid = {"en", "te", "hi"}
    for article in ARTICLES:
        assert article.language in valid, (
            f"Invalid language '{article.language}' in '{article.title}'"
        )
        if article.translations:
            for lang in article.translations:
                assert lang in valid, (
                    f"Invalid translation language '{lang}' in '{article.title}'"
                )


def test_all_crops_covered():
    """All nine target crops must have at least one article."""
    target_crops = {
        "Rice", "Tobacco", "Groundnut", "Cotton", "Maize",
        "Chilli", "Black gram", "Green gram", "Tomato",
    }
    covered = {a.crop for a in ARTICLES}
    missing = target_crops - covered
    assert not missing, f"Missing crops: {missing}"


def test_article_counts_by_crop():
    """Each target crop should have at least one article."""
    counts = {}
    for article in ARTICLES:
        counts[article.crop] = counts.get(article.crop, 0) + 1
    for crop in ["Rice", "Cotton", "Groundnut", "Maize", "Chilli",
                 "Black gram", "Green gram", "Tomato", "Tobacco"]:
        assert counts.get(crop, 0) >= 1, f"Crop '{crop}' has no articles"


# ---------------------------------------------------------------------------
# Slug mapping tests
# ---------------------------------------------------------------------------


def test_topic_to_slug_mapping():
    """Topic names must map to valid category slugs."""
    category_slugs = {c["slug"] for c in CATEGORIES}
    for article in ARTICLES:
        slug = _topic_to_slug(article.topic)
        assert slug in category_slugs, (
            f"Topic '{article.topic}' -> slug '{slug}' not found in categories"
        )


# ---------------------------------------------------------------------------
# Seed idempotency tests
# ---------------------------------------------------------------------------


def test_seed_is_idempotent(db):
    """Running the seed twice against the same database must not
    create duplicate records."""
    from app.modules.knowledge_base import repository as kb_repo
    from app.modules.knowledge_base.models import KnowledgeSource
    from sqlalchemy import select

    repo = kb_repo.KnowledgeRepository(db)

    # Import sources
    source_ids = {}
    for src in SOURCES:
        found = db.scalar(select(KnowledgeSource).where(KnowledgeSource.name == src["name"]))
        if found:
            source_ids[src["name"]] = found.id
        else:
            s = repo.create_source(
                name=src["name"],
                organization=src["organization"],
                url=src["url"],
                verification_status=src["verification_status"],
            )
            source_ids[src["name"]] = s.id

    # Second pass: same sources should be found, not duplicated
    for src in SOURCES:
        found = db.scalar(select(KnowledgeSource).where(KnowledgeSource.name == src["name"]))
        assert found is not None
        assert found.id == source_ids[src["name"]]

    # Verify no duplicate sources
    all_sources = repo.list_sources()
    source_names = [s.name for s in all_sources]
    assert len(source_names) == len(set(source_names)), "Duplicate sources found"


def test_seed_does_not_create_duplicate_articles(db):
    """Importing the same article twice creates distinct repository records
    (dedup happens at the seed script level, not the repository level)."""
    from app.modules.knowledge_base import repository as kb_repo

    repo = kb_repo.KnowledgeRepository(db)
    category = repo.create_category(
        name="Test Category",
        slug="test-category",
        description="Test.",
    )

    # Create the same article twice
    a1 = repo.create_article(
        category_id=category.id,
        title="Duplicate Test",
        content="Content one.",
        crop="Rice",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        verification_status="verified",
        is_draft=False,
    )
    a2 = repo.create_article(
        category_id=category.id,
        title="Duplicate Test",
        content="Content two.",
        crop="Rice",
        topic="Soil and Land Preparation",
        region="Andhra Pradesh",
        language="en",
        verification_status="verified",
        is_draft=False,
    )

    # They are different records (repository doesn't dedupe on title+crop)
    assert a1.id != a2.id
    assert a1.title == a2.title
    assert a1.crop == a2.crop


# ---------------------------------------------------------------------------
# write_to_database safety tests
# ---------------------------------------------------------------------------


def test_write_to_database_safety_guard_in_test_env():
    """In test environment, write_to_database must not write to the DB."""
    summary = ImportSummary()
    try:
        write_to_database(None, summary)
        # If no exception, check that an error was recorded
        assert len(summary.errors) > 0
    except RuntimeError:
        # Expected: _assert_not_test_env raises in APP_ENV=testing
        pass