from app.modules.ai_engine.context import AIContext
from app.modules.ai_engine.providers.ai_provider import AIProvider, AIProviderError
from app.modules.chat.language import response_language
from app.modules.chat.prompts import (
    chat_system_prompt,
    chat_user_prompt,
)


class ChatPlanner:

    def __init__(self):
        self.provider = AIProvider()

    async def ask(
        self,
        *,
        context: AIContext,
        history: str,
        question: str,
        language: str | None = None,
    ) -> str:
        """
        Generate AI response using
        FarmMate chat context.
        """

        language = response_language(question, language or context.language)
        system_prompt = chat_system_prompt(language)

        user_prompt = chat_user_prompt(
            context=context,
            history=history,
            question=question,
            language=language,
        )

        try:
            response = await self.provider.generate(
                system_prompt=system_prompt,
                user_prompt=user_prompt,
                language=language,
            )
        except AIProviderError as exc:
            exc.language=language
            raise

        return response.strip()
