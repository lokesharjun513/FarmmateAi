import logging
from types import SimpleNamespace
from uuid import uuid4

import pytest

from app.modules.chat.service import ChatService


class FakeContextBuilder:
    async def build(self, farmer):
        return SimpleNamespace()


class FakeSessionService:
    def __init__(self):
        self.refresh_count = 0

    def get_or_create_session(self, farmer):
        return SimpleNamespace(id=uuid4())

    def refresh_session(self, session):
        self.refresh_count += 1
        return session


class FakeMessageRepository:
    def __init__(self):
        self.user_messages = []
        self.assistant_messages = []

    def get_recent_messages(self, session_id, limit):
        return []

    def create_user_message(self, *, session_id, content):
        self.user_messages.append(content)

    def create_assistant_message(self, *, session_id, content):
        self.assistant_messages.append(content)


class FakePlanner:
    async def ask(self, *, context, history, question):
        return "SENSITIVE-ASSISTANT-ANSWER"


@pytest.mark.asyncio
async def test_chat_logs_step_timings_without_message_content(caplog):
    service = ChatService.__new__(ChatService)
    service.context_builder = FakeContextBuilder()
    service.session_service = FakeSessionService()
    service.message_repository = FakeMessageRepository()
    service.planner = FakePlanner()

    farmer = SimpleNamespace(id=uuid4())
    secret_message = "SENSITIVE-FARMER-QUESTION"

    with caplog.at_level(logging.INFO, logger="app.modules.chat.service"):
        answer = await service.chat(
            current_farmer=farmer,
            message=secret_message,
        )

    assert answer == "SENSITIVE-ASSISTANT-ANSWER"
    messages = "\n".join(record.getMessage() for record in caplog.records)

    assert "ask_fm performance:" in messages
    for field in (
        "total=",
        "session=",
        "history=",
        "context=",
        "ai=",
        "persistence=",
        "refresh=",
    ):
        assert field in messages

    assert f"farmer_id={farmer.id}" in messages
    assert f"message_len={len(secret_message)}" in messages
    assert secret_message not in messages
    assert "SENSITIVE-ASSISTANT-ANSWER" not in messages
