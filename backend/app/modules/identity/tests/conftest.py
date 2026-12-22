"""Disposable PostgreSQL fixtures for identity integration tests.

Every test gets its own database cloned from a session-scoped template
that was migrated with Alembic. The persistent ``farmate_test_db`` is
never modified: ``TEST_PG_URL`` is validated to target the local test
cluster, and all created databases are uniquely named and dropped after
use.
"""

from __future__ import annotations

import os
import re
import secrets
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest
from app.core.config import settings
from app.core.email import BrevoEmailService, SmtpEmailService
from app.database.session import get_db
from app.main import app
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL
from sqlalchemy.orm import Session, sessionmaker

BACKEND_DIR = Path(__file__).resolve().parents[4]
_TEMPLATE_RE = re.compile(r"^farmate_audit_tpl_[0-9a-f]{8}$")
_CLONE_RE = re.compile(r"^farmate_audit_test_[0-9a-f]{12}$")


def _validated_base_url() -> URL:
    raw = os.environ.get("TEST_PG_URL", "").strip()
    if not raw:
        pytest.skip("TEST_PG_URL not set - skipping PostgreSQL integration tests")

    from tests.pg_test_support import validate_test_cluster

    url = validate_test_cluster(raw)
    if (url.host or "").lower() not in {"127.0.0.1", "localhost", "::1"}:
        pytest.fail("TEST_PG_URL must target a local loopback PostgreSQL host")
    if url.port != 55433:
        pytest.fail("TEST_PG_URL must target the local test PostgreSQL port 55433")
    if (url.database or "") == "farmate_test_db":
        pytest.fail("TEST_PG_URL must not target the persistent farmate_test_db")
    return url


def _url_for_database(base: URL, database: str) -> URL:
    return URL.create(
        drivername="postgresql+psycopg",
        username=base.username,
        password=base.password,
        host=base.host,
        port=base.port,
        database=database,
        query=base.query,
    )


def _redact(text: str, base: URL) -> str:
    if base.password:
        text = text.replace(str(base.password), "<redacted>")
    return text


def _drop_database(maintenance_engine, name: str) -> None:
    if not (_TEMPLATE_RE.match(name) or _CLONE_RE.match(name)):
        raise RuntimeError("Refusing to drop a non-disposable database")
    with maintenance_engine.connect() as conn:
        conn.execute(
            text(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE datname = :name AND pid <> pg_backend_pid()"
            ),
            {"name": name},
        )
        conn.execute(text(f'DROP DATABASE IF EXISTS "{name}"'))


@pytest.fixture(scope="session")
def _pg_template():
    base = _validated_base_url()
    maintenance_engine = create_engine(
        _url_for_database(base, base.database or "postgres"),
        isolation_level="AUTOCOMMIT",
        pool_pre_ping=True,
    )
    template_name = "farmate_audit_tpl_" + secrets.token_hex(4)

    with maintenance_engine.connect() as conn:
        conn.execute(
            text(f'CREATE DATABASE "{template_name}" TEMPLATE template0')
        )

    env = dict(os.environ)
    env["APP_ENV"] = "testing"
    env["DATABASE_URL"] = _url_for_database(
        base, template_name
    ).render_as_string(hide_password=False)

    try:
        proc = subprocess.run(
            [sys.executable, "-m", "alembic", "upgrade", "head"],
            cwd=str(BACKEND_DIR),
            check=False,
            env=env,
            capture_output=True,
            text=True,
            timeout=240,
        )
    except Exception:
        _drop_database(maintenance_engine, template_name)
        maintenance_engine.dispose()
        raise

    if proc.returncode != 0:
        stderr = _redact(proc.stderr[-3000:], base)
        stdout = _redact(proc.stdout[-1000:], base)
        _drop_database(maintenance_engine, template_name)
        maintenance_engine.dispose()
        raise RuntimeError(
            "Alembic upgrade head failed for disposable template "
            f"{template_name}:\n{stdout}\n{stderr}"
        )

    try:
        yield {
            "name": template_name,
            "base": base,
            "maintenance_engine": maintenance_engine,
        }
    finally:
        _drop_database(maintenance_engine, template_name)
        maintenance_engine.dispose()


@pytest.fixture
def pg_url(_pg_template):
    """Create a fresh disposable database per test from the template."""
    name = "farmate_audit_test_" + secrets.token_hex(6)
    maintenance_engine = _pg_template["maintenance_engine"]
    template_name = _pg_template["name"]

    with maintenance_engine.connect() as conn:
        conn.execute(
            text(
                f'CREATE DATABASE "{name}" TEMPLATE "{template_name}"'
            )
        )

    try:
        yield _url_for_database(_pg_template["base"], name)
    finally:
        _drop_database(maintenance_engine, name)


@pytest.fixture
def pg_engine(pg_url):
    engine = create_engine(pg_url, pool_pre_ping=True)
    try:
        yield engine
    finally:
        engine.dispose()


@pytest.fixture
def pg_session_factory(pg_engine):
    return sessionmaker(
        bind=pg_engine,
        expire_on_commit=False,
        autoflush=False,
    )


@pytest.fixture
def pg_session(pg_session_factory) -> Session:
    session = pg_session_factory()
    try:
        yield session
    finally:
        session.close()


class RecordingEmailService:
    def __init__(self, sent: list[dict]) -> None:
        self._sent = sent

    def send_email(
        self,
        to_address: str,
        subject: str,
        html_content: str,
        text_content: str,
    ) -> None:
        self._sent.append(
            {
                "to_address": to_address,
                "subject": subject,
                "html_content": html_content,
                "text_content": text_content,
            }
        )


def _override_get_db(session_factory):
    def override():
        db = session_factory()
        try:
            yield db
        finally:
            db.close()

    return override


@pytest.fixture
def api(pg_session_factory, monkeypatch):
    import app.modules.identity.email_verification_service as ev_module
    import app.modules.password_reset.service as pr_module

    sent: list[dict] = []
    recording_service = RecordingEmailService(sent)

    monkeypatch.setattr(
        ev_module, "get_email_service", lambda: recording_service
    )
    monkeypatch.setattr(
        pr_module, "get_email_service", lambda: recording_service
    )

    app.dependency_overrides[get_db] = _override_get_db(pg_session_factory)
    from fastapi.testclient import TestClient

    client = TestClient(app)
    try:
        yield SimpleNamespace(
            client=client,
            sent=sent,
            session_factory=pg_session_factory,
        )
    finally:
        app.dependency_overrides.clear()


@pytest.fixture
def api_client_disabled_email(pg_session_factory, monkeypatch):
    """Client with the real testing email configuration (disabled provider).

    External transports are patched to fail loudly if ever invoked.
    """

    def _forbidden(*args, **kwargs):
        raise AssertionError("External email transport must not be called in tests")

    monkeypatch.setattr(BrevoEmailService, "send_email", _forbidden)
    monkeypatch.setattr(SmtpEmailService, "send_email", _forbidden)
    assert settings.EMAIL_PROVIDER == "disabled"

    app.dependency_overrides[get_db] = _override_get_db(pg_session_factory)
    from fastapi.testclient import TestClient

    client = TestClient(app)
    try:
        yield client
    finally:
        app.dependency_overrides.clear()
