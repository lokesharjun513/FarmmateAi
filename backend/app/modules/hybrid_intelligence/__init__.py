"""Hybrid Intelligence V1 - local-first AI for FarmMate.

Provides agricultural assistance without external AI when providers
are not approved for production farmer traffic.
"""

from app.modules.hybrid_intelligence.farm_resolver import FarmContext, FarmResolver
from app.modules.hybrid_intelligence.intent_classifier import (
    Intent,
    classify_intent,
    needs_clarification,
)
from app.modules.hybrid_intelligence.knowledge_retriever import (
    KnowledgeRetriever,
    KnowledgeResult,
)
from app.modules.hybrid_intelligence.orchestrator import (
    ExecutionSource,
    HybridOrchestrator,
    HybridResult,
)
from app.modules.hybrid_intelligence.response_assembler import (
    LocalResponse,
    ResponseAssembler,
)

__all__ = [
    "FarmContext",
    "FarmResolver",
    "Intent",
    "classify_intent",
    "needs_clarification",
    "KnowledgeRetriever",
    "KnowledgeResult",
    "ExecutionSource",
    "HybridOrchestrator",
    "HybridResult",
    "LocalResponse",
    "ResponseAssembler",
]
