import sys
from logging.config import fileConfig

from alembic import context
from alembic.script import ScriptDirectory
from sqlalchemy import create_engine, pool

from app.core.config import settings
from app.core.migration_safety import (
    MIGRATION_CONNECT_TIMEOUT_SECONDS,
    MigrationSafetyError,
    assert_migration_allowed,
    format_plan,
    read_current_revision,
    verify_server_identity,
)
from app.database.base import Base
import app.database.models


# ============================================================
# ALEMBIC CONFIGURATION
# ============================================================

config = context.config


# ============================================================
# LOGGING
# ============================================================

if config.config_file_name is not None:
    fileConfig(config.config_file_name)


# ============================================================
# MIGRATION SAFETY GUARD
#
# Fail closed before any connection is opened. Direct Alembic
# execution, run_migrations.py and deployment scripts all pass
# through this module, so none of them can bypass the policy.
#
# Credentials are never printed: the guard only displays
# driver, host, port and database.
# ============================================================

try:
    target = assert_migration_allowed(
        settings.APP_ENV,
        settings.DATABASE_URL,
    )
except MigrationSafetyError as exc:
    print(f"[db-guard] REFUSED: {exc}", file=sys.stderr)
    raise SystemExit(2)


def _intended_revision() -> str:
    heads = ScriptDirectory.from_config(config).get_heads()
    return ", ".join(heads) if heads else "unknown"


# ============================================================
# DATABASE URL
#
# Use the same DATABASE_URL as the application.
#
# This keeps SQLAlchemy and Alembic connected to the same
# database configuration.
# ============================================================

# configparser performs %-interpolation on option values; a URL with a
# percent-encoded password (e.g. %21 for "!") would raise
# "invalid interpolation syntax". Doubling % keeps the effective value
# identical after interpolation while making any URL safe.
config.set_main_option(
    "sqlalchemy.url",
    settings.DATABASE_URL.replace("%", "%%"),
)


# ============================================================
# MODEL METADATA
#
# Importing app.database.models ensures all SQLAlchemy models
# are registered with Base.metadata before Alembic performs
# autogeneration.
# ============================================================

target_metadata = Base.metadata


# ============================================================
# OFFLINE MIGRATIONS
# ============================================================


def run_migrations_offline() -> None:
    """Run migrations in offline mode."""
    print(format_plan(target, "unknown (offline)", _intended_revision()))

    url = settings.DATABASE_URL

    context.configure(
        url=url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={
            "paramstyle": "named",
        },
    )

    with context.begin_transaction():
        context.run_migrations()


# ============================================================
# ONLINE MIGRATIONS
# ============================================================


def run_migrations_online() -> None:
    """Run migrations in online mode."""
    connect_args = {}
    if target.driver.startswith("postgresql"):
        connect_args["connect_timeout"] = MIGRATION_CONNECT_TIMEOUT_SECONDS

    connectable = create_engine(
        settings.DATABASE_URL,
        poolclass=pool.NullPool,
        connect_args=connect_args,
    )

    with connectable.connect() as connection:
        # Prove the server is the validated target before migrating.
        verify_server_identity(connection, target)
        current_revision = read_current_revision(connection, target)

        # End the read-only transaction autobegun by the checks above so
        # Alembic owns (and commits) its own migration transaction.
        connection.rollback()

        print(format_plan(target, current_revision, _intended_revision()))

        context.configure(
            connection=connection,
            target_metadata=target_metadata,
        )

        with context.begin_transaction():
            context.run_migrations()


# ============================================================
# RUN MIGRATIONS
# ============================================================

if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
