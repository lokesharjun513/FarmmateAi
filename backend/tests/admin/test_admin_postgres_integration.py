"""Real PostgreSQL integration tests for the administration portal.

Opt-in: requires TEST_PG_URL targeting a disposable local PostgreSQL
cluster. Each test gets a uniquely named database created from
template0, migrated with Alembic, and dropped afterwards. The persistent
acceptance database and production Supabase are never touched.
"""

from __future__ import annotations

import os
import secrets
import subprocess
import sys
import threading
import time
from datetime import timedelta
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest
from sqlalchemy import create_engine, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import sessionmaker

from tests.pg_test_support import admin_test_url, connect_admin, url_with_db

BACKEND_DIR = Path(__file__).resolve().parents[2]
NAME_PREFIX = "farmate_admin_flow_test_"


# ============================================================
# Disposable database + client plumbing
# ============================================================


@pytest.fixture
def pg_database_url():
    _require_pg()
    name = NAME_PREFIX + secrets.token_hex(6)
    base = admin_test_url()
    connection = connect_admin()
    connection.autocommit = True
    with connection.cursor() as cursor:
        cursor.execute(f'CREATE DATABASE "{name}" TEMPLATE template0')

    database_url = url_with_db(base, name)
    env = dict(os.environ)
    env["APP_ENV"] = "testing"
    env["DATABASE_URL"] = database_url
    try:
        proc = subprocess.run(
            [sys.executable, "-m", "alembic", "upgrade", "head"],
            cwd=str(BACKEND_DIR),
            env=env,
            capture_output=True,
            text=True,
            timeout=300,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                "Alembic upgrade failed for disposable database: "
                + proc.stderr[-2000:]
            )
        yield database_url
    finally:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity "
                "WHERE datname = %s AND pid <> pg_backend_pid()",
                (name,),
            )
            cursor.execute(f'DROP DATABASE IF EXISTS "{name}"')
        connection.close()


def _require_pg():
    if not os.environ.get("TEST_PG_URL", "").strip():
        pytest.skip("TEST_PG_URL not set - skipping PostgreSQL integration tests")


@pytest.fixture
def pg(pg_database_url):
    from fastapi.testclient import TestClient

    from app.database.session import get_db
    from app.main import app

    engine = create_engine(pg_database_url)
    SessionFactory = sessionmaker(bind=engine, expire_on_commit=False)

    def override_get_db():
        session = SessionFactory()
        try:
            yield session
        finally:
            session.close()

    app.dependency_overrides[get_db] = override_get_db
    client = TestClient(app)
    try:
        yield SimpleNamespace(
            client=client,
            engine=engine,
            session_factory=SessionFactory,
            url=pg_database_url,
        )
    finally:
        app.dependency_overrides.clear()
        engine.dispose()


# ============================================================
# Seed helpers
# ============================================================


def _seed_admin(session_factory, *, email="pg-admin@example.com"):
    from app.admin.models import AdminUser, AdminUserRole
    from app.admin.permissions import ensure_rbac_seed
    from app.modules.identity.security import hash_password

    from .conftest import ADMIN_PASSWORD

    with session_factory() as db:
        role = ensure_rbac_seed(db)
        admin = AdminUser(
            full_name="PG Administrator",
            email=email,
            password_hash=hash_password(ADMIN_PASSWORD),
            is_active=True,
        )
        db.add(admin)
        db.flush()
        db.add(AdminUserRole(admin_user_id=admin.id, role_id=role.id))
        db.commit()
        return admin.id, role.id


def _seed_admin_session(session_factory, admin_id):
    from app.admin.models import AdminSession
    from app.admin.security import hash_session_token
    from app.admin.timeutils import utcnow

    with session_factory() as db:
        row = AdminSession(
            admin_user_id=admin_id,
            token_hash=hash_session_token(secrets.token_urlsafe(48)),
            created_at=utcnow(),
            last_seen_at=utcnow(),
            expires_at=utcnow() + timedelta(hours=1),
        )
        db.add(row)
        db.commit()
        return row.id


def _seed_user(
    session_factory,
    *,
    email,
    mobile,
    password=None,
    **overrides,
):
    from app.modules.identity.models import User
    from app.modules.identity.security import hash_password

    values = {
        "full_name": "PG Farmer",
        "email": email,
        "mobile": mobile,
        "password_hash": hash_password(password or "Farmer!Passw0rd"),
        "is_active": True,
        "is_email_verified": True,
    }
    values.update(overrides)
    with session_factory() as db:
        user = User(**values)
        db.add(user)
        db.commit()
        return user.id


def _login(client, email="pg-admin@example.com"):
    from .conftest import ADMIN_PASSWORD, extract_csrf

    csrf = extract_csrf(client.get("/admin/login").text)
    return client.post(
        "/admin/login",
        data={"csrf_token": csrf, "email": email, "password": ADMIN_PASSWORD},
        follow_redirects=False,
    )


# ============================================================
# 1. Broad HTTP lifecycle
# ============================================================


def test_admin_lifecycle_on_postgres(pg):
    from app.admin.models import AdminAuditLog, AdminSession
    from app.modules.farmer.models import Farmer
    from app.modules.identity.jwt import create_access_token
    from app.modules.identity.models import User

    from .conftest import ADMIN_PASSWORD, extract_csrf

    _seed_admin(pg.session_factory)
    user_id = _seed_user(
        pg.session_factory, email="pg-farmer@example.com", mobile="9876543210"
    )
    with pg.session_factory() as db:
        db.add(Farmer(user_id=user_id))
        db.commit()
    token = create_access_token(str(user_id))

    response = _login(pg.client)
    assert response.status_code == 303
    assert pg.client.get("/admin").status_code == 200

    detail = pg.client.get(f"/admin/users/{user_id}")
    assert detail.status_code == 200
    assert "PG Farmer" in detail.text

    csrf = extract_csrf(pg.client.get(f"/admin/users/{user_id}/suspend").text)
    response = pg.client.post(
        f"/admin/users/{user_id}/suspend",
        data={"csrf_token": csrf, "reason": "PostgreSQL integration"},
        follow_redirects=False,
    )
    assert response.status_code == 303

    with pg.session_factory() as db:
        refreshed = db.get(User, user_id)
        assert refreshed.is_suspended is True
        assert refreshed.auth_revoked_at is not None

    assert (
        pg.client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"}
        ).status_code
        == 401
    )

    csrf = extract_csrf(pg.client.get(f"/admin/users/{user_id}/enable").text)
    response = pg.client.post(
        f"/admin/users/{user_id}/enable",
        data={"csrf_token": csrf, "reason": "Integration complete"},
        follow_redirects=False,
    )
    assert response.status_code == 303
    with pg.session_factory() as db:
        assert db.get(User, user_id).is_suspended is False

    csrf = extract_csrf(pg.client.get(f"/admin/users/{user_id}/delete").text)
    response = pg.client.post(
        f"/admin/users/{user_id}/delete",
        data={
            "csrf_token": csrf,
            "reason": "Disposable integration data",
            "confirmation": "pg-farmer@example.com",
            "password": ADMIN_PASSWORD,
        },
        follow_redirects=False,
    )
    assert response.status_code == 303

    with pg.session_factory() as db:
        assert db.get(User, user_id) is None
        assert db.scalar(select(Farmer).where(Farmer.user_id == user_id)) is None
        entry = db.scalar(
            select(AdminAuditLog).where(AdminAuditLog.action == "user.deleted")
        )
        assert entry is not None
        assert entry.target_entity_id == str(user_id)
        assert db.scalars(select(AdminSession)).all()


# ============================================================
# 2. RBAC constraints
# ============================================================


def test_role_and_permission_constraints(pg):
    from app.admin.models import (
        AdminPermission,
        AdminRole,
        AdminRolePermission,
        AdminUser,
        AdminUserRole,
    )
    from app.admin.permissions import (
        ALL_PERMISSIONS,
        ensure_rbac_seed,
        permissions_for_admin,
    )
    from app.modules.identity.security import hash_password

    with pg.session_factory() as db:
        role = ensure_rbac_seed(db)
        db.commit()

        admin = AdminUser(
            full_name="RBAC Admin",
            email="rbac@example.com",
            password_hash=hash_password("x"),
        )
        db.add(admin)
        db.flush()
        db.add(AdminUserRole(admin_user_id=admin.id, role_id=role.id))
        db.commit()
        assert permissions_for_admin(db, admin) == set(ALL_PERMISSIONS)

        with pytest.raises(IntegrityError):
            db.add(AdminPermission(code="users.view", description="dup"))
            db.commit()
        db.rollback()

        with pytest.raises(IntegrityError):
            db.add(AdminRole(name=role.name))
            db.commit()
        db.rollback()

        temp_role = AdminRole(name="Temporary Role")
        db.add(temp_role)
        db.flush()
        permission = db.scalar(
            select(AdminPermission).where(
                AdminPermission.code == "dashboard.view"
            )
        )
        db.add(
            AdminRolePermission(
                role_id=temp_role.id, permission_id=permission.id
            )
        )
        db.add(
            AdminUserRole(
                admin_user_id=admin.id, role_id=temp_role.id
            )
        )
        db.commit()
        temp_role_id = temp_role.id

        db.delete(db.get(AdminRole, temp_role_id))
        db.commit()
        assert (
            db.scalar(
                select(AdminUserRole).where(
                    AdminUserRole.role_id == temp_role_id
                )
            )
            is None
        )
        assert (
            db.scalar(
                select(AdminRolePermission).where(
                    AdminRolePermission.role_id == temp_role_id
                )
            )
            is None
        )


# ============================================================
# 3. Concurrency: duplicate creation and conflicting updates
# ============================================================


def _run_threads(workers):
    results = []
    threads = [
        threading.Thread(target=worker, args=(results,)) for worker in workers
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)
    assert all(not thread.is_alive() for thread in threads)
    return results


def test_concurrent_duplicate_admin_creation(pg):
    from app.admin.models import AdminUser, AdminUserRole
    from app.admin.permissions import ensure_rbac_seed
    from app.modules.identity.security import hash_password

    with pg.session_factory() as db:
        role = ensure_rbac_seed(db)
        db.commit()
        role_id = role.id

    barrier = threading.Barrier(2)

    def worker(results):
        with pg.session_factory() as db:
            try:
                barrier.wait(timeout=10)
                admin = AdminUser(
                    full_name="Race Admin",
                    email="race@example.com",
                    password_hash=hash_password("x"),
                )
                db.add(admin)
                db.flush()
                db.add(
                    AdminUserRole(admin_user_id=admin.id, role_id=role_id)
                )
                db.commit()
                results.append("ok")
            except IntegrityError:
                db.rollback()
                results.append("duplicate")

    results = _run_threads([worker, worker])
    assert sorted(results) == ["duplicate", "ok"]
    with pg.session_factory() as db:
        assert (
            len(db.scalars(select(AdminUser).where(AdminUser.email == "race@example.com")).all())
            == 1
        )


def test_concurrent_conflicting_email_updates(pg):
    from app.admin.models import AdminUser
    from app.admin.services import ServiceError, update_user

    admin_id, _ = _seed_admin(pg.session_factory)
    first_id = _seed_user(
        pg.session_factory, email="first@example.com", mobile="9876540001"
    )
    second_id = _seed_user(
        pg.session_factory, email="second@example.com", mobile="9876540002"
    )
    barrier = threading.Barrier(2)

    def worker(user_id, mobile, results):
        with pg.session_factory() as db:
            admin = db.get(AdminUser, admin_id)
            try:
                barrier.wait(timeout=10)
                update_user(
                    db,
                    admin=admin,
                    user_id=user_id,
                    full_name="Racer",
                    email="shared@example.com",
                    mobile=mobile,
                    request_id="concurrency",
                )
                results.append("ok")
            except ServiceError:
                results.append("conflict")

    results = _run_threads(
        [
            lambda r: worker(first_id, "9876540001", r),
            lambda r: worker(second_id, "9876540002", r),
        ]
    )
    assert sorted(results) == ["conflict", "ok"]
    with pg.session_factory() as db:
        from app.modules.identity.models import User

        assert (
            len(
                db.scalars(
                    select(User).where(User.email == "shared@example.com")
                ).all()
            )
            == 1
        )


# ============================================================
# 4. Sessions, disabling and suspension semantics
# ============================================================


def test_session_revocation_and_disabled_admin(pg):
    from app.admin.models import AdminSession, AdminUser
    from app.admin.security import hash_session_token
    from app.admin.services import resolve_admin_session, authenticate_admin
    from app.admin.timeutils import utcnow

    from .conftest import ADMIN_PASSWORD

    admin_id, _ = _seed_admin(pg.session_factory)
    with pg.session_factory() as db:
        outcome = authenticate_admin(
            db,
            email="pg-admin@example.com",
            password=ADMIN_PASSWORD,
            ip="127.0.0.1",
            user_agent="test",
            request_id="pg",
        )
        assert outcome.success
        raw_token = outcome.raw_token
        session_id = db.scalar(
            select(AdminSession.id).where(
                AdminSession.token_hash == hash_session_token(raw_token)
            )
        )
        assert resolve_admin_session(db, raw_token) is not None

        # Explicit revocation.
        row = db.get(AdminSession, session_id)
        row.revoked_at = utcnow()
        db.commit()
        assert resolve_admin_session(db, raw_token) is None

    # A disabled administrator loses access immediately.
    with pg.session_factory() as db:
        outcome = authenticate_admin(
            db,
            email="pg-admin@example.com",
            password=ADMIN_PASSWORD,
            ip="127.0.0.1",
            user_agent="test",
            request_id="pg2",
        )
        raw_token = outcome.raw_token
        admin = db.get(AdminUser, admin_id)
        admin.is_active = False
        db.commit()
        assert resolve_admin_session(db, raw_token) is None


def test_suspension_and_recovery_controls_on_postgres(pg):
    from app.admin.models import AdminUser
    from app.admin.services import enable_user, suspend_user
    from app.modules.identity.email_verification_models import generate_otp
    from app.modules.identity.email_verification_repository import (
        EmailVerificationChallengeRepository,
    )
    from app.modules.identity.email_verification_service import (
        verify_email_otp_outcome,
    )
    from app.modules.identity.jwt import create_access_token
    from app.modules.identity.models import User
    from app.modules.password_reset.models import PasswordResetChallenge
    from app.modules.password_reset.service import (
        _issue_reset_authorization,
        forgot_password,
        reset_password,
    )

    admin_id, _ = _seed_admin(pg.session_factory)
    user_id = _seed_user(
        pg.session_factory, email="suspend@example.com", mobile="9876541111"
    )
    token = create_access_token(str(user_id))

    with pg.session_factory() as db:
        admin = db.get(AdminUser, admin_id)
        suspend_user(
            db,
            admin=admin,
            user_id=user_id,
            reason="PostgreSQL suspension",
            request_id="pg",
        )

    assert (
        pg.client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"}
        ).status_code
        == 401
    )
    login = pg.client.post(
        "/api/v1/auth/login",
        json={"identifier": "suspend@example.com", "password": "Farmer!Passw0rd"},
    )
    assert login.status_code == 401

    with pg.session_factory() as db:
        forgot_password("suspend@example.com", db)
        assert (
            db.scalar(
                select(PasswordResetChallenge).where(
                    PasswordResetChallenge.user_id == str(user_id)
                )
            )
            is None
        )

        otp = generate_otp()
        EmailVerificationChallengeRepository(db).create_challenge(
            str(user_id), otp
        )
        assert verify_email_otp_outcome("suspend@example.com", otp, db).data is None

        authorization = _issue_reset_authorization(str(user_id))
        with pytest.raises(ValueError):
            reset_password(authorization, "New!Password123", db)

        admin = db.get(AdminUser, admin_id)
        user = db.get(User, user_id)
        revoked_at = user.auth_revoked_at
        enable_user(
            db,
            admin=admin,
            user_id=user_id,
            reason="PostgreSQL enable",
            request_id="pg",
        )
        refreshed = db.get(User, user_id)
        assert refreshed.is_suspended is False
        assert refreshed.is_email_verified is True
        assert refreshed.auth_revoked_at == revoked_at

    assert (
        pg.client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"}
        ).status_code
        == 401
    )


# ============================================================
# 5. Deletion: atomicity, preservation, rollback and locking
# ============================================================


def _seed_deletable_account(session_factory, *, suffix):
    from app.modules.activity.models import Activity, ActivityType
    from app.modules.farm.models import Farm
    from app.modules.farmer.models import Farmer
    from app.modules.identity.email_verification_models import (
        EmailVerificationChallenge,
    )
    from app.modules.identity.models import User
    from app.modules.identity.security import hash_password
    from app.modules.notifications.models import Notification, NotificationType
    from app.modules.notifications.models_device import DeviceToken
    from app.modules.password_reset.models import PasswordResetChallenge
    from app.modules.crop_season.models import CropSeason, FarmingSeason
    from datetime import date

    with session_factory() as db:
        user = User(
            full_name=f"Deletable {suffix}",
            email=f"deletable-{suffix}@example.com",
            mobile=f"98765{suffix:05d}",
            password_hash=hash_password("Farmer!Passw0rd"),
            is_active=True,
            is_email_verified=True,
        )
        db.add(user)
        db.flush()
        farmer = Farmer(user_id=user.id)
        db.add(farmer)
        db.flush()
        farm = Farm(
            farmer_id=farmer.id,
            farm_name="Deletion Farm",
            state="Telangana",
            district="Warangal",
            mandal="Hanamkonda",
            village="Kazipet",
            land_area=1.0,
        )
        db.add(farm)
        db.flush()
        season = CropSeason(
            farm_id=farm.id,
            crop_name="Rice",
            land_area=1.0,
            season=FarmingSeason.KHARIF,
            year=2026,
            sowing_date=date(2026, 6, 1),
        )
        db.add(season)
        db.flush()
        db.add(
            Activity(
                crop_season_id=season.id,
                activity_type=ActivityType.SOWING,
                title="Sow",
                scheduled_date=date(2026, 6, 2),
            )
        )
        db.add(
            Notification(
                farmer_id=farmer.id,
                title="Hello",
                message="World",
                type=NotificationType.SYSTEM,
            )
        )
        db.add(DeviceToken(farmer_id=farmer.id, fid=f"fid-{suffix}"))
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
        return user.id


def test_deletion_atomicity_and_shared_data_preservation(pg):
    from app.admin.models import AdminAuditLog
    from app.admin.models import AdminSession
    from app.admin.services import delete_user
    from app.modules.activity.models import Activity
    from app.modules.farm.models import Farm
    from app.modules.farmer.models import Farmer
    from app.modules.identity.models import User
    from app.modules.locations.models import PincodeLocation
    from app.modules.notifications.models_device import DeviceToken
    from app.modules.password_reset.models import PasswordResetChallenge

    from .conftest import ADMIN_PASSWORD

    admin_id, _ = _seed_admin(pg.session_factory)
    session_id = _seed_admin_session(pg.session_factory, admin_id)
    target_id = _seed_deletable_account(pg.session_factory, suffix=1)
    survivor_id = _seed_deletable_account(pg.session_factory, suffix=2)

    with pg.session_factory() as db:
        db.add(
            PincodeLocation(
                state_code=36,
                district_code=1,
                subdistrict_code=1,
                village_code=1,
                state="Telangana",
                district="Warangal",
                mandal="Hanamkonda",
                village="Kazipet",
                pin_code="506001",
                source="lgd",
            )
        )
        db.commit()

    with pg.session_factory() as db:
        from app.admin.models import AdminUser

        admin = db.get(AdminUser, admin_id)
        session_row = db.get(AdminSession, session_id)
        result = delete_user(
            db,
            admin=admin,
            session_row=session_row,
            user_id=target_id,
            reason="PostgreSQL deletion test",
            confirmation="deletable-1@example.com",
            password=ADMIN_PASSWORD,
            request_id="pg",
        )
        assert result.ok

    with pg.session_factory() as db:
        from sqlalchemy import func

        assert db.get(User, target_id) is None
        assert db.get(User, survivor_id) is not None
        # Exactly the survivor's owned records remain.
        assert db.scalar(select(func.count()).select_from(Farm)) == 1
        assert db.scalar(select(func.count()).select_from(Activity)) == 1
        assert db.scalar(select(func.count()).select_from(DeviceToken)) == 1
        assert db.scalar(select(func.count()).select_from(Farmer)) == 1
        assert db.scalar(select(func.count()).select_from(PincodeLocation)) == 1
        assert (
            db.scalar(
                select(AdminAuditLog).where(
                    AdminAuditLog.target_entity_id == str(target_id)
                )
            )
            is not None
        )
        assert (
            db.scalar(
                select(PasswordResetChallenge).where(
                    PasswordResetChallenge.user_id == str(target_id)
                )
            )
            is None
        )


def test_deletion_rollback_after_injected_failure(pg, monkeypatch):
    from app.admin import audit
    from app.admin.models import AdminSession
    from app.admin.services import delete_user
    from app.modules.identity.models import User

    from .conftest import ADMIN_PASSWORD

    admin_id, _ = _seed_admin(pg.session_factory)
    session_id = _seed_admin_session(pg.session_factory, admin_id)
    target_id = _seed_deletable_account(pg.session_factory, suffix=3)

    original = audit.record_audit

    def explode(*args, **kwargs):
        if kwargs.get("action") == audit.USER_DELETED:
            raise RuntimeError("injected audit failure")
        return original(*args, **kwargs)

    import app.admin.services as services_module

    monkeypatch.setattr(services_module.audit, "record_audit", explode)

    with pg.session_factory() as db:
        from app.admin.models import AdminUser

        admin = db.get(AdminUser, admin_id)
        session_row = db.get(AdminSession, session_id)
        with pytest.raises(RuntimeError):
            delete_user(
                db,
                admin=admin,
                session_row=session_row,
                user_id=target_id,
                reason="Rollback test",
                confirmation="deletable-3@example.com",
                password=ADMIN_PASSWORD,
                request_id="pg",
            )

    with pg.session_factory() as db:
        refreshed = db.get(User, target_id)
        assert refreshed is not None
        assert refreshed.deletion_pending_at is None


def test_deletion_waits_for_inflight_claim_lock(pg):
    from app.admin.models import AdminSession, AdminUser
    from app.admin.services import delete_user
    from app.core.db_locks import acquire_claim_shared_lock

    from .conftest import ADMIN_PASSWORD

    admin_id, _ = _seed_admin(pg.session_factory)
    session_id = _seed_admin_session(pg.session_factory, admin_id)
    target_id = _seed_user(
        pg.session_factory, email="locktarget@example.com", mobile="9876547777"
    )

    holder = pg.session_factory()
    holder.execute(text("SELECT 1"))
    acquire_claim_shared_lock(holder)

    results = []

    def worker():
        with pg.session_factory() as db:
            try:
                admin = db.get(AdminUser, admin_id)
                session_row = db.get(AdminSession, session_id)
                delete_user(
                    db,
                    admin=admin,
                    session_row=session_row,
                    user_id=target_id,
                    reason="Lock coordination test",
                    confirmation="locktarget@example.com",
                    password=ADMIN_PASSWORD,
                    request_id="pg",
                )
                results.append("ok")
            except Exception as exc:  # noqa: BLE001 - reported below
                results.append(type(exc).__name__)

    thread = threading.Thread(target=worker)
    thread.start()
    time.sleep(1.0)

    # Deletion published its marker but is waiting on the exclusive lock.
    assert thread.is_alive()
    with pg.session_factory() as db:
        from app.modules.identity.models import User

        assert db.get(User, target_id).deletion_pending_at is not None

    holder.commit()
    holder.close()
    thread.join(timeout=30)

    assert not thread.is_alive()
    assert results == ["ok"]
    with pg.session_factory() as db:
        from app.modules.identity.models import User

        assert db.get(User, target_id) is None


# ============================================================
# 6. Login rate limiting under concurrency
# ============================================================


def test_concurrent_login_rate_limiting(pg, monkeypatch):
    from app.admin.services import authenticate_admin
    from app.core.config import settings

    _seed_admin(pg.session_factory)
    monkeypatch.setattr(settings, "ADMIN_LOGIN_MAX_ATTEMPTS", 3)

    barrier = threading.Barrier(6)

    def worker(results):
        with pg.session_factory() as db:
            barrier.wait(timeout=15)
            outcome = authenticate_admin(
                db,
                email="pg-admin@example.com",
                password="definitely-wrong",
                ip="127.0.0.1",
                user_agent="test",
                request_id=str(uuid4()),
            )
            results.append(outcome.rate_limited)

    results = _run_threads([worker] * 6)
    assert results.count(True) == 3
    assert results.count(False) == 3
