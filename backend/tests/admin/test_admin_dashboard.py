"""Dashboard aggregate accuracy tests."""

from __future__ import annotations

import re
from datetime import timedelta

from app.admin.dashboard import load_dashboard
from app.admin.timeutils import (
    local_day_start_utc,
    local_today,
)
from app.modules.farmer.models import Farmer
from app.modules.identity.models import User


def _seed_user(db, index: int, created_at, **overrides) -> User:
    values = {
        "full_name": f"Farmer {index}",
        "mobile": f"98765200{index:02d}",
        "email": f"dashboard{index}@example.com",
        "password_hash": "x",
        "is_active": True,
        "is_email_verified": True,
        "created_at": created_at,
    }
    values.update(overrides)
    user = User(**values)
    db.add(user)
    db.commit()
    db.refresh(user)
    return user


def _day_timestamp(days_ago: int, hour: int = 1):
    return local_day_start_utc(local_today() - timedelta(days=days_ago)) + timedelta(
        hours=hour
    )


def _stat(html: str, label: str) -> int:
    match = re.search(
        r'<span class="stat-label">' + re.escape(label) + r'</span>\s*'
        r'<span class="stat-value">(\d+)</span>',
        html,
    )
    assert match, f"stat card not found: {label}"
    return int(match.group(1))


def test_dashboard_counts_reflect_account_lifecycle(db):
    today = _day_timestamp(0)
    ten_days = _day_timestamp(10)
    forty_days = _day_timestamp(40)

    verified = _seed_user(db, 1, today)
    db.add(Farmer(user_id=verified.id, onboarding_completed=True))
    db.commit()

    _seed_user(
        db,
        2,
        ten_days,
        is_active=False,
        is_email_verified=False,
    )
    _seed_user(
        db,
        3,
        forty_days,
        is_suspended=True,
        suspension_reason="Abuse",
    )
    _seed_user(db, 4, ten_days)
    _seed_user(db, 5, forty_days, is_email_verified=None)

    data = load_dashboard(db)

    assert data.total_users == 5
    assert data.verified == 3
    assert data.unverified == 1
    assert data.legacy_unknown == 1
    assert data.enabled == 3
    assert data.suspended == 1
    assert data.inactive_lifecycle == 1
    assert data.new_today == 1
    assert data.new_7d == 1
    assert data.new_30d == 3
    assert data.onboarding_completed == 1
    assert data.onboarding_pending == 0
    assert data.no_farmer_profile == 4
    assert len(data.trend) == 30


def test_unverified_inactive_is_not_administratively_disabled(db):
    _seed_user(
        db,
        1,
        _day_timestamp(0),
        is_active=False,
        is_email_verified=False,
    )
    data = load_dashboard(db)
    assert data.suspended == 0
    assert data.inactive_lifecycle == 1
    assert data.enabled == 0


def test_dashboard_onboarding_counts_match_users_filters(
    client, super_admin, login, db
):
    completed = _seed_user(db, 1, _day_timestamp(0))
    db.add(
        Farmer(
            user_id=completed.id,
            onboarding_completed=True,
            profile_completion=100,
        )
    )

    pending = _seed_user(db, 2, _day_timestamp(1))
    db.add(
        Farmer(
            user_id=pending.id,
            onboarding_completed=False,
            profile_completion=20,
        )
    )

    _seed_user(db, 3, _day_timestamp(2))  # no farmer profile

    db.commit()

    login(super_admin.email)

    dashboard = client.get("/admin/dashboard")
    assert dashboard.status_code == 200
    assert _stat(dashboard.text, "Onboarding completed") == 1
    assert _stat(dashboard.text, "Onboarding pending") == 1

    def matching(path: str) -> int:
        response = client.get(path)
        assert response.status_code == 200
        match = re.search(r"(\d+) matching farmer account", response.text)
        assert match, response.text
        return int(match.group(1))

    assert matching("/admin/users?onboarding=completed") == 1
    assert matching("/admin/users?onboarding=pending") == 1
    assert matching("/admin/users?onboarding=no_profile") == 1

    # Every user is represented by exactly one onboarding class.
    assert (
        matching("/admin/users?onboarding=completed")
        + matching("/admin/users?onboarding=pending")
        + matching("/admin/users?onboarding=no_profile")
        == 3
    )


def test_dashboard_renders_empty_dataset(client, super_admin, login):
    login(super_admin.email)
    response = client.get("/admin")
    assert response.status_code == 200
    assert _stat(response.text, "Registered users") == 0
    assert _stat(response.text, "Verified emails") == 0
    assert _stat(response.text, "Administratively disabled") == 0
    assert "No users yet" in response.text
    assert response.text.count('class="trend-bar"') == 30


def test_dashboard_renders_seeded_counts(client, super_admin, login, db):
    _seed_user(db, 1, _day_timestamp(0))
    _seed_user(
        db,
        2,
        _day_timestamp(5),
        is_active=False,
        is_email_verified=False,
    )
    _seed_user(db, 3, _day_timestamp(3), is_suspended=True)

    login(super_admin.email)
    response = client.get("/admin/dashboard")
    assert response.status_code == 200
    assert _stat(response.text, "Registered users") == 3
    assert _stat(response.text, "Administratively disabled") == 1
    assert _stat(response.text, "New today") == 1
    assert _stat(response.text, "New in 7 days") == 3
