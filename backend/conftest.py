import os

# Every pytest run targets the testing environment so that email
# delivery is forced to "disabled" (see Settings._enforce_email_isolation)
# and no real external email can ever be sent from test runs. An
# externally-set APP_ENV (e.g. CI) is respected.
os.environ.setdefault("APP_ENV", "testing")

# Hard guard: never let Settings() load the production DATABASE_URL from
# the developer's .env during tests.  Test fixtures use their own local
# in-memory SQLite engine; this only ensures the production URL is never
# validated/connected by the test process.
os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")

# The administration portal is exercised by tests. It is enabled here
# (never in committed environment files) with a throwaway session secret
# so routes are registered before the settings singleton is imported.
os.environ.setdefault("ADMIN_ENABLED", "true")
os.environ.setdefault(
    "ADMIN_SESSION_SECRET",
    "pytest-only-admin-session-secret-0123456789abcdef",
)

import pytest


@pytest.fixture(autouse=True)
def _reset_rate_limiters():
    """Keep in-memory auth rate-limit state isolated between tests."""
    from app.core.rate_limit import reset_all_limiters

    reset_all_limiters()
    yield
    reset_all_limiters()
