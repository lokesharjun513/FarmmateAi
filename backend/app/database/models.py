from app.modules.identity.models import User
from app.modules.identity.refresh_models import RefreshToken
from app.modules.identity.email_verification_models import EmailVerificationChallenge
from app.modules.password_reset.models import PasswordResetChallenge
from app.modules.farmer.models import Farmer
from app.modules.farm.models import Farm
from app.modules.crop_season.models import CropSeason
from app.modules.crop_stage.models import CropStage
from app.modules.activity.models import Activity, ActivityEvent

from app.modules.chat.models import (
    AskFMSession,
    AskFMMessage,
)

from app.modules.notifications.models import Notification
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_outbox import NotificationOutbox
from app.modules.notifications.models_preferences import NotificationPreference
from app.modules.locations.models import PincodeLocation

from app.admin.models import (
    AdminAuditLog,
    AdminLoginAttempt,
    AdminPermission,
    AdminRole,
    AdminRolePermission,
    AdminSession,
    AdminUser,
    AdminUserRole,
)
from app.modules.scheduler.models import (
    ScheduledJob,
    ScheduledJobExecution,
)
from app.modules.schedule.models import ScheduleOperation
from app.modules.ai_gateway.models import (
    AICombo,
    AIComboModel,
    AIModel,
    AIModelBenchmark,
    AIModelMetric,
    AIProvider,
)
from app.modules.knowledge_base.models import (
    KnowledgeArticle,
    KnowledgeCategory,
    KnowledgeReviewHistory,
    KnowledgeSource,
    KnowledgeTranslation,
)


__all__ = (
    "User",
    "EmailVerificationChallenge",
    "PasswordResetChallenge",
    "Farmer",
    "Farm",
    "CropSeason",
    "CropStage",
    "Activity",
    "ActivityEvent",
    "ScheduleOperation",
    "AskFMSession",
    "AskFMMessage",
    "Notification",
    "DeviceToken",
    "PincodeLocation",
    "NotificationOutbox",
    "NotificationPreference",
    "ScheduledJob",
    "ScheduledJobExecution",
    "AdminUser",
    "AdminRole",
    "AdminPermission",
    "AdminUserRole",
    "AdminRolePermission",
    "AdminSession",
    "AdminAuditLog",
    "AdminLoginAttempt",
    "AIProvider",
    "AIModel",
    "AICombo",
    "AIComboModel",
    "AIModelMetric",
    "AIModelBenchmark",
    "KnowledgeArticle",
    "KnowledgeCategory",
    "KnowledgeReviewHistory",
    "KnowledgeSource",
    "KnowledgeTranslation",
)
