"""Pydantic schemas for the agricultural knowledge base."""

from datetime import date
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class KnowledgeSourceBase(BaseModel):
    name: str = Field(..., max_length=255)
    organization: str = Field(..., max_length=255)
    url: str = Field(..., max_length=2048)
    verification_status: str = Field(..., max_length=40)


class KnowledgeSourceCreate(KnowledgeSourceBase):
    pass


class KnowledgeSourceResponse(KnowledgeSourceBase):
    id: UUID
    created_at: date
    updated_at: date

    model_config = ConfigDict(from_attributes=True)


class KnowledgeCategoryBase(BaseModel):
    name: str = Field(..., max_length=255)
    slug: str = Field(..., max_length=255)
    description: Optional[str] = None


class KnowledgeCategoryCreate(KnowledgeCategoryBase):
    pass


class KnowledgeCategoryResponse(KnowledgeCategoryBase):
    id: UUID
    created_at: date
    updated_at: date

    model_config = ConfigDict(from_attributes=True)


class KnowledgeArticleBase(BaseModel):
    category_id: UUID
    title: str = Field(..., max_length=500)
    content: str
    crop: str = Field(..., max_length=100)
    variety: Optional[str] = Field(None, max_length=100)
    growth_stage: Optional[str] = Field(None, max_length=100)
    topic: str = Field(..., max_length=255)
    region: Optional[str] = Field(None, max_length=100)
    language: str = Field(..., max_length=10)
    source_url: Optional[str] = Field(None, max_length=2048)
    publication_date: Optional[date] = None
    last_review_date: Optional[date] = None
    verification_status: str = Field(default="unverified", max_length=40)
    version: str = Field(default="1", max_length=32)
    is_draft: bool = True


class KnowledgeArticleCreate(KnowledgeArticleBase):
    source_id: Optional[UUID] = None


class KnowledgeArticleUpdate(BaseModel):
    title: Optional[str] = Field(None, max_length=500)
    content: Optional[str] = None
    crop: Optional[str] = Field(None, max_length=100)
    variety: Optional[str] = Field(None, max_length=100)
    growth_stage: Optional[str] = Field(None, max_length=100)
    topic: Optional[str] = Field(None, max_length=255)
    region: Optional[str] = Field(None, max_length=100)
    language: Optional[str] = Field(None, max_length=10)
    source_url: Optional[str] = Field(None, max_length=2048)
    publication_date: Optional[date] = None
    last_review_date: Optional[date] = None
    verification_status: Optional[str] = Field(None, max_length=40)
    version: Optional[str] = Field(None, max_length=32)
    is_draft: Optional[bool] = None


class KnowledgeArticleResponse(KnowledgeArticleBase):
    id: UUID
    source_id: Optional[UUID] = None
    version: str
    is_draft: bool
    created_at: date
    updated_at: date

    model_config = ConfigDict(from_attributes=True)


class KnowledgeTranslationBase(BaseModel):
    language: str = Field(..., max_length=10)
    title: str = Field(..., max_length=500)
    content: str
    is_verified: bool = False


class KnowledgeTranslationCreate(KnowledgeTranslationBase):
    pass


class KnowledgeTranslationResponse(KnowledgeTranslationBase):
    id: UUID
    article_id: UUID
    created_at: date
    updated_at: date

    model_config = ConfigDict(from_attributes=True)


class KnowledgeReviewHistoryBase(BaseModel):
    review_date: date
    verification_status: str = Field(..., max_length=40)
    notes: Optional[str] = None


class KnowledgeReviewHistoryCreate(KnowledgeReviewHistoryBase):
    reviewer_id: Optional[UUID] = None


class KnowledgeReviewHistoryResponse(KnowledgeReviewHistoryBase):
    id: UUID
    article_id: UUID
    reviewer_id: Optional[UUID] = None
    created_at: date

    model_config = ConfigDict(from_attributes=True)


class KnowledgeArticleStats(BaseModel):
    total: int
    verified: int
    draft: int


class KnowledgeSearchResult(BaseModel):
    article_id: UUID
    title: str
    content: str
    crop: str
    topic: str
    language: str
    source_url: Optional[str] = None
    verification_status: str
    is_draft: bool
    source_name: Optional[str] = None
