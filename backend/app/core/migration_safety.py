"""Centralized, fail-closed safety guard for database migrations.

Every migration entry point (the Alembic CLI, ``run_migrations.py`` and any
deployment script that goes through ``alembic/env.py``) calls
:func:`assert_migration_allowed` before a database connection is opened, and
:func:`verify_server_identity` before any migration statement runs.

Policy
------
* ``development`` - only SQLite or a loopback PostgreSQL target. A remote
  target (including Supabase) is refused, so local development can never
  silently migrate production.
* ``test`` - only SQLite or a loopback disposable cluster that is not on the
  persistent default port 5432 and whose database name looks disposable.
* ``staging`` / ``production`` - only a non-local target, with explicit
  authorization (``MIGRATION_ALLOW_NONLOCAL=1``) and an exact target
  confirmation (``MIGRATION_CONFIRM_TARGET=<host>:<port>/<database>``).

Credentials are never stored in :class:`DatabaseTarget` and never printed:
:attr:`DatabaseTarget.display` contains only driver, host, port and database.
"""

from __future__ import annotations

import os
from dataclasses import dataclass

from sqlalchemy import text
from sqlalchemy.engine import make_url

# ============================================================
# CONSTANTS
# ============================================================

VALID_ENVIRONMENTS = frozenset(
    {"development", "test", "staging", "production"}
)
_ALIASES = {"testing": "test"}
LOOPBACK_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})
PERSISTENT_POSTGRES_PORT = 5432
DISPOSABLE_DB_MARKERS = ("test", "p51", "tmp", "disposable", "audit")

ALLOW_NONLOCAL_ENV = "MIGRATION_ALLOW_NONLOCAL"
CONFIRM_TARGET_ENV = "MIGRATION_CONFIRM_TARGET"

MIGRATION_CONNECT_TIMEOUT_SECONDS = 10


class MigrationSafetyError(RuntimeError):
    """Raised when a migration target cannot be proven safe."""


# ============================================================
# TARGET PARSING
# ============================================================


@dataclass(frozen=True)
class DatabaseTarget:
    environment: str
    driver: str
    host: str | None
    port: int | None
    database: str
    is_sqlite: bool
    is_loopback: bool

    @property
    def is_local(self) -> bool:
        return self.is_sqlite or self.is_loopback

    @property
    def confirmation_token(self) -> str:
        if self.is_sqlite:
            return f"sqlite:{self.database}"
        return f"{self.host}:{self.port}/{self.database}"

    @property
    def display(self) -> str:
        """Sanitized target: no user, password or full URL."""
        if self.is_sqlite:
            return f"sqlite:///{self.database}"
        return f"{self.driver}://{self.host}:{self.port}/{self.database}"


def normalize_environment(value: str | None) -> str:
    env = (value or "").strip().lower()
    env = _ALIASES.get(env, env)
    if env not in VALID_ENVIRONMENTS:
        raise MigrationSafetyError(
            "APP_ENV must be explicitly set to one of "
            "development, test, staging or production before running "
            f"migrations (got {value!r})."
        )
    return env


def parse_target(database_url: str, environment: str) -> DatabaseTarget:
    if not database_url or not database_url.strip():
        raise MigrationSafetyError("DATABASE_URL is not set.")
    try:
        url = make_url(database_url)
    except Exception:  # noqa: BLE001 - never echo the URL
        raise MigrationSafetyError(
            "DATABASE_URL is not a valid database URL."
        ) from None

    driver = url.drivername or ""
    if any(key.lower() in {"host", "hostaddr", "port", "service", "dbname"} for key in url.query):
        raise MigrationSafetyError("Migration target overrides are not allowed.")
    host = (url.host or "").strip().lower() or None
    port = url.port
    database = url.database or ""

    return DatabaseTarget(
        environment=environment,
        driver=driver,
        host=host,
        port=port,
        database=database,
        is_sqlite=driver.startswith("sqlite"),
        is_loopback=host in LOOPBACK_HOSTS,
    )


# ============================================================
# POLICY
# ============================================================


def _reject(environment: str, reason: str) -> None:
    raise MigrationSafetyError(f"{environment}: {reason}")


def evaluate_target(
    target: DatabaseTarget, environ: dict[str, str] | None = None
) -> None:
    """Apply the environment/target policy. Raises MigrationSafetyError."""
    environ = environ if environ is not None else dict(os.environ)
    env = target.environment

    if env == "development":
        if not target.is_local:
            _reject(
                env,
                "migrations must target a local database, refusing remote "
                f"target {target.display}. Set DATABASE_URL to localhost/127.0.0.1 "
                "(never the production Supabase database).",
            )
        return

    if env == "test":
        if target.is_sqlite:
            return
        if not target.is_loopback:
            _reject(
                env,
                f"migrations must target a disposable local database, refusing "
                f"remote target {target.display}.",
            )
        if target.port == PERSISTENT_POSTGRES_PORT:
            _reject(
                env,
                f"refusing port {PERSISTENT_POSTGRES_PORT}: that is the "
                "persistent PostgreSQL instance, not a disposable test cluster.",
            )
        lowered = target.database.lower()
        if not any(marker in lowered for marker in DISPOSABLE_DB_MARKERS):
            _reject(
                env,
                f"database name {target.database!r} does not look disposable "
                "(expected one of: "
                + ", ".join(DISPOSABLE_DB_MARKERS)
                + ").",
            )
        return

    # staging / production
    if target.is_sqlite or target.is_loopback:
        _reject(
            env,
            f"environment {env} cannot target a local database "
            f"({target.display}).",
        )

    if environ.get(ALLOW_NONLOCAL_ENV) != "1":
        _reject(
            env,
            f"non-local migrations require explicit authorization: set "
            f"{ALLOW_NONLOCAL_ENV}=1.",
        )

    supplied = environ.get(CONFIRM_TARGET_ENV, "")
    if supplied != target.confirmation_token:
        _reject(
            env,
            f"target confirmation mismatch: set {CONFIRM_TARGET_ENV} to the "
            f"exact intended target {target.confirmation_token!r}.",
        )


def assert_migration_allowed(
    environment: str | None,
    database_url: str,
    environ: dict[str, str] | None = None,
) -> DatabaseTarget:
    """Validate environment, target and authorization. Returns the target."""
    env = normalize_environment(environment)
    target = parse_target(database_url, env)
    evaluate_target(target, environ)
    return target


# ============================================================
# RUNTIME IDENTITY VERIFICATION
# ============================================================


def verify_server_identity(connection, target: DatabaseTarget) -> None:
    """Verify the connected server matches the validated target.

    Compares database name, port and local/remote classification. Raises
    MigrationSafetyError (never echoing credentials).
    """
    row = connection.execute(
        text(
            "SELECT current_database(), inet_server_port(), "
            "coalesce(host(inet_server_addr()), '')"
        )
    ).one()
    database, port, server_address = row

    if str(database) != target.database:
        raise MigrationSafetyError(
            "database identity mismatch: connected to "
            f"{database!r}, expected {target.database!r}."
        )

    if target.port is not None and int(port) != int(target.port):
        raise MigrationSafetyError(
            f"database identity mismatch: server port {port} does not match "
            f"configured port {target.port}."
        )

    address = (server_address or "").strip().split("/", 1)[0]
    loopback_address = address in ("127.0.0.1", "::1")
    if target.is_loopback and address and not loopback_address:
        raise MigrationSafetyError(
            "database identity mismatch: target is loopback but the server "
            f"address is {address}."
        )
    if not target.is_loopback and loopback_address:
        raise MigrationSafetyError(
            "database identity mismatch: target is non-local but the server "
            "address is loopback."
        )


def read_current_revision(connection, target: DatabaseTarget) -> str:
    """Return the applied Alembic revision without failing on a fresh DB."""
    if target.is_sqlite:
        exists = connection.execute(
            text(
                "SELECT name FROM sqlite_master WHERE type='table' "
                "AND name='alembic_version'"
            )
        ).first()
    else:
        exists = connection.execute(
            text("SELECT to_regclass('alembic_version')")
        ).scalar()

    if not exists:
        return "none"
    row = connection.execute(
        text("SELECT version_num FROM alembic_version LIMIT 1")
    ).first()
    return str(row[0]) if row else "none"


def format_plan(
    target: DatabaseTarget, current_revision: str, intended_revision: str
) -> str:
    """Human-readable, sanitized migration plan."""
    return "\n".join(
        [
            f"[db-guard] environment: {target.environment}",
            f"[db-guard] target: {target.display}",
            f"[db-guard] current revision: {current_revision}",
            f"[db-guard] intended revision: {intended_revision}",
        ]
    )
