"""
Regression tests for health endpoints (Task 2).

Verifies:
- GET /health returns 200 with lightweight liveness info
- GET /health/ready returns database readiness status
- No sensitive configuration is exposed
"""

import asyncio
import threading

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine

from app.main import app


class TestHealthEndpoint:
    """Test the /health liveness endpoint."""

    def test_health_returns_200(self):
        client = TestClient(app)
        response = client.get("/health")
        assert response.status_code == 200

    def test_health_returns_healthy_status(self):
        client = TestClient(app)
        data = client.get("/health").json()
        assert data["status"] == "healthy"
        assert data["application"] == "FarmMate AI"

    def test_health_does_not_expose_environment(self):
        """Health endpoint should not expose APP_ENV or other config."""
        client = TestClient(app)
        data = client.get("/health").json()
        assert "environment" not in data
        assert "database" not in data
        assert "DATABASE_URL" not in str(data)
        assert "AI_API_KEY" not in str(data)


class TestHealthReadyEndpoint:
    """Test the /health/ready database readiness endpoint."""

    @pytest.fixture(autouse=True)
    def isolated_database(self, monkeypatch):
        engine = create_engine("sqlite://")
        monkeypatch.setattr("app.main.engine", engine)
        yield engine
        engine.dispose()

    @pytest.mark.asyncio
    async def test_unavailable_database_does_not_block_loop_or_leak_details(
        self, isolated_database, monkeypatch
    ):
        from app.main import health_ready

        threads = []

        def unavailable():
            threads.append(threading.get_ident())
            raise RuntimeError("private connection details")

        monkeypatch.setattr(isolated_database, "connect", unavailable)
        response = await asyncio.wait_for(health_ready(), timeout=2)
        assert threads and threads[0] != threading.get_ident()
        assert response.status_code == 503
        assert b"private" not in response.body

    def test_health_ready_returns_200(self):
        client = TestClient(app)
        response = client.get("/health/ready")
        assert response.status_code == 200

    def test_health_ready_returns_database_status(self):
        client = TestClient(app)
        data = client.get("/health/ready").json()
        assert "status" in data
        assert "database" in data

    def test_health_ready_does_not_expose_connection_details(self):
        """Readiness check should not leak DB credentials or host."""
        client = TestClient(app)
        data = client.get("/health/ready").json()
        data_str = str(data)
        assert "DATABASE_URL" not in data_str
        assert "postgresql" not in data_str
        assert "supabase" not in data_str.lower()
        assert "localhost" not in data_str


class TestRootEndpoint:
    """Test the root / endpoint (existing health)."""

    def test_root_returns_200(self):
        client = TestClient(app)
        response = client.get("/")
        assert response.status_code == 200

    def test_root_returns_status(self):
        client = TestClient(app)
        data = client.get("/").json()
        assert data["status"] == "healthy"
