"""Knowledge base router for Hybrid Intelligence V1 admin management."""

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.admin.auth import require_permission
from app.database.session import get_db
from app.modules.knowledge_base import repository as kb_repo
from app.modules.knowledge_base.schemas import (
    KnowledgeArticleCreate,
    KnowledgeArticleResponse,
    KnowledgeArticleStats,
    KnowledgeArticleUpdate,
    KnowledgeCategoryCreate,
    KnowledgeCategoryResponse,
    KnowledgeReviewHistoryCreate,
    KnowledgeReviewHistoryResponse,
    KnowledgeSourceCreate,
    KnowledgeSourceResponse,
    KnowledgeTranslationCreate,
    KnowledgeTranslationResponse,
)
from app.modules.knowledge_base.service import KnowledgeService

router = APIRouter(
    prefix="/knowledge-base",
    tags=["Knowledge Base"],
)


def _get_service(db: Session) -> KnowledgeService:
    repository = kb_repo.KnowledgeRepository(db)
    return KnowledgeService(repository=repository)


# ------------------------------------------------------------------
# Sources
# ------------------------------------------------------------------
@router.post(
    "/sources",
    response_model=KnowledgeSourceResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_source(
    data: KnowledgeSourceCreate,
    db=Depends(get_db),
    _principal=Depends(require_permission("knowledge-base.manage")),
):
    service = _get_service(db)
    return service.create_source(data)


@router.get("/sources", response_model=list[KnowledgeSourceResponse])
async def list_sources(db=Depends(get_db)):
    service = _get_service(db)
    return service.list_sources()


@router.get("/sources/{source_id}", response_model=KnowledgeSourceResponse)
async def get_source(
    source_id: UUID,
    db=Depends(get_db),
):
    service = _get_service(db)
    source = service.get_source(source_id)
    if source is None:
        raise HTTPException(status_code=404, detail="Knowledge source not found")
    return source


# ------------------------------------------------------------------
# Categories
# ------------------------------------------------------------------
@router.post(
    "/categories",
    response_model=KnowledgeCategoryResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_category(
    data: KnowledgeCategoryCreate,
    db=Depends(get_db),
    _principal=Depends(require_permission("knowledge-base.manage")),
):
    service = _get_service(db)
    return service.create_category(data)


@router.get("/categories", response_model=list[KnowledgeCategoryResponse])
async def list_categories(db=Depends(get_db)):
    service = _get_service(db)
    return service.list_categories()


@router.get("/categories/{category_id}", response_model=KnowledgeCategoryResponse)
async def get_category(
    category_id: UUID,
    db=Depends(get_db),
):
    service = _get_service(db)
    category = service.get_category(category_id)
    if category is None:
        raise HTTPException(status_code=404, detail="Knowledge category not found")
    return category


@router.get("/categories/slug/{slug}", response_model=KnowledgeCategoryResponse)
async def get_category_by_slug(
    slug: str,
    db=Depends(get_db),
):
    service = _get_service(db)
    category = service.get_category_by_slug(slug)
    if category is None:
        raise HTTPException(status_code=404, detail="Knowledge category not found")
    return category


# ------------------------------------------------------------------
# Articles
# ------------------------------------------------------------------
@router.post(
    "/articles",
    response_model=KnowledgeArticleResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_article(
    data: KnowledgeArticleCreate,
    db=Depends(get_db),
    _principal=Depends(require_permission("knowledge-base.manage")),
):
    service = _get_service(db)
    return service.create_article(data)


@router.get("/articles", response_model=list[KnowledgeArticleResponse])
async def list_articles(
    language: str | None = None,
    crop: str | None = None,
    topic: str | None = None,
    region: str | None = None,
    verification_status: str | None = None,
    is_draft: bool | None = None,
    limit: int = 50,
    db=Depends(get_db),
):
    service = _get_service(db)
    return service.list_articles(
        language=language,
        crop=crop,
        topic=topic,
        region=region,
        verification_status=verification_status,
        is_draft=is_draft,
        limit=limit,
    )


@router.get("/articles/search", response_model=list[KnowledgeArticleResponse])
async def search_articles(
    query: str,
    language: str | None = None,
    crop: str | None = None,
    topic: str | None = None,
    region: str | None = None,
    limit: int = 20,
    db=Depends(get_db),
):
    service = _get_service(db)
    return service.search_articles(
        query=query,
        language=language,
        crop=crop,
        topic=topic,
        region=region,
        limit=limit,
    )


@router.get("/articles/{article_id}", response_model=KnowledgeArticleResponse)
async def get_article(
    article_id: UUID,
    db=Depends(get_db),
):
    service = _get_service(db)
    article = service.get_article(article_id)
    if article is None:
        raise HTTPException(status_code=404, detail="Knowledge article not found")
    return article


@router.patch(
    "/articles/{article_id}", response_model=KnowledgeArticleResponse
)
async def update_article(
    article_id: UUID,
    data: KnowledgeArticleUpdate,
    db=Depends(get_db),
    _principal=Depends(require_permission("knowledge-base.manage")),
):
    service = _get_service(db)
    article = service.get_article(article_id)
    if article is None:
        raise HTTPException(status_code=404, detail="Knowledge article not found")
    return service.update_article(article, data)


@router.get("/articles/stats", response_model=KnowledgeArticleStats)
async def article_stats(db=Depends(get_db)):
    service = _get_service(db)
    return service.stats()


# ------------------------------------------------------------------
# Translations
# ------------------------------------------------------------------
@router.post(
    "/translations",
    response_model=KnowledgeTranslationResponse,
    status_code=status.HTTP_201_CREATED,
)
async def create_translation(
    data: KnowledgeTranslationCreate,
    db=Depends(get_db),
    _principal=Depends(require_permission("knowledge-base.manage")),
):
    service = _get_service(db)
    return service.create_translation(data)


@router.get(
    "/articles/{article_id}/translations/{language}",
    response_model=KnowledgeTranslationResponse,
)
async def get_translation(
    article_id: UUID,
    language: str,
    db=Depends(get_db),
):
    service = _get_service(db)
    translation = service.get_translation(article_id, language)
    if translation is None:
        raise HTTPException(status_code=404, detail="Translation not found")
    return translation


# ------------------------------------------------------------------
# Review history
# ------------------------------------------------------------------
@router.post(
    "/review-history",
    response_model=KnowledgeReviewHistoryResponse,
    status_code=status.HTTP_201_CREATED,
)
async def add_review_history(
    data: KnowledgeReviewHistoryCreate,
    db=Depends(get_db),
    _principal=Depends(require_permission("knowledge-base.manage")),
):
    service = _get_service(db)
    return service.add_review_history(data)


@router.get("/stats", response_model=KnowledgeArticleStats)
async def knowledge_stats(db=Depends(get_db)):
    service = _get_service(db)
    return service.stats()
