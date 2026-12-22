"""Data access for the administration portal.

All user-facing queries are parameterized through the SQLAlchemy ORM;
sorting is restricted to an explicit column allow-list and pagination
is bounded.
"""

from __future__ import annotations

import uuid
from datetime import datetime
from uuid import UUID

from sqlalchemy import String, cast, func, or_, select, update
from sqlalchemy.orm import Session

from app.admin.models import (
    AdminAuditLog,
    AdminLoginAttempt,
    AdminRecoveryCode,
    AdminSession,
    AdminUser,
)
from app.admin.schemas import AuditListParams, UserListParams
from app.admin.timeutils import local_day_bounds, utcnow
from app.modules.activity.models import Activity
from app.modules.chat.models import AskFMMessage, AskFMSession
from app.modules.crop_season.models import CropSeason
from app.modules.crop_stage.models import CropStage
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
)
from app.modules.identity.models import User
from app.modules.notifications.models import Notification
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_outbox import NotificationOutbox
from app.modules.password_reset.models import PasswordResetChallenge
from app.modules.scheduler.models import ScheduledJob, ScheduledJobExecution


def _like_pattern(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    )
    return f"%{escaped.lower()}%"


# ============================================================
# ADMIN USERS / SESSIONS
# ============================================================


class AdminUserRepository:
    def __init__(self, db: Session):
        self.db = db

    def get_by_email(self, email: str) -> AdminUser | None:
        normalized = email.strip().lower()
        return self.db.scalar(
            select(AdminUser).where(AdminUser.email == normalized)
        )

    def get_by_id(self, admin_id: UUID) -> AdminUser | None:
        return self.db.get(AdminUser, admin_id)

    def count(self) -> int:
        return (
            self.db.scalar(select(func.count()).select_from(AdminUser)) or 0
        )


class AdminSessionRepository:
    def __init__(self, db: Session):
        self.db = db

    def add(self, session_row: AdminSession) -> AdminSession:
        self.db.add(session_row)
        self.db.flush()
        return session_row

    def get_by_token_hash(self, token_hash: str) -> AdminSession | None:
        return self.db.scalar(
            select(AdminSession).where(
                AdminSession.token_hash == token_hash
            )
        )

    def revoke(self, session_row: AdminSession, when: datetime | None = None) -> None:
        if session_row.revoked_at is None:
            session_row.revoked_at = when or utcnow()
            self.db.flush()

    def revoke_all_for_admin(
        self,
        admin_user_id: UUID,
        when: datetime | None = None,
        *,
        except_session_id: UUID | None = None,
    ) -> int:
        statement = update(AdminSession).where(
            AdminSession.admin_user_id == admin_user_id,
            AdminSession.revoked_at.is_(None),
        )
        if except_session_id is not None:
            statement = statement.where(AdminSession.id != except_session_id)
        result = self.db.execute(
            statement.values(revoked_at=when or utcnow())
        )
        return result.rowcount or 0

    def delete_stale(self, older_than: datetime) -> int:
        result = self.db.execute(
            AdminSession.__table__.delete().where(
                or_(
                    AdminSession.expires_at < older_than,
                    AdminSession.revoked_at < older_than,
                )
            )
        )
        return result.rowcount or 0


class AdminLoginAttemptRepository:
    def __init__(self, db: Session):
        self.db = db

    def record(
        self,
        *,
        email_hash: str,
        ip_hash: str | None,
        succeeded: bool,
    ) -> None:
        self.db.add(
            AdminLoginAttempt(
                email_hash=email_hash,
                ip_hash=ip_hash,
                succeeded=succeeded,
            )
        )

    def count_failures_since(
        self,
        *,
        since: datetime,
        email_hash: str | None,
        ip_hash: str | None,
    ) -> int:
        conditions = []
        if email_hash:
            conditions.append(AdminLoginAttempt.email_hash == email_hash)
        if ip_hash:
            conditions.append(AdminLoginAttempt.ip_hash == ip_hash)
        if not conditions:
            return 0
        return (
            self.db.scalar(
                select(func.count())
                .select_from(AdminLoginAttempt)
                .where(
                    AdminLoginAttempt.attempted_at >= since,
                    AdminLoginAttempt.succeeded.is_(False),
                    or_(*conditions),
                )
            )
            or 0
        )

    def clear_for_email(self, email_hash: str) -> None:
        self.db.execute(
            AdminLoginAttempt.__table__.delete().where(
                AdminLoginAttempt.email_hash == email_hash
            )
        )

    def prune(self, older_than: datetime) -> None:
        self.db.execute(
            AdminLoginAttempt.__table__.delete().where(
                AdminLoginAttempt.attempted_at < older_than
            )
        )


# ============================================================
# MFA RECOVERY CODES
# ============================================================


class AdminRecoveryCodeRepository:
    def __init__(self, db: Session):
        self.db = db

    def replace_all(
        self,
        admin_user_id: UUID,
        code_hashes: list[str],
    ) -> None:
        self.db.execute(
            AdminRecoveryCode.__table__.delete().where(
                AdminRecoveryCode.admin_user_id == admin_user_id
            )
        )
        for code_hash in code_hashes:
            self.db.add(
                AdminRecoveryCode(
                    admin_user_id=admin_user_id,
                    code_hash=code_hash,
                )
            )

    def count_remaining(self, admin_user_id: UUID) -> int:
        return (
            self.db.scalar(
                select(func.count())
                .select_from(AdminRecoveryCode)
                .where(
                    AdminRecoveryCode.admin_user_id == admin_user_id,
                    AdminRecoveryCode.used_at.is_(None),
                )
            )
            or 0
        )

    def consume(
        self,
        admin_user_id: UUID,
        code_hash: str,
        *,
        ip_hash: str | None = None,
    ) -> bool:
        """Atomically redeem a recovery code. Returns True on success."""
        result = self.db.execute(
            update(AdminRecoveryCode)
            .where(
                AdminRecoveryCode.admin_user_id == admin_user_id,
                AdminRecoveryCode.code_hash == code_hash,
                AdminRecoveryCode.used_at.is_(None),
            )
            .values(used_at=utcnow(), used_ip_hash=ip_hash)
            .returning(AdminRecoveryCode.id)
        )
        return result.scalar_one_or_none() is not None


# ============================================================
# AUDIT LOG (read-only)
# ============================================================


class AdminAuditRepository:
    def __init__(self, db: Session):
        self.db = db

    def _filtered(self, params: AuditListParams):
        statement = select(AdminAuditLog)
        if params.q:
            pattern = _like_pattern(params.q)
            conditions = [
                func.lower(AdminAuditLog.action).like(pattern, escape="\\"),
                func.lower(func.coalesce(AdminAuditLog.admin_email, "")).like(
                    pattern, escape="\\"
                ),
                func.lower(func.coalesce(AdminAuditLog.target_entity_id, "")).like(
                    pattern, escape="\\"
                ),
                func.lower(func.coalesce(AdminAuditLog.reason, "")).like(
                    pattern, escape="\\"
                ),
            ]
            statement = statement.where(or_(*conditions))
        if params.action:
            statement = statement.where(AdminAuditLog.action == params.action)
        if params.outcome:
            statement = statement.where(
                AdminAuditLog.outcome == params.outcome
            )
        if params.created_from:
            start, _ = local_day_bounds(params.created_from)
            statement = statement.where(AdminAuditLog.created_at >= start)
        if params.created_to:
            _, end = local_day_bounds(params.created_to)
            statement = statement.where(AdminAuditLog.created_at < end)
        return statement

    def list(self, params: AuditListParams) -> list[AdminAuditLog]:
        statement = (
            self._filtered(params)
            .order_by(AdminAuditLog.created_at.desc(), AdminAuditLog.id)
            .offset((params.page - 1) * params.page_size)
            .limit(params.page_size)
        )
        return list(self.db.scalars(statement).all())

    def count(self, params: AuditListParams) -> int:
        subquery = self._filtered(params).subquery()
        return (
            self.db.scalar(select(func.count()).select_from(subquery)) or 0
        )

    def distinct_actions(self) -> list[str]:
        return list(
            self.db.scalars(
                select(AdminAuditLog.action)
                .distinct()
                .order_by(AdminAuditLog.action)
            ).all()
        )

    def for_target(
        self, target_entity_id: str, limit: int = 10
    ) -> list[AdminAuditLog]:
        return list(
            self.db.scalars(
                select(AdminAuditLog)
                .where(AdminAuditLog.target_entity_id == target_entity_id)
                .order_by(AdminAuditLog.created_at.desc())
                .limit(limit)
            ).all()
        )


# ============================================================
# FARMER USER QUERIES
# ============================================================


SORT_COLUMNS = {
    "full_name": User.full_name,
    "email": User.email,
    "mobile": User.mobile,
    "created_at": User.created_at,
    "updated_at": User.updated_at,
    "is_email_verified": User.is_email_verified,
    "account_status": User.is_suspended,
}


class UserQueryRepository:
    def __init__(self, db: Session):
        self.db = db

    # --------------------------------------------------------
    # Filtering
    # --------------------------------------------------------

    def _apply_filters(self, statement, params: UserListParams):
        statement = statement.outerjoin(
            Farmer, Farmer.user_id == User.id
        )

        if params.q:
            pattern = _like_pattern(params.q)
            statement = statement.where(
                or_(
                    func.lower(User.full_name).like(pattern, escape="\\"),
                    func.lower(User.email).like(pattern, escape="\\"),
                    User.mobile.like(pattern, escape="\\"),
                    cast(User.id, String).like(pattern, escape="\\"),
                )
            )

        if params.verification == "verified":
            statement = statement.where(User.is_email_verified.is_(True))
        elif params.verification == "unverified":
            statement = statement.where(User.is_email_verified.is_(False))
        elif params.verification == "legacy":
            statement = statement.where(User.is_email_verified.is_(None))

        if params.account_status == "suspended":
            statement = statement.where(User.is_suspended.is_(True))
        elif params.account_status == "enabled":
            statement = statement.where(
                User.is_suspended.is_(False), User.is_active.is_(True)
            )
        elif params.account_status == "inactive":
            statement = statement.where(
                User.is_suspended.is_(False), User.is_active.is_(False)
            )

        if params.onboarding == "completed":
            statement = statement.where(Farmer.onboarding_completed.is_(True))
        elif params.onboarding == "pending":
            statement = statement.where(
                Farmer.id.is_not(None),
                Farmer.onboarding_completed.is_(False),
            )
        elif params.onboarding == "no_profile":
            statement = statement.where(Farmer.id.is_(None))

        if params.created_from:
            start, _ = local_day_bounds(params.created_from)
            statement = statement.where(User.created_at >= start)
        if params.created_to:
            _, end = local_day_bounds(params.created_to)
            statement = statement.where(User.created_at < end)

        return statement

    def _ordered(self, statement, params: UserListParams):
        column = SORT_COLUMNS.get(params.sort, User.created_at)
        ordering = column.asc() if params.direction == "asc" else column.desc()
        return statement.order_by(ordering, User.id.asc())

    # --------------------------------------------------------
    # Listing
    # --------------------------------------------------------

    def list(self, params: UserListParams) -> list[User]:
        statement = self._ordered(
            self._apply_filters(select(User), params), params
        )
        statement = statement.offset(
            (params.page - 1) * params.page_size
        ).limit(params.page_size)
        return list(self.db.scalars(statement).unique().all())

    def count(self, params: UserListParams) -> int:
        subquery = self._apply_filters(select(User.id), params).subquery()
        return (
            self.db.scalar(select(func.count()).select_from(subquery)) or 0
        )

    def export_rows(self, params: UserListParams, limit: int = 50_000):
        statement = self._ordered(
            self._apply_filters(select(User, Farmer), params), params
        ).limit(limit)
        result = self.db.execute(
            statement.execution_options(yield_per=500)
        )
        yield from ((row[0], row[1]) for row in result)

    # --------------------------------------------------------
    # Single user
    # --------------------------------------------------------

    def get_user(self, user_id: UUID) -> User | None:
        return self.db.get(User, user_id)

    def get_farmer(self, user_id: UUID) -> Farmer | None:
        return self.db.scalar(
            select(Farmer).where(Farmer.user_id == user_id)
        )

    def lock_user(self, user_id: UUID) -> User | None:
        """Row lock on PostgreSQL; a no-op on SQLite.

        The lock serializes concurrent administrative mutations for the
        same account. Background workers claim their work with
        SKIP LOCKED, so they never wait on this lock.
        """
        statement = select(User).where(User.id == user_id)
        if self.db.bind is not None and self.db.bind.dialect.name == "postgresql":
            statement = statement.with_for_update()
        return self.db.scalar(statement)

    # --------------------------------------------------------
    # Dependency counts (details page + deletion confirmation)
    # --------------------------------------------------------

    def dependency_counts(self, user: User) -> dict[str, int]:
        farmer = self.get_farmer(user.id)
        counts: dict[str, int] = {
            "farmer_profiles": 1 if farmer else 0,
            "farms": 0,
            "crop_seasons": 0,
            "crop_stages": 0,
            "activities": 0,
            "notifications": 0,
            "notification_outbox": 0,
            "ai_conversations": 0,
            "ai_messages": 0,
            "registered_devices": 0,
            "scheduled_jobs": 0,
            "scheduled_job_executions": 0,
            "email_verification_challenges": 0,
            "password_reset_challenges": 0,
        }

        counts["email_verification_challenges"] = (
            self.db.scalar(
                select(func.count())
                .select_from(EmailVerificationChallenge)
                .where(EmailVerificationChallenge.user_id == user.id)
            )
            or 0
        )
        counts["password_reset_challenges"] = (
            self.db.scalar(
                select(func.count())
                .select_from(PasswordResetChallenge)
                .where(PasswordResetChallenge.user_id == str(user.id))
            )
            or 0
        )

        if farmer is None:
            return counts

        counts["farms"] = (
            self.db.scalar(
                select(func.count())
                .select_from(Farm)
                .where(Farm.farmer_id == farmer.id)
            )
            or 0
        )
        counts["crop_seasons"] = (
            self.db.scalar(
                select(func.count())
                .select_from(CropSeason)
                .join(Farm, Farm.id == CropSeason.farm_id)
                .where(Farm.farmer_id == farmer.id)
            )
            or 0
        )
        counts["crop_stages"] = (
            self.db.scalar(
                select(func.count())
                .select_from(CropStage)
                .join(CropSeason, CropSeason.id == CropStage.crop_season_id)
                .join(Farm, Farm.id == CropSeason.farm_id)
                .where(Farm.farmer_id == farmer.id)
            )
            or 0
        )
        counts["activities"] = (
            self.db.scalar(
                select(func.count())
                .select_from(Activity)
                .join(CropSeason, CropSeason.id == Activity.crop_season_id)
                .join(Farm, Farm.id == CropSeason.farm_id)
                .where(Farm.farmer_id == farmer.id)
            )
            or 0
        )
        counts["notifications"] = (
            self.db.scalar(
                select(func.count())
                .select_from(Notification)
                .where(Notification.farmer_id == farmer.id)
            )
            or 0
        )
        counts["notification_outbox"] = (
            self.db.scalar(
                select(func.count())
                .select_from(NotificationOutbox)
                .where(NotificationOutbox.farmer_id == farmer.id)
            )
            or 0
        )
        counts["ai_conversations"] = (
            self.db.scalar(
                select(func.count())
                .select_from(AskFMSession)
                .where(AskFMSession.farmer_id == farmer.id)
            )
            or 0
        )
        counts["ai_messages"] = (
            self.db.scalar(
                select(func.count())
                .select_from(AskFMMessage)
                .join(AskFMSession, AskFMSession.id == AskFMMessage.session_id)
                .where(AskFMSession.farmer_id == farmer.id)
            )
            or 0
        )
        counts["registered_devices"] = (
            self.db.scalar(
                select(func.count())
                .select_from(DeviceToken)
                .where(DeviceToken.farmer_id == farmer.id)
            )
            or 0
        )
        counts["scheduled_jobs"] = (
            self.db.scalar(
                select(func.count())
                .select_from(ScheduledJob)
                .join(Farm, Farm.id == ScheduledJob.farm_id)
                .where(Farm.farmer_id == farmer.id)
            )
            or 0
        )
        counts["scheduled_job_executions"] = (
            self.db.scalar(
                select(func.count())
                .select_from(ScheduledJobExecution)
                .join(ScheduledJob, ScheduledJob.id == ScheduledJobExecution.job_id)
                .join(Farm, Farm.id == ScheduledJob.farm_id)
                .where(Farm.farmer_id == farmer.id)
            )
            or 0
        )
        return counts

    def farm_ids_for_farmer(self, farmer_id: UUID) -> list[UUID]:
        return list(
            self.db.scalars(
                select(Farm.id).where(Farm.farmer_id == farmer_id)
            ).all()
        )


def normalize_uuid(value: str) -> uuid.UUID | None:
    try:
        return uuid.UUID(value)
    except (ValueError, TypeError, AttributeError):
        return None
