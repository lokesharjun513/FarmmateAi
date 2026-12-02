import os

# Every pytest run targets the testing environment so that email
# delivery is forced to "disabled" (see Settings._enforce_email_isolation)
# and no real external email can ever be sent from test runs. An
# externally-set APP_ENV (e.g. CI) is respected.
os.environ.setdefault("APP_ENV", "testing")
