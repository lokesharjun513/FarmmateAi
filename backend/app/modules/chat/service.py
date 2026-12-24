import time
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
from app.modules.weather.service import WeatherService
from app.shared.exceptions import FarmNotFoundError

MAX_HISTORY_MESSAGES = 20

logger = logging.getLogger(__name__)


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

        self.session_service = SessionService(
            repository=session_repository,
        )

        self.message_repository = message_repository

        self.planner = ChatPlanner()

    async def chat(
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
            raise ValueError(
                "Message cannot be empty."
            )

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

            # --- Step 5: Ask AI ---
            t0 = time.perf_counter()
            answer = await self.planner.ask(
                context=context,
                history=history,
                question=message,
            )
            t_ai = time.perf_counter() - t0

            if not answer:
                raise AIProviderError(
                    "AI returned an empty response."
                )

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
                "persistence=%.1fms refresh=%.1fms farmer_id=%s "
                "message_len=%d",
                round(t_total * 1000, 1),
                round(t_session * 1000, 1),
                round(t_history * 1000, 1),
                round(t_context * 1000, 1),
                round(t_ai * 1000, 1),
                round(t_persistence * 1000, 1),
                round(t_refresh * 1000, 1),
                current_farmer.id,
                len(message),
            )
