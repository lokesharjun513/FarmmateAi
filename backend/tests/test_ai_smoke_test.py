import pytest
from pydantic import SecretStr

from app.modules.ai_engine.providers.ai_provider import (
    AIProvider,
    AIProviderConnectionError,
    AIProviderPaymentRequiredError,
)
from scripts import ai_smoke_test

SECRET = "super-secret-key-never-print"


class FakeProvider(AIProvider):

    def __init__(self, outcome=None):
        self.outcome = outcome
        self.last_status_code = None

    async def generate(
        self,
        *,
        system_prompt,
        user_prompt,
        temperature=None,
        max_tokens=None,
    ):
        if self.outcome is not None:
            self.last_status_code = getattr(self.outcome, "status_code", None)
            raise self.outcome

        self.last_status_code = 200
        return "OK"


@pytest.fixture(autouse=True)
def safe_settings(monkeypatch):
    monkeypatch.setattr(
        ai_smoke_test.settings,
        "AI_API_URL",
        "https://provider.example/v1",
    )
    monkeypatch.setattr(ai_smoke_test.settings, "AI_MODEL", "test-model")
    monkeypatch.setattr(
        ai_smoke_test.settings,
        "AI_API_KEY",
        SecretStr(SECRET),
    )


def test_safe_hostname_reports_only_the_host():
    assert (
        ai_smoke_test.safe_hostname(
            "https://user:password@provider.example/v1/chat?x=1"
        )
        == "provider.example"
    )
    assert ai_smoke_test.safe_hostname("not a url") == "<invalid url>"


@pytest.mark.asyncio
async def test_smoke_success_output(capsys):
    code = await ai_smoke_test.run_smoke(FakeProvider())

    output = capsys.readouterr().out

    assert code == 0
    assert "Provider hostname : provider.example" in output
    assert "Configured model  : test-model" in output
    assert "API key configured: Yes" in output
    assert "HTTP status       : 200" in output
    assert "Response parsing  : OK (2 characters)" in output
    assert "Failure reason    : none" in output
    assert SECRET not in output


@pytest.mark.asyncio
async def test_smoke_payment_failure_is_friendly(capsys):
    code = await ai_smoke_test.run_smoke(
        FakeProvider(
            AIProviderPaymentRequiredError(
                "AI provider returned HTTP 402 (payment or credits required).",
                status_code=402,
            )
        )
    )

    output = capsys.readouterr().out

    assert code == 1
    assert "HTTP status       : 402" in output
    assert "Response parsing  : FAILED" in output
    assert "payment or credits" in output
    assert SECRET not in output
    assert "Bearer" not in output


@pytest.mark.asyncio
async def test_smoke_connection_failure_without_response(capsys):
    code = await ai_smoke_test.run_smoke(
        FakeProvider(AIProviderConnectionError("Unable to connect."))
    )

    output = capsys.readouterr().out

    assert code == 1
    assert "HTTP status       : no response" in output
    assert "Could not connect to the AI provider." in output
    assert SECRET not in output


@pytest.mark.asyncio
async def test_smoke_reports_missing_key(monkeypatch, capsys):
    monkeypatch.setattr(
        ai_smoke_test.settings,
        "AI_API_KEY",
        SecretStr("   "),
    )

    code = await ai_smoke_test.run_smoke(FakeProvider())

    output = capsys.readouterr().out

    assert code == 0
    assert "API key configured: No" in output
