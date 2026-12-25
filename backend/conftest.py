import ipaddress
import os
import socket

# Every pytest run targets the testing environment so that email
# delivery is forced to "disabled" (see Settings._enforce_email_isolation)
# and no real external email can ever be sent from test runs. An
# externally-set APP_ENV (e.g. CI) is respected.
for key in tuple(os.environ):
    if key.startswith("AI_PROVIDER_"):
        del os.environ[key]
os.environ.update(
    APP_ENV="testing",
    PYTHON_DOTENV_DISABLED="1",
    DATABASE_URL="sqlite:///:memory:",
    AI_API_URL="https://example.invalid/v1",
    AI_API_KEY="inert",
    AI_MODEL="farmmate-auto",
    JWT_SECRET_KEY="pytest-only-local-signing-placeholder",
)

# The administration portal is exercised by tests. It is enabled here
# (never in committed environment files) with a throwaway session secret
# so routes are registered before the settings singleton is imported.
os.environ.setdefault("ADMIN_ENABLED", "true")
os.environ.setdefault(
    "ADMIN_SESSION_SECRET",
    "pytest-only-admin-session-secret-0123456789abcdef",
)

import pytest


@pytest.fixture(scope="session", autouse=True)
def _block_external_sockets():
    """Keep unit tests offline; explicit disposable PostgreSQL is loopback."""
    def loopback(host):
        if host in (None, "", "localhost"):
            return True
        try:
            return ipaddress.ip_address(host).is_loopback
        except ValueError:
            return False

    def connect(original):
        def guarded(sock, address):
            if sock.family in (socket.AF_INET, socket.AF_INET6) and not loopback(address[0]):
                raise OSError("Tests cannot connect to an external address")
            return original(sock, address)
        return guarded

    getaddrinfo = socket.getaddrinfo

    def resolve(host, *args, **kwargs):
        if not loopback(host):
            raise OSError("Tests cannot resolve an external address")
        return getaddrinfo(host, *args, **kwargs)

    with pytest.MonkeyPatch.context() as patch:
        patch.setattr(socket.socket, "connect", connect(socket.socket.connect))
        patch.setattr(socket.socket, "connect_ex", connect(socket.socket.connect_ex))
        patch.setattr(socket, "getaddrinfo", resolve)
        yield


@pytest.fixture(autouse=True)
def _reset_rate_limiters():
    """Keep in-memory auth rate-limit state isolated between tests."""
    from app.core.rate_limit import reset_all_limiters

    reset_all_limiters()
    yield
    reset_all_limiters()
