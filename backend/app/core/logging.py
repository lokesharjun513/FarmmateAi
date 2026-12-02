import logging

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