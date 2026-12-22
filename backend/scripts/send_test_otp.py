"""Exercise the real recovery flow for an explicitly chosen test account."""

import argparse

from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from app.core.config import settings
from app.database import models  # noqa: F401 - register relationships
from app.modules.identity.repository import UserRepository
from app.modules.password_reset.service import forgot_password


def send_test_otp(email: str) -> None:
    with Session(create_engine(settings.DATABASE_URL)) as db:
        if not UserRepository(db).get_by_email(email.lower().strip()):
            raise SystemExit("Test account not found.")
        forgot_password(email, db)
        print("Recovery requested. Verify delivery separately.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--to", required=True, help="Owner-controlled test inbox")
    try:
        send_test_otp(parser.parse_args().to)
    except Exception as exc:
        raise SystemExit(f"Recovery request failed: {type(exc).__name__}") from None
