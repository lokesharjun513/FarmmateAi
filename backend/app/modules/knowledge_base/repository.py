"""Repository for the agricultural knowledge base."""

from datetime import date
from uuid import UUID

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.modules.knowledge_base.models import (
    KnowledgeArticle,
    KnowledgeCategory,
    KnowledgeReviewHistory,
    KnowledgeSource,
    KnowledgeTranslation,
)


class KnowledgeRepository:
    def __init__(self, db: Session):
        self.db = db

    # ------------------------------------------------------------------
    # Sources
    # ------------------------------------------------------------------
    def get_source(self, source_id: UUID) -> KnowledgeSource | None:
        return self.db.get(KnowledgeSource, source_id)

    def list_sources(self) -> list[KnowledgeSource]:
        return self.db.scalars(select(KnowledgeSource).order_by(KnowledgeSource.name)).all()

    def create_source(
        self,
        *,
        name: str,
        organization: str,
        url: str,
        verification_status: str,
    ) -> KnowledgeSource:
        source = KnowledgeSource(
            name=name,
            organization=organization,
            url=url,
            verification_status=verification_status,
        )
        self.db.add(source)
        self.db.flush()
        return source

    # ------------------------------------------------------------------
    # Categories
    # ------------------------------------------------------------------
    def get_category(self, category_id: UUID) -> KnowledgeCategory | None:
        return self.db.get(KnowledgeCategory, category_id)

    def get_category_by_slug(self, slug: str) -> KnowledgeCategory | None:
        return self.db.scalar(
            select(KnowledgeCategory).where(KnowledgeCategory.slug == slug)
        )

    def list_categories(self) -> list[KnowledgeCategory]:
        return self.db.scalars(
            select(KnowledgeCategory).order_by(KnowledgeCategory.name)
        ).all()

    def create_category(
        self,
        *,
        name: str,
        slug: str,
        description: str | None = None,
    ) -> KnowledgeCategory:
        category = KnowledgeCategory(
            name=name,
            slug=slug,
            description=description,
        )
        self.db.add(category)
        self.db.flush()
        return category

    # ------------------------------------------------------------------
    # Articles
    # ------------------------------------------------------------------
    def get_article(self, article_id: UUID) -> KnowledgeArticle | None:
        return self.db.get(KnowledgeArticle, article_id)

    def list_articles(
        self,
        *,
        language: str | None = None,
        crop: str | None = None,
        topic: str | None = None,
        region: str | None = None,
        verification_status: str | None = None,
        is_draft: bool | None = None,
        limit: int = 50,
    ) -> list[KnowledgeArticle]:
        statement = select(KnowledgeArticle)
        if language is not None:
            statement = statement.where(KnowledgeArticle.language == language)
        if crop is not None:
            statement = statement.where(KnowledgeArticle.crop == crop)
        if topic is not None:
            statement = statement.where(KnowledgeArticle.topic.ilike(f"%{topic}%"))
        if region is not None:
            statement = statement.where(KnowledgeArticle.region == region)
        if verification_status is not None:
            statement = statement.where(
                KnowledgeArticle.verification_status == verification_status
            )
        if is_draft is not None:
            statement = statement.where(KnowledgeArticle.is_draft == is_draft)
        statement = statement.order_by(KnowledgeArticle.created_at.desc()).limit(limit)
        return self.db.scalars(statement).all()

    def search_articles(
        self,
        *,
        query: str,
        language: str | None = None,
        crop: str | None = None,
        topic: str | None = None,
        region: str | None = None,
        limit: int = 20,
    ) -> list[KnowledgeArticle]:
        """Full-text + metadata search over knowledge articles.

        Only non-draft articles are returned. Draft content is never
        served to farmers.
        """
        statement = select(KnowledgeArticle).where(
            KnowledgeArticle.is_draft.is_(False)
        )
        terms = query.strip().split()
        for term in terms:
            like = f"%{term}%"
            statement = statement.where(
                or_(
                    KnowledgeArticle.title.ilike(like),
                    KnowledgeArticle.content.ilike(like),
                    KnowledgeArticle.topic.ilike(like),
                )
            )
        if language is not None:
            statement = statement.where(KnowledgeArticle.language == language)
        if crop is not None:
            statement = statement.where(KnowledgeArticle.crop == crop)
        if topic is not None:
            statement = statement.where(KnowledgeArticle.topic.ilike(f"%{topic}%"))
        if region is not None:
            statement = statement.where(KnowledgeArticle.region == region)
        statement = statement.order_by(KnowledgeArticle.created_at.desc()).limit(limit)
        return self.db.scalars(statement).all()

    def count_articles(self) -> int:
        return self.db.scalar(select(func.count(KnowledgeArticle.id))) or 0

    def count_verified_articles(self) -> int:
        return self.db.scalar(
            select(func.count(KnowledgeArticle.id)).where(
                KnowledgeArticle.is_draft.is_(False)
            )
        ) or 0

    def create_article(
        self,
        *,
        category_id: UUID,
        title: str,
        content: str,
        crop: str,
        topic: str,
        language: str,
        source_id: UUID | None = None,
        variety: str | None = None,
        growth_stage: str | None = None,
        region: str | None = None,
        source_url: str | None = None,
        publication_date: date | None = None,
        last_review_date: date | None = None,
        verification_status: str = "unverified",
        version: str = "1",
        is_draft: bool = True,
    ) -> KnowledgeArticle:
        article = KnowledgeArticle(
            category_id=category_id,
            source_id=source_id,
            title=title,
            content=content,
            crop=crop,
            variety=variety,
            growth_stage=growth_stage,
            topic=topic,
            region=region,
            language=language,
            source_url=source_url,
            publication_date=publication_date,
            last_review_date=last_review_date,
            verification_status=verification_status,
            version=version,
            is_draft=is_draft,
        )
        self.db.add(article)
        self.db.flush()
        return article

    def update_article(
        self,
        article: KnowledgeArticle,
        **fields,
    ) -> KnowledgeArticle:
        for key, value in fields.items():
            if hasattr(article, key):
                setattr(article, key, value)
        self.db.flush()
        return article

    # ------------------------------------------------------------------
    # Translations
    # ------------------------------------------------------------------
    def get_translation(
        self, article_id: UUID, language: str
    ) -> KnowledgeTranslation | None:
        return self.db.scalar(
            select(KnowledgeTranslation).where(
                KnowledgeTranslation.article_id == article_id,
                KnowledgeTranslation.language == language,
            )
        )

    def create_translation(
        self,
        *,
        article_id: UUID,
        language: str,
        title: str,
        content: str,
        is_verified: bool = False,
    ) -> KnowledgeTranslation:
        translation = KnowledgeTranslation(
            article_id=article_id,
            language=language,
            title=title,
            content=content,
            is_verified=is_verified,
        )
        self.db.add(translation)
        self.db.flush()
        return translation

    # ------------------------------------------------------------------
    # Review history
    # ------------------------------------------------------------------
    def add_review_history(
        self,
        *,
        article_id: UUID,
        review_date: date,
        verification_status: str,
        reviewer_id: UUID | None = None,
        notes: str | None = None,
    ) -> KnowledgeReviewHistory:
        history = KnowledgeReviewHistory(
            article_id=article_id,
            reviewer_id=reviewer_id,
            review_date=review_date,
            verification_status=verification_status,
            notes=notes,
        )
        self.db.add(history)
        self.db.flush()
        return history

    # ------------------------------------------------------------------
    # Stats
    # ------------------------------------------------------------------
    def article_stats(self) -> dict[str, int]:
        total = self.count_articles()
        verified = self.count_verified_articles()
        draft = total - verified
        return {
            "total": total,
            "verified": verified,
            "draft": draft,
        }
