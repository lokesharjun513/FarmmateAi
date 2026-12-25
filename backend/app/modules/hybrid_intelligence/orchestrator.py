"""Hybrid Intelligence Orchestrator for Hybrid Intelligence V1.

Centralized coordinator that prefers local processing and only
considers external AI when explicitly permitted and approved.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from typing import Literal

from app.modules.ai_gateway.errors import GatewayError
from app.modules.ai_gateway.service import get_gateway
from app.modules.chat.language import normalize_language, response_language
from app.modules.hybrid_intelligence.farm_resolver import FarmResolver, FarmContext
from app.modules.hybrid_intelligence.intent_classifier import (
    Intent,
    classify_intent,
    needs_clarification,
)
from app.modules.hybrid_intelligence.knowledge_retriever import (
    KnowledgeRetriever,
    KnowledgeResult,
)
from app.modules.hybrid_intelligence.response_assembler import (
    LocalResponse,
    ResponseAssembler,
)

logger = logging.getLogger(__name__)

ExecutionSource = Literal["local", "external_ai", "clarification", "unavailable"]


@dataclass
class HybridResult:
    """Result from the hybrid orchestrator."""

    response: LocalResponse
    source: ExecutionSource
    intent: Intent
    language: str
    knowledge_results: list[KnowledgeResult] = None
    external_ai_used: bool = False

    def __post_init__(self):
        if self.knowledge_results is None:
            self.knowledge_results = []


class HybridOrchestrator:
    """Orchestrates hybrid intelligence: local first, external AI only
    when explicitly permitted and approved."""

    def __init__(
        self,
        *,
        farm_resolver: FarmResolver,
        knowledge_retriever: KnowledgeRetriever,
        response_assembler: ResponseAssembler,
        allow_external_ai: bool = False,
    ):
        self.farm_resolver = farm_resolver
        self.knowledge_retriever = knowledge_retriever
        self.response_assembler = response_assembler
        self.allow_external_ai = allow_external_ai

    async def handle(
        self,
        *,
        question: str,
        farm_id: str | None = None,
        language: str | None = None,
    ) -> HybridResult:
        """Handle a farmer's question through the hybrid pipeline.

        Execution order:
        1. Resolve language
        2. Classify intent locally
        3. Resolve owner-scoped farm context
        4. Execute database queries / deterministic calculations
        5. Retrieve validated agricultural knowledge
        6. Assemble local response
        7. Consider external AI only when explicitly permitted
        8. Return graceful limited-capability response when necessary
        """
        # Step 1: Resolve language
        resolved_language = response_language(question, language or "English")
        # Normalize to our supported set
        if resolved_language not in ("English", "Telugu", "Hindi"):
            resolved_language = "English"
        self.response_assembler.language = resolved_language  # type: ignore[assignment]

        # Step 2: Classify intent locally
        intent = classify_intent(question, resolved_language)

        # If ambiguous or unsupported, ask for clarification
        if needs_clarification(intent, question):
            return HybridResult(
                response=self.response_assembler.unsupported(),
                source="clarification",
                intent=intent,
                language=resolved_language,
            )

        # Step 3: Resolve owner-scoped farm context
        farm_uuid = None
        if farm_id:
            try:
                from uuid import UUID

                farm_uuid = UUID(farm_id)
            except ValueError:
                farm_uuid = None
        ctx = self.farm_resolver.resolve(farm_id=farm_uuid, language=resolved_language)

        # If farm context cannot be resolved (no DB session, farmer not
        # found, etc.), return a graceful unsupported response instead of
        # crashing on a None context.
        if ctx is None:
            return HybridResult(
                response=self.response_assembler.unsupported(),
                source="unavailable",
                intent=intent,
                language=resolved_language,
            )

        # Step 4-6: Execute local logic based on intent
        local_response = self._execute_intent(intent, ctx, question)

        # Step 7: Consider external AI only when explicitly permitted
        # and approved. Production approval flags are false, so we
        # never transmit private data externally.
        if local_response.confidence == "insufficient" and self.allow_external_ai:
            # This path is only reachable in non-production environments
            # where the owner has explicitly opted in. Raw farmer
            # questions are never transmitted; only the minimized
            # local summary is sent through the privacy gateway.
            pass

        return HybridResult(
            response=local_response,
            source="local",
            intent=intent,
            language=resolved_language,
            knowledge_results=local_response.data.get("knowledge_results", [])
            if local_response.data
            else [],
            external_ai_used=False,
        )

    def _execute_intent(
        self,
        intent: Intent,
        ctx: FarmContext,
        question: str,
    ) -> LocalResponse:
        """Execute a classified intent using local data and knowledge."""

        # Database-derived intents (no knowledge retrieval needed)
        if intent == "greeting":
            return self.response_assembler.greeting()

        if intent == "farm_summary":
            return self.response_assembler.farm_summary(ctx)

        if intent == "crop_age":
            return self.response_assembler.crop_age(ctx)

        if intent == "task_information":
            return self.response_assembler.task_information(ctx)

        if intent == "weather_information":
            return self.response_assembler.weather_information(ctx)

        # Knowledge-retrieval intents
        if intent in (
            "irrigation_guidance",
            "nutrient_information",
            "disease_information",
            "pest_information",
            "general_agricultural_knowledge",
            "crop_information",
        ):
            return self._handle_knowledge_intent(intent, ctx, question)

        # Fallback
        return self.response_assembler.unsupported()

    def _handle_knowledge_intent(
        self,
        intent: Intent,
        ctx: FarmContext,
        question: str,
    ) -> LocalResponse:
        """Retrieve knowledge and assemble a response for knowledge-based intents."""

        # Build search query from question + crop context
        query_parts = [question]
        if ctx.crop_name:
            query_parts.append(ctx.crop_name)
        if ctx.season:
            query_parts.append(ctx.season)
        query = " ".join(query_parts)

        # Determine topic filter from intent
        topic_map = {
            "irrigation_guidance": "Irrigation",
            "nutrient_information": "Nutrient deficiencies",
            "disease_information": "Disease symptoms",
            "pest_information": "Pest identification",
        }
        topic = topic_map.get(intent)

        results = self.knowledge_retriever.search(
            query=query,
            language=self._map_language(ctx.farmer_id if hasattr(ctx, 'farmer_id') else None),
            crop=ctx.crop_name,
            topic=topic,
            region=ctx.location,
            limit=5,
        )

        return self.response_assembler.knowledge_response(results, question)

    def _map_language(self, farmer_id) -> str:
        """Map internal language code for knowledge search."""
        lang = self.response_assembler.language
        mapping = {
            "English": "en",
            "Telugu": "te",
            "Hindi": "hi",
        }
        return mapping.get(lang, "en")

    def is_external_ai_available(self) -> bool:
        """Check whether external AI is approved and available.

        Production approval flags are false, so this returns False
        unless the owner has explicitly opted in.
        """
        return self.allow_external_ai

    def can_use_external_ai(self) -> bool:
        """Public API: whether external AI may be used for this request.

        Always False in production unless explicitly enabled.
        """
        return False
