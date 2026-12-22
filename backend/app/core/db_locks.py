"""Cross-process coordination locks for background work and deletion.

Background schedulers and the notification outbox claim work in short
transactions. Account deletion takes the exclusive form of the same
advisory lock, which guarantees:

* an in-flight claim finishes before deletion inspects RUNNING work;
* no new claim can start while deletion holds the lock;
* claim queries exclude deletion-pending accounts anyway, so work queued
  after the deletion marker is committed is never claimed.

The lock is transaction-scoped and released on commit/rollback. On
SQLite (unit tests) advisory locks do not exist and the functions are
no-ops; the deletion marker filters still apply.
"""

from __future__ import annotations

import hashlib

from sqlalchemy import text
from sqlalchemy.orm import Session

# Arbitrary application-wide constant ("FMCL" = FarmMate Claim Lock).
CLAIM_COORDINATION_LOCK_KEY = 0x464D434C

# Serializes creation of singleton maintenance schedules ("FMGL").
GLOBAL_JOB_INIT_LOCK_KEY = 0x464D474C


def acquire_xact_lock(db: Session, key: int) -> None:
    """Transaction-scoped exclusive advisory lock (PostgreSQL only)."""
    if not _is_postgresql(db):
        return
    db.execute(
        text("SELECT pg_advisory_xact_lock(:key)"),
        {"key": key},
    )


def _is_postgresql(db: Session) -> bool:
    bind = db.get_bind()
    return bind is not None and bind.dialect.name == "postgresql"


def acquire_claim_shared_lock(db: Session) -> None:
    """Shared lock held by a worker while it claims background work."""
    if not _is_postgresql(db):
        return
    db.execute(
        text("SELECT pg_advisory_xact_lock_shared(:key)"),
        {"key": CLAIM_COORDINATION_LOCK_KEY},
    )


def acquire_login_attempt_lock(db: Session, email: str) -> None:
    """Serialize login attempts for one administrator email.

    Makes the failure count + verify + record sequence atomic, so
    concurrent requests cannot exceed the configured attempt limit.
    """
    if not _is_postgresql(db):
        return
    digest = hashlib.sha256(email.strip().lower().encode()).digest()
    key = int.from_bytes(digest[:8], "big", signed=True)
    db.execute(
        text("SELECT pg_advisory_xact_lock(:key)"),
        {"key": key},
    )


def acquire_deletion_lock(db: Session) -> None:
    """Exclusive lock waited for by account deletion.

    Blocks until every in-flight claim transaction has finished and
    prevents new claims until the deletion transaction ends.
    """
    if not _is_postgresql(db):
        return
    db.execute(
        text("SELECT pg_advisory_xact_lock(:key)"),
        {"key": CLAIM_COORDINATION_LOCK_KEY},
    )
