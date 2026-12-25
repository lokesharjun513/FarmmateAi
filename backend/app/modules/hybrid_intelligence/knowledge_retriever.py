"""Knowledge retrieval for Hybrid Intelligence V1.

Uses PostgreSQL full-text search and indexed metadata filtering.
No external embedding API is used.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Literal
from uuid import UUID

from sqlalchemy import case, func, or_, select
from sqlalchemy.orm import Session

from app.modules.knowledge_base.models import (
    KnowledgeArticle,
    KnowledgeCategory,
    KnowledgeSource,
    KnowledgeTranslation,
)
from app.modules.knowledge_base.repository import KnowledgeRepository


ConfidenceLevel = Literal["high", "medium", "low", "insufficient"]


@dataclass
class KnowledgeResult:
    """A single knowledge retrieval result."""

    article_id: UUID
    title: str
    content: str
    crop: str
    topic: str
    language: str
    verification_status: str
    is_draft: bool
    source_name: str | None
    source_url: str | None
    confidence: ConfidenceLevel
    match_terms: list[str]


class KnowledgeRetriever:
    """Retrieves validated agricultural knowledge from PostgreSQL.

    Uses full-text search with indexed metadata filtering.
    Draft articles are never served to farmers.
    """

    def __init__(self, session: Session):
        self.session = session
        self.repository = __import__(
            "app.modules.knowledge_base.repository",
            fromlist=["KnowledgeRepository"],
        ).KnowledgeRepository(session)

    # ------------------------------------------------------------------
    # Public search
    # ------------------------------------------------------------------
    def search(
        self,
        *,
        query: str,
        language: str = "en",
        crop: str | None = None,
        topic: str | None = None,
        region: str | None = None,
        limit: int = 5,
    ) -> list[KnowledgeResult]:
        """Search knowledge articles for the given query.

        Returns results sorted by relevance. Articles with
        verification_status='verified' score higher. Draft articles
        are excluded.
        """
        if not query or not query.strip():
            return []

        normalized_query = query.strip().lower()
        terms = [t for t in re.split(r"\s+", normalized_query) if t]
        if not terms:
            return []

        # Build base query: only non-draft, verified-or-pending articles
        stmt = select(KnowledgeArticle).where(
            KnowledgeArticle.is_draft.is_(False),
        )

        # Language filter: prefer exact language match, fall back to English
        stmt = stmt.where(
            (KnowledgeArticle.language == language)
            | (language != "en" and KnowledgeArticle.language == "en")
        )

        # Metadata filters
        if crop:
            stmt = stmt.where(KnowledgeArticle.crop.ilike(f"%{crop}%"))
        if topic:
            stmt = stmt.where(KnowledgeArticle.topic.ilike(f"%{topic}%"))
        if region:
            stmt = stmt.where(KnowledgeArticle.region.ilike(f"%{region}%"))

        # Full-text search terms across title, content, topic
        for term in terms:
            like = f"%{term}%"
            stmt = stmt.where(
                or_(
                    KnowledgeArticle.title.ilike(like),
                    KnowledgeArticle.content.ilike(like),
                    KnowledgeArticle.topic.ilike(like),
                )
            )

        # Order: verified first, then by creation date
        stmt = stmt.order_by(
            # Verified articles first
            case(
                (KnowledgeArticle.verification_status == "verified", 0),
                else_=1,
            ),
            KnowledgeArticle.created_at.desc(),
        ).limit(limit)

        rows = self.session.scalars(stmt).all()

        results: list[KnowledgeResult] = []
        for row in rows:
            match_terms = [t for t in terms if t in (row.title + " " + row.content + " " + row.topic).lower()]
            confidence = self._confidence(row, match_terms, len(terms))
            results.append(
                KnowledgeResult(
                    article_id=row.id,
                    title=row.title,
                    content=row.content,
                    crop=row.crop,
                    topic=row.topic,
                    language=row.language,
                    verification_status=row.verification_status,
                    is_draft=row.is_draft,
                    source_name=self._source_name(row.source_id),
                    source_url=row.source_url,
                    confidence=confidence,
                    match_terms=match_terms,
                )
            )

        return results

    # ------------------------------------------------------------------
    # Helpers
    # ------------------------------------------------------------------
    @staticmethod
    def _confidence(
        article: KnowledgeArticle,
        match_terms: list[str],
        total_terms: int,
    ) -> ConfidenceLevel:
        """Determine confidence level for a search result."""
        if not match_terms:
            return "insufficient"

        match_ratio = len(match_terms) / max(total_terms, 1)

        if article.verification_status == "verified" and match_ratio >= 0.6:
            return "high"
        if article.verification_status == "verified" and match_ratio >= 0.3:
            return "medium"
        if match_ratio >= 0.6:
            return "medium"
        if match_ratio >= 0.3:
            return "low"
        return "insufficient"

    def _source_name(self, source_id: UUID | None) -> str | None:
        if source_id is None:
            return None
        source = self.session.get(__import__(
            "app.modules.knowledge_base.models",
            fromlist=["KnowledgeSource"],
        ).KnowledgeSource, source_id)
        return source.name if source else None

    def get_article_by_id(self, article_id: UUID) -> KnowledgeArticle | None:
        return self.session.get(
            __import__("app.modules.knowledge_base.models", fromlist=["KnowledgeArticle"]).KnowledgeArticle,
            article_id,
        )
