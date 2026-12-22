import time
import uuid

from fastapi import HTTPException, Request, status
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from app.core.logging import (
    SENSITIVE_QUERY_PARAMS,
    logger,
    sanitize_query_params,
)

# Kept for backward compatibility with existing imports/tests.
_SENSITIVE_QUERY_PARAMS = SENSITIVE_QUERY_PARAMS


class RequestSizeLimitMiddleware:
    """Reject request bodies larger than ``max_bytes``.

    Enforced from the Content-Length header when present, and by
    counting streamed bytes for chunked uploads.
    """

    def __init__(self, app, max_bytes: int) -> None:
        self.app = app
        self.max_bytes = max_bytes

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        content_length: int | None = None
        for name, value in scope.get("headers", []):
            if name == b"content-length":
                try:
                    content_length = int(value)
                except ValueError:
                    content_length = -1
                break

        if content_length is not None and (
            content_length < 0 or content_length > self.max_bytes
        ):
            response = JSONResponse(
                {"detail": "Request body too large."},
                status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            )
            await response(scope, receive, send)
            return

        received = 0

        async def limited_receive():
            nonlocal received
            message = await receive()
            if message["type"] == "http.request":
                received += len(message.get("body", b""))
                if received > self.max_bytes:
                    raise HTTPException(
                        status_code=status.HTTP_413_CONTENT_TOO_LARGE,
                        detail="Request body too large.",
                    )
            return message

        await self.app(scope, limited_receive, send)


def _sanitize_path_with_query(url) -> str:
    """Return the path with sensitive query parameters redacted."""
    return sanitize_query_params(url)


class RequestLoggingMiddleware(BaseHTTPMiddleware):

    async def dispatch(
        self,
        request: Request,
        call_next,
    ):

        request_id = str(uuid.uuid4())
        request.state.request_id = request_id

        start = time.perf_counter()

        safe_path = sanitize_query_params(str(request.url))

        logger.info(
            "[%s] %s %s",
            request_id,
            request.method,
            safe_path,
        )

        try:

            response = await call_next(request)

        except Exception:

            duration = round(
                (time.perf_counter() - start) * 1000,
                2,
            )

            logger.exception(
                "[%s] %s %s FAILED (%sms)",
                request_id,
                request.method,
                safe_path,
                duration,
            )

            raise

        duration = round(
            (time.perf_counter() - start) * 1000,
            2,
        )

        logger.info(
            "[%s] %s %s %s (%sms)",
            request_id,
            request.method,
            safe_path,
            response.status_code,
            duration,
        )

        response.headers["X-Request-ID"] = request_id

        return response
