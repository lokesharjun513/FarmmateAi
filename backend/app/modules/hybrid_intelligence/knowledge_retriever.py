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
    KnowledgeSource,
)


ConfidenceLevel = Literal["high", "medium", "low", "insufficient"]
_CROP_ALIASES = {
    "paddy": "rice", "వరి": "rice", "धान": "rice",
    "peanut": "groundnut", "corn": "maize",
}
_QUESTION_WORDS = frozenset(
    "what how when where should can i my is for the to me about tell please "
    "does do a an in on of grow".split()
)
_KNOWLEDGE_TERMS = {
    "నీటిపారుదల": "irrigation", "सिंचाई": "irrigation",
    "ఎరువు": "fertilizer", "खाद": "fertilizer",
    "irrigate": "irrigation",
}


def normalize_crop(crop: str) -> str:
    name = " ".join(crop.casefold().split())
    return _CROP_ALIASES.get(name, name)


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

        All meaningful query terms must match a verified, published article.
        """
        if not query or not query.strip():
            return []

        terms = list(dict.fromkeys(
            _KNOWLEDGE_TERMS.get(term, normalize_crop(term))
            for term in re.sub(r"""[.,!?;:()"']""", " ", query.casefold()).split()
            if term not in _QUESTION_WORDS
        ))
        if not terms:
            return []

        stmt = select(KnowledgeArticle).where(
            KnowledgeArticle.is_draft.is_(False),
            KnowledgeArticle.verification_status == "verified",
        )

        # Language filter: prefer exact language match, fall back to English
        stmt = stmt.where(
            (KnowledgeArticle.language == language)
            | (language != "en" and KnowledgeArticle.language == "en")
        )

        # Metadata filters
        if crop:
            stmt = stmt.where(func.lower(KnowledgeArticle.crop) == normalize_crop(crop))
        if topic:
            stmt = stmt.where(func.lower(KnowledgeArticle.topic).contains(
                topic.casefold(), autoescape=True
            ))
        if region:
            stmt = stmt.where(or_(
                func.lower(KnowledgeArticle.region) == region.strip().casefold(),
                KnowledgeArticle.region.is_(None),
            ))

        # Full-text search terms across title, content, topic
        for term in terms:
            stmt = stmt.where(
                or_(
                    func.lower(KnowledgeArticle.title).contains(term, autoescape=True),
                    func.lower(KnowledgeArticle.content).contains(term, autoescape=True),
                    func.lower(KnowledgeArticle.topic).contains(term, autoescape=True),
                )
            )

        stmt = stmt.order_by(
            case((KnowledgeArticle.language == language, 0), else_=1),
            case((KnowledgeArticle.region.is_not(None), 0), else_=1),
            KnowledgeArticle.created_at.desc(),
            KnowledgeArticle.id,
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
