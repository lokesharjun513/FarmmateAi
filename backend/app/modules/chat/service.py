import time
import asyncio
import hashlib
import logging
from uuid import UUID

from app.modules.activity.repository import ActivityRepository
from app.modules.ai_engine.context_builder import AIContextBuilder
from app.modules.ai_engine.providers.ai_provider import AIProviderError
from app.modules.chat.chat_planner import ChatPlanner
from app.modules.chat.language import Language
from app.modules.chat.message_repository import MessageRepository
from app.modules.chat.session_repository import SessionRepository
from app.modules.chat.session_service import SessionService
from app.modules.crop_season.repository import CropSeasonRepository
from app.modules.farm.repository import FarmRepository
from app.modules.farmer.models import Farmer
from app.modules.hybrid_intelligence.farm_resolver import FarmResolver
from app.modules.hybrid_intelligence.knowledge_retriever import KnowledgeRetriever
from app.modules.hybrid_intelligence.orchestrator import HybridOrchestrator
from app.modules.hybrid_intelligence.response_assembler import ResponseAssembler
from app.modules.hybrid_intelligence.service import HybridChatService
from app.modules.weather.service import WeatherService
from app.shared.exceptions import FarmNotFoundError

MAX_HISTORY_MESSAGES = 20

logger = logging.getLogger(__name__)

# Coalesce simultaneous retransmissions only within the authenticated scope.
_pending: dict[tuple, asyncio.Future] = {}


class ChatService:
    def __init__(
        self,
        *,
        farm_repository: FarmRepository,
        crop_repository: CropSeasonRepository,
        activity_repository: ActivityRepository,
        session_repository: SessionRepository,
        message_repository: MessageRepository,
        weather_service: WeatherService,
    ):
        self.context_builder = AIContextBuilder(
            farm_repository=farm_repository,
            crop_repository=crop_repository,
            activity_repository=activity_repository,
            weather_service=weather_service,
        )

        self.farm_repository = farm_repository
        self.crop_repository = crop_repository
        self.activity_repository = activity_repository
        self.weather_service = weather_service

        self.session_service = SessionService(
            repository=session_repository,
        )

        self.message_repository = message_repository

        self.planner = ChatPlanner()

    def _build_hybrid(self, db_session, farmer: Farmer, language: str = "English"):
        """Build a per-request hybrid service bound to the current session
        and farmer. External AI is disabled; local intelligence handles
        requests when providers are unavailable.

        Returns None if db_session is not available (e.g., in tests
        using fake repositories without a real database session).
        """
        if db_session is None:
            return None
        return HybridChatService(
            chat_service=self,
            farm_resolver=FarmResolver(
                session=db_session,
                farmer=farmer,
                farm_repository=getattr(self, "farm_repository", None),
                crop_repository=getattr(self, "crop_repository", None),
                activity_repository=getattr(self, "activity_repository", None),
                weather_service=getattr(self, "weather_service", None),
            ),
            knowledge_retriever=KnowledgeRetriever(session=db_session),
            response_assembler=ResponseAssembler(language=language),
            allow_external_ai=False,
        )

    async def chat(
        self,
        *,
        current_farmer: Farmer,
        message: str,
        farm_id: UUID | None = None,
        language: Language | None = None,
    ) -> str:
        key = (
            current_farmer.id,
            farm_id,
            language,
            hashlib.sha256(message.strip().encode()).digest(),
        )
        if key in _pending:
            if isinstance(self.message_repository, MessageRepository):
                self.message_repository.db.commit()
            return await asyncio.shield(_pending[key])
        task = asyncio.create_task(
            self._exchange(
                current_farmer=current_farmer,
                message=message,
                farm_id=farm_id,
                language=language,
            )
        )
        _pending[key] = task
        try:
            return await task
        finally:
            _pending.pop(key, None)

    async def _exchange(
        self,
        *,
        current_farmer: Farmer,
        message: str,
        farm_id: UUID | None = None,
        language: Language | None = None,
    ) -> str:
        """
        Complete Ask FM workflow.

        1. Get/Create session
        2. Load previous conversation
        3. Save farmer message
        4. Build farm context
        5. Ask AI
        6. Save AI response
        7. Refresh session timeout

        Performance instrumentation: each step is timed with a monotonic
        clock and logged at INFO level (no sensitive content is logged).
        """
        t_total = time.perf_counter()

        message = message.strip()

        if not message:
            raise ValueError("Message cannot be empty.")

        # The selected farm must belong to the authenticated farmer. The
        # client-provided id is never trusted for ownership.
        farm = None

        if farm_id is not None:
            farm = self.farm_repository.get_by_id_and_farmer(
                farm_id=farm_id,
                farmer_id=current_farmer.id,
            )

            if farm is None:
                raise FarmNotFoundError()

        # Initialize all timing variables to avoid UnboundLocalError
        # in the finally block when an exception occurs early.
        t_session = t_history = t_context = t_ai = t_persistence = t_refresh = 0.0

        # --- Step 1: Get/Create session ---
        t0 = time.perf_counter()
        session = self.session_service.get_or_create_session(
            current_farmer,
        )
        t_session = time.perf_counter() - t0

        # --- Step 2: Load previous conversation ---
        t0 = time.perf_counter()
        chat_messages = self.message_repository.get_recent_messages(
            session.id,
            limit=MAX_HISTORY_MESSAGES,
        )
        t_history = time.perf_counter() - t0

        history = "\n".join(
            f"{chat_message.role.value}: {chat_message.content}"
            for chat_message in chat_messages
        )

        try:
            # --- Step 4: Build farm context ---
            t0 = time.perf_counter()
            context = (
                await self.context_builder.build(
                    current_farmer,
                    farm_id=farm.id,
                )
                if farm is not None
                else await self.context_builder.build(current_farmer)
            )
            if language is not None:
                # The builder creates a fresh context per exchange. Never mutate Farmer.
                context = context.model_copy(update={"language": language})
            t_context = time.perf_counter() - t0

            # --- Step 5: Ask AI (local-first, external only if permitted) ---
            if isinstance(self.message_repository, MessageRepository):
                self.message_repository.db.commit()
            t0 = time.perf_counter()

            answer = None

            # Local intelligence runs first with only local database data
            # and verified knowledge base articles. Private farmer data
            # never leaves the system.
            db_session = (
                self.message_repository.db
                if isinstance(self.message_repository, MessageRepository)
                else None
            )
            hybrid = self._build_hybrid(
                db_session, current_farmer, language
            )
            if hybrid is not None:
                hybrid_result = await hybrid.orchestrator.handle(
                    question=message,
                    farm_id=str(farm_id) if farm_id else None,
                    language=language,
                )
                answer = hybrid_result.response.text
                source = hybrid_result.source
                t_ai = time.perf_counter() - t0

                # External AI is used only when explicitly permitted AND local
                # intelligence returns insufficient results. Both external
                # providers are disabled in production, so this path is never
                # taken for real farmer traffic.
                if (
                    source == "insufficient"
                    and hybrid.allow_external_ai
                    and hybrid_result.intent != "unsupported"
                ):
                    try:
                        external_answer = await self.planner.ask(
                            context=context,
                            history=history,
                            question=message,
                        )
                        if external_answer:
                            answer = external_answer
                            t_ai = time.perf_counter() - t0
                    except AIProviderError:
                        # External AI also failed; keep the local response.
                        pass
            else:
                # No DB session available (e.g., tests with fake repositories
                # without a real database session). Fall back to the external
                # AI planner. If that also fails, return a graceful local
                # greeting instead of surfacing an error to the farmer.
                try:
                    external_answer = await self.planner.ask(
                        context=context,
                        history=history,
                        question=message,
                    )
                    if external_answer:
                        answer = external_answer
                        t_ai = time.perf_counter() - t0
                except AIProviderError:
                    # External AI unavailable; return a graceful limited
                    # capability response rather than surfacing an error.
                    answer = ResponseAssembler(language="English").greeting().text

            if not answer:
                raise AIProviderError("AI returned an empty response.")

            # --- Step 3 & 6: Save messages (user + assistant) ---
            t0 = time.perf_counter()
            create_exchange = getattr(
                self.message_repository,
                "create_exchange",
                None,
            )

            if callable(create_exchange):
                create_exchange(
                    session_id=session.id,
                    user_content=message,
                    assistant_content=answer,
                )
            else:
                self.message_repository.create_user_message(
                    session_id=session.id,
                    content=message,
                )
                self.message_repository.create_assistant_message(
                    session_id=session.id,
                    content=answer,
                )
            t_persistence = time.perf_counter() - t0

            return answer

        finally:
            # --- Step 7: Refresh session timeout ---
            t0 = time.perf_counter()
            self.session_service.refresh_session(
                session,
            )
            t_refresh = time.perf_counter() - t0

            t_total = time.perf_counter() - t_total

            logger.info(
                "ask_fm performance: total=%.1fms session=%.1fms "
                "history=%.1fms context=%.1fms ai=%.1fms "
                "persistence=%.1fms refresh=%.1fms "
                "message_len=%d",
                round(t_total * 1000, 1),
                round(t_session * 1000, 1),
                round(t_history * 1000, 1),
                round(t_context * 1000, 1),
                round(t_ai * 1000, 1),
                round(t_persistence * 1000, 1),
                round(t_refresh * 1000, 1),
                len(message),
            )
