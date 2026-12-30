"""Isolated tests for the one-off Super Admin password reset operator CLI."""

from __future__ import annotations

import hashlib
from datetime import UTC, datetime, timedelta

from sqlalchemy import func, select

from app.admin import audit
from app.admin.models import (
    AdminAuditLog,
    AdminRecoveryCode,
    AdminRole,
    AdminSession,
    AdminUser,
    AdminUserRole,
)
from app.admin.permissions import SUPER_ADMIN_ROLE_NAME
from app.modules.identity.models import User
from app.modules.identity.security import hash_password, verify_password
from scripts import reset_super_admin_password as cli


def _add_session(db, admin_id, label: str) -> AdminSession:
    now = datetime.now(UTC)
    session_row = AdminSession(
        admin_user_id=admin_id,
        token_hash=hashlib.sha256(label.encode()).hexdigest(),
        created_at=now,
        last_seen_at=now,
        expires_at=now + timedelta(hours=1),
    )
    db.add(session_row)
    db.commit()
    db.refresh(session_row)
    return session_row


def _seed_target(db, make_admin):
    admin = make_admin(email="owner-admin@example.com")
    admin.totp_secret_encrypted = "synthetic-encrypted-totp-config"
    admin.totp_confirmed_at = datetime.now(UTC)
    admin.totp_last_used_step = 12345
    admin.last_login_at = datetime.now(UTC) - timedelta(days=1)
    admin.password_changed_at = datetime.now(UTC) - timedelta(days=30)
    db.add(
        AdminRecoveryCode(
            admin_user_id=admin.id,
            code_hash=hashlib.sha256(b"recovery-code").hexdigest(),
        )
    )
    farmer = User(
        full_name="Synthetic Farmer",
        mobile="9000000001",
        email="synthetic-farmer@example.com",
        password_hash=hash_password("Synthetic!FarmerPass123"),
        is_active=True,
    )
    db.add(farmer)
    db.commit()
    db.refresh(admin)
    db.refresh(farmer)
    return admin, farmer


def _invoke(monkeypatch, session_factory, *, inputs, passwords):
    monkeypatch.setattr(cli, "SessionLocal", lambda: session_factory())
    input_values = iter(inputs)
    monkeypatch.setattr("builtins.input", lambda prompt="": next(input_values))
    password_values = iter(passwords)
    monkeypatch.setattr(
        "getpass.getpass", lambda prompt="": next(password_values)
    )
    return cli.main([])


def test_reset_updates_only_target_admin_and_required_related_rows(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target, farmer = _seed_target(db, make_admin)
    other = make_admin(email="other-admin@example.com")
    other_hash_before = other.password_hash
    target_session = _add_session(db, target.id, "target-session")
    other_session = _add_session(db, other.id, "other-session")

    old_password = "Adm1n!TestPassword"
    new_password = "N3w!SyntheticPass456"
    assert verify_password(old_password, target.password_hash)
    assert verify_password(old_password, other.password_hash)

    before = {
        "id": target.id,
        "email": target.email,
        "full_name": target.full_name,
        "is_active": target.is_active,
        "role_ids": sorted(
            str(role_id)
            for role_id in db.scalars(
                select(AdminUserRole.role_id).where(
                    AdminUserRole.admin_user_id == target.id
                )
            ).all()
        ),
        "totp_secret": target.totp_secret_encrypted,
        "totp_confirmed_at": target.totp_confirmed_at,
        "totp_last_used_step": target.totp_last_used_step,
        "last_login_at": target.last_login_at,
        "password_changed_at": target.password_changed_at,
        "password_hash": target.password_hash,
        "counts": {
            "admins": db.scalar(select(func.count()).select_from(AdminUser)),
            "roles": db.scalar(select(func.count()).select_from(AdminRole)),
            "role_links": db.scalar(
                select(func.count()).select_from(AdminUserRole)
            ),
            "sessions": db.scalar(select(func.count()).select_from(AdminSession)),
            "recovery": db.scalar(
                select(func.count()).select_from(AdminRecoveryCode)
            ),
            "audits": db.scalar(select(func.count()).select_from(AdminAuditLog)),
            "users": db.scalar(select(func.count()).select_from(User)),
        },
        "farmer": (
            farmer.id,
            farmer.full_name,
            farmer.mobile,
            farmer.email,
            farmer.password_hash,
            farmer.is_active,
            farmer.is_suspended,
        ),
    }

    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=[
            "yes",
            target.email,
            target.email,
            cli.OWNER_CONFIRMATION_PHRASE,
        ],
        passwords=[new_password, new_password],
    )
    assert exit_code == 0

    output = capsys.readouterr().out
    assert new_password not in output
    assert "$2b$" not in output
    assert "Super Admin password reset committed successfully" in output

    db.expire_all()
    updated = db.scalar(select(AdminUser).where(AdminUser.id == target.id))
    assert updated is not None
    assert updated.id == before["id"]
    assert updated.email == before["email"]
    assert updated.full_name == before["full_name"]
    assert updated.is_active == before["is_active"]
    assert updated.totp_secret_encrypted == before["totp_secret"]
    assert updated.totp_confirmed_at == before["totp_confirmed_at"]
    assert updated.totp_last_used_step == before["totp_last_used_step"]
    assert updated.last_login_at == before["last_login_at"]
    assert updated.password_hash != before["password_hash"]
    assert verify_password(old_password, updated.password_hash) is False
    assert verify_password(new_password, updated.password_hash) is True
    assert updated.password_changed_at is not None
    assert updated.password_changed_at > before["password_changed_at"]

    role_ids = sorted(
        str(role.id) for role in updated.roles
    )
    assert role_ids == before["role_ids"]
    assert SUPER_ADMIN_ROLE_NAME in {role.name for role in updated.roles}

    db.refresh(target_session)
    db.refresh(other_session)
    assert target_session.revoked_at is not None
    assert other_session.revoked_at is None

    other_after = db.scalar(select(AdminUser).where(AdminUser.id == other.id))
    assert other_after is not None
    assert other_after.password_hash == other_hash_before
    assert other_after.email == other.email

    farmer_after = db.scalar(select(User).where(User.id == farmer.id))
    assert farmer_after is not None
    assert (
        farmer_after.id,
        farmer_after.full_name,
        farmer_after.mobile,
        farmer_after.email,
        farmer_after.password_hash,
        farmer_after.is_active,
        farmer_after.is_suspended,
    ) == before["farmer"]

    after_counts = {
        "admins": db.scalar(select(func.count()).select_from(AdminUser)),
        "roles": db.scalar(select(func.count()).select_from(AdminRole)),
        "role_links": db.scalar(select(func.count()).select_from(AdminUserRole)),
        "sessions": db.scalar(select(func.count()).select_from(AdminSession)),
        "recovery": db.scalar(select(func.count()).select_from(AdminRecoveryCode)),
        "audits": db.scalar(select(func.count()).select_from(AdminAuditLog)),
        "users": db.scalar(select(func.count()).select_from(User)),
    }
    for key in (
        "admins",
        "roles",
        "role_links",
        "sessions",
        "recovery",
        "users",
    ):
        assert after_counts[key] == before["counts"][key]
    assert after_counts["audits"] == before["counts"]["audits"] + 1

    rows = db.scalars(
        select(AdminAuditLog).where(
            AdminAuditLog.action == audit.ADMIN_PASSWORD_RESET_BY_OPERATOR
        )
    ).all()
    assert len(rows) == 1
    entry = rows[0]
    assert entry.admin_user_id == target.id
    assert entry.admin_email == target.email
    assert entry.target_entity_type == "admin_user"
    assert entry.target_entity_id == str(target.id)
    assert entry.outcome == audit.OUTCOME_SUCCESS
    assert entry.changed_fields == {
        "source": "operator_cli",
        "password_changed": True,
        "sessions_revoked": 1,
    }


def test_transaction_rolls_back_on_failure(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target = make_admin(email="rollback-admin@example.com")
    old_hash = target.password_hash
    old_changed_at = target.password_changed_at
    session_row = _add_session(db, target.id, "rollback-session")

    def fail_audit(*args, **kwargs):
        raise RuntimeError("simulated failure")

    monkeypatch.setattr(cli.audit, "record_audit", fail_audit)
    new_password = "Rollback!SyntheticPass789"
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=[
            "yes",
            target.email,
            target.email,
            cli.OWNER_CONFIRMATION_PHRASE,
        ],
        passwords=[new_password, new_password],
    )
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out

    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == target.id))
    assert after is not None
    assert after.password_hash == old_hash
    assert after.password_changed_at == old_changed_at
    assert verify_password("Adm1n!TestPassword", after.password_hash)
    db.refresh(session_row)
    assert session_row.revoked_at is None
    assert db.scalar(select(func.count()).select_from(AdminAuditLog)) == 0


def test_wrong_email_confirmation_aborts(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target = make_admin(email="confirm-admin@example.com")
    old_hash = target.password_hash
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=["yes", target.email, "wrong@example.com"],
        passwords=[],
    )
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == target.id))
    assert after is not None and after.password_hash == old_hash


def test_wrong_owner_confirmation_aborts(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target = make_admin(email="owner-confirm@example.com")
    old_hash = target.password_hash
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=["yes", target.email, target.email, "RESET"],
        passwords=[],
    )
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == target.id))
    assert after is not None and after.password_hash == old_hash


def test_weak_password_rejected_and_nothing_written(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target = make_admin(email="weak-admin@example.com")
    old_hash = target.password_hash
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=[
            "yes",
            target.email,
            target.email,
            cli.OWNER_CONFIRMATION_PHRASE,
        ],
        passwords=["weakpassword", "weakpassword"],
    )
    assert exit_code == 1
    out = capsys.readouterr().out
    assert "weakpassword" not in out
    assert "Password rejected" in out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == target.id))
    assert after is not None and after.password_hash == old_hash


def test_password_mismatch_aborts(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target = make_admin(email="mismatch-admin@example.com")
    old_hash = target.password_hash
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=[
            "yes",
            target.email,
            target.email,
            cli.OWNER_CONFIRMATION_PHRASE,
        ],
        passwords=["N3w!SyntheticPass456", "Different!SyntheticPass456"],
    )
    assert exit_code == 1
    out = capsys.readouterr().out
    assert "N3w!SyntheticPass456" not in out
    assert "Passwords do not match" in out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == target.id))
    assert after is not None and after.password_hash == old_hash


def test_non_super_admin_target_is_rejected(
    db, session_factory, make_admin, monkeypatch, capsys
):
    admin = make_admin(
        email="viewer-admin@example.com",
        permissions=["dashboard.view"],
        role_name="Viewer",
    )
    old_hash = admin.password_hash
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=["yes", admin.email],
        passwords=[],
    )
    assert exit_code == 1
    assert "not a Super Admin" in capsys.readouterr().out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == admin.id))
    assert after is not None and after.password_hash == old_hash


def test_remote_target_requires_explicit_production_flags(
    monkeypatch, capsys
):
    monkeypatch.setattr(cli, "_looks_remote", lambda url: True)
    assert cli.main([]) == 1
    assert "Re-run with --production" in capsys.readouterr().out

    assert cli.main(["--production"]) == 1
    assert "APP_ENV=production" in capsys.readouterr().out


def test_redacted_target_hides_credentials():
    target = cli._redacted_target(
        "postgresql://synthetic_user:synthetic_pass@db.example.com:5432/appdb"
    )
    assert target == "db.example.com:5432/appdb"
    assert "synthetic_user" not in target
    assert "synthetic_pass" not in target
