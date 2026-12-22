"""PostgreSQL integration tests for the authentication module.

Unlike the SQLite unit tests, these run against a disposable database
cloned from an Alembic-migrated template on the local test PostgreSQL
cluster. They verify UUID columns, timezone-aware timestamps, atomic
transaction boundaries, single-use OTP consumption, concurrent races,
and password-reset token replay protection.
"""

from __future__ import annotations

import re
import threading
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
    verify_otp,
)
from app.modules.identity.email_verification_repository import (
    EmailVerificationChallengeRepository,
)
from app.modules.identity.models import User
from app.modules.identity.repository import UserRepository
from app.modules.identity.schemas import RegisterRequest
from app.modules.identity.security import hash_password, verify_password
from app.modules.identity.service import register_user
from app.modules.password_reset.repository import PasswordResetChallengeRepository
from app.modules.password_reset.service import (
    reset_password,
    verify_reset_otp,
)
from app.shared.exceptions import (
    EmailAlreadyExistsError,
    MobileAlreadyExistsError,
)
from sqlalchemy import select, text, update
from sqlalchemy.exc import SQLAlchemyError

AUTH = "/api/v1/auth"
DEFAULT_PASSWORD = "OldPass123!"
NEW_PASSWORD = "NewPass456!"


# ============================================================
# HELPERS
# ============================================================


def _register_json(**overrides) -> dict:
    data = {
        "full_name": "Test Farmer",
        "mobile": "9876543210",
        "email": "farmer@example.com",
        "password": DEFAULT_PASSWORD,
    }
    data.update(overrides)
    return data


def _otp_from_email(message: dict) -> str:
    match = re.search(r"\b(\d{6})\b", message["text_content"])
    assert match, "OTP missing from captured email"
    return match.group(1)


def _emails(api, address: str, subject_fragment: str) -> list[dict]:
    return [
        message
        for message in api.sent
        if message["to_address"] == address
        and subject_fragment in message["subject"]
    ]


def _register(api, **overrides):
    payload = _register_json(**overrides)
    response = api.client.post(f"{AUTH}/register", json=payload)
    assert response.status_code == 200, response.text
    matching = _emails(api, payload["email"], "Verify Your Email")
    assert len(matching) == 1
    return response, _otp_from_email(matching[0]), payload


def _verify_email(api, email: str, otp: str):
    return api.client.post(
        f"{AUTH}/verify-email-otp", json={"email": email, "otp": otp}
    )


def _login(client, identifier: str, password: str):
    return client.post(
        f"{AUTH}/login",
        json={"identifier": identifier, "password": password},
    )


def _register_and_verify(api, **overrides) -> dict:
    _, otp, payload = _register(api, **overrides)
    response = _verify_email(api, payload["email"], otp)
    assert response.status_code == 200, response.text
    return payload


def _forgot(api, identifier: str):
    return api.client.post(
        f"{AUTH}/forgot-password", json={"identifier": identifier}
    )


def _request_reset_otp(api, email: str) -> str:
    response = _forgot(api, email)
    assert response.status_code == 200, response.text
    assert response.json()["data"]["status"] == "sent"
    emails = _emails(api, email, "Password Reset Code")
    assert len(emails) == 1
    return _otp_from_email(emails[0])


def _verify_reset(api, email: str, otp: str):
    return api.client.post(
        f"{AUTH}/verify-reset-otp", json={"email": email, "otp": otp}
    )


def _reset(api, token: str, new_password: str = NEW_PASSWORD):
    return api.client.post(
        f"{AUTH}/reset-password",
        json={"reset_token": token, "new_password": new_password},
    )


def _run_concurrently(callables):
    barrier = threading.Barrier(len(callables))

    def runner(fn):
        barrier.wait(timeout=15)
        try:
            return ("ok", fn())
        except Exception as exc:  # noqa: BLE001 - returned to the test
            return ("error", exc)

    with ThreadPoolExecutor(max_workers=len(callables)) as executor:
        futures = [executor.submit(runner, fn) for fn in callables]
        return [future.result(timeout=45) for future in futures]


def _with_session(session_factory, fn):
    def inner():
        db = session_factory()
        try:
            return fn(db)
        finally:
            db.close()

    return inner


# ============================================================
# SCHEMA
# ============================================================


def test_migrated_schema_uses_uuid_timezone_fk_and_indexes(pg_engine):
    with pg_engine.connect() as conn:
        assert (
            conn.execute(
                text(
                    "SELECT data_type FROM information_schema.columns "
                    "WHERE table_name='users' AND column_name='id'"
                )
            ).scalar_one()
            == "uuid"
        )
        assert (
            conn.execute(
                text(
                    "SELECT udt_name FROM information_schema.columns "
                    "WHERE table_name='users' "
                    "AND column_name='password_changed_at'"
                )
            ).scalar_one()
            == "timestamptz"
        )
        assert (
            conn.execute(
                text(
                    "SELECT data_type FROM information_schema.columns "
                    "WHERE table_name='email_verification_challenges' "
                    "AND column_name='user_id'"
                )
            ).scalar_one()
            == "uuid"
        )
        delete_action = conn.execute(
            text(
                "SELECT confdeltype FROM pg_constraint "
                "WHERE conname='fk_email_verification_challenges_user_id_users'"
            )
        ).scalar_one()
        assert delete_action == "c"

        indexes = {
            row[0]
            for row in conn.execute(
                text(
                    "SELECT indexname FROM pg_indexes "
                    "WHERE tablename IN "
                    "('users', 'email_verification_challenges')"
                )
            )
        }
        assert {
            "ix_users_is_email_verified",
            "ix_users_is_active",
            "ix_email_verification_challenges_user_id",
            "uq_email_verification_challenges_user_id",
        } <= indexes

        assert (
            conn.execute(
                text("SELECT version_num FROM alembic_version")
            ).scalar_one()
            == "a1b2c3d4e5f6"
        )


# ============================================================
# REGISTRATION
# ============================================================


def test_registration_is_atomic_and_creates_one_challenge(api, pg_session):
    response, otp, payload = _register(api)
    body = response.json()
    assert body["success"] is True
    data = body["data"]
    assert data["is_active"] is False
    assert data["is_email_verified"] is False
    user_id = UUID(data["id"])

    user = UserRepository(pg_session).get_by_email(payload["email"])
    assert user is not None
    assert user.id == user_id
    assert user.mobile == payload["mobile"]
    assert user.password_hash != payload["password"]
    assert verify_password(payload["password"], user.password_hash)

    challenges = (
        pg_session.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user_id
            )
        )
        .scalars()
        .all()
    )
    assert len(challenges) == 1
    challenge = challenges[0]
    assert challenge.is_consumed == 0
    assert challenge.is_revoked == 0
    assert verify_otp(otp, challenge.otp_hash)

    assert len(api.sent) == 1
    assert api.sent[0]["to_address"] == payload["email"]


def test_duplicate_registration_returns_409_and_keeps_one_user(api, pg_session):
    _register(api)

    duplicate_email = api.client.post(
        f"{AUTH}/register",
        json=_register_json(mobile="9999999999"),
    )
    assert duplicate_email.status_code == 409

    duplicate_mobile = api.client.post(
        f"{AUTH}/register",
        json=_register_json(email="other@example.com", mobile="9876543210"),
    )
    assert duplicate_mobile.status_code == 409

    users = pg_session.execute(select(User)).scalars().all()
    assert len(users) == 1


def test_concurrent_duplicate_registration_has_single_winner(
    api, pg_session_factory, pg_session
):
    payload = _register_json()
    request = RegisterRequest(**payload)

    def attempt():
        return _with_session(
            pg_session_factory,
            lambda db: register_user(UserRepository(db), request),
        )()

    results = _run_concurrently([attempt, attempt, attempt, attempt])
    successes = [value for status, value in results if status == "ok"]
    failures = [value for status, value in results if status == "error"]

    assert len(successes) == 1, results
    assert len(failures) == 3, results
    assert all(
        isinstance(exc, (EmailAlreadyExistsError, MobileAlreadyExistsError))
        for exc in failures
    ), failures

    users = (
        pg_session.execute(select(User).where(User.email == payload["email"]))
        .scalars()
        .all()
    )
    assert len(users) == 1
    challenges = (
        pg_session.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == users[0].id
            )
        )
        .scalars()
        .all()
    )
    assert len(challenges) == 1


def test_registration_rolls_back_user_when_challenge_creation_fails(
    api, pg_session, monkeypatch
):
    payload = _register_json(email="rollback@example.com", mobile="9000000011")
    request = RegisterRequest(**payload)

    def boom(self, user_id, otp, *, commit=True):
        raise SQLAlchemyError("simulated challenge failure")

    monkeypatch.setattr(
        EmailVerificationChallengeRepository, "create_challenge", boom
    )

    with pytest.raises(SQLAlchemyError):
        register_user(UserRepository(pg_session), request)

    assert pg_session.execute(select(User)).scalars().all() == []
    assert (
        pg_session.execute(select(EmailVerificationChallenge)).scalars().all()
        == []
    )
    assert api.sent == []


# ============================================================
# EMAIL VERIFICATION
# ============================================================


def test_verify_email_activates_account_and_allows_login(api, pg_session):
    _, otp, payload = _register(api)
    email = payload["email"]

    before = _login(api.client, email, DEFAULT_PASSWORD)
    assert before.status_code == 200
    assert before.json()["data"]["verification_required"] is True
    assert before.json()["data"]["access_token"] == ""

    wrong = "000000" if otp != "000000" else "111111"
    assert _verify_email(api, email, wrong).status_code == 400

    verified = _verify_email(api, email, otp)
    assert verified.status_code == 200, verified.text

    user = UserRepository(pg_session).get_by_email(email)
    assert user.is_email_verified is True
    assert user.is_active is True
    assert user.email_verified_at is not None
    assert user.email_verified_at.tzinfo is not None

    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    assert challenge.is_consumed == 1

    # OTP is single use: replaying it must fail.
    assert _verify_email(api, email, otp).status_code == 400

    login = _login(api.client, email, DEFAULT_PASSWORD)
    assert login.status_code == 200
    assert login.json()["data"]["verification_required"] is False
    token = login.json()["data"]["access_token"]
    assert token

    me = api.client.get(
        f"{AUTH}/me", headers={"Authorization": f"Bearer {token}"}
    )
    assert me.status_code == 200
    assert me.json()["data"]["email"] == email

    mobile_login = _login(api.client, payload["mobile"], DEFAULT_PASSWORD)
    assert mobile_login.status_code == 200
    assert mobile_login.json()["data"]["access_token"]


def test_five_wrong_email_otps_consume_challenge(api, pg_session):
    _, otp, payload = _register(api)
    wrong = "000000" if otp != "000000" else "111111"

    for _ in range(5):
        assert _verify_email(api, payload["email"], wrong).status_code == 400

    assert _verify_email(api, payload["email"], otp).status_code == 400

    user = UserRepository(pg_session).get_by_email(payload["email"])
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    assert challenge.is_consumed == 1
    assert user.is_email_verified is False


def test_expired_email_otp_is_rejected_and_consumed(api, pg_session):
    _, otp, payload = _register(api)
    user = UserRepository(pg_session).get_by_email(payload["email"])
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    challenge.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
    pg_session.commit()

    assert _verify_email(api, payload["email"], otp).status_code == 400

    pg_session.expire_all()
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    assert challenge.is_consumed == 1

    user = UserRepository(pg_session).get_by_email(payload["email"])
    assert user.is_email_verified is False
    assert user.is_active is False


def test_resend_email_otp_replaces_challenge_and_old_otp_fails(
    api, pg_session
):
    _, old_otp, payload = _register(api)
    email = payload["email"]

    cooldown = api.client.post(
        f"{AUTH}/resend-email-otp", json={"email": email}
    )
    assert cooldown.status_code == 200
    assert cooldown.json()["data"]["status"] == "sent"
    assert cooldown.json()["message"] == (
        "If an account exists, a verification code will be sent."
    )
    # Cooldown is enforced server-side without exposing it in the response.
    assert len(_emails(api, email, "Verify Your Email")) == 1

    user = UserRepository(pg_session).get_by_email(email)
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    original_hash = challenge.otp_hash

    new_otp = old_otp
    for _ in range(10):
        pg_session.execute(
            update(EmailVerificationChallenge)
            .where(EmailVerificationChallenge.id == challenge.id)
            .values(
                resend_cooldown_until=datetime.now(timezone.utc)
                - timedelta(seconds=1)
            )
        )
        pg_session.commit()

        before_count = len(_emails(api, email, "Verify Your Email"))
        response = api.client.post(
            f"{AUTH}/resend-email-otp", json={"email": email}
        )
        assert response.status_code == 200
        assert response.json()["data"]["status"] == "sent"

        emails = _emails(api, email, "Verify Your Email")
        assert len(emails) == before_count + 1
        new_otp = _otp_from_email(emails[-1])
        if new_otp != old_otp:
            break

    assert new_otp != old_otp

    pg_session.expire_all()
    challenges = (
        pg_session.execute(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user.id
            )
        )
        .scalars()
        .all()
    )
    assert len(challenges) == 1
    challenge = challenges[0]
    assert challenge.otp_hash != original_hash
    assert verify_otp(new_otp, challenge.otp_hash)
    assert challenge.is_consumed == 0
    assert challenge.is_revoked == 0

    assert _verify_email(api, email, old_otp).status_code == 400
    assert _verify_email(api, email, new_otp).status_code == 200


def test_concurrent_email_verification_has_single_winner(
    api, pg_session_factory, pg_session
):
    from app.modules.identity.email_verification_service import (
        verify_email_otp,
    )

    _, otp, payload = _register(api)
    email = payload["email"]

    def attempt():
        return _with_session(
            pg_session_factory,
            lambda db: verify_email_otp(email, otp, db),
        )()

    results = _run_concurrently([attempt, attempt])
    assert all(status == "ok" for status, _ in results), results
    values = [value for _, value in results]
    assert sum(1 for value in values if value is not None) == 1

    user = UserRepository(pg_session).get_by_email(email)
    assert user.is_email_verified is True
    assert user.is_active is True
    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    assert challenge.is_consumed == 1


# ============================================================
# ACCOUNT / TOKEN STATE
# ============================================================


def test_legacy_null_email_verification_account_can_login(api, pg_session):
    user = User(
        full_name="Legacy Farmer",
        mobile="9000000001",
        email="legacy@example.com",
        password_hash=hash_password("LegacyPass123!"),
        is_active=True,
        is_email_verified=None,
    )
    pg_session.add(user)
    pg_session.commit()

    login = _login(api.client, "legacy@example.com", "LegacyPass123!")
    assert login.status_code == 200
    token = login.json()["data"]["access_token"]
    assert token
    me = api.client.get(
        f"{AUTH}/me", headers={"Authorization": f"Bearer {token}"}
    )
    assert me.status_code == 200


def test_disabled_account_existing_token_is_rejected(api, pg_session):
    _register_and_verify(api)
    email = "farmer@example.com"
    token = _login(api.client, email, DEFAULT_PASSWORD).json()["data"][
        "access_token"
    ]

    user = UserRepository(pg_session).get_by_email(email)
    user.is_active = False
    pg_session.commit()

    me = api.client.get(
        f"{AUTH}/me", headers={"Authorization": f"Bearer {token}"}
    )
    assert me.status_code == 401
    assert _login(api.client, email, DEFAULT_PASSWORD).status_code == 401


# ============================================================
# PASSWORD RESET
# ============================================================


def test_forgot_password_sends_to_registered_email_for_email_and_mobile(
    api,
):
    _register_and_verify(api)
    email = "farmer@example.com"

    response = _forgot(api, "9876543210")
    assert response.status_code == 200
    assert response.json()["success"] is True
    assert response.json()["data"]["status"] == "sent"

    reset_emails = _emails(api, email, "Password Reset Code")
    assert len(reset_emails) == 1
    assert reset_emails[0]["to_address"] == email
    assert _otp_from_email(reset_emails[0])

    sent_count = len(api.sent)
    unknown = _forgot(api, "nobody@example.com")
    assert unknown.status_code == 200
    assert unknown.json()["message"] == response.json()["message"]
    assert unknown.json()["data"]["status"] == "sent"
    assert len(api.sent) == sent_count


def test_reset_otp_wrong_and_expired_rejected(api, pg_session):
    _register_and_verify(api)
    email = "farmer@example.com"
    otp = _request_reset_otp(api, email)
    wrong = "000000" if otp != "000000" else "111111"

    assert _verify_reset(api, email, wrong).status_code == 400

    user = UserRepository(pg_session).get_by_email(email)
    challenge = PasswordResetChallengeRepository(
        pg_session
    ).get_active_challenge(str(user.id))
    assert challenge is not None
    challenge.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
    pg_session.commit()

    assert _verify_reset(api, email, otp).status_code == 400

    pg_session.expire_all()
    user = UserRepository(pg_session).get_by_email(email)
    assert (
        PasswordResetChallengeRepository(pg_session).get_active_challenge(
            str(user.id)
        )
        is None
    )


def test_concurrent_reset_otp_verification_issues_one_authorization(
    api, pg_session_factory
):
    _register_and_verify(api)
    email = "farmer@example.com"
    otp = _request_reset_otp(api, email)

    def attempt():
        return _with_session(
            pg_session_factory,
            lambda db: verify_reset_otp(email, otp, db),
        )()

    results = _run_concurrently([attempt, attempt])
    assert all(status == "ok" for status, _ in results), results
    values = [value for _, value in results]
    successes = [value for value in values if value is not None]
    assert len(successes) == 1
    assert successes[0]["reset_authorization"]

    replay = _with_session(
        pg_session_factory,
        lambda db: verify_reset_otp(email, otp, db),
    )()
    assert replay is None


def test_password_reset_replay_rejected_and_old_tokens_invalidated(
    api, pg_session
):
    _register_and_verify(api)
    email = "farmer@example.com"

    old_token = _login(api.client, email, DEFAULT_PASSWORD).json()["data"][
        "access_token"
    ]
    assert (
        api.client.get(
            f"{AUTH}/me", headers={"Authorization": f"Bearer {old_token}"}
        ).status_code
        == 200
    )

    otp = _request_reset_otp(api, email)
    verify = _verify_reset(api, email, otp)
    assert verify.status_code == 200
    reset_token = verify.json()["data"]["reset_authorization"]

    # Reset authorization cannot be used as an access token.
    assert (
        api.client.get(
            f"{AUTH}/me",
            headers={"Authorization": f"Bearer {reset_token}"},
        ).status_code
        == 401
    )

    first = _reset(api, reset_token, NEW_PASSWORD)
    assert first.status_code == 200
    assert first.json()["success"] is True

    # Replaying the same reset authorization must fail and must not
    # change the password a second time.
    replay = _reset(api, reset_token, "ThirdPass789!")
    assert replay.status_code == 400

    old_me = api.client.get(
        f"{AUTH}/me", headers={"Authorization": f"Bearer {old_token}"}
    )
    assert old_me.status_code == 401

    assert _login(api.client, email, DEFAULT_PASSWORD).status_code == 401
    assert _login(api.client, email, "ThirdPass789!").status_code == 401

    fresh = _login(api.client, email, NEW_PASSWORD)
    assert fresh.status_code == 200
    new_token = fresh.json()["data"]["access_token"]
    assert (
        api.client.get(
            f"{AUTH}/me", headers={"Authorization": f"Bearer {new_token}"}
        ).status_code
        == 200
    )

    user = UserRepository(pg_session).get_by_email(email)
    assert verify_password(NEW_PASSWORD, user.password_hash)
    assert not verify_password(DEFAULT_PASSWORD, user.password_hash)
    assert user.password_changed_at is not None
    assert user.password_changed_at.tzinfo is not None


def test_concurrent_reset_password_has_single_winner(
    api, pg_session_factory, pg_session
):
    _register_and_verify(api)
    email = "farmer@example.com"
    otp = _request_reset_otp(api, email)
    token = _verify_reset(api, email, otp).json()["data"][
        "reset_authorization"
    ]

    passwords = ["WinnerPass111!", "WinnerPass222!"]

    def attempt(password: str):
        def run(db):
            try:
                return reset_password(token, password, db)
            except ValueError as exc:
                return exc

        return _with_session(pg_session_factory, run)()

    results = _run_concurrently(
        [lambda: attempt(passwords[0]), lambda: attempt(passwords[1])]
    )
    assert all(status == "ok" for status, _ in results), results
    outcomes = [value for _, value in results]
    assert sum(1 for value in outcomes if isinstance(value, dict)) == 1
    assert sum(1 for value in outcomes if isinstance(value, ValueError)) == 1

    user = UserRepository(pg_session).get_by_email(email)
    matched = [
        password
        for password in passwords
        if verify_password(password, user.password_hash)
    ]
    assert len(matched) == 1
    winner_password = matched[0]
    loser_password = (
        passwords[1] if winner_password == passwords[0] else passwords[0]
    )

    assert _login(api.client, email, winner_password).status_code == 200
    assert _login(api.client, email, loser_password).status_code == 401


def test_reset_password_rejects_access_token(api):
    _register_and_verify(api)
    email = "farmer@example.com"
    access_token = _login(api.client, email, DEFAULT_PASSWORD).json()["data"][
        "access_token"
    ]

    response = _reset(api, access_token, NEW_PASSWORD)
    assert response.status_code == 400
    assert _login(api.client, email, DEFAULT_PASSWORD).status_code == 200


# ============================================================
# DISABLED EMAIL PROVIDER
# ============================================================


def test_disabled_email_provider_registration_still_creates_challenge(
    api_client_disabled_email, pg_session
):
    payload = _register_json(
        email="disabled@example.com", mobile="9000000002"
    )
    response = api_client_disabled_email.post(
        f"{AUTH}/register", json=payload
    )
    assert response.status_code == 200, response.text

    user = UserRepository(pg_session).get_by_email(payload["email"])
    assert user is not None
    assert user.is_active is False
    assert user.is_email_verified is False

    challenge = pg_session.execute(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    ).scalar_one()
    assert challenge.is_consumed == 0
    assert challenge.is_revoked == 0
    assert challenge.otp_hash

    resend = api_client_disabled_email.post(
        f"{AUTH}/resend-email-otp", json={"email": payload["email"]}
    )
    assert resend.status_code == 200
