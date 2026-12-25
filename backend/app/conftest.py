import os
from collections.abc import Generator

import pytest

from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.database.base import Base

# Pytest runs always target the testing environment so that email
# delivery is forced to "disabled" (see Settings._enforce_email_isolation)
# and no real external email can ever be sent from test runs. An
# externally-set APP_ENV (e.g. CI) is respected.
os.environ.setdefault("APP_ENV", "testing")

# Hard guard: ensure the testing environment never accidentally loads
# the production DATABASE_URL from .env.  The remote-DB validator in
# config.py will reject any remote host in testing mode, but setting
# the env var here makes Settings() load a safe value regardless of
# what the developer's .env contains.
os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")


# ============================================================
# IMPORT ALL MODELS
# ============================================================

from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
)
from app.modules.identity.models import User
from app.modules.farmer.models import Farmer
from app.modules.farm.models import Farm
from app.modules.crop_season.models import CropSeason
from app.modules.crop_stage.models import CropStage
from app.modules.activity.models import Activity, ActivityEvent
from app.modules.notifications.models import Notification
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_preferences import NotificationPreference
from app.modules.chat.models import AskFMSession
from app.modules.locations.models import PincodeLocation
from app.modules.scheduler.models import ScheduledJob, ScheduledJobExecution
from app.modules.schedule.models import ScheduleOperation
from app.admin.models import (  # noqa: F401 - register admin tables
    AdminAuditLog,
    AdminLoginAttempt,
    AdminPermission,
    AdminRole,
    AdminRolePermission,
    AdminSession,
    AdminUser,
    AdminUserRole,
)
from app.modules.ai_gateway.models import (  # noqa: F401
    AICombo,
    AIComboModel,
    AIModel,
    AIModelBenchmark,
    AIModelMetric,
    AIProvider,
)


# ============================================================
# TEST DATABASE
# ============================================================

TEST_DATABASE_URL = "sqlite:///:memory:"


@pytest.fixture
def db() -> Generator[Session, None, None]:
    """
    Create a fresh in-memory SQLite database for each test.

    All models are imported before create_all() so SQLAlchemy
    knows about every table and relationship.
    """

    engine = create_engine(
        TEST_DATABASE_URL,
        connect_args={
            "check_same_thread": False,
        },
        poolclass=StaticPool,
    )

    # Create all registered tables.
    Base.metadata.create_all(bind=engine)

    # Create test session.
    with Session(engine) as session:
        yield session

        # Clean up any uncommitted transaction.
        session.rollback()

    # Drop all tables.
    Base.metadata.drop_all(bind=engine)

    # Dispose engine.
    engine.dispose()