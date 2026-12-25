"""Hybrid chat service for Hybrid Intelligence V1.

Wraps the existing ChatService and provides local-first AI responses
when external AI providers are not approved or available.
External AI is never used for raw farmer questions unless explicitly
permitted (production approval flags are false).
"""

from __future__ import annotations

import logging
from typing import Any
from uuid import UUID

from app.modules.ai_gateway.errors import GatewayError
from app.modules.chat.language import normalize_language
from app.modules.chat.message_repository import MessageRepository
from app.modules.chat.session_repository import SessionRepository
from app.modules.chat.schemas import ChatRequest
from app.modules.chat.session_service import SessionService
from app.modules.farmer.models import Farmer
from app.modules.hybrid_intelligence.farm_resolver import FarmResolver
from app.modules.hybrid_intelligence.intent_classifier import (
    Intent,
    classify_intent,
    needs_clarification,
)
from app.modules.hybrid_intelligence.knowledge_retriever import KnowledgeRetriever
from app.modules.hybrid_intelligence.orchestrator import HybridOrchestrator
from app.modules.hybrid_intelligence.response_assembler import (
    LocalResponse,
    ResponseAssembler,
)

logger = logging.getLogger(__name__)


class HybridChatService:
    """Chat service that prefers local hybrid intelligence.

    External AI is only used when explicitly permitted. Production
    approval flags are false, so local responses are the default.
    """

    def __init__(
        self,
        *,
        chat_service: Any,
        farm_resolver: FarmResolver,
        knowledge_retriever: KnowledgeRetriever,
        response_assembler: ResponseAssembler,
        allow_external_ai: bool = False,
    ):
        self.chat_service = chat_service
        self.farm_resolver = farm_resolver
        self.knowledge_retriever = knowledge_retriever
        self.response_assembler = response_assembler
        self.allow_external_ai = allow_external_ai

        self.orchestrator = HybridOrchestrator(
            farm_resolver=farm_resolver,
            knowledge_retriever=knowledge_retriever,
            response_assembler=response_assembler,
            allow_external_ai=allow_external_ai,
        )

    async def chat(
        self,
        *,
        current_farmer: Farmer,
        message: str,
        farm_id: UUID | None = None,
        language: str | None = None,
    ) -> str:
        """Handle a chat message through the hybrid pipeline.

        1. Try local hybrid intelligence first
        2. If local cannot answer and external AI is permitted, fall
           back to external AI (only with minimized data through the
           privacy gateway)
        3. Otherwise return a graceful limited-capability response
        """
        # Normalize language
        resolved_language = normalize_language(language) or "English"
        if resolved_language not in ("English", "Telugu", "Hindi"):
            resolved_language = "English"

        # Step 1: Try local hybrid intelligence
        hybrid_result = await self.orchestrator.handle(
            question=message,
            farm_id=str(farm_id) if farm_id else None,
            language=resolved_language,
        )

        # If local response is sufficient, return it
        if hybrid_result.source in ("local", "clarification"):
            return hybrid_result.response.text

        # Local returned insufficient - try external AI only if permitted
        if self.allow_external_ai and hybrid_result.intent != "unsupported":
            try:
                return await self._try_external_ai(
                    current_farmer=current_farmer,
                    message=message,
                    farm_id=farm_id,
                    language=resolved_language,
                    local_response=hybrid_result.response,
                )
            except GatewayError as exc:
                logger.warning(
                    "External AI unavailable, falling back to local response: %s",
                    exc.category,
                )
                return hybrid_result.response.text

        # Return local response (may be limited capability)
        return hybrid_result.response.text

    async def _try_external_ai(
        self,
        *,
        current_farmer: Farmer,
        message: str,
        farm_id: UUID | None,
        language: str,
        local_response: LocalResponse,
    ) -> str:
        """Attempt external AI through the privacy gateway.

        Only called when explicitly permitted. The privacy gateway
        sanitizes all outbound data before transmission.
        """
        # Delegate to the existing ChatService which uses the privacy
        # gateway and structured error handling
        return await self.chat_service.chat(
            current_farmer=current_farmer,
            message=message,
            farm_id=farm_id,
            language=language,
        )
