import logging
import re
from urllib.parse import urlparse, urlsplit, parse_qs

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(name)s | %(message)s",
)

# httpx logs every request URL at INFO — including query strings,
# which would leak API keys (e.g. WEATHERAPI_API_KEY). Silence the
# httpx/httpcore loggers so outbound request URLs never reach logs.
logging.getLogger("httpx").setLevel(logging.WARNING)
logging.getLogger("httpcore").setLevel(logging.WARNING)

logger = logging.getLogger("farmmate")

# ---------------------------------------------------------------------------
# Sensitive query parameter names that must never be logged in URLs.
# ---------------------------------------------------------------------------
SENSITIVE_QUERY_PARAMS = {
    "password",
    "password_hash",
    "otp",
    "otp_code",
    "token",
    "access_token",
    "refresh_token",
    "id_token",
    "jwt",
    "secret",
    "api_key",
    "api_secret",
    "email",
    "mobile",
    "phone",
    "latitude",
    "longitude",
    "lat",
    "lon",
    "lng",
    "location",
    "place",
    "address",
    "q",
    "query",
    "search",
    "fid",
    "device_token",
    "session_id",
    "authorization",
    "cookie",
}

# Backwards-compatible private alias.
_SENSITIVE_QUERY_PARAMS = SENSITIVE_QUERY_PARAMS


def _safe_query(query: str) -> str:
    params = parse_qs(query, keep_blank_values=True)
    safe_parts = []
    for key, values in params.items():
        if key.lower() in SENSITIVE_QUERY_PARAMS:
            safe_parts.append(f"{key}=[REDACTED]")
        else:
            for value in values:
                safe_parts.append(f"{key}={value}")
    return "&".join(safe_parts)


def sanitize_query_params(url: str) -> str:
    """Return a URL with sensitive query parameters redacted.

    Only the parameter *values* for known-sensitive keys are replaced
    with ``[REDACTED]``. The URL structure, path, and non-sensitive
    query parameters are preserved. Relative request targets
    (``/path?query``) keep their relative form.
    """
    url_str = str(url)
    parsed = urlparse(url_str)
    if not parsed.query:
        return url_str
    query = _safe_query(parsed.query)
    prefix = (
        f"{parsed.scheme}://{parsed.netloc}"
        if parsed.scheme or parsed.netloc
        else ""
    )
    return f"{prefix}{parsed.path}?{query}" if query else f"{prefix}{parsed.path}"


# ---------------------------------------------------------------------------
# Uvicorn access log formatter that redacts sensitive query parameters.
# ---------------------------------------------------------------------------

# Uvicorn's default access record is:
#   '%s - "%s %s HTTP/%s" %d'
#   (client_addr, method, full_path, http_version, status_code)
# so the request line is embedded inside a larger message. Match the
# request target anywhere in the message instead of assuming the whole
# message is "METHOD PATH PROTOCOL".
_HTTP_REQUEST_LINE_RE = re.compile(
    r"(?P<method>[A-Z]{3,10}) (?P<target>\S+) HTTP/(?P<version>\d+(?:\.\d+)?)"
)

# Fallback: redact any remaining "key=value" pair for a sensitive key.
_SENSITIVE_PAIR_RE = re.compile(
    r"(?i)\b(?P<key>"
    + "|".join(
        re.escape(key)
        for key in sorted(SENSITIVE_QUERY_PARAMS, key=len, reverse=True)
    )
    + r")=[^&\s\"']+"
)

# Credentials embedded in a URL: keep only scheme/host/port/database.
_DATABASE_URL_RE = re.compile(
    r"(?i)\b(?P<scheme>postgres(?:ql)?(?:\+\w+)?|mysql(?:\+\w+)?"
    r"|mssql(?:\+\w+)?|redis(?:\+\w+)?)://[^\s\"'<>]+"
)

# "Bearer <token>" / "Basic <credentials>" never reach a log.
_AUTH_HEADER_RE = re.compile(
    r"(?i)\b(?P<scheme>bearer|basic)\s+[A-Za-z0-9._~+/=-]+"
)

_SECRET_PAIR_RE = re.compile(
    r"(?i)\b(?P<key>password|passwd|pwd|secret|api_key|apikey|token"
    r"|access_token|refresh_token|client_secret)=[^&\s\"']+"
)


def redact_database_url(url: str) -> str:
    """Return a database URL without user, password or query string.

    Unknown/unparseable values are replaced entirely rather than echoed.
    """
    try:
        parts = urlsplit(str(url))
        host = parts.hostname or ""
        port = f":{parts.port}" if parts.port else ""
        database = (parts.path or "").lstrip("/")
        scheme = parts.scheme or "database"
    except (ValueError, TypeError):
        return "[REDACTED DATABASE URL]"

    if not host:
        return f"{scheme}:///{database}" if database else f"{scheme}://"

    return f"{scheme}://{host}{port}/{database}"


def redact_sensitive_text(text: str) -> str:
    """Best-effort redaction of secrets embedded in arbitrary log text."""
    value = str(text)

    value = _DATABASE_URL_RE.sub(
        lambda match: redact_database_url(match.group(0)),
        value,
    )
    value = _AUTH_HEADER_RE.sub(
        lambda match: f"{match.group('scheme')} [REDACTED]",
        value,
    )
    value = _SECRET_PAIR_RE.sub(
        lambda match: f"{match.group('key')}=[REDACTED]",
        value,
    )

    if "?" in value:
        try:
            value = sanitize_query_params(value)
        except ValueError:
            pass

    return value


class SensitiveLogFilter(logging.Filter):
    """Redact secrets from a record before any formatter sees it.

    Works independently of the handler formatter, so it survives Uvicorn
    reconfiguring its logging after the application is imported.
    """

    def filter(self, record: logging.LogRecord) -> bool:
        try:
            if isinstance(record.msg, str):
                record.msg = redact_sensitive_text(record.msg)
            if isinstance(record.args, tuple):
                record.args = tuple(
                    redact_sensitive_text(arg)
                    if isinstance(arg, str)
                    else arg
                    for arg in record.args
                )
            elif isinstance(record.args, dict):
                record.args = {
                    key: (
                        redact_sensitive_text(value)
                        if isinstance(value, str)
                        else value
                    )
                    for key, value in record.args.items()
                }
            # Formatters append the traceback after the message, so
            # redact it here (pre-populating exc_text) as well.
            if record.exc_info and not record.exc_text:
                record.exc_text = redact_sensitive_text(
                    logging.Formatter().formatException(record.exc_info)
                )
        except Exception:  # noqa: BLE001 - logging must never break
            pass
        return True


_FILTERED_LOGGERS = (
    "uvicorn.access",
    "uvicorn.error",
    "farmmate",
)


def install_log_privacy_filters() -> None:
    """Install the redaction filter on loggers and root handlers.

    Idempotent. Called at import and again from application startup so it
    is applied after Uvicorn has configured its logging.
    """
    for name in _FILTERED_LOGGERS:
        target = logging.getLogger(name)
        if not any(
            isinstance(item, SensitiveLogFilter) for item in target.filters
        ):
            target.addFilter(SensitiveLogFilter())

    for handler in logging.getLogger().handlers:
        if not any(
            isinstance(item, SensitiveLogFilter) for item in handler.filters
        ):
            handler.addFilter(SensitiveLogFilter())


install_log_privacy_filters()


class SafeAccessFormatter(logging.Formatter):
    """Access log formatter that redacts sensitive query parameters.

    Works with Uvicorn's built-in access log format as well as plain
    ``METHOD PATH PROTOCOL`` messages. Non-sensitive content (client
    address, path, status, timings) is preserved.
    """

    def formatMessage(self, record: logging.LogRecord) -> str:
        msg = record.getMessage()

        match = _HTTP_REQUEST_LINE_RE.search(msg)
        if match:
            target = match.group("target")
            safe_target = sanitize_query_params(target)
            msg = (
                msg[: match.start("target")]
                + safe_target
                + msg[match.end("target") :]
            )

        # Catch sensitive key=value pairs that were not part of a
        # recognizable request line (e.g. exception messages).
        return _SENSITIVE_PAIR_RE.sub(
            lambda m: f"{m.group('key')}=[REDACTED]",
            msg,
        )


# Silence SQLAlchemy's default logging to prevent duplicate/sensitive output.
logging.getLogger("sqlalchemy.engine").setLevel(logging.WARNING)
logging.getLogger("sqlalchemy.pool").setLevel(logging.WARNING)
logging.getLogger("sqlalchemy.dialects").setLevel(logging.WARNING)
logging.getLogger("sqlalchemy.orm").setLevel(logging.WARNING)
