"""Regression tests for request hardening middleware."""

from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.middleware import RequestSizeLimitMiddleware


def _app(max_bytes: int = 1024) -> FastAPI:
    app = FastAPI()

    @app.post("/echo")
    async def echo(payload: dict):
        return payload

    app.add_middleware(RequestSizeLimitMiddleware, max_bytes=max_bytes)
    return app


def test_oversized_request_is_rejected_with_413():
    client = TestClient(_app())
    response = client.post("/echo", json={"value": "x" * 2048})
    assert response.status_code == 413


def test_request_at_limit_is_allowed():
    client = TestClient(_app(max_bytes=1024))
    response = client.post("/echo", json={"value": "x" * 10})
    assert response.status_code == 200
    assert response.json() == {"value": "x" * 10}


def test_chunked_oversized_request_is_rejected():
    client = TestClient(_app())

    def chunks():
        for _ in range(64):
            yield b"x" * 64

    response = client.post(
        "/echo",
        content=chunks(),
        headers={"content-type": "application/json"},
    )
    assert response.status_code == 413
