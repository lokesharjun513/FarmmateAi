"""PostgreSQL-backed refresh-token tests on a disposable cluster.

Skipped unless TEST_PG_URL targets the dedicated local test cluster
(see app/modules/identity/tests/conftest.py). These cover what SQLite
cannot prove: real row locks, FK/unique constraints and the migration.
"""

import threading
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest
from sqlalchemy import inspect
from sqlalchemy.exc import IntegrityError

from app.modules.identity.models import User
from app.modules.identity.refresh_models import RefreshToken
from app.modules.identity.refresh_service import (
    RefreshError,
    issue_refresh_token,
    revoke_refresh_token,
    rotate_refresh_token,
)
from app.modules.identity.security import hash_password


def _create_user(session) -> User:
    user = User(
        id=uuid4(),
        full_name="PG Tester",
        mobile="9" + uuid4().hex[:9],
        email=f"pg-{uuid4().hex[:8]}@example.com",
        password_hash=hash_password("Secret@2026"),
        is_active=True,
        is_email_verified=True,
    )
    session.add(user)
    session.commit()
    return user


def _row(user_id, token_hash, expires_at=None) -> RefreshToken:
    return RefreshToken(
        user_id=user_id,
        token_hash=token_hash,
        family_id=uuid4(),
        expires_at=expires_at or (datetime.now(UTC) + timedelta(days=30)),
    )


# ============================================================
# MIGRATION / SCHEMA
# ============================================================


def test_migration_created_refresh_tokens_schema(pg_engine):
    inspector = inspect(pg_engine)

    assert "refresh_tokens" in inspector.get_table_names()

    columns = {column["name"] for column in inspector.get_columns("refresh_tokens")}
    assert {
        "id",
        "user_id",
        "token_hash",
        "family_id",
        "expires_at",
        "revoked_at",
        "replaced_by_id",
        "created_at",
        "updated_at",
    } <= columns

    indexes = {index["name"] for index in inspector.get_indexes("refresh_tokens")}
    assert "ix_refresh_tokens_token_hash" in indexes
    assert "ix_refresh_tokens_user_id" in indexes
    assert "ix_refresh_tokens_family_id" in indexes

    foreign_keys = inspector.get_foreign_keys("refresh_tokens")
    assert any(fk["referred_table"] == "users" for fk in foreign_keys)


# ============================================================
# CONSTRAINTS
# ============================================================


def test_foreign_key_and_unique_constraints(pg_session):
    user = _create_user(pg_session)

    # Unknown user is rejected by the FK.
    pg_session.add(_row(uuid4(), "a" * 64))
    with pytest.raises(IntegrityError):
        pg_session.flush()
    pg_session.rollback()

    # Duplicate token hashes are rejected by the unique index.
    pg_session.add(_row(user.id, "b" * 64))
    pg_session.commit()

    pg_session.add(_row(user.id, "b" * 64))
    with pytest.raises(IntegrityError):
        pg_session.commit()
    pg_session.rollback()


# ============================================================
# CONCURRENCY / TRANSACTIONS
# ============================================================


def test_concurrent_refresh_consumes_token_once(pg_session_factory):
    setup = pg_session_factory()
    try:
        user = _create_user(setup)
        raw = issue_refresh_token(setup, user.id)
    finally:
        setup.close()

    barrier = threading.Barrier(2)

    def attempt():
        session = pg_session_factory()
        try:
            barrier.wait(timeout=10)
            return rotate_refresh_token(session, raw)
        except RefreshError:
            return None
        finally:
            session.close()

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(lambda _: attempt(), range(2)))

    assert sum(1 for result in results if result is not None) == 1


def test_replay_revokes_family_on_postgres(pg_session):
    user = _create_user(pg_session)
    raw = issue_refresh_token(pg_session, user.id)
    _, rotated = rotate_refresh_token(pg_session, raw)

    with pytest.raises(RefreshError):
        rotate_refresh_token(pg_session, raw)

    pg_session.expire_all()
    rows = pg_session.query(RefreshToken).filter_by(user_id=user.id).all()
    assert rows
    assert all(row.revoked_at is not None for row in rows)

    # The rotation issued before the replay is dead as well.
    with pytest.raises(RefreshError):
        rotate_refresh_token(pg_session, rotated)


# ============================================================
# EXPIRY / LOGOUT
# ============================================================


def test_logout_and_expiry_on_postgres(pg_session):
    user = _create_user(pg_session)

    raw = issue_refresh_token(pg_session, user.id)
    assert revoke_refresh_token(pg_session, raw) is True
    with pytest.raises(RefreshError):
        rotate_refresh_token(pg_session, raw)
    # Logout is idempotent.
    assert revoke_refresh_token(pg_session, raw) is False

    expired_raw = issue_refresh_token(pg_session, user.id)
    row = (
        pg_session.query(RefreshToken)
        .filter(RefreshToken.revoked_at.is_(None))
        .one()
    )
    row.expires_at = datetime.now(UTC) - timedelta(minutes=1)
    pg_session.commit()

    with pytest.raises(RefreshError) as info:
        rotate_refresh_token(pg_session, expired_raw)
    assert info.value.reason == "expired"
