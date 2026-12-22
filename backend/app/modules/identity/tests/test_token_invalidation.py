"""Token invalidation and JWT backward-compatibility tests.

Covers the password-changed invalidation in ``get_current_user``:
fractional ``iat_ts``, legacy ``iat`` fallback, same-second changes,
naive/aware database timestamps, malformed claims and reset-token
rejection.
"""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta, timezone
from types import SimpleNamespace

import pytest
from fastapi import HTTPException
from fastapi.security import HTTPAuthorizationCredentials
import jwt as pyjwt

import app.modules.identity.jwt as jwt_module
from app.core.auth import get_current_user
from app.core.config import settings
from app.modules.identity.jwt import create_token_payload
from app.modules.identity.repository import UserRepository

USER_ID = str(uuid.uuid4())


def _token(payload: dict) -> str:
    return pyjwt.encode(
        payload, settings.JWT_SECRET_KEY, algorithm=settings.JWT_ALGORITHM
    )


def _payload(**overrides) -> dict:
    base = {
        "sub": USER_ID,
        "type": "access",
        "exp": datetime.now(UTC) + timedelta(minutes=5),
        "jti": str(uuid.uuid4()),
    }
    base.update(overrides)
    return base


def _authorize(monkeypatch, token: str, changed_at: datetime | None):
    user = SimpleNamespace(
        id=uuid.UUID(USER_ID),
        is_active=True,
        is_suspended=False,
        auth_revoked_at=None,
        password_changed_at=changed_at,
    )
    monkeypatch.setattr(
        UserRepository, "get_by_id", lambda self, user_id: user
    )
    return get_current_user(
        credentials=HTTPAuthorizationCredentials(
            scheme="Bearer", credentials=token
        ),
        db=None,
    )


def _assert_rejected(monkeypatch, token: str, changed_at: datetime | None):
    with pytest.raises(HTTPException) as exc_info:
        _authorize(monkeypatch, token, changed_at)
    assert exc_info.value.status_code == 401


# ======================================================================
# Issuance
# ======================================================================


def test_new_tokens_carry_fractional_iat_ts(monkeypatch):
    fixed = datetime(2026, 1, 1, 12, 0, 0, 123456, tzinfo=UTC)

    class _FixedDatetime(datetime):
        @classmethod
        def now(cls, tz=None):
            return fixed

    monkeypatch.setattr(jwt_module, "datetime", _FixedDatetime)

    payload = create_token_payload(USER_ID)

    assert payload["iat"] == fixed
    assert isinstance(payload["iat_ts"], float)
    assert payload["iat_ts"] == pytest.approx(fixed.timestamp(), abs=1e-9)

    decoded = pyjwt.decode(
        _token(payload),
        settings.JWT_SECRET_KEY,
        algorithms=[settings.JWT_ALGORITHM],
        options={"verify_exp": False},
    )
    assert decoded["iat"] == int(fixed.timestamp())
    assert decoded["iat_ts"] == pytest.approx(fixed.timestamp(), abs=1e-9)


# ======================================================================
# Legacy tokens / before-after password change
# ======================================================================


def test_legacy_token_without_iat_ts_uses_iat(monkeypatch):
    changed_at = datetime(2026, 1, 1, 12, 0, 5, tzinfo=UTC)
    iat = int(datetime(2026, 1, 1, 12, 0, 10, tzinfo=UTC).timestamp())

    assert _authorize(monkeypatch, _token(_payload(iat=iat)), changed_at)

    old_iat = int(datetime(2026, 1, 1, 12, 0, 0, tzinfo=UTC).timestamp())
    _assert_rejected(monkeypatch, _token(_payload(iat=old_iat)), changed_at)


def test_tokens_around_password_change(monkeypatch):
    changed_at = datetime(2026, 1, 1, 12, 0, 5, tzinfo=UTC)

    before = _payload(iat_ts=(changed_at - timedelta(seconds=1)).timestamp())
    after = _payload(iat_ts=(changed_at + timedelta(seconds=1)).timestamp())

    _assert_rejected(monkeypatch, _token(before), changed_at)
    assert _authorize(monkeypatch, _token(after), changed_at)


def test_same_second_password_change_uses_sub_second_precision(monkeypatch):
    changed_at = datetime(2026, 1, 1, 12, 0, 0, 500000, tzinfo=UTC)

    just_before = _payload(iat_ts=(changed_at - timedelta(milliseconds=100)).timestamp())
    just_after = _payload(iat_ts=(changed_at + timedelta(milliseconds=100)).timestamp())

    _assert_rejected(monkeypatch, _token(just_before), changed_at)
    assert _authorize(monkeypatch, _token(just_after), changed_at)

    # Legacy whole-second tokens cannot prove they were issued after the
    # change, so the same second fails closed.
    legacy = _payload(iat=int(changed_at.timestamp()))
    _assert_rejected(monkeypatch, _token(legacy), changed_at)


def test_null_password_changed_at_accepts_all_tokens(monkeypatch):
    assert _authorize(monkeypatch, _token(_payload(iat=0)), None)


# ======================================================================
# Naive / aware database timestamps
# ======================================================================


def test_naive_and_aware_password_changed_at():
    naive_changed = datetime(2026, 1, 1, 12, 0, 5)  # noqa: DTZ001 - naive is the point
    aware_changed = datetime(2026, 1, 1, 17, 30, 5, tzinfo=timezone(timedelta(hours=5, minutes=30)))
    after = _payload(iat_ts=datetime(2026, 1, 1, 12, 0, 10, tzinfo=UTC).timestamp())
    before = _payload(iat_ts=datetime(2026, 1, 1, 12, 0, 0, tzinfo=UTC).timestamp())

    for changed_at in (naive_changed, aware_changed):
        with pytest.MonkeyPatch.context() as mp:
            assert _authorize(mp, _token(after), changed_at)
        with pytest.MonkeyPatch.context() as mp:
            _assert_rejected(mp, _token(before), changed_at)


# ======================================================================
# Missing / malformed claims must fail closed
# ======================================================================


def test_token_without_timestamp_claim_is_rejected(monkeypatch):
    changed_at = datetime(2026, 1, 1, 12, 0, 5, tzinfo=UTC)
    _assert_rejected(monkeypatch, _token(_payload()), changed_at)


def test_explicit_null_iat_ts_does_not_shadow_iat(monkeypatch):
    changed_at = datetime(2026, 1, 1, 12, 0, 5, tzinfo=UTC)
    old_iat = int(datetime(2026, 1, 1, 12, 0, 0, tzinfo=UTC).timestamp())
    new_iat = int(datetime(2026, 1, 1, 12, 0, 10, tzinfo=UTC).timestamp())

    _assert_rejected(
        monkeypatch, _token(_payload(iat_ts=None, iat=old_iat)), changed_at
    )
    assert _authorize(
        monkeypatch, _token(_payload(iat_ts=None, iat=new_iat)), changed_at
    )


@pytest.mark.parametrize(
    "bad_value",
    ["not-a-number", {}, [1], float("nan"), float("inf")],
)
def test_malformed_iat_ts_is_rejected(monkeypatch, bad_value):
    changed_at = datetime(2026, 1, 1, 12, 0, 5, tzinfo=UTC)
    _assert_rejected(
        monkeypatch, _token(_payload(iat_ts=bad_value)), changed_at
    )


# ======================================================================
# Reset authorization is not an access token
# ======================================================================


def test_reset_authorization_cannot_access_protected_endpoint(monkeypatch):
    changed_at = None
    token = _token(_payload(type="password_reset"))
    _assert_rejected(monkeypatch, token, changed_at)


# ======================================================================
# Account states are rejected
# ======================================================================


@pytest.mark.parametrize(
    "attrs",
    [
        {"is_active": False},
        {"is_suspended": True},
        {"deletion_pending_at": datetime(2026, 1, 1, tzinfo=UTC)},
    ],
)
def test_inactive_suspended_and_deletion_pending_users_are_rejected(
    monkeypatch, attrs
):
    user = dict(
        id=uuid.UUID(USER_ID),
        is_active=True,
        is_suspended=False,
        auth_revoked_at=None,
        password_changed_at=None,
    )
    user.update(attrs)
    monkeypatch.setattr(
        UserRepository,
        "get_by_id",
        lambda self, user_id: SimpleNamespace(**user),
    )

    with pytest.raises(HTTPException) as exc_info:
        get_current_user(
            credentials=HTTPAuthorizationCredentials(
                scheme="Bearer", credentials=_token(_payload())
            ),
            db=None,
        )
    assert exc_info.value.status_code == 401
