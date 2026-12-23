"""Refresh-token issue, rotation and revocation.

Tokens are opaque random strings; only their SHA-256 hash is stored.
Rotation is single-use: every successful refresh revokes the presented
token and issues a replacement in the same family. Reusing a revoked
token revokes the entire family (theft detection).
"""

import hashlib
import secrets
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from app.core.config import settings
from app.modules.identity.jwt import create_access_token
from app.modules.identity.models import User
from app.modules.identity.refresh_models import RefreshToken


class RefreshError(Exception):
    """The refresh token is invalid, expired or revoked."""

    def __init__(self, reason: str):
        self.reason = reason
        super().__init__(reason)


def _hash_token(raw: str) -> str:
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()


def _as_utc(value: datetime) -> datetime:
    # SQLite-backed tests may return naive timestamps.
    return value if value.tzinfo is not None else value.replace(tzinfo=UTC)


def issue_refresh_token(
    db: Session,
    user_id: uuid.UUID,
    *,
    family_id: uuid.UUID | None = None,
    commit: bool = True,
) -> str:
    """Create and persist a refresh token, returning its raw value once."""

    raw = secrets.token_urlsafe(48)

    row = RefreshToken(
        user_id=user_id,
        token_hash=_hash_token(raw),
        family_id=family_id or uuid.uuid4(),
        expires_at=datetime.now(UTC)
        + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS),
    )

    db.add(row)
    if commit:
        db.commit()
    else:
        db.flush()

    return raw


def rotate_refresh_token(db: Session, raw: str) -> tuple[str, str]:
    """Exchange a refresh token for a new access + refresh pair.

    Returns (access_token, refresh_token). Raises RefreshError when the
    presented token is unknown, expired or revoked.
    """

    # Lock the row for the whole rotation: a concurrent request with the same
    # token blocks here, then sees the rotated state and is treated as a
    # replay. Without the lock both requests could consume the token.
    row = db.execute(
        select(RefreshToken)
        .where(RefreshToken.token_hash == _hash_token(raw))
        .with_for_update()
    ).scalar_one_or_none()

    if row is None:
        raise RefreshError("invalid")

    now = datetime.now(UTC)

    if row.revoked_at is not None:
        # Reuse of a rotated token: assume theft and revoke the family.
        db.execute(
            update(RefreshToken)
            .where(
                RefreshToken.family_id == row.family_id,
                RefreshToken.revoked_at.is_(None),
            )
            .values(revoked_at=now)
        )
        db.commit()
        raise RefreshError("revoked")

    if _as_utc(row.expires_at) <= now:
        raise RefreshError("expired")

    user = db.get(User, row.user_id)

    if (
        user is None
        or not user.is_active
        or user.is_suspended
        or user.deletion_pending_at is not None
    ):
        raise RefreshError("invalid")

    raw_new = issue_refresh_token(
        db,
        user.id,
        family_id=row.family_id,
        commit=False,
    )

    new_row = db.execute(
        select(RefreshToken).where(RefreshToken.token_hash == _hash_token(raw_new))
    ).scalar_one()

    row.revoked_at = now
    row.replaced_by_id = new_row.id

    db.commit()

    return create_access_token(str(user.id)), raw_new


def revoke_refresh_token(db: Session, raw: str | None) -> bool:
    """Revoke one refresh token (logout). Idempotent; never raises."""

    if not raw:
        return False

    row = db.execute(
        select(RefreshToken).where(RefreshToken.token_hash == _hash_token(raw))
    ).scalar_one_or_none()

    if row is None or row.revoked_at is not None:
        return False

    row.revoked_at = datetime.now(UTC)
    db.commit()

    return True


def cleanup_cutoff(
    *, grace_days: int = 7, now: datetime | None = None
) -> datetime:
    """Rows expiring before this instant are safe to delete.

    The grace period keeps recently expired rows around long enough for
    replay investigations and for clocks that are slightly behind.
    """
    return (now or datetime.now(UTC)) - timedelta(days=max(grace_days, 0))


def count_expired_refresh_tokens(
    db: Session, *, grace_days: int = 7, now: datetime | None = None
) -> int:
    cutoff = cleanup_cutoff(grace_days=grace_days, now=now)
    return db.execute(
        select(func.count())
        .select_from(RefreshToken)
        .where(RefreshToken.expires_at < cutoff)
    ).scalar_one()


def cleanup_refresh_tokens(
    db: Session, *, grace_days: int = 7, now: datetime | None = None
) -> int:
    """Delete refresh tokens that expired beyond the grace period.

    Only rows past ``expires_at`` are removed: an expired token can never
    authenticate again, while unexpired rotated/revoked rows stay for replay
    detection within their family. Returns the number of deleted rows.
    """

    cutoff = cleanup_cutoff(grace_days=grace_days, now=now)

    result = db.execute(
        delete(RefreshToken).where(RefreshToken.expires_at < cutoff)
    )
    db.commit()

    return result.rowcount or 0
