"""Agricultural knowledge base for Hybrid Intelligence V1.

Provides verified agricultural knowledge articles with multilingual
translations, source attribution, and review history.
"""

from app.modules.knowledge_base.models import (
    KnowledgeArticle,
    KnowledgeCategory,
    KnowledgeReviewHistory,
    KnowledgeSource,
    KnowledgeTranslation,
)
from app.modules.knowledge_base.router import router

__all__ = [
    "router",
    "KnowledgeArticle",
    "KnowledgeCategory",
    KnowledgeReviewHistory,
    KnowledgeSource,
    KnowledgeTranslation,
]
