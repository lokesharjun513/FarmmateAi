"""Real PostgreSQL tests for farmer-profile onboarding persistence.

Opt-in: requires ``TEST_PG_URL`` targeting a disposable local PostgreSQL
cluster. Each test gets a uniquely named database created from template0,
migrated with Alembic, and dropped afterwards. The persistent acceptance
database and production Supabase are never touched.
"""

from __future__ import annotations

import os
import secrets
import subprocess
import sys
import threading
from pathlib import Path

import pytest
from sqlalchemy import create_engine, func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import sessionmaker

import app.database.models  # noqa: F401 - register every mapper
from app.modules.farmer.models import Farmer
from app.modules.farmer.schemas import FarmerCreateRequest, FarmerUpdateRequest
from app.modules.farmer.service import (
    create_farmer_profile,
    update_farmer_profile,
)
from app.modules.farmer.repository import FarmerRepository
from app.modules.identity.models import User
from app.shared.exceptions import FarmerProfileAlreadyExistsError
from tests.pg_test_support import admin_test_url, connect_admin, url_with_db

BACKEND_DIR = Path(__file__).resolve().parents[1]
NAME_PREFIX = "farmate_farmer_flow_test_"


@pytest.fixture
def pg_database_url():
    name = NAME_PREFIX + secrets.token_hex(6)
    base = admin_test_url()
    connection = connect_admin()
    connection.autocommit = True

    with connection.cursor() as cursor:
        cursor.execute(f'CREATE DATABASE "{name}" TEMPLATE template0')

    database_url = url_with_db(base, name)
    env = dict(os.environ)
    env["APP_ENV"] = "testing"
    env["DATABASE_URL"] = database_url

    try:
        proc = subprocess.run(
            [sys.executable, "-m", "alembic", "upgrade", "head"],
            cwd=str(BACKEND_DIR),
            env=env,
            capture_output=True,
            text=True,
            timeout=300,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                "Alembic upgrade failed for disposable database: "
                + proc.stderr[-2000:]
            )
        yield database_url
    finally:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE datname = %s AND pid <> pg_backend_pid()",
                (name,),
            )
            cursor.execute(f'DROP DATABASE IF EXISTS "{name}"')
        connection.close()


@pytest.fixture
def pg_session_factory(pg_database_url):
    engine = create_engine(pg_database_url)
    factory = sessionmaker(bind=engine, expire_on_commit=False)
    try:
        yield factory
    finally:
        engine.dispose()


def _create_user(factory, index: int) -> User:
    session = factory()
    try:
        user = User(
            full_name=f"Onboarding Farmer {index}",
            mobile=f"98766{index:05d}",
            email=f"onboarding{index}@example.com",
            password_hash="x",
            is_active=True,
            is_email_verified=True,
        )
        session.add(user)
        session.commit()
        session.refresh(user)
        return user
    finally:
        session.close()


def _count_farmers(factory, user_id) -> int:
    session = factory()
    try:
        return int(
            session.scalar(
                select(func.count(Farmer.id)).where(Farmer.user_id == user_id)
            )
            or 0
        )
    finally:
        session.close()


def test_completion_is_persisted_atomically_with_creation(pg_session_factory):
    user = _create_user(pg_session_factory, 1)

    session = pg_session_factory()
    try:
        created = create_farmer_profile(
            repository=FarmerRepository(session),
            user_id=user.id,
            request=FarmerCreateRequest(
                preferred_language="Telugu",
                experience_years=5,
                complete_onboarding=True,
            ),
        )
        assert created.onboarding_completed is True
        assert created.profile_completion == 100
    finally:
        session.close()

    # "Application restart": a brand new session sees the committed state.
    session = pg_session_factory()
    try:
        reloaded = FarmerRepository(session).get_by_user_id(user.id)
        assert reloaded is not None
        assert reloaded.onboarding_completed is True
        assert reloaded.profile_completion == 100
    finally:
        session.close()

    assert _count_farmers(pg_session_factory, user.id) == 1


def test_lost_response_retry_is_idempotent(pg_session_factory):
    user = _create_user(pg_session_factory, 2)

    session = pg_session_factory()
    try:
        repository = FarmerRepository(session)
        create_farmer_profile(
            repository=repository,
            user_id=user.id,
            request=FarmerCreateRequest(complete_onboarding=True),
        )
    finally:
        session.close()

    # The response was lost: the client retries with a PATCH.
    for _ in range(2):
        session = pg_session_factory()
        try:
            retried = update_farmer_profile(
                repository=FarmerRepository(session),
                user_id=user.id,
                request=FarmerUpdateRequest(complete_onboarding=True),
            )
            assert retried.onboarding_completed is True
            assert retried.profile_completion == 100
        finally:
            session.close()

    assert _count_farmers(pg_session_factory, user.id) == 1


def test_duplicate_creation_is_rejected(pg_session_factory):
    user = _create_user(pg_session_factory, 3)

    session = pg_session_factory()
    try:
        repository = FarmerRepository(session)
        create_farmer_profile(
            repository=repository,
            user_id=user.id,
            request=FarmerCreateRequest(),
        )

        with pytest.raises(FarmerProfileAlreadyExistsError):
            create_farmer_profile(
                repository=repository,
                user_id=user.id,
                request=FarmerCreateRequest(),
            )
    finally:
        session.close()

    assert _count_farmers(pg_session_factory, user.id) == 1


def test_concurrent_creation_yields_exactly_one_profile(pg_session_factory):
    user = _create_user(pg_session_factory, 4)

    barrier = threading.Barrier(2)
    outcomes: list[str] = []
    lock = threading.Lock()

    def worker() -> None:
        session = pg_session_factory()
        try:
            farmer = Farmer(
                user_id=user.id,
                preferred_language="English",
                profile_completion=20,
                onboarding_completed=False,
            )
            session.add(farmer)
            barrier.wait()
            try:
                session.commit()
                outcome = "created"
            except IntegrityError:
                session.rollback()
                outcome = "duplicate"
        finally:
            session.close()

        with lock:
            outcomes.append(outcome)

    threads = [threading.Thread(target=worker) for _ in range(2)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=60)

    assert not any(thread.is_alive() for thread in threads)
    assert sorted(outcomes) == ["created", "duplicate"]
    assert _count_farmers(pg_session_factory, user.id) == 1


def test_profile_ownership_follows_the_authenticated_user(pg_session_factory):
    first = _create_user(pg_session_factory, 5)
    second = _create_user(pg_session_factory, 6)

    session = pg_session_factory()
    try:
        repository = FarmerRepository(session)
        create_farmer_profile(
            repository=repository,
            user_id=first.id,
            request=FarmerCreateRequest(preferred_language="Telugu"),
        )
        create_farmer_profile(
            repository=repository,
            user_id=second.id,
            request=FarmerCreateRequest(preferred_language="Hindi"),
        )

        first_profile = repository.get_by_user_id(first.id)
        second_profile = repository.get_by_user_id(second.id)

        assert first_profile is not None
        assert second_profile is not None
        assert first_profile.user_id == first.id
        assert second_profile.user_id == second.id
        assert first_profile.preferred_language == "Telugu"
        assert second_profile.preferred_language == "Hindi"
    finally:
        session.close()
