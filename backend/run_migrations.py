"""Guarded entry point for applying all database migrations.

The real safety policy lives in ``alembic/env.py`` (see
``app.core.migration_safety``), so this script cannot bypass it. Use:

    python run_migrations.py

Environment, target and authorization are validated before connecting;
production targets additionally require ``MIGRATION_ALLOW_NONLOCAL=1`` and
``MIGRATION_CONFIRM_TARGET=<host>:<port>/<database>``.
"""

import os
import sys
from pathlib import Path

from alembic import command
from alembic.config import Config


def main() -> int:
    backend = Path(__file__).resolve().parent
    os.chdir(backend)

    config = Config(str(backend / "alembic.ini"))
    config.set_main_option("script_location", str(backend / "alembic"))
    command.upgrade(config, "head")
    return 0


if __name__ == "__main__":
    sys.exit(main())
