"""Super Admin creation script tests (no real credentials created)."""

from __future__ import annotations

from sqlalchemy import select

from scripts import create_super_admin as cli

from app.admin.models import AdminUser, AdminUserRole
from app.admin.permissions import SUPER_ADMIN_ROLE_NAME


def _create(db, **overrides):
    values = {
        "full_name": "Root Administrator",
        "email": "root@example.com",
        "password": "Str0ng!Password123",
    }
    values.update(overrides)
    return cli.create_super_admin(db, **values)


def test_creates_super_admin_with_role(db):
    admin = _create(db)
    assert admin.email == "root@example.com"
    assert admin.full_name == "Root Administrator"
    assert admin.is_active is True
    assert admin.password_hash != "Str0ng!Password123"

    role_ids = db.scalars(
        select(AdminUserRole.role_id).where(
            AdminUserRole.admin_user_id == admin.id
        )
    ).all()
    assert role_ids
    from app.admin.models import AdminRole

    names = db.scalars(
        select(AdminRole.name).where(AdminRole.id.in_(role_ids))
    ).all()
    assert SUPER_ADMIN_ROLE_NAME in names


def test_duplicate_admin_rejected(db):
    _create(db)
    try:
        _create(db, email="ROOT@example.com")
    except RuntimeError as exc:
        assert "already exists" in str(exc)
    else:
        raise AssertionError("duplicate administrator was accepted")
    assert len(db.scalars(select(AdminUser)).all()) == 1


def test_weak_password_rejected(db):
    for password in ("short", "alllowercase1!", "NoDigitsHere!", "NoSymbols123"):
        try:
            _create(db, password=password)
        except ValueError:
            continue
        raise AssertionError(f"weak password accepted: {password}")
    assert db.scalars(select(AdminUser)).all() == []


def test_invalid_email_rejected(db):
    try:
        _create(db, email="not-an-email")
    except ValueError:
        pass
    else:
        raise AssertionError("invalid email accepted")


def test_password_cannot_be_passed_on_command_line():
    import pytest

    with pytest.raises(SystemExit):
        cli.main(["--password", "secret"])


def test_production_confirmation_requires_exact_word(monkeypatch):
    monkeypatch.setattr("builtins.input", lambda prompt="": "PRODUCTION")
    assert cli._confirm_target(target="db.example/app", production=True) is True

    monkeypatch.setattr("builtins.input", lambda prompt="": "yes")
    assert cli._confirm_target(target="db.example/app", production=True) is False


def test_interactive_creation_never_prints_password(
    db, session_factory, monkeypatch, capsys
):
    inputs = iter(["yes", "CLI Administrator", "cli@example.com"])
    monkeypatch.setattr("builtins.input", lambda prompt="": next(inputs))
    passwords = iter(["Cli!Password123", "Cli!Password123"])
    monkeypatch.setattr("getpass.getpass", lambda prompt="": next(passwords))
    monkeypatch.setattr(cli, "SessionLocal", lambda: session_factory())

    exit_code = cli.main([])
    assert exit_code == 0

    output = capsys.readouterr().out
    assert "Cli!Password123" not in output
    assert "bcrypt" not in output.lower()
    assert "Super Admin created successfully" in output

    created = db.scalar(select(AdminUser).where(AdminUser.email == "cli@example.com"))
    assert created is not None


def test_interactive_creation_aborts_on_password_mismatch(
    db, session_factory, monkeypatch, capsys
):
    inputs = iter(["yes", "CLI Administrator", "mismatch@example.com"])
    monkeypatch.setattr("builtins.input", lambda prompt="": next(inputs))
    passwords = iter(["Cli!Password123", "Different!Password123"])
    monkeypatch.setattr("getpass.getpass", lambda prompt="": next(passwords))
    monkeypatch.setattr(cli, "SessionLocal", lambda: session_factory())

    assert cli.main([]) == 1
    assert db.scalar(select(AdminUser).where(AdminUser.email == "mismatch@example.com")) is None
