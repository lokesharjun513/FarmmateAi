"""Shared helpers for PostgreSQL integration tests.

The tests require an explicitly supplied ``TEST_PG_URL``. Credentials are
never hardcoded or included in failure messages.
"""

from __future__ import annotations

import os
from urllib.parse import urlsplit, urlunsplit

import psycopg2
from sqlalchemy.engine import URL, make_url
from sqlalchemy.exc import ArgumentError


def redact_pg_url(url: str) -> str:
    """Return a host-only label for error messages; never credentials."""
    parsed = urlsplit(url)
    host = parsed.hostname or ""
    if parsed.port:
        host = f"{host}:{parsed.port}"
    return urlunsplit((parsed.scheme, host, parsed.path, "", ""))


def validate_test_cluster(raw: str) -> URL:
    """Restrict administrative fixtures to the explicit local maintenance URL."""
    try:
        url = make_url(raw)
        if (
            url.drivername in {"postgresql", "postgresql+psycopg", "postgresql+psycopg2"}
            and url.host in {"localhost", "127.0.0.1", "::1"}
            and url.port == 55433
            and url.database == "postgres"
            and not url.query
        ):
            return url
    except (ValueError, TypeError, ArgumentError):
        pass
    raise ValueError("Expected the disposable loopback cluster on 55433, database postgres")


def admin_test_url() -> str:
    """Return TEST_PG_URL, or skip the calling test when unset.

    Never falls back to a local persistent database: an accidental
    default would let destructive integration tests run against the
    acceptance data.
    """
    url = os.environ.get("TEST_PG_URL", "").strip()
    if not url:
        import pytest

        pytest.skip(
            "TEST_PG_URL not set - skipping PostgreSQL integration tests"
        )
    validate_test_cluster(url)
    return url


def connect_admin() -> psycopg2.extensions.connection:
    url = admin_test_url()
    try:
        return psycopg2.connect(url)
    except psycopg2.Error as exc:
        raise RuntimeError(
            "Could not connect to TEST_PG_URL target {} (SQLSTATE: {})".format(
                redact_pg_url(url), getattr(exc, "pgcode", "unknown")
            )
        ) from None


def url_with_db(template: str, dbname: str) -> str:
    """Swap the database component while preserving credentials/query.

    Uses SQLAlchemy URL handling so percent-encoded special characters in
    passwords (slashes, '@', colons, '%' etc.) are preserved correctly.
    """
    return (
        make_url(template)
        .set(database=dbname)
        .render_as_string(hide_password=False)
    )


def url_with_credentials(
    template: str, username: str, password: str | None = None
) -> str:
    """Return a URL targeting the same server/database with new credentials.

    ``password=None`` intentionally omits the password completely.
    """
    base = make_url(template)
    kwargs = {
        "drivername": base.drivername,
        "username": username,
        "host": base.host,
        "port": base.port,
        "database": base.database,
        "query": base.query,
    }
    if password is not None:
        kwargs["password"] = password
    return URL.create(**kwargs).render_as_string(hide_password=False)
