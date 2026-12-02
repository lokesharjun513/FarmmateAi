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
