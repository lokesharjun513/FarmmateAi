"""Isolated tests for the narrow AI Gateway RBAC seed operator CLI."""

from __future__ import annotations

from sqlalchemy import func, select

from app.admin import audit
from app.admin.models import (
    AdminAuditLog,
    AdminPermission,
    AdminRole,
    AdminRolePermission,
    AdminUser,
)
from app.admin.permissions import PERMISSIONS, SUPER_ADMIN_ROLE_NAME
from app.modules.identity.models import User
from scripts import seed_ai_gateway_permissions as cli


def _strip_ai_gateway_seed(db) -> None:
    role = db.scalar(
        select(AdminRole).where(AdminRole.name == SUPER_ADMIN_ROLE_NAME)
    )
    assert role is not None
    perms = db.scalars(
        select(AdminPermission).where(
            AdminPermission.code.in_(cli.TARGET_PERMISSION_CODES)
        )
    ).all()
    for permission in perms:
        links = db.scalars(
            select(AdminRolePermission).where(
                AdminRolePermission.permission_id == permission.id
            )
        ).all()
        for link in links:
            db.delete(link)
        db.flush()
        db.delete(permission)
    db.commit()


def _counts(db) -> dict[str, int]:
    return {
        "permissions": db.scalar(select(func.count()).select_from(AdminPermission)),
        "roles": db.scalar(select(func.count()).select_from(AdminRole)),
        "role_permissions": db.scalar(
            select(func.count()).select_from(AdminRolePermission)
        ),
        "admin_users": db.scalar(select(func.count()).select_from(AdminUser)),
        "users": db.scalar(select(func.count()).select_from(User)),
        "audits": db.scalar(select(func.count()).select_from(AdminAuditLog)),
    }


def _invoke(monkeypatch, session_factory, inputs):
    monkeypatch.setattr(cli, "SessionLocal", lambda: session_factory())
    values = iter(inputs)
    monkeypatch.setattr("builtins.input", lambda prompt="": next(values))
    return cli.main([])


def test_seed_inserts_only_missing_ai_gateway_permissions_and_links(
    db, session_factory, make_admin, monkeypatch, capsys
):
    admin = make_admin(email="owner-admin@example.com")
    _strip_ai_gateway_seed(db)

    before = _counts(db)
    assert before["permissions"] == len(PERMISSIONS) - 2
    assert before["role_permissions"] == len(PERMISSIONS) - 2
    legacy_descriptions = {
        p.code: p.description
        for p in db.scalars(select(AdminPermission)).all()
    }
    role = db.scalar(
        select(AdminRole).where(AdminRole.name == SUPER_ADMIN_ROLE_NAME)
    )
    assert role is not None

    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=["yes", cli.CONFIRMATION_PHRASE],
    )
    assert exit_code == 0, capsys.readouterr().out
    out = capsys.readouterr().out
    assert "AI Gateway RBAC seed committed successfully" in out
    assert "ai_gateway.view" in out
    assert "ai_gateway.manage" in out

    db.expire_all()
    after = _counts(db)
    assert after["permissions"] == before["permissions"] + 2
    assert after["role_permissions"] == before["role_permissions"] + 2
    assert after["roles"] == before["roles"]
    assert after["admin_users"] == before["admin_users"]
    assert after["users"] == before["users"]
    assert after["audits"] == before["audits"] + 1

    for code in cli.TARGET_PERMISSION_CODES:
        permission = db.scalar(
            select(AdminPermission).where(AdminPermission.code == code)
        )
        assert permission is not None
        assert permission.description == PERMISSIONS[code]
        link = db.scalar(
            select(AdminRolePermission).where(
                AdminRolePermission.role_id == role.id,
                AdminRolePermission.permission_id == permission.id,
            )
        )
        assert link is not None

    for code, description in legacy_descriptions.items():
        permission = db.scalar(
            select(AdminPermission).where(AdminPermission.code == code)
        )
        assert permission is not None and permission.description == description

    admin_after = db.scalar(select(AdminUser).where(AdminUser.id == admin.id))
    assert admin_after is not None and admin_after.email == admin.email

    entry = db.scalar(
        select(AdminAuditLog).where(
            AdminAuditLog.action == audit.ADMIN_RBAC_PERMISSIONS_SEEDED
        )
    )
    assert entry is not None
    assert entry.target_entity_type == "admin_role"
    assert entry.target_entity_id == str(role.id)
    assert entry.outcome == audit.OUTCOME_SUCCESS
    assert entry.changed_fields == {
        "source": "operator_cli",
        "role": SUPER_ADMIN_ROLE_NAME,
        "inserted_permission_codes": ["ai_gateway.view", "ai_gateway.manage"],
        "linked_permission_codes": ["ai_gateway.view", "ai_gateway.manage"],
    }


def test_seed_rolls_back_on_failure(
    db, session_factory, make_admin, monkeypatch, capsys
):
    make_admin(email="rollback-admin@example.com")
    _strip_ai_gateway_seed(db)
    before = _counts(db)

    def fail_audit(*args, **kwargs):
        raise RuntimeError("simulated failure")

    monkeypatch.setattr(cli.audit, "record_audit", fail_audit)
    exit_code = _invoke(
        monkeypatch,
        session_factory,
        inputs=["yes", cli.CONFIRMATION_PHRASE],
    )
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out

    db.expire_all()
    after = _counts(db)
    assert after == before
    assert (
        db.scalar(
            select(func.count())
            .select_from(AdminPermission)
            .where(AdminPermission.code.in_(cli.TARGET_PERMISSION_CODES))
        )
        == 0
    )


def test_wrong_confirmation_aborts(
    db, session_factory, make_admin, monkeypatch, capsys
):
    make_admin(email="confirm-admin@example.com")
    _strip_ai_gateway_seed(db)
    before = _counts(db)
    exit_code = _invoke(monkeypatch, session_factory, inputs=["yes", "WRONG"])
    assert exit_code == 1
    assert "Nothing was written" in capsys.readouterr().out
    db.expire_all()
    assert _counts(db) == before


def test_remote_target_requires_explicit_production_flags(monkeypatch, capsys):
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
