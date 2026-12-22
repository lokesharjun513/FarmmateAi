"""User administration behaviour: search, detail, edit, suspension,
identity controls, CSV export and safe deletion."""

from __future__ import annotations

import re
from datetime import date, datetime, timedelta, timezone
from uuid import uuid4

import pytest
from sqlalchemy import select

from app.admin import audit
from app.admin.models import AdminAuditLog
from app.admin.services import ServiceError, delete_user, update_user
from app.modules.activity.models import Activity, ActivityType
from app.modules.chat.models import AskFMMessage, AskFMRole, AskFMSession
from app.modules.crop_season.models import CropSeason, FarmingSeason
from app.modules.crop_stage.models import CropStage
from app.modules.farm.models import Farm
from app.modules.farmer.models import Farmer
from app.modules.identity.email_verification_models import (
    EmailVerificationChallenge,
    generate_otp,
)
from app.modules.identity.email_verification_repository import (
    EmailVerificationChallengeRepository,
)
from app.modules.identity.jwt import create_access_token
from app.modules.identity.models import User
from app.modules.notifications.models import Notification, NotificationType
from app.modules.notifications.models_device import DeviceToken
from app.modules.notifications.models_outbox import NotificationOutbox
from app.modules.password_reset.models import PasswordResetChallenge
from app.modules.password_reset.service import _issue_reset_authorization, reset_password
from app.modules.scheduler.models import (
    ScheduledJob,
    ScheduledJobExecution,
)

from .conftest import ADMIN_PASSWORD, extract_csrf


# ============================================================
# Factories
# ============================================================


def _seed_user(db, **overrides) -> User:
    values = {
        "full_name": "Farmer One",
        "mobile": "9876500001",
        "email": "farmer1@example.com",
        "password_hash": "secret-hash-value",
        "is_active": True,
        "is_email_verified": True,
    }
    values.update(overrides)
    user = User(**values)
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


def _seed_farmer(db, user, *, onboarding_completed=False) -> Farmer:
    farmer = Farmer(
        user_id=user.id,
        preferred_language="Telugu",
        experience_years=4,
        profile_completion=50,
        onboarding_completed=onboarding_completed,
    )
    db.add(farmer)
    db.commit()
    db.refresh(farmer)
    return farmer


def _seed_farm(db, farmer) -> Farm:
    farm = Farm(
        farmer_id=farmer.id,
        farm_name="Home Farm",
        state="Telangana",
        district="Warangal",
        mandal="Hanamkonda",
        village="Kazipet",
        latitude=17.385,
        longitude=78.4867,
        land_area=2.5,
    )
    db.add(farm)
    db.commit()
    db.refresh(farm)
    return farm


def _seed_full_account(db) -> dict:
    user = _seed_user(db)
    farmer = _seed_farmer(db, user)
    farm = _seed_farm(db, farmer)

    season = CropSeason(
        farm_id=farm.id,
        crop_name="Rice",
        land_area=1.5,
        season=FarmingSeason.KHARIF,
        year=2026,
        sowing_date=date(2026, 6, 1),
    )
    db.add(season)
    db.flush()

    stage = CropStage(
        crop_season_id=season.id,
        name="Nursery",
        stage_order=1,
        start_day=1,
        end_day=10,
    )
    db.add(stage)
    db.flush()

    activity = Activity(
        crop_season_id=season.id,
        stage_id=stage.id,
        activity_type=ActivityType.IRRIGATION,
        title="Water the nursery",
        scheduled_date=date(2026, 6, 5),
    )
    db.add(activity)

    notification = Notification(
        farmer_id=farmer.id,
        title="Reminder",
        message="Water your crop",
        type=NotificationType.SYSTEM,
    )
    db.add(notification)
    db.flush()

    db.add(
        NotificationOutbox(
            notification_id=notification.id,
            farmer_id=farmer.id,
            farm_id=farm.id,
            crop_season_id=season.id,
            notification_type="SYSTEM",
            idempotency_key=f"test:{uuid4()}",
            scheduled_delivery_at=datetime.now(timezone.utc),
            farm_local_scheduled_date=date(2026, 6, 5),
            farm_timezone="Asia/Kolkata",
        )
    )

    device = DeviceToken(
        farmer_id=farmer.id,
        fid="device-secret-fid",
        device_name="Pixel",
    )
    db.add(device)

    chat_session = AskFMSession(
        farmer_id=farmer.id,
        started_at=datetime.now(timezone.utc),
        last_activity_at=datetime.now(timezone.utc),
        expires_at=datetime.now(timezone.utc) + timedelta(hours=1),
    )
    db.add(chat_session)
    db.flush()
    db.add(
        AskFMMessage(
            session_id=chat_session.id,
            message_order=1,
            role=AskFMRole.USER,
            content="private-ai-message",
        )
    )

    job = ScheduledJob(
        farm_id=farm.id,
        job_type="WEATHER_REFRESH",
        local_hour=6,
        local_minute=0,
        next_run_at=datetime.now(timezone.utc),
    )
    db.add(job)
    db.flush()
    db.add(
        ScheduledJobExecution(
            job_id=job.id,
            job_type="WEATHER_REFRESH",
            farm_id=farm.id,
            scheduled_for=datetime.now(timezone.utc),
            idempotency_key=f"exec:{uuid4()}",
            status="SUCCEEDED",
        )
    )

    db.add(
        EmailVerificationChallenge(
            user_id=user.id,
            otp_hash="0" * 64,
        )
    )
    db.add(
        PasswordResetChallenge(
            user_id=str(user.id),
            otp_hash="1" * 64,
        )
    )
    db.commit()

    return {
        "user": user,
        "farmer": farmer,
        "farm": farm,
        "season": season,
        "stage": stage,
        "activity": activity,
        "notification": notification,
        "device": device,
        "chat_session": chat_session,
        "job": job,
    }


def _count_card(html: str, label: str) -> int:
    match = re.search(
        r'<span class="count-value">(\d+)</span>\s*'
        r'<span class="count-label">' + re.escape(label) + r"</span>",
        html,
    )
    assert match, f"count card not found: {label}"
    return int(match.group(1))


# ============================================================
# Listing / search / filters / pagination
# ============================================================


def test_users_list_search_and_filters(client, super_admin, login, db):
    verified = _seed_user(db)
    unverified = _seed_user(
        db,
        full_name="Second Farmer",
        mobile="9876500002",
        email="second@example.com",
        is_active=False,
        is_email_verified=False,
    )
    suspended = _seed_user(
        db,
        full_name="Suspended Farmer",
        mobile="9876500003",
        email="suspended@example.com",
        is_suspended=True,
    )
    _seed_farmer(db, verified, onboarding_completed=True)

    login(super_admin.email)

    response = client.get("/admin/users")
    assert response.status_code == 200
    for user in (verified, unverified, suspended):
        assert user.full_name in response.text

    response = client.get("/admin/users?q=second@example")
    assert "Second Farmer" in response.text
    assert "Suspended Farmer" not in response.text

    response = client.get("/admin/users?verification=unverified")
    assert "Second Farmer" in response.text
    assert "Farmer One" not in response.text

    response = client.get("/admin/users?account_status=suspended")
    assert "Suspended Farmer" in response.text
    assert "Second Farmer" not in response.text

    response = client.get("/admin/users?onboarding=completed")
    assert "Farmer One" in response.text
    assert "Second Farmer" not in response.text


def test_users_list_pagination_and_sorting(client, super_admin, login, db):
    for index in range(12):
        _seed_user(
            db,
            full_name=f"Farmer {index:02d}",
            mobile=f"98765100{index:02d}",
            email=f"farmer{index}@example.com",
        )

    login(super_admin.email)

    page_one = client.get("/admin/users?page_size=10&sort=full_name&direction=asc")
    assert page_one.status_code == 200
    assert "Farmer 00" in page_one.text
    assert "Farmer 11" not in page_one.text
    assert "Page 1 of 2" in page_one.text

    page_two = client.get(
        "/admin/users?page_size=10&sort=full_name&direction=asc&page=2"
    )
    assert "Farmer 11" in page_two.text

    invalid_size = client.get("/admin/users?page_size=999999")
    assert invalid_size.status_code == 200
    assert "25 per page" in invalid_size.text


def test_sql_injection_in_filters_is_harmless(client, super_admin, login, db):
    _seed_user(db)
    login(super_admin.email)

    for payload in (
        "' OR 1=1 --",
        "'; DROP TABLE users; --",
        "%' UNION SELECT password_hash FROM users --",
    ):
        response = client.get("/admin/users", params={"q": payload})
        assert response.status_code == 200, response.text

    # Table still intact and searchable.
    response = client.get("/admin/users?q=farmer1@example.com")
    assert "Farmer One" in response.text


def test_stored_xss_is_escaped(client, super_admin, login, db):
    _seed_user(
        db,
        full_name='<script>alert("x")</script>',
        email="xss@example.com",
        mobile="9876500055",
    )
    login(super_admin.email)

    response = client.get("/admin/users?q=xss")
    assert response.status_code == 200
    assert "<script>alert" not in response.text
    assert "&lt;script&gt;" in response.text


# ============================================================
# Detail
# ============================================================


def test_user_detail_shows_profile_and_counts_without_secrets(
    client, super_admin, login, db
):
    seeded = _seed_full_account(db)
    login(super_admin.email)

    response = client.get(f"/admin/users/{seeded['user'].id}")
    assert response.status_code == 200
    html = response.text

    assert seeded["user"].full_name in html
    assert seeded["user"].email in html
    assert "Telugu" in html
    assert _count_card(html, "Farms") == 1
    assert _count_card(html, "Crop seasons") == 1
    assert _count_card(html, "Crop stages") == 1
    assert _count_card(html, "Activities") == 1
    assert _count_card(html, "Notifications") == 1
    assert _count_card(html, "AI conversations") == 1
    assert _count_card(html, "Registered devices") == 1

    # Secrets and private content must never be rendered.
    assert "secret-hash-value" not in html
    assert "device-secret-fid" not in html
    assert "private-ai-message" not in html
    assert "17.385" not in html
    assert "78.4867" not in html


def test_user_detail_without_farmer_profile(client, super_admin, login, db):
    user = _seed_user(db)
    login(super_admin.email)
    response = client.get(f"/admin/users/{user.id}")
    assert response.status_code == 200
    assert "No farmer profile" in response.text


def test_unknown_user_is_404(client, super_admin, login):
    login(super_admin.email)
    assert client.get(f"/admin/users/{uuid4()}").status_code == 404
    assert client.get("/admin/users/not-a-uuid").status_code == 404


# ============================================================
# Create / edit
# ============================================================


def test_create_user(client, super_admin, login, db, monkeypatch):
    setup_codes: list[str] = []

    def fake_setup_email(email: str, otp: str) -> str:
        setup_codes.append(otp)
        return "accepted"

    monkeypatch.setattr(
        "app.admin.services.send_password_reset_otp", fake_setup_email
    )

    login(super_admin.email)
    page = client.get("/admin/users/new")
    csrf = extract_csrf(page.text)

    response = client.post(
        "/admin/users/new",
        data={
            "csrf_token": csrf,
            "full_name": "New Farmer",
            "email": "NEW@example.com",
            "mobile": "9876500099",
            "send_setup_email": "on",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303, response.text

    db.expire_all()
    user = db.scalar(select(User).where(User.email == "new@example.com"))
    assert user is not None
    assert user.is_active is False
    assert user.is_email_verified is False
    assert user.password_hash.startswith("$2")
    assert len(setup_codes) == 1

    challenge = db.scalar(
        select(PasswordResetChallenge).where(
            PasswordResetChallenge.user_id == str(user.id)
        )
    )
    assert challenge is not None
    assert challenge.otp_hash != ""

    # No verification challenge is created up front: the user completes
    # email verification through the normal login/verify flow.
    assert (
        db.scalar(
            select(EmailVerificationChallenge).where(
                EmailVerificationChallenge.user_id == user.id
            )
        )
        is None
    )

    entries = db.scalars(select(AdminAuditLog)).all()
    assert any(entry.action == audit.USER_CREATED for entry in entries)
    for entry in entries:
        assert setup_codes[0] not in str(entry.changed_fields)
        assert user.password_hash not in str(entry.changed_fields)


def test_create_user_rejects_duplicates(client, super_admin, login, db):
    existing = _seed_user(db)
    login(super_admin.email)
    page = client.get("/admin/users/new")
    csrf = extract_csrf(page.text)

    for email, mobile in (
        (existing.email, "9876500088"),
        ("unique@example.com", existing.mobile),
    ):
        response = client.post(
            "/admin/users/new",
            data={
                "csrf_token": csrf,
                "full_name": "Duplicate Farmer",
                "email": email,
                "mobile": mobile,
            },
            follow_redirects=False,
        )
        assert response.status_code == 400
        assert "already exists" in response.text

    db.expire_all()
    assert db.scalar(select(User).where(User.email == "unique@example.com")) is None


def test_edit_user_identity_fields(client, super_admin, login, db):
    user = _seed_user(db)
    login(super_admin.email)
    page = client.get(f"/admin/users/{user.id}/edit")
    csrf = extract_csrf(page.text)

    response = client.post(
        f"/admin/users/{user.id}/edit",
        data={
            "csrf_token": csrf,
            "full_name": "Renamed Farmer",
            "email": user.email,
            "mobile": "9876500077",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.full_name == "Renamed Farmer"
    assert refreshed.mobile == "9876500077"
    assert refreshed.is_email_verified is True
    assert refreshed.auth_revoked_at is None


def test_email_change_resets_verification_and_revokes(client, super_admin, login, db):
    user = _seed_user(db)
    _seed_farmer(db, user)
    db.add(
        PasswordResetChallenge(user_id=str(user.id), otp_hash="2" * 64)
    )
    db.add(
        EmailVerificationChallenge(user_id=user.id, otp_hash="3" * 64)
    )
    db.commit()

    login(super_admin.email)
    page = client.get(f"/admin/users/{user.id}/edit")
    csrf = extract_csrf(page.text)

    response = client.post(
        f"/admin/users/{user.id}/edit",
        data={
            "csrf_token": csrf,
            "full_name": user.full_name,
            "email": "changed@example.com",
            "mobile": user.mobile,
        },
        follow_redirects=False,
    )
    assert response.status_code == 303

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.email == "changed@example.com"
    assert refreshed.is_email_verified is False
    assert refreshed.email_verified_at is None
    assert refreshed.is_active is False
    assert refreshed.auth_revoked_at is not None

    email_challenge = db.scalar(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    )
    reset_challenge = db.scalar(
        select(PasswordResetChallenge).where(
            PasswordResetChallenge.user_id == str(user.id)
        )
    )
    assert email_challenge is None or email_challenge.is_revoked == 1
    assert reset_challenge is None or reset_challenge.is_revoked == 1

    entry = db.scalar(
        select(AdminAuditLog).where(AdminAuditLog.action == audit.USER_UPDATED)
    )
    assert entry is not None
    assert entry.changed_fields["email_verification_reset"] is True
    assert "changed@example.com" not in str(entry.changed_fields)


def test_email_change_preserves_suspension(client, super_admin, login, db):
    user = _seed_user(db, is_suspended=True, suspension_reason="Abuse")
    login(super_admin.email)
    page = client.get(f"/admin/users/{user.id}/edit")
    csrf = extract_csrf(page.text)

    client.post(
        f"/admin/users/{user.id}/edit",
        data={
            "csrf_token": csrf,
            "full_name": user.full_name,
            "email": "changed-suspended@example.com",
            "mobile": user.mobile,
        },
        follow_redirects=False,
    )

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.is_suspended is True
    assert refreshed.suspension_reason == "Abuse"


def test_duplicate_email_update_is_rejected(client, super_admin, login, db):
    first = _seed_user(db)
    second = _seed_user(
        db,
        full_name="Second",
        email="second@example.com",
        mobile="9876500002",
    )
    login(super_admin.email)
    page = client.get(f"/admin/users/{second.id}/edit")
    csrf = extract_csrf(page.text)

    response = client.post(
        f"/admin/users/{second.id}/edit",
        data={
            "csrf_token": csrf,
            "full_name": second.full_name,
            "email": first.email,
            "mobile": second.mobile,
        },
        follow_redirects=False,
    )
    assert response.status_code == 400

    db.expire_all()
    assert db.get(User, second.id).email == "second@example.com"


# ============================================================
# Suspension / enable / revocation
# ============================================================


def _suspend(client, user, reason="Policy violation"):
    page = client.get(f"/admin/users/{user.id}/suspend")
    csrf = extract_csrf(page.text)
    return client.post(
        f"/admin/users/{user.id}/suspend",
        data={"csrf_token": csrf, "reason": reason},
        follow_redirects=False,
    )


def _enable(client, user, reason="Appeal accepted"):
    page = client.get(f"/admin/users/{user.id}/enable")
    csrf = extract_csrf(page.text)
    return client.post(
        f"/admin/users/{user.id}/enable",
        data={"csrf_token": csrf, "reason": reason},
        follow_redirects=False,
    )


def test_suspend_blocks_jwt_login_and_recovery(client, super_admin, login, db):
    from app.modules.identity.security import hash_password

    seeded = _seed_full_account(db)
    user = seeded["user"]
    user.password_hash = hash_password("Farmer!Passw0rd")
    db.commit()
    token = create_access_token(str(user.id))

    # Sanity check: the credentials work before the suspension.
    before = client.post(
        "/api/v1/auth/login",
        json={"identifier": user.email, "password": "Farmer!Passw0rd"},
    )
    assert before.status_code == 200

    login(super_admin.email)
    response = _suspend(client, user, reason="Repeated abuse")
    assert response.status_code == 303

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.is_suspended is True
    assert refreshed.suspended_at is not None
    assert refreshed.suspension_reason == "Repeated abuse"
    assert refreshed.auth_revoked_at is not None
    # Verification state and lifecycle flag are preserved.
    assert refreshed.is_email_verified is True
    assert refreshed.is_active is True

    # Device tokens removed, queued notifications cancelled.
    assert db.scalars(
        select(DeviceToken).where(DeviceToken.farmer_id == seeded["farmer"].id)
    ).all() == []
    outbox = db.scalars(select(NotificationOutbox)).all()
    assert outbox and all(row.status == "CANCELLED" for row in outbox)

    # Existing JWT no longer works on the farmer API.
    farm_api = client.get(
        "/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"}
    )
    assert farm_api.status_code == 401

    # Login with the *correct* password is rejected while suspended.
    login_response = client.post(
        "/api/v1/auth/login",
        json={"identifier": user.email, "password": "Farmer!Passw0rd"},
    )
    assert login_response.status_code == 401


def test_suspended_user_cannot_use_password_recovery(client, db):
    user = _seed_user(db, is_suspended=True, suspension_reason="Abuse")
    from app.modules.password_reset.service import forgot_password

    forgot_password(user.email, db)
    challenge = db.scalar(
        select(PasswordResetChallenge).where(
            PasswordResetChallenge.user_id == str(user.id)
        )
    )
    assert challenge is None


def test_suspended_user_cannot_verify_email_into_access(client, db):
    user = _seed_user(
        db,
        is_active=False,
        is_email_verified=False,
        is_suspended=True,
    )
    otp = generate_otp()
    EmailVerificationChallengeRepository(db).create_challenge(
        str(user.id), otp
    )

    from app.modules.identity.email_verification_service import (
        verify_email_otp_outcome,
    )

    outcome = verify_email_otp_outcome(user.email, otp, db)
    assert outcome.data is None

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.is_email_verified is False
    assert refreshed.is_active is False


def test_reset_password_authorization_cannot_bypass_suspension(db):
    user = _seed_user(db, is_suspended=True, suspension_reason="Abuse")
    token = _issue_reset_authorization(str(user.id))

    with pytest.raises(ValueError):
        reset_password(token, "NewPassword123", db)

    db.expire_all()
    assert db.get(User, user.id).password_hash == "secret-hash-value"


def test_enable_preserves_verification_and_requires_login(
    client, super_admin, login, db
):
    user = _seed_user(db, is_suspended=True, suspension_reason="Abuse")
    revoked_at = datetime.now(timezone.utc) - timedelta(minutes=5)
    user.auth_revoked_at = revoked_at
    db.commit()

    login(super_admin.email)
    response = _enable(client, user)
    assert response.status_code == 303

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.is_suspended is False
    assert refreshed.suspended_at is None
    assert refreshed.is_email_verified is True
    assert refreshed.auth_revoked_at is not None


def test_revoke_sessions(client, super_admin, login, db):
    user = _seed_user(db)
    token = create_access_token(str(user.id))
    login(super_admin.email)

    page = client.get(f"/admin/users/{user.id}")
    csrf = extract_csrf(page.text)
    response = client.post(
        f"/admin/users/{user.id}/revoke-sessions",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303

    db.expire_all()
    assert db.get(User, user.id).auth_revoked_at is not None
    assert (
        client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"}
        ).status_code
        == 401
    )


# ============================================================
# Identity controls
# ============================================================


def test_password_recovery_blocked_for_unverified(
    client, super_admin, login, db
):
    user = _seed_user(db, is_active=False, is_email_verified=False)
    login(super_admin.email)

    page = client.get(f"/admin/users/{user.id}")
    csrf = extract_csrf(page.text)
    response = client.post(
        f"/admin/users/{user.id}/reset-password",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert "notice=no_email" in response.headers["location"]

    db.expire_all()
    assert (
        db.scalar(
            select(PasswordResetChallenge).where(
                PasswordResetChallenge.user_id == str(user.id)
            )
        )
        is None
    )


def test_password_recovery_queued_for_active_user(
    client, super_admin, login, db
):
    user = _seed_user(db)
    login(super_admin.email)
    page = client.get(f"/admin/users/{user.id}")
    csrf = extract_csrf(page.text)

    response = client.post(
        f"/admin/users/{user.id}/reset-password",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert "notice=password_recovery" in response.headers["location"]

    db.expire_all()
    assert (
        db.scalar(
            select(PasswordResetChallenge).where(
                PasswordResetChallenge.user_id == str(user.id)
            )
        )
        is not None
    )


def test_resend_verification_does_not_verify(client, super_admin, login, db):
    user = _seed_user(
        db, is_active=False, is_email_verified=False, email_verified_at=None
    )
    login(super_admin.email)
    page = client.get(f"/admin/users/{user.id}")
    csrf = extract_csrf(page.text)

    response = client.post(
        f"/admin/users/{user.id}/resend-verification",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.is_email_verified is False
    assert refreshed.is_active is False
    assert refreshed.email_verified_at is None
    challenge = db.scalar(
        select(EmailVerificationChallenge).where(
            EmailVerificationChallenge.user_id == user.id
        )
    )
    assert challenge is not None


# ============================================================
# CSV export
# ============================================================


def test_csv_export_is_filtered_and_formula_safe(
    client, super_admin, login, db
):
    _seed_user(
        db,
        full_name="=cmd|' /C calc'!A0",
        email="formula@example.com",
        mobile="9876500011",
    )
    _seed_user(
        db,
        full_name="Other Farmer",
        email="other@example.com",
        mobile="9876500012",
    )
    login(super_admin.email)

    response = client.get("/admin/users/export.csv?q=formula")
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/csv")
    assert "attachment" in response.headers["content-disposition"]
    assert response.headers["cache-control"] == "no-store"

    body = response.text
    assert "formula@example.com" in body
    assert "other@example.com" not in body
    assert "'=cmd" in body
    assert "secret-hash-value" not in body
    assert "password" not in body.lower().splitlines()[0]

    db.expire_all()
    entry = db.scalar(
        select(AdminAuditLog).where(AdminAuditLog.action == audit.USERS_EXPORTED)
    )
    assert entry is not None


# ============================================================
# Deletion
# ============================================================


def test_delete_requires_password_confirmation_and_permission(
    client, super_admin, login, db
):
    seeded = _seed_full_account(db)
    user = seeded["user"]
    login(super_admin.email)

    page = client.get(f"/admin/users/{user.id}/delete")
    assert page.status_code == 200
    csrf = extract_csrf(page.text)

    # Wrong password.
    response = client.post(
        f"/admin/users/{user.id}/delete",
        data={
            "csrf_token": csrf,
            "reason": "GDPR request",
            "confirmation": user.email,
            "password": "wrong-password",
        },
        follow_redirects=False,
    )
    assert response.status_code == 400
    assert "password is incorrect" in response.text
    db.expire_all()
    assert db.get(User, user.id) is not None

    # Wrong typed confirmation.
    response = client.post(
        f"/admin/users/{user.id}/delete",
        data={
            "csrf_token": csrf,
            "reason": "GDPR request",
            "confirmation": "wrong@example.com",
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 400
    db.expire_all()
    assert db.get(User, user.id) is not None


def test_delete_removes_owned_records_and_keeps_audit(
    client, super_admin, login, db
):
    seeded = _seed_full_account(db)
    user = seeded["user"]
    user_id = str(user.id)
    login(super_admin.email)

    page = client.get(f"/admin/users/{user.id}/delete")
    csrf = extract_csrf(page.text)

    response = client.post(
        f"/admin/users/{user.id}/delete",
        data={
            "csrf_token": csrf,
            "reason": "Account owner request",
            "confirmation": user.email,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 303, response.text

    db.expunge_all()
    assert db.get(User, user.id) is None
    assert db.scalar(select(Farmer).where(Farmer.user_id == user.id)) is None
    assert db.scalar(select(Farm)) is None
    assert db.scalar(select(CropSeason)) is None
    assert db.scalar(select(CropStage)) is None
    assert db.scalar(select(Activity)) is None
    assert db.scalar(select(Notification)) is None
    assert db.scalar(select(DeviceToken)) is None
    assert db.scalar(select(AskFMSession)) is None
    assert db.scalar(select(AskFMMessage)) is None
    assert db.scalar(select(NotificationOutbox)) is None
    assert db.scalar(select(ScheduledJob)) is None
    assert db.scalar(select(ScheduledJobExecution)) is None
    assert db.scalar(select(PasswordResetChallenge)) is None
    assert db.scalar(select(EmailVerificationChallenge)) is None

    entry = db.scalar(
        select(AdminAuditLog).where(AdminAuditLog.action == audit.USER_DELETED)
    )
    assert entry is not None
    assert entry.target_entity_id == user_id


def test_delete_blocked_by_running_job(client, super_admin, login, db):
    seeded = _seed_full_account(db)
    execution = db.scalar(select(ScheduledJobExecution))
    execution.status = "RUNNING"
    db.commit()
    login(super_admin.email)

    page = client.get(f"/admin/users/{seeded['user'].id}/delete")
    assert "currently running" in page.text

    csrf = extract_csrf(page.text)
    response = client.post(
        f"/admin/users/{seeded['user'].id}/delete",
        data={
            "csrf_token": csrf,
            "reason": "Cleanup",
            "confirmation": seeded["user"].email,
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 400
    assert "currently running" in response.text


def test_delete_rolls_back_on_failure(
    client, super_admin, login, db, monkeypatch
):
    from app.admin.models import AdminSession
    from app.admin.timeutils import utcnow

    seeded = _seed_full_account(db)
    user = seeded["user"]
    session_row = AdminSession(
        admin_user_id=super_admin.id,
        token_hash="f" * 64,
        created_at=utcnow(),
        last_seen_at=utcnow(),
        expires_at=utcnow() + timedelta(hours=1),
    )
    db.add(session_row)
    db.commit()
    login(super_admin.email)

    # Baseline audit entry from setup, then force the audit write inside
    # the deletion transaction to fail.
    original = audit.record_audit

    def explode(*args, **kwargs):
        if kwargs.get("action") == audit.USER_DELETED:
            raise RuntimeError("forced failure")
        return original(*args, **kwargs)

    import app.admin.services as services_module

    monkeypatch.setattr(services_module.audit, "record_audit", explode)

    with pytest.raises(RuntimeError):
        delete_user(
            db,
            admin=super_admin,
            session_row=session_row,
            user_id=user.id,
            reason="Test rollback",
            confirmation=user.email,
            password=ADMIN_PASSWORD,
            request_id="test",
        )

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed is not None
    # The coordination marker is cleared after the rollback.
    assert refreshed.deletion_pending_at is None


def test_concurrent_duplicate_email_update_rolls_back(db, super_admin):
    first = _seed_user(db)
    second = _seed_user(
        db,
        full_name="Second",
        email="second@example.com",
        mobile="9876500002",
    )

    with pytest.raises(ServiceError):
        update_user(
            db,
            admin=super_admin,
            user_id=second.id,
            full_name=second.full_name,
            email=first.email,
            mobile=second.mobile,
            request_id="test",
        )

    db.expire_all()
    assert db.get(User, second.id).email == "second@example.com"


# ============================================================
# Administrator-created account setup lifecycle
# ============================================================


def test_admin_created_user_password_setup_lifecycle(
    client, super_admin, login, db, monkeypatch
):
    """Create -> emailed setup code -> set password -> verify email -> access."""
    setup_codes: list[str] = []
    verification_codes: list[str] = []

    monkeypatch.setattr(
        "app.admin.services.send_password_reset_otp",
        lambda email, otp: setup_codes.append(otp) or "accepted",
    )
    monkeypatch.setattr(
        "app.modules.identity.email_verification_service.send_email_verification_otp",
        lambda email, otp: verification_codes.append(otp) or "accepted",
    )

    login(super_admin.email)
    csrf = extract_csrf(client.get("/admin/users/new").text)
    created = client.post(
        "/admin/users/new",
        data={
            "csrf_token": csrf,
            "full_name": "Lifecycle Farmer",
            "email": "lifecycle@example.com",
            "mobile": "9876500123",
            "send_setup_email": "on",
        },
        follow_redirects=False,
    )
    assert created.status_code == 303
    assert len(setup_codes) == 1

    db.expire_all()
    user = db.scalar(select(User).where(User.email == "lifecycle@example.com"))
    assert user.is_email_verified is False
    assert user.is_active is False
    stored_hash = user.password_hash

    # The emailed single-use code drives the existing reset flow.
    verified = client.post(
        "/api/v1/auth/verify-reset-otp",
        json={"identifier": "lifecycle@example.com", "otp": setup_codes[0]},
    )
    assert verified.status_code == 200
    reset_token = verified.json()["data"]["reset_authorization"]

    reset = client.post(
        "/api/v1/auth/reset-password",
        json={
            "reset_token": reset_token,
            "new_password": "Chosen!Passw0rd",
        },
    )
    assert reset.status_code == 200

    # Replay of the same authorization is rejected (single use).
    replay = client.post(
        "/api/v1/auth/reset-password",
        json={
            "reset_token": reset_token,
            "new_password": "Replay!Passw0rd",
        },
    )
    assert replay.status_code == 400

    login_attempt = client.post(
        "/api/v1/auth/login",
        json={"identifier": "lifecycle@example.com", "password": "Chosen!Passw0rd"},
    )
    assert login_attempt.status_code == 200
    assert login_attempt.json()["data"]["verification_required"] is True
    assert login_attempt.json()["data"]["access_token"] == ""

    resent = client.post(
        "/api/v1/auth/resend-email-otp",
        json={"identifier": "lifecycle@example.com"},
    )
    assert resent.status_code == 200
    assert verification_codes

    final = client.post(
        "/api/v1/auth/verify-email-otp",
        json={
            "identifier": "lifecycle@example.com",
            "otp": verification_codes[-1],
        },
    )
    assert final.status_code == 200
    assert final.json()["data"]["access_token"]

    db.expire_all()
    refreshed = db.get(User, user.id)
    assert refreshed.is_email_verified is True
    assert refreshed.is_active is True
    assert refreshed.password_hash != stored_hash

    # The administrator UI never exposes the password or its hash.
    detail = client.get(f"/admin/users/{user.id}")
    assert "Chosen!Passw0rd" not in detail.text
    assert refreshed.password_hash not in detail.text


def test_create_user_email_failure_is_audited_without_secrets(
    client, super_admin, login, db, monkeypatch
):
    def failing_email(email: str, otp: str) -> str:
        raise RuntimeError("provider down")

    monkeypatch.setattr(
        "app.admin.services.send_password_reset_otp", failing_email
    )

    login(super_admin.email)
    csrf = extract_csrf(client.get("/admin/users/new").text)
    response = client.post(
        "/admin/users/new",
        data={
            "csrf_token": csrf,
            "full_name": "Mail Fail Farmer",
            "email": "mailfail@example.com",
            "mobile": "9876500124",
            "send_setup_email": "on",
        },
        follow_redirects=False,
    )
    # The account exists; the delivery failure is reported, not hidden.
    assert response.status_code == 303

    db.expire_all()
    user = db.scalar(select(User).where(User.email == "mailfail@example.com"))
    assert user is not None
    entry = db.scalar(
        select(AdminAuditLog).where(
            AdminAuditLog.action == audit.USER_EMAIL_DELIVERY
        )
    )
    assert entry is not None
    assert entry.outcome == audit.OUTCOME_FAILURE
    assert entry.changed_fields["delivery_status"] == "failed"


# ============================================================
# Audit phase consistency for identity actions
# ============================================================


def _phases(db, action):
    db.expire_all()
    rows = db.scalars(
        select(AdminAuditLog).where(AdminAuditLog.action == action)
    ).all()
    return [row.changed_fields.get("phase") for row in rows]


def test_password_recovery_audit_phases(client, super_admin, login, db):
    user = _seed_user(db)
    login(super_admin.email)
    csrf = extract_csrf(client.get(f"/admin/users/{user.id}").text)

    response = client.post(
        f"/admin/users/{user.id}/reset-password",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303

    phases = _phases(db, audit.USER_PASSWORD_RECOVERY)
    assert "requested" in phases
    assert "completed" in phases


def test_password_recovery_failure_phase(db, super_admin, monkeypatch):
    from app.admin.services import initiate_password_recovery

    user = _seed_user(db)

    def explode(*args, **kwargs):
        raise RuntimeError("identity failure")

    monkeypatch.setattr("app.admin.services.forgot_password", explode)

    with pytest.raises(RuntimeError):
        initiate_password_recovery(
            db,
            admin=super_admin,
            user_id=user.id,
            background_tasks=None,
            request_id="test",
        )

    phases = _phases(db, audit.USER_PASSWORD_RECOVERY)
    assert "requested" in phases
    assert "failed" in phases


def test_verification_resend_audit_phases(client, super_admin, login, db):
    user = _seed_user(
        db, is_active=False, is_email_verified=False, email_verified_at=None
    )
    login(super_admin.email)
    csrf = extract_csrf(client.get(f"/admin/users/{user.id}").text)

    response = client.post(
        f"/admin/users/{user.id}/resend-verification",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    assert response.status_code == 303

    phases = _phases(db, audit.USER_VERIFICATION_RESENT)
    assert "requested" in phases
    assert "completed" in phases


def test_verification_resend_failure_phase(db, super_admin, monkeypatch):
    from app.admin.services import resend_verification_email

    user = _seed_user(
        db, is_active=False, is_email_verified=False, email_verified_at=None
    )

    def explode(*args, **kwargs):
        raise RuntimeError("identity failure")

    monkeypatch.setattr("app.admin.services.resend_email_otp", explode)

    with pytest.raises(RuntimeError):
        resend_verification_email(
            db,
            admin=super_admin,
            user_id=user.id,
            background_tasks=None,
            request_id="test",
        )

    phases = _phases(db, audit.USER_VERIFICATION_RESENT)
    assert "requested" in phases
    assert "failed" in phases
