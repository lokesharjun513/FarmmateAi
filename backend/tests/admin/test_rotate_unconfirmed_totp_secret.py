"""Isolated tests for the unconfirmed TOTP secret rotation operator CLI."""

from __future__ import annotations

import json
from datetime import UTC, datetime

from pydantic import SecretStr
from sqlalchemy import func, select

from app.admin import audit, mfa
from app.admin.models import (
    AdminAuditLog,
    AdminPermission,
    AdminRecoveryCode,
    AdminRole,
    AdminRolePermission,
    AdminSession,
    AdminUser,
    AdminUserRole,
)
from app.admin.permissions import permissions_for_admin
from app.modules.identity.models import User
from app.modules.identity.security import hash_password
from scripts import rotate_unconfirmed_totp_secret as cli

TEST_ADMIN_SECRET = "SyntheticAdminSecret!ForTests-1234567890"


def _counts(db) -> dict[str, int]:
    return {
        "admins": db.scalar(select(func.count()).select_from(AdminUser)),
        "roles": db.scalar(select(func.count()).select_from(AdminRole)),
        "permissions": db.scalar(select(func.count()).select_from(AdminPermission)),
        "role_permissions": db.scalar(
            select(func.count()).select_from(AdminRolePermission)
        ),
        "role_links": db.scalar(
            select(func.count()).select_from(AdminUserRole)
        ),
        "sessions": db.scalar(select(func.count()).select_from(AdminSession)),
        "recovery": db.scalar(
            select(func.count()).select_from(AdminRecoveryCode)
        ),
        "audits": db.scalar(select(func.count()).select_from(AdminAuditLog)),
        "users": db.scalar(select(func.count()).select_from(User)),
    }


def _invoke(monkeypatch, session_factory, inputs):
    monkeypatch.setattr(cli, "SessionLocal", lambda: session_factory())
    monkeypatch.setattr(
        cli.settings, "ADMIN_SESSION_SECRET", SecretStr(TEST_ADMIN_SECRET)
    )
    values = iter(inputs)
    monkeypatch.setattr("builtins.input", lambda prompt="": next(values))
    return cli.main([])


def _seed_admin(db, make_admin, email: str):
    admin = make_admin(email=email)
    old_secret = mfa.generate_totp_secret()
    admin.totp_secret_encrypted = mfa.encrypt_secret(
        old_secret, TEST_ADMIN_SECRET
    )
    admin.totp_confirmed_at = None
    admin.totp_last_used_step = None
    db.add(
        AdminRecoveryCode(
            admin_user_id=admin.id,
            code_hash="synthetic-unused-recovery-code-hash",
        )
    )
    db.commit()
    db.refresh(admin)
    return admin, old_secret


def test_rotation_replaces_only_unconfirmed_secret_and_audits(
    db, session_factory, make_admin, monkeypatch, capsys
):
    target, old_secret = _seed_admin(db, make_admin, "totp-owner@example.com")
    other = make_admin(email="other-admin@example.com")
    other_hash = other.password_hash
    farmer = User(
        full_name="Synthetic Farmer",
        mobile="9000000002",
        email="synthetic-farmer2@example.com",
        password_hash=hash_password("Synthetic!FarmerPass123"),
        is_active=True,
    )
    db.add(farmer)
    db.commit()
    db.refresh(target)
    db.refresh(other)
    db.refresh(farmer)

    before = {
        "counts": _counts(db),
        "id": target.id,
        "email": target.email,
        "full_name": target.full_name,
        "is_active": target.is_active,
        "role_ids": sorted(str(role.id) for role in target.roles),
        "role_names": sorted(role.name for role in target.roles),
        "permissions": sorted(permissions_for_admin(db, target)),
        "password_hash": target.password_hash,
        "totp_ciphertext": target.totp_secret_encrypted,
        "totp_confirmed_at": target.totp_confirmed_at,
        "totp_last_used_step": target.totp_last_used_step,
        "last_login_at": target.last_login_at,
        "password_changed_at": target.password_changed_at,
        "other_password_hash": other.password_hash,
        "farmer": (
            farmer.id,
            farmer.full_name,
            farmer.mobile,
            farmer.email,
            farmer.password_hash,
            farmer.is_active,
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
    )
    assert exit_code == 0, capsys.readouterr().out
    out = capsys.readouterr().out
    assert "TOTP secret rotated successfully" in out
    assert "still unconfirmed" in out
    assert old_secret not in out

    db.expire_all()
    updated = db.scalar(select(AdminUser).where(AdminUser.id == before["id"]))
    assert updated is not None
    assert updated.email == before["email"]
    assert updated.full_name == before["full_name"]
    assert updated.is_active == before["is_active"]
    assert sorted(str(role.id) for role in updated.roles) == before["role_ids"]
    assert sorted(role.name for role in updated.roles) == before["role_names"]
    assert sorted(permissions_for_admin(db, updated)) == before["permissions"]
    assert updated.password_hash == before["password_hash"]
    assert updated.totp_confirmed_at is None
    assert updated.totp_confirmed_at == before["totp_confirmed_at"]
    assert updated.totp_last_used_step is None
    assert updated.last_login_at == before["last_login_at"]
    assert updated.password_changed_at == before["password_changed_at"]
    assert updated.totp_secret_encrypted is not None
    assert updated.totp_secret_encrypted != before["totp_ciphertext"]
    new_secret = mfa.decrypt_secret(
        updated.totp_secret_encrypted, TEST_ADMIN_SECRET
    )
    assert new_secret != old_secret
    assert len(new_secret) == 32
    assert updated.totp_secret_encrypted not in out
    assert new_secret not in out

    after = _counts(db)
    for key in ("admins", "roles", "permissions", "role_permissions", "role_links", "sessions", "recovery", "users"):
        assert after[key] == before["counts"][key]
    assert after["audits"] == before["counts"]["audits"] + 1

    other_after = db.scalar(
        select(AdminUser).where(AdminUser.email == other.email)
    )
    assert other_after is not None and other_after.password_hash == other_hash
    farmer_after = db.scalar(select(User).where(User.id == farmer.id))
    assert farmer_after is not None
    assert (
        farmer_after.id,
        farmer_after.full_name,
        farmer_after.mobile,
        farmer_after.email,
        farmer_after.password_hash,
        farmer_after.is_active,
    ) == before["farmer"]

    entry = db.scalar(
        select(AdminAuditLog).where(
            AdminAuditLog.action
            == audit.ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR
        )
    )
    assert entry is not None
    assert entry.admin_user_id == target.id
    assert entry.admin_email == target.email
    assert entry.target_entity_type == "admin_user"
    assert entry.target_entity_id == str(target.id)
    assert entry.outcome == audit.OUTCOME_SUCCESS
    assert entry.changed_fields == {
        "source": "operator_cli",
        "unconfirmed_secret_rotated": True,
        "previous_secret_invalidated": True,
    }
    serialized_audit = json.dumps(entry.changed_fields)
    assert new_secret not in serialized_audit
    assert updated.totp_secret_encrypted not in serialized_audit


def test_rotation_rolls_back_on_failure(
    db, session_factory, make_admin, monkeypatch, capsys
):
    admin, _old_secret = _seed_admin(db, make_admin, "rollback-totp@example.com")
    old_ciphertext = admin.totp_secret_encrypted
    old_hash = admin.password_hash

    def fail_audit(*args, **kwargs):
        raise RuntimeError("simulated failure")

    monkeypatch.setattr(cli.audit, "record_audit", fail_audit)
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=[
            "yes",
            admin.email,
            admin.email,
            cli.OWNER_CONFIRMATION_PHRASE,
        ],
    )
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out

    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == admin.id))
    assert after is not None
    assert after.totp_secret_encrypted == old_ciphertext
    assert after.totp_confirmed_at is None
    assert after.password_hash == old_hash
    assert (
        db.scalar(
            select(func.count())
            .select_from(AdminAuditLog)
            .where(
                AdminAuditLog.action
                == audit.ADMIN_MFA_ENROLLMENT_SECRET_ROTATED_BY_OPERATOR
            )
        )
        == 0
    )


def test_confirmed_mfa_account_is_refused(
    db, session_factory, make_admin, monkeypatch, capsys
):
    admin, _old_secret = _seed_admin(db, make_admin, "confirmed-mfa@example.com")
    admin.totp_confirmed_at = datetime.now(UTC)
    db.commit()
    db.refresh(admin)
    old_ciphertext = admin.totp_secret_encrypted
    exit_code = _invoke(
        monkeypatch, session_factory, inputs=["yes", admin.email]
    )
    assert exit_code == 1
    assert "already confirmed" in capsys.readouterr().out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == admin.id))
    assert after is not None
    assert after.totp_secret_encrypted == old_ciphertext
    assert after.totp_confirmed_at is not None


def test_wrong_confirmation_aborts(
    db, session_factory, make_admin, monkeypatch, capsys
):
    admin, _old_secret = _seed_admin(db, make_admin, "confirm-totp@example.com")
    old_ciphertext = admin.totp_secret_encrypted
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=["yes", admin.email, admin.email, "WRONG"],
    )
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out
    db.expire_all()
    after = db.scalar(select(AdminUser).where(AdminUser.id == admin.id))
    assert after is not None and after.totp_secret_encrypted == old_ciphertext


def test_non_super_admin_target_is_rejected(
    db, session_factory, make_admin, monkeypatch, capsys
):
    admin = make_admin(
        email="viewer-totp@example.com",
        permissions=["dashboard.view"],
        role_name="Viewer",
    )
    admin.totp_secret_encrypted = mfa.encrypt_secret(
        mfa.generate_totp_secret(), TEST_ADMIN_SECRET
    )
    admin.totp_confirmed_at = None
    db.commit()
    exit_code = _invoke(
        monkeypatch, session_factory, inputs=["yes", admin.email]
    )
    assert exit_code == 1
    assert "not a Super Admin" in capsys.readouterr().out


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
