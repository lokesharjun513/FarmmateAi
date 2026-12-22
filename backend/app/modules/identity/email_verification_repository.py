"""Repository layer for email verification challenge operations.

Provides atomic database operations for managing email verification
challenges with security controls including rate limiting, cooldown
enforcement, concurrent request safety, and single-use guarantee.

All operations use atomic SQLAlchemy constructs to prevent race conditions
where concurrent requests could otherwise consume or invalidate the same
challenge more than once.
"""

import uuid
from datetime import datetime, timedelta, timezone

from app.core.config import settings
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
    hash_otp,
)
from sqlalchemy import select, update
from sqlalchemy.exc import SQLAlchemyError

RESEND_COOLDOWN_SECONDS = 60


class EmailVerificationChallengeRepository:
    """Repository for email verification challenge CRUD and state
    operations."""

    def __init__(self, session_factory):
        self._session_factory = session_factory

    def create_challenge(
        self,
        user_id: str,
        otp: str,
        *,
        commit: bool = True,
    ) -> EmailVerificationChallenge:
        """Create a new email verification challenge for a user.

        Atomically creates a challenge and invalidates any existing
        unconsumed challenges for the same user.

        Args:
            user_id: The user's UUID string.
            otp: The plaintext 6-digit OTP to hash and store.
            commit: When True (default) commit the change. When False
                the change is flushed inside the caller's transaction so
                user creation and challenge creation commit atomically.

        Returns:
            The newly created EmailVerificationChallenge instance.

        Raises:
            SQLAlchemyError: If database operations fail.
        """
        otp_hash = hash_otp(otp)
        user_uuid = uuid.UUID(user_id)
        try:
            # Revoke all existing unconsumed challenges for this user
            self._session_factory.execute(
                update(EmailVerificationChallenge)
                .where(
                    EmailVerificationChallenge.user_id == user_uuid,
                    EmailVerificationChallenge.is_consumed == 0,
                    EmailVerificationChallenge.is_revoked == 0,
                )
                .values(is_revoked=1)
            )

            cooldown_until = (
                datetime.now(timezone.utc)
                + timedelta(seconds=RESEND_COOLDOWN_SECONDS)
            )

            result = self._session_factory.execute(
                update(EmailVerificationChallenge)
                .where(EmailVerificationChallenge.user_id == user_uuid)
                .values(
                    otp_hash=otp_hash,
                    is_consumed=0,
                    is_revoked=0,
                    verification_attempts=0,
                    created_at=datetime.now(timezone.utc),
                    expires_at=datetime.now(timezone.utc)
                    + timedelta(minutes=settings.OTP_EXPIRE_MINUTES),
                    resend_cooldown_until=cooldown_until,
                )
                .returning(EmailVerificationChallenge.id)
            )
            challenge_id = result.scalar_one_or_none()

            if challenge_id is None:
                challenge = EmailVerificationChallenge(
                    user_id=user_uuid,
                    otp_hash=otp_hash,
                    resend_cooldown_until=cooldown_until,
                )
                self._session_factory.add(challenge)
                self._session_factory.flush()
                challenge_id = challenge.id

            if commit:
                self._session_factory.commit()
            else:
                self._session_factory.flush()

            # Re-fetch to return a fully-populated instance
            challenge = self._session_factory.execute(
                select(EmailVerificationChallenge).where(
                    EmailVerificationChallenge.id == challenge_id
                )
            ).scalars().first()

            return challenge
        except SQLAlchemyError:
            self._session_factory.rollback()
            raise

    def get_active_challenge(
        self, user_id: str
    ) -> EmailVerificationChallenge | None:
        """Get the active (unconsumed, not revoked) challenge for a user.

        Args:
            user_id: The user's UUID string.

        Returns:
            The active EmailVerificationChallenge instance, or None.
        """
        user_uuid = uuid.UUID(user_id)
        result = self._session_factory.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user_uuid,
                EmailVerificationChallenge.is_consumed == 0,
                EmailVerificationChallenge.is_revoked == 0,
            )
        )
        return result.scalars().first()

    def consume_challenge(self, challenge_id: str) -> bool:
        """Atomically mark a challenge as consumed.

        Uses a single UPDATE statement with a WHERE clause that checks
        the challenge is not already consumed/revoked. Returns True if
        the update succeeded.

        Args:
            challenge_id: The UUID string of the challenge to consume.

        Returns:
            True if the challenge was successfully consumed.
        """
        try:
            result = self._session_factory.execute(
                update(EmailVerificationChallenge)
                .where(
                    EmailVerificationChallenge.id == challenge_id,
                    EmailVerificationChallenge.is_consumed == 0,
                    EmailVerificationChallenge.is_revoked == 0,
                )
                .values(is_consumed=1)
                .returning(EmailVerificationChallenge.id)
            )
            consumed_id = result.scalar_one_or_none()
            self._session_factory.commit()
            return consumed_id is not None
        except SQLAlchemyError:
            self._session_factory.rollback()
            raise

    def revoke_challenge(self, challenge_id: str) -> None:
        """Atomically revoke a challenge.

        Args:
            challenge_id: The UUID string of the challenge to revoke.
        """
        try:
            self._session_factory.execute(
                update(EmailVerificationChallenge)
                .where(EmailVerificationChallenge.id == challenge_id)
                .values(is_revoked=1)
            )
            self._session_factory.commit()
        except SQLAlchemyError:
            self._session_factory.rollback()
            raise

    def revoke_challenges_for_user(self, user_id: str) -> None:
        """Atomically revoke all outstanding challenges for a user.

        Args:
            user_id: The user's UUID string.
        """
        user_uuid = uuid.UUID(user_id)
        try:
            self._session_factory.execute(
                update(EmailVerificationChallenge)
                .where(
                    EmailVerificationChallenge.user_id == user_uuid,
                    EmailVerificationChallenge.is_consumed == 0,
                    EmailVerificationChallenge.is_revoked == 0,
                )
                .values(is_revoked=1)
            )
            self._session_factory.commit()
        except SQLAlchemyError:
            self._session_factory.rollback()
            raise

    def increment_attempts(self, challenge_id: str) -> int | None:
        """Atomically reserve one verification attempt.

        The UPDATE only succeeds while the challenge is still active
        and below its attempt cap, so concurrent submissions can never
        exceed ``max_attempts`` evaluated OTP guesses.

        Args:
            challenge_id: The UUID string of the challenge.

        Returns:
            The new verification attempt count, or None when the
            challenge is consumed, revoked, or already at the cap.
        """
        try:
            result = self._session_factory.execute(
                update(EmailVerificationChallenge)
                .where(
                    EmailVerificationChallenge.id == challenge_id,
                    EmailVerificationChallenge.is_consumed == 0,
                    EmailVerificationChallenge.is_revoked == 0,
                    EmailVerificationChallenge.verification_attempts
                    < EmailVerificationChallenge.max_attempts,
                )
                .values(
                    verification_attempts=EmailVerificationChallenge.verification_attempts
                    + 1
                )
                .returning(EmailVerificationChallenge.verification_attempts)
            )
            new_count = result.scalar_one_or_none()
            self._session_factory.commit()
            return new_count
        except SQLAlchemyError:
            self._session_factory.rollback()
            raise

    def get_challenge(self, challenge_id: str) -> EmailVerificationChallenge | None:
        """Get a challenge by its ID.

        Args:
            challenge_id: The UUID string of the challenge.

        Returns:
            The EmailVerificationChallenge instance, or None.
        """
        result = self._session_factory.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.id == challenge_id
            )
        )
        return result.scalars().first()
