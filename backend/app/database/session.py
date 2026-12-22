from collections.abc import Generator

from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker

from app.core.config import settings


def build_engine_kwargs(
    database_url: str,
    *,
    pool_size: int = settings.DB_POOL_SIZE,
    max_overflow: int = settings.DB_MAX_OVERFLOW,
    pool_timeout: int = settings.DB_POOL_TIMEOUT,
    pool_recycle: int = settings.DB_POOL_RECYCLE,
    pool_pre_ping: bool = settings.DB_POOL_PRE_PING,
) -> dict:
    """
    Build SQLAlchemy engine options.

    QueuePool sizing only applies to server databases; SQLite (including
    in-memory test databases) keeps its default pool implementation.
    """

    kwargs = {
        "echo": False,  # Never echo SQL — prevents sensitive data (mobile, email, etc.) from leaking into logs
        "hide_parameters": True,  # Hide query parameters in SQLAlchemy logs
        "pool_pre_ping": pool_pre_ping,
    }

    if not database_url.lower().startswith("sqlite"):
        kwargs.update(
            pool_size=pool_size,
            max_overflow=max_overflow,
            pool_timeout=pool_timeout,
            pool_recycle=pool_recycle,
        )

    return kwargs


engine = create_engine(
    settings.DATABASE_URL,
    **build_engine_kwargs(settings.DATABASE_URL),
)


# Silence SQLAlchemy's default logging to prevent duplicate/sensitive output
import logging as _logging

_logging.getLogger("sqlalchemy.engine").setLevel(_logging.WARNING)
_logging.getLogger("sqlalchemy.pool").setLevel(_logging.WARNING)
_logging.getLogger("sqlalchemy.dialects").setLevel(_logging.WARNING)
_logging.getLogger("sqlalchemy.orm").setLevel(_logging.WARNING)


SessionLocal = sessionmaker(
    bind=engine,
    autoflush=False,
    autocommit=False,
    expire_on_commit=False,
)


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()

    try:
        yield db
    finally:
        db.close()