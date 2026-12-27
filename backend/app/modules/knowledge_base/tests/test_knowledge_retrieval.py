"""Tests for knowledge retrieval integration with the PostgreSQL knowledge base.

Covers crop filtering, language filtering, topic filtering, region
filtering, relevance scoring, source attribution, published-content-only
retrieval, low-confidence detection, and bounded query results.
"""

from datetime import date
from uuid import uuid4

import pytest

from app.modules.hybrid_intelligence.knowledge_retriever import (
    KnowledgeRetriever,
    KnowledgeResult,
)
from app.modules.knowledge_base.seed_content import ARTICLES


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _make_retriever(session):
    return KnowledgeRetriever(session=session)


def _seed_article(repo, crop, language="en", topic="Irrigation", region="Andhra Pradesh",
                  is_draft=False, verification_status="verified", content="test content"):
    """Create a knowledge article through the repository."""
    from app.modules.knowledge_base import repository as kb_repo

    r = kb_repo.KnowledgeRepository(repo)
    category = r.create_category(name="Irrigation", slug="irrigation")
    source = r.create_source(
        name="Test Source",
        organization="Test Org",
        url="https://example.org/",
        verification_status="verified",
    )
    return r.create_article(
        category_id=category.id,
        source_id=source.id,
        title=f"{crop} {topic} Guide",
        content=content,
        crop=crop,
        topic=topic,
        region=region,
        language=language,
        source_url="https://icar.gov.in/",
        publication_date=date(2023, 6, 1),
        last_review_date=date(2024, 6, 1),
        verification_status=verification_status,
        version="1",
        is_draft=is_draft,
    )


# ---------------------------------------------------------------------------
# Crop filtering
# ---------------------------------------------------------------------------


def test_retrieval_crop_filter(db):
    """Search results must be filtered by crop."""
    retriever = _make_retriever(db)

    _seed_article(repo=db, crop="Rice", topic="Irrigation", content="Rice irrigation water management")
    _seed_article(repo=db, crop="Wheat", topic="Irrigation", content="Wheat irrigation scheduling")

    results = retriever.search(query="irrigation", crop="Rice", language="en")
    assert len(results) == 1
    assert results[0].crop == "Rice"


def test_retrieval_no_crop_filter_returns_all(db):
    """Without crop filter, results span all crops."""
    retriever = _make_retriever(db)

    _seed_article(repo=db, crop="Rice", topic="Irrigation", content="Rice irrigation water management")
    _seed_article(repo=db, crop="Cotton", topic="Irrigation", content="Cotton irrigation water management")

    results = retriever.search(query="irrigation", language="en")
    assert len(results) == 2


# ---------------------------------------------------------------------------
# Language filtering
# ---------------------------------------------------------------------------


def test_retrieval_language_filter(db):
    """Search results must be filtered by language."""
    retriever = _make_retriever(db)

    _seed_article(repo=db, crop="Rice", language="en", topic="Irrigation", content="Rice irrigation water management")
    _seed_article(repo=db, crop="Rice", language="te", topic="Irrigation", content="\u0c28\u0c32\u0c32\u0c4d\u0c32\u0c21 \u0c26\u0c41\u0c2a\u0c3e\u0c24\u0c4d\u0c2a\u0c41.")

    en_results = retriever.search(query="irrigation", language="en", crop="Rice")
    assert len(en_results) == 1
    assert en_results[0].language == "en"

    te_results = retriever.search(query="\u0c26\u0c41\u0c2a\u0c3e\u0c24\u0c4d\u0c2a\u0c41", language="te", crop="Rice")
    assert len(te_results) == 1
    assert te_results[0].language == "te"


# ---------------------------------------------------------------------------
# Topic filtering
# ---------------------------------------------------------------------------


def test_retrieval_topic_filter(db):
    """Search results must be filtered by topic."""
    retriever = _make_retriever(db)

    _seed_article(repo=db, crop="Rice", topic="Irrigation", content="Water management for rice fields")
    _seed_article(repo=db, crop="Rice", topic="Nutrient Deficiencies", content="NPK fertilizer application for rice")

    results = retriever.search(query="rice", topic="Irrigation", language="en")
    assert len(results) == 1
    assert results[0].topic == "Irrigation"


# ---------------------------------------------------------------------------
# Region filtering
# ---------------------------------------------------------------------------


def test_retrieval_region_filter(db):
    """Search results must be filtered by region."""
    retriever = _make_retriever(db)

    _seed_article(repo=db, crop="Rice", region="Andhra Pradesh", topic="Irrigation", content="AP rice irrigation")
    _seed_article(repo=db, crop="Rice", region="Punjab", topic="Irrigation", content="Punjab rice irrigation")

    results = retriever.search(query="irrigation", region="Andhra Pradesh", language="en", crop="Rice")
    assert len(results) == 1
    assert results[0].crop == "Rice"
    assert results[0].topic == "Irrigation"


# ---------------------------------------------------------------------------
# Draft exclusion
# ---------------------------------------------------------------------------


def test_retrieval_excludes_drafts(db):
    """Draft articles must never be returned in search results."""
    retriever = _make_retriever(db)

    _seed_article(repo=db, crop="Rice", topic="Irrigation", content="Published rice irrigation guide", is_draft=False)
    _seed_article(repo=db, crop="Rice", topic="Irrigation", content="Draft rice irrigation content", is_draft=True)

    results = retriever.search(query="irrigation", language="en", crop="Rice")
    assert len(results) == 1
    assert results[0].is_draft is False


# ---------------------------------------------------------------------------
# Relevance scoring / confidence
# ---------------------------------------------------------------------------


def test_retrieval_confidence_high_for_verified_match(db):
    """Verified articles with good term matches should have high confidence."""
    retriever = _make_retriever(db)

    _seed_article(
        repo=db, crop="Rice", topic="Irrigation",
        content="Rice irrigation water management scheduling for paddy fields",
        verification_status="verified",
    )
    results = retriever.search(query="rice irrigation water", language="en", crop="Rice")
    assert len(results) >= 1
    assert results[0].confidence in ("high", "medium")


def test_retrieval_low_confidence_for_partial_match(db):
    """Poor matches should have low or insufficient confidence."""
    retriever = _make_retriever(db)

    _seed_article(
        repo=db, crop="Rice", topic="Irrigation",
        content="Rice irrigation water management",
        verification_status="unverified",
    )
    results = retriever.search(query="xyz unknown crop disease", language="en", crop="Rice")
    # Results may be empty or low confidence
    for r in results:
        assert r.confidence in ("low", "insufficient")


# ---------------------------------------------------------------------------
# Empty results
# ---------------------------------------------------------------------------


def test_retrieval_empty_for_nonexistent_query(db):
    """Search for nonexistent content returns empty list."""
    retriever = _make_retriever(db)
    results = retriever.search(query="xyzabc nonexistent crop", language="en")
    assert results == []


def test_retrieval_empty_for_empty_query(db):
    """Empty query returns empty list."""
    retriever = _make_retriever(db)
    results = retriever.search(query="", language="en")
    assert results == []
    results = retriever.search(query="   ", language="en")
    assert results == []


# ---------------------------------------------------------------------------
# Source attribution
# ---------------------------------------------------------------------------


def test_retrieval_includes_source_name(db):
    """Results should include source attribution when available."""
    retriever = _make_retriever(db)

    from app.modules.knowledge_base import repository as kb_repo
    r = kb_repo.KnowledgeRepository(db)
    category = r.create_category(name="Irrigation", slug="irrigation")
    source = r.create_source(
        name="ICAR Test Source",
        organization="ICAR",
        url="https://icar.gov.in/",
        verification_status="verified",
    )
    article = r.create_article(
        category_id=category.id,
        source_id=source.id,
        title="Rice Irrigation",
        content="Rice irrigation water management",
        crop="Rice",
        topic="Irrigation",
        region="Andhra Pradesh",
        language="en",
        source_url="https://icar.gov.in/",
        verification_status="verified",
        is_draft=False,
    )

    results = retriever.search(query="irrigation", language="en", crop="Rice")
    assert len(results) == 1
    assert results[0].source_name == "ICAR Test Source"


# ---------------------------------------------------------------------------
# Bounded results
# ---------------------------------------------------------------------------


def test_retrieval_limit_respected(db):
    """Search results must respect the limit parameter."""
    retriever = _make_retriever(db)

    for i in range(15):
        _seed_article(repo=db, crop="Rice", topic="Irrigation",
                      content=f"Rice irrigation article number {i}")

    results = retriever.search(query="rice irrigation", language="en", crop="Rice", limit=5)
    assert len(results) == 5

    results = retriever.search(query="rice irrigation", language="en", crop="Rice", limit=10)
    assert len(results) == 10


@pytest.mark.parametrize(
    ("language", "query", "fallback"),
    [
        ("en", "How should I irrigate paddy?", None),
        ("te", "వరి నీటిపారుదల", "ధృవీకరించిన తెలుగు సమాచారం లేదు"),
        ("hi", "धान सिंचाई", "सत्यापित हिंदी जानकारी उपलब्ध नहीं है"),
    ],
)
def test_published_rice_irrigation_and_labeled_language_fallback(db, language, query, fallback):
    from app.modules.hybrid_intelligence.response_assembler import ResponseAssembler

    article = next(row for row in ARTICLES if row.title == "Rice: Irrigation Management")
    _seed_article(db, article.crop, content=article.content, topic=article.topic)
    _seed_article(db, article.crop, language="te", content=article.content,
                  topic=article.topic, verification_status="pending")

    retriever = _make_retriever(db)
    results = retriever.search(query=query, crop="Paddy", topic="Irrigation",
                               language=language, region="Andhra Pradesh")
    assert [result.content for result in results] == [article.content]
    assert retriever.search(query=query, crop="Rice", language=language, region="Telangana") == []
    assert retriever.search(query="rice disease spots", crop="Rice", language=language) == []
    assembler = ResponseAssembler({"en": "English", "te": "Telugu", "hi": "Hindi"}[language])
    response = assembler.knowledge_response(results, query)
    assert response.sources[0]["source"] == "Test Source"
    if fallback:
        assert response.text.startswith(fallback) or fallback in response.text.splitlines()[0]


@pytest.mark.asyncio
async def test_verified_local_rice_plan_is_structured_and_disallows_region_mismatch(db):
    from types import SimpleNamespace
    from unittest.mock import Mock

    from app.modules.crop_planner.service import CropPlannerService
    from app.modules.crop_season.models import CropSeasonStatus, FarmingSeason
    from app.modules.knowledge_base.repository import KnowledgeRepository
    from app.shared.exceptions import ValidationError

    article = next(row for row in ARTICLES if row.title == "Rice: Growth Stages and Duration")
    knowledge = KnowledgeRepository(db)
    category = knowledge.create_category(name="Growth", slug="growth")
    source = knowledge.create_source(name=article.source_name, organization=article.source_organization,
                                     url=article.source_url, verification_status="verified")
    knowledge.create_article(category_id=category.id, source_id=source.id, title=article.title,
                             content=article.content, crop=article.crop, topic=article.topic,
                             language=article.language, region=article.region,
                             verification_status=article.verification_status, is_draft=False)
    repository = Mock(db=db)
    repository.has_plan.return_value = False
    service = CropPlannerService(repository)
    service.planner = Mock()
    service._save_plan = Mock()
    crop = SimpleNamespace(
        id=uuid4(), crop_name="Paddy", crop_variety=None, season=FarmingSeason.RABI,
        status=CropSeasonStatus.PLANNED, farm=SimpleNamespace(state="Andhra Pradesh"),
    )
    args = dict(crop_season=crop, state="Andhra Pradesh", district="Nellore",
                village="QA Village", soil_type=None)
    result = await service.generate_plan(**args)
    assert result.crop_name == "Paddy"
    assert [stage.start_day for stage in result.stages] == [1, 9, 42, 82]
    assert all(stage.activities[0].activity_type == "OTHER" for stage in result.stages)
    assert all(article.source_name in stage.description for stage in result.stages)
    service.planner.generate.assert_not_called()
    repository.commit.assert_called_once()
    crop.farm.state = "Telangana"
    with pytest.raises(ValidationError, match="No verified local crop plan"):
        await service.generate_plan(**args)
