"""Service layer for the agricultural knowledge base."""

from datetime import date
from uuid import UUID

from app.modules.knowledge_base import repository as repo
from app.modules.knowledge_base.models import KnowledgeArticle
from app.modules.knowledge_base.schemas import (
    KnowledgeArticleCreate,
    KnowledgeArticleStats,
    KnowledgeArticleUpdate,
    KnowledgeCategoryCreate,
    KnowledgeReviewHistoryCreate,
    KnowledgeSourceCreate,
    KnowledgeTranslationCreate,
)


class KnowledgeService:
    def __init__(self, repository: repo.KnowledgeRepository):
        self.repository = repository

    # ------------------------------------------------------------------
    # Sources
    # ------------------------------------------------------------------
    def create_source(self, data: KnowledgeSourceCreate):
        return self.repository.create_source(
            name=data.name,
            organization=data.organization,
            url=data.url,
            verification_status=data.verification_status,
        )

    def list_sources(self):
        return self.repository.list_sources()

    def get_source(self, source_id: UUID):
        return self.repository.get_source(source_id)

    # ------------------------------------------------------------------
    # Categories
    # ------------------------------------------------------------------
    def create_category(self, data: KnowledgeCategoryCreate):
        return self.repository.create_category(
            name=data.name,
            slug=data.slug,
            description=data.description,
        )

    def list_categories(self):
        return self.repository.list_categories()

    def get_category(self, category_id: UUID):
        return self.repository.get_category(category_id)

    def get_category_by_slug(self, slug: str):
        return self.repository.get_category_by_slug(slug)

    # ------------------------------------------------------------------
    # Articles
    # ------------------------------------------------------------------
    def create_article(self, data: KnowledgeArticleCreate) -> KnowledgeArticle:
        return self.repository.create_article(
            category_id=data.category_id,
            source_id=data.source_id,
            title=data.title,
            content=data.content,
            crop=data.crop,
            variety=data.variety,
            growth_stage=data.growth_stage,
            topic=data.topic,
            region=data.region,
            language=data.language,
            source_url=data.source_url,
            publication_date=data.publication_date,
            last_review_date=data.last_review_date,
            verification_status=data.verification_status,
            version=data.version,
            is_draft=data.is_draft,
        )

    def get_article(self, article_id: UUID) -> KnowledgeArticle | None:
        return self.repository.get_article(article_id)

    def update_article(
        self, article: KnowledgeArticle, data: KnowledgeArticleUpdate
    ) -> KnowledgeArticle:
        fields = data.model_dump(exclude_unset=True)
        return self.repository.update_article(article, **fields)

    def list_articles(self, **filters):
        return self.repository.list_articles(**filters)

    def search_articles(
        self,
        *,
        query: str,
        language: str | None = None,
        crop: str | None = None,
        topic: str | None = None,
        region: str | None = None,
        limit: int = 20,
    ):
        return self.repository.search_articles(
            query=query,
            language=language,
            crop=crop,
            topic=topic,
            region=region,
            limit=limit,
        )

    def stats(self) -> KnowledgeArticleStats:
        raw = self.repository.article_stats()
        return KnowledgeArticleStats(**raw)

    # ------------------------------------------------------------------
    # Translations
    # ------------------------------------------------------------------
    def create_translation(self, data: KnowledgeTranslationCreate):
        return self.repository.create_translation(
            article_id=data.article_id,
            language=data.language,
            title=data.title,
            content=data.content,
            is_verified=data.is_verified,
        )

    def get_translation(self, article_id: UUID, language: str):
        return self.repository.get_translation(article_id, language)

    # ------------------------------------------------------------------
    # Review history
    # ------------------------------------------------------------------
    def add_review_history(self, data: KnowledgeReviewHistoryCreate):
        return self.repository.add_review_history(
            article_id=data.article_id,
            review_date=data.review_date,
            verification_status=data.verification_status,
            reviewer_id=data.reviewer_id,
            notes=data.notes,
        )
