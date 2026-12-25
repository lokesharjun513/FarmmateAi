"""Tests for the knowledge base repository layer.

Covers source, category, article, translation, and review history
operations including filtering, search, and draft exclusion.
"""

from datetime import date
from uuid import uuid4

import pytest

from app.modules.knowledge_base import repository as kb_repo
from app.modules.knowledge_base.models import (
    KnowledgeArticle,
    KnowledgeCategory,
    KnowledgeSource,
    KnowledgeTranslation,
)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _make_source(repo, name="Test Source", org="Test Org", url="https://t.org/"):
    return repo.create_source(
        name=name,
        organization=org,
        url=url,
        verification_status="verified",
    )


def _make_category(repo, name="Soil Prep", slug="soil-prep"):
    return repo.create_category(
        name=name,
        slug=slug,
        description="Soil preparation.",
    )


def _make_article(repo, category_id, source_id=None, **overrides):
    data = dict(
        category_id=category_id,
        title="Test Article",
        content="Test content body.",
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
    data.update(overrides)
    if source_id is not None:
        data["source_id"] = source_id
    return repo.create_article(**data)


# ---------------------------------------------------------------------------
# Source tests
# ---------------------------------------------------------------------------


def test_create_and_get_source(db):
    repo = kb_repo.KnowledgeRepository(db)
    source = _make_source(repo)
    fetched = repo.get_source(source.id)
    assert fetched is not None
    assert fetched.name == "Test Source"
    assert fetched.organization == "Test Org"


def test_list_sources(db):
    repo = kb_repo.KnowledgeRepository(db)
    _make_source(repo, name="Alpha Source")
    _make_source(repo, name="Beta Source")
    sources = repo.list_sources()
    assert len(sources) == 2
    names = [s.name for s in sources]
    assert names == sorted(names)


# ---------------------------------------------------------------------------
# Category tests
# ---------------------------------------------------------------------------


def test_create_and_get_category(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    fetched = repo.get_category(category.id)
    assert fetched is not None
    assert fetched.slug == "soil-prep"

    fetched_by_slug = repo.get_category_by_slug("soil-prep")
    assert fetched_by_slug is not None
    assert fetched_by_slug.id == category.id


def test_list_categories(db):
    repo = kb_repo.KnowledgeRepository(db)
    _make_category(repo, name="Alpha", slug="alpha")
    _make_category(repo, name="Beta", slug="beta")
    categories = repo.list_categories()
    assert len(categories) == 2


# ---------------------------------------------------------------------------
# Article tests
# ---------------------------------------------------------------------------


def test_create_and_get_article(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    source = _make_source(repo)
    article = _make_article(repo, category.id, source.id)
    fetched = repo.get_article(article.id)
    assert fetched is not None
    assert fetched.title == "Test Article"
    assert fetched.crop == "Rice"
    assert fetched.language == "en"
    assert fetched.is_draft is False


def test_list_articles_filters(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    source = _make_source(repo)

    _make_article(repo, category.id, source.id, crop="Rice", language="en", is_draft=False)
    _make_article(repo, category.id, source.id, crop="Wheat", language="en", is_draft=False)
    _make_article(repo, category.id, source.id, crop="Rice", language="te", is_draft=False)
    _make_article(repo, category.id, source.id, crop="Rice", language="en", is_draft=True)

    # Filter by crop
    rice = repo.list_articles(crop="Rice")
    assert len(rice) == 3

    # Filter by language - all English articles (including draft)
    en = repo.list_articles(language="en")
    assert len(en) == 3

    # Filter by draft=False (exclude drafts)
    published = repo.list_articles(is_draft=False)
    assert len(published) == 3

    # Combined filters
    rice_en_published = repo.list_articles(crop="Rice", language="en", is_draft=False)
    assert len(rice_en_published) == 1


def test_search_articles_excludes_drafts(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    source = _make_source(repo)

    _make_article(repo, category.id, source.id, crop="Rice", title="Rice Fertilizer Guide", is_draft=False)
    _make_article(repo, category.id, source.id, crop="Rice", title="Draft Rice Article", is_draft=True)

    results = repo.search_articles(query="fertilizer", crop="Rice")
    assert len(results) == 1
    assert results[0].title == "Rice Fertilizer Guide"

    # Draft articles should not appear in search
    titles = [r.title for r in results]
    assert "Draft Rice Article" not in titles


def test_search_articles_language_filter(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    source = _make_source(repo)

    _make_article(repo, category.id, source.id, crop="Rice", language="en",
                  title="Rice Fertilizer Guide",
                  content="Rice fertilizer application guide for farmers",
                  is_draft=False)
    _make_article(repo, category.id, source.id, crop="Rice", language="te",
                  title="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21 \u0c26\u0c41\u0c2a\u0c3e\u0c24\u0c4d\u0c2a\u0c41",
                  content="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21 \u0c26\u0c41\u0c2a\u0c3e\u0c24\u0c4d\u0c2a\u0c41 \u0c35\u0c3e\u0c28\u0c4d\u0c28\u0c3f\u0c2f\u0c3e\u0c28.",
                  is_draft=False)

    en_results = repo.search_articles(query="fertilizer", language="en", crop="Rice")
    assert len(en_results) == 1
    assert en_results[0].language == "en"

    te_results = repo.search_articles(query="\u0c35\u0c3e\u0c28\u0c4d\u0c28\u0c3f\u0c2f\u0c3e\u0c28", language="te", crop="Rice")
    assert len(te_results) == 1
    assert te_results[0].language == "te"


def test_count_articles(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    source = _make_source(repo)

    assert repo.count_articles() == 0
    assert repo.count_verified_articles() == 0

    _make_article(repo, category.id, source.id, is_draft=False)
    _make_article(repo, category.id, source.id, is_draft=True)

    assert repo.count_articles() == 2
    assert repo.count_verified_articles() == 1


def test_article_stats(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    source = _make_source(repo)

    _make_article(repo, category.id, source.id, is_draft=False)
    _make_article(repo, category.id, source.id, is_draft=False)
    _make_article(repo, category.id, source.id, is_draft=True)

    stats = repo.article_stats()
    assert stats["total"] == 3
    assert stats["verified"] == 2
    assert stats["draft"] == 1


# ---------------------------------------------------------------------------
# Translation tests
# ---------------------------------------------------------------------------


def test_create_and_get_translation(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    article = _make_article(repo, category.id)
    translation = repo.create_translation(
        article_id=article.id,
        language="te",
        title="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21",
        content="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21 \u0c26\u0c41\u0c2a\u0c3e\u0c24\u0c4d\u0c2a\u0c41.",
        is_verified=False,
    )
    fetched = repo.get_translation(article.id, "te")
    assert fetched is not None
    assert fetched.language == "te"
    assert fetched.is_verified is False


# ---------------------------------------------------------------------------
# Review history tests
# ---------------------------------------------------------------------------


def test_add_review_history(db):
    repo = kb_repo.KnowledgeRepository(db)
    category = _make_category(repo)
    article = _make_article(repo, category.id, is_draft=False)
    history = repo.add_review_history(
        article_id=article.id,
        review_date=date(2024, 6, 1),
        verification_status="verified",
        notes="Expert review passed.",
    )
    assert history.review_date == date(2024, 6, 1)
    assert history.verification_status == "verified"
    assert history.notes == "Expert review passed."