"""Professional startup banner for the FarmMate AI backend.

The banner is a terminal-only convenience: it never gates startup and it
never prints credentials, database URLs or session secrets. Everything it
shows is derived from the current settings, the running server arguments and
an optional lightweight database probe.
"""

from __future__ import annotations

import asyncio
import ipaddress
import logging
import os
import socket
import sys
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from urllib.parse import urlsplit, urlunsplit

from sqlalchemy import text
from sqlalchemy.engine import Engine

from app.core.config import settings

DEFAULT_PORT = 8000

_ADMIN_MFA_COLUMNS = (
    "totp_secret_encrypted",
    "totp_confirmed_at",
    "totp_last_used_step",
)

# ANSI styles (kept dependency-free).
_RESET = "\033[0m"
_BOLD = "\033[1m"
_DIM = "\033[2m"
_RED = "\033[31m"
_GREEN = "\033[32m"
_YELLOW = "\033[33m"
_BLUE = "\033[34m"
_CYAN = "\033[36m"


# ---------------------------------------------------------------------------
# Server arguments
# ---------------------------------------------------------------------------


def _coerce_port(value: object) -> int | None:
    try:
        port = int(str(value))
    except (TypeError, ValueError):
        return None
    return port if 0 < port < 65536 else None


def resolve_server_port(
    argv: Sequence[str] | None = None,
    environ: Mapping[str, str] | None = None,
    default: int = DEFAULT_PORT,
) -> int:
    """Resolve the port the current server process actually listens on.

    Uvicorn accepts ``--port`` on the command line; deployments such as
    Render provide ``PORT`` in the environment. Falls back to 8000.
    """
    args = list(sys.argv[1:] if argv is None else argv)
    env = os.environ if environ is None else environ

    for index, arg in enumerate(args):
        if arg == "--port" and index + 1 < len(args):
            port = _coerce_port(args[index + 1])
            if port is not None:
                return port
        elif arg.startswith("--port="):
            port = _coerce_port(arg.split("=", 1)[1])
            if port is not None:
                return port

    port = _coerce_port(env.get("PORT"))
    return port if port is not None else default


# ---------------------------------------------------------------------------
# LAN address detection
# ---------------------------------------------------------------------------


def _usable_ipv4(value: str | None) -> bool:
    if not value:
        return False
    try:
        address = ipaddress.IPv4Address(value)
    except ipaddress.AddressValueError:
        return False
    return not (
        address.is_loopback
        or address.is_unspecified
        or address.is_link_local
        or address.is_multicast
    )


def _probe_udp_ipv4() -> str | None:
    """Ask the routing table which source address reaches the internet.

    A UDP ``connect`` sends no packets; it only resolves the local route.
    """
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("8.8.8.8", 80))
            return sock.getsockname()[0]
    except OSError:
        return None


def _probe_hostname_ipv4() -> str | None:
    try:
        infos = socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET)
    except OSError:
        return None
    for info in infos:
        candidate = info[4][0]
        if _usable_ipv4(candidate):
            return candidate
    return None


def detect_lan_ipv4() -> str | None:
    """Return the active LAN IPv4 address, or None when unavailable."""
    for candidate in (_probe_udp_ipv4(), _probe_hostname_ipv4()):
        if _usable_ipv4(candidate):
            return candidate
    return None


# ---------------------------------------------------------------------------
# URL rendering
# ---------------------------------------------------------------------------


def redact_url(url: str) -> str:
    """Strip credentials, query string and fragment from a URL.

    The banner only builds URLs from an IP and port, but this keeps a
    future caller from accidentally printing a token or password.
    """
    parts = urlsplit(str(url))
    host = parts.hostname or ""
    if ":" in host and not host.startswith("["):
        host = f"[{host}]"
    try:
        port = parts.port
    except ValueError:
        port = None
    netloc = f"{host}:{port}" if port else host
    return urlunsplit((parts.scheme, netloc, parts.path, "", ""))


def _base_url(host: str, port: int) -> str:
    return redact_url(f"http://{host}:{port}")


# ---------------------------------------------------------------------------
# Banner model
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class BannerContext:
    app_name: str
    version: str
    environment: str
    port: int
    lan_ip: str | None
    database: str
    scheduler: str
    admin_portal: str
    admin_schema_pending: bool = False
    docs_enabled: bool = True


def scheduler_status() -> str:
    if not settings.SCHEDULER_ENABLED:
        return "Disabled"
    if settings.is_local_test or settings.APP_ENV in ("testing", "development"):
        return "Disabled (non-production)"
    return "Enabled"


def admin_portal_status() -> str:
    return "Enabled" if settings.ADMIN_ENABLED else "Disabled"


def supports_color(
    stream: object | None = None,
    environ: Mapping[str, str] | None = None,
) -> bool:
    env = os.environ if environ is None else environ
    if "NO_COLOR" in env:
        return False
    if str(env.get("FORCE_COLOR", "")).lower() in ("1", "true", "yes"):
        return True
    target = stream if stream is not None else sys.stdout
    return bool(getattr(target, "isatty", lambda: False)())


def _status_color(status: str) -> str:
    lowered = status.lower()
    if lowered.startswith(("connected", "enabled")):
        return _GREEN
    if lowered.startswith(("unavailable", "failed", "error")):
        return _RED
    if lowered.startswith("skipped"):
        return _DIM
    return _YELLOW


def _paint(value: str, code: str, color: bool) -> str:
    return f"{code}{value}{_RESET}" if color else value


def _padded(value: str, width: int, code: str, color: bool) -> str:
    return _paint(value.ljust(width), code, color)


def build_banner(context: BannerContext, *, color: bool = False) -> str:
    """Render the banner as plain text, optionally with ANSI colors."""
    local = _base_url("127.0.0.1", context.port)
    lan = _base_url(context.lan_ip, context.port) if context.lan_ip else None

    rows: list[tuple[str, str, str | None]] = [
        ("Backend API", local, lan),
    ]
    if context.docs_enabled:
        rows.extend(
            [
                ("Swagger UI", f"{local}/docs", f"{lan}/docs" if lan else None),
                ("ReDoc", f"{local}/redoc", f"{lan}/redoc" if lan else None),
            ]
        )
    if context.admin_portal.lower().startswith("enabled"):
        rows.extend(
            [
                ("Admin Portal", f"{local}/admin", f"{lan}/admin" if lan else None),
                (
                    "Admin Login",
                    f"{local}/admin/login",
                    f"{lan}/admin/login" if lan else None,
                ),
            ]
        )
    rows.extend(
        [
            ("Health", f"{local}/health", f"{lan}/health" if lan else None),
            (
                "Readiness",
                f"{local}/health/ready",
                f"{lan}/health/ready" if lan else None,
            ),
        ]
    )

    headers = ("Endpoint", "Local", "LAN") if lan else ("Endpoint", "Local")
    label_width = max(len(headers[0]), *(len(row[0]) for row in rows))
    local_width = max(len(headers[1]), *(len(row[1]) for row in rows))
    lan_width = max(len(headers[2]), *(len(row[2] or "") for row in rows)) if lan else 0

    status_rows = [
        ("Environment", context.environment, _CYAN),
        ("Database", context.database, _status_color(context.database)),
        ("Scheduler", context.scheduler, _status_color(context.scheduler)),
        ("Admin Portal", context.admin_portal, _status_color(context.admin_portal)),
    ]
    status_width = max(len(label) for label, _, _ in status_rows)

    title = f"{context.app_name}  |  Backend v{context.version}"
    total_width = max(
        len(title) + 4,
        2 + label_width + 2 + local_width + (2 + lan_width if lan else 0),
        2 + status_width + 2 + 24,
    )
    rule = "-" * total_width

    lines = [
        "",
        _paint(f"  {title}", _BOLD + _CYAN, color),
        _paint(f"  {rule}", _DIM, color),
    ]

    for label, value, code in status_rows:
        lines.append(
            "  "
            + _paint(label.ljust(status_width) + ":", _BOLD, color)
            + " "
            + _paint(value, code, color)
        )

    lines.append("")
    header = "  " + _padded(headers[0], label_width, _BOLD, color)
    header += "  " + _padded(headers[1], local_width, _BOLD, color)
    if lan:
        header += "  " + _paint(headers[2], _BOLD, color)
    lines.append(header)

    separator = "  " + "-" * label_width + "  " + "-" * local_width
    if lan:
        separator += "  " + "-" * lan_width
    lines.append(_paint(separator, _DIM, color))

    for label, local_url, lan_url in rows:
        line = "  " + _padded(label, label_width, _BOLD, color)
        line += "  " + _padded(local_url, local_width, _BLUE, color)
        if lan:
            line += "  " + _paint((lan_url or "unavailable"), _BLUE, color)
        lines.append(line)

    if not lan:
        lines.append("")
        lines.append(
            _paint(
                "  LAN URL unavailable: no active non-loopback IPv4 address.",
                _YELLOW,
                color,
            )
        )

    if context.admin_schema_pending:
        lines.append("")
        lines.append(
            _paint(
                "  ! Admin schema migrations are pending "
                "(admin MFA columns/table missing).",
                _YELLOW,
                color,
            )
        )
        lines.append(
            _paint(
                "    Admin sign-in will fail until the approved migration "
                "is applied.",
                _YELLOW,
                color,
            )
        )

    lines.append("")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Database probe
# ---------------------------------------------------------------------------


def _admin_schema_pending(conn) -> bool | None:
    if conn.dialect.name != "postgresql":
        return None
    try:
        columns = conn.execute(
            text(
                "SELECT count(*) FROM information_schema.columns "
                "WHERE table_schema = 'public' AND table_name = 'admin_users' "
                "AND column_name IN ("
                "'totp_secret_encrypted', 'totp_confirmed_at', "
                "'totp_last_used_step')"
            )
        ).scalar()
        recovery_table = conn.execute(
            text("SELECT to_regclass('public.admin_recovery_codes')")
        ).scalar()
    except Exception:
        return None
    return (columns or 0) < len(_ADMIN_MFA_COLUMNS) or recovery_table is None


def _probe_database_sync(engine: Engine) -> tuple[str, bool | None]:
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
            pending = _admin_schema_pending(conn)
        return "Connected", pending
    except Exception:
        return "Unavailable", None


async def probe_database(
    engine: Engine, timeout: float = 8.0
) -> tuple[str, bool | None]:
    try:
        return await asyncio.wait_for(
            asyncio.to_thread(_probe_database_sync, engine), timeout
        )
    except Exception:
        return "Unavailable", None


def _probe_allowed() -> bool:
    # Test suites must never open the configured database just to draw a
    # banner; the rendering tests inject their own values.
    return settings.APP_ENV not in ("test", "testing") and "pytest" not in sys.modules


# ---------------------------------------------------------------------------
# Emission
# ---------------------------------------------------------------------------

_printed = False


def _startup_logger() -> logging.Logger:
    logger = logging.getLogger("farmmate.startup")
    if not logger.handlers:
        handler = logging.StreamHandler(sys.stdout)
        handler.setFormatter(logging.Formatter("%(message)s"))
        logger.addHandler(handler)
        logger.setLevel(logging.INFO)
        logger.propagate = False
    return logger


def emit_startup_banner(banner: str) -> bool:
    """Write the banner once per process. Returns False when suppressed."""
    global _printed
    if _printed:
        return False
    _startup_logger().info("%s", banner)
    _printed = True
    return True


async def log_startup_banner(
    engine: Engine,
    *,
    argv: Sequence[str] | None = None,
    environ: Mapping[str, str] | None = None,
) -> bool:
    """Collect live status and emit the startup banner. Never raises."""
    try:
        if _probe_allowed():
            database, admin_pending = await probe_database(engine)
        else:
            database, admin_pending = "Skipped (test)", None

        context = BannerContext(
            app_name=settings.APP_NAME,
            version=settings.APP_VERSION,
            environment=settings.APP_ENV,
            port=resolve_server_port(argv, environ),
            lan_ip=detect_lan_ipv4(),
            database=database,
            scheduler=scheduler_status(),
            admin_portal=admin_portal_status(),
            admin_schema_pending=bool(admin_pending),
            docs_enabled=not settings.is_production,
        )
        return emit_startup_banner(build_banner(context, color=supports_color()))
    except Exception as error:  # cosmetic only: never block startup
        logging.getLogger(__name__).debug("Startup banner skipped: %s", error)
        return False
