from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest

from app.modules.scheduler import jobs


def _make_settings():
    return SimpleNamespace(
        is_local_test=False,
        APP_ENV="production",
        SCHEDULER_ENABLED=True,
    )


# ============================================================
# START SCHEDULER
# ============================================================


def test_start_scheduler(monkeypatch):
    mock_dispatcher = MagicMock()
    mock_dispatcher.running = False

    monkeypatch.setattr(jobs, "settings", _make_settings())
    monkeypatch.setattr(jobs, "Dispatcher", MagicMock(return_value=mock_dispatcher))
    monkeypatch.setattr(jobs, "_dispatcher", mock_dispatcher)

    jobs.start_scheduler()

    mock_dispatcher.start.assert_called_once()


def test_start_scheduler_does_not_start_duplicate(monkeypatch):
    mock_dispatcher = MagicMock()
    mock_dispatcher.running = True

    monkeypatch.setattr(jobs, "settings", _make_settings())
    monkeypatch.setattr(jobs, "Dispatcher", MagicMock(return_value=mock_dispatcher))
    monkeypatch.setattr(jobs, "_dispatcher", mock_dispatcher)

    jobs.start_scheduler()

    mock_dispatcher.start.assert_not_called()


def test_start_scheduler_noop_in_test_env(monkeypatch):
    """Scheduler is a no-op when APP_ENV=testing."""
    monkeypatch.setattr(jobs, "settings", SimpleNamespace(
        is_local_test=True, APP_ENV="testing", SCHEDULER_ENABLED=False)
    )
    monkeypatch.setattr(jobs, "Dispatcher", MagicMock())

    jobs.start_scheduler()
    jobs.Dispatcher.assert_not_called()


def test_stop_scheduler(monkeypatch):
    mock_dispatcher = MagicMock()
    mock_dispatcher.running = True
    jobs._dispatcher = mock_dispatcher

    jobs.stop_scheduler()

    mock_dispatcher.stop.assert_called_once()


def test_stop_scheduler_not_running(monkeypatch):
    jobs._dispatcher = None

    jobs.stop_scheduler()  # Should not raise.
