"""AI Gateway diagnostics: credential status, connectivity probe, circuit reset."""

from __future__ import annotations

from sqlalchemy import select

from app.admin import audit
from app.admin.models import AdminAuditLog
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.models import AIProvider
from app.modules.ai_gateway.tests.helpers import provider_cfg


def _seed_provider(db, *, approved=False, free=False):
    cfg = provider_cfg(1, "gemini", approved=approved, free=free)
    provider = repo.upsert_provider(db, cfg)
    db.commit()
    return provider


def test_gateway_page_explains_blocked_state_without_secrets(
    client, db, super_admin, login
):
    _seed_provider(db)
    login("super@example.com")
    response = client.get("/admin/ai-gateway")
    assert response.status_code == 200
    assert "AI Gateway" in response.text
    assert "Metadata discovery queued or not yet completed" in response.text
    assert "Not approved" in response.text
    assert "replace-with-provider" not in response.text
    assert "secret-p1-key" not in response.text


def test_connectivity_check_requires_manage_permission(
    client, db, make_admin, super_admin, login, csrf_from_page
):
    _seed_provider(db)
    make_admin(
        email="viewer@example.com",
        permissions=["ai_gateway.view"],
        role_name="gateway-viewer",
    )
    login("viewer@example.com")
    csrf = csrf_from_page("/admin/ai-gateway")
    forbidden = client.post(
        "/admin/ai-gateway/providers/check",
        data={"csrf_token": csrf, "provider_name": "gemini"},
        follow_redirects=False,
    )
    assert forbidden.status_code == 403


def test_connectivity_check_requires_csrf(client, db, super_admin, login):
    _seed_provider(db)
    login("super@example.com")
    no_csrf = client.post(
        "/admin/ai-gateway/providers/check",
        data={"provider_name": "gemini"},
        follow_redirects=False,
    )
    assert no_csrf.status_code == 400


def test_connectivity_check_is_audited_and_does_not_change_approval(
    client, db, super_admin, login, csrf_from_page, monkeypatch
):
    provider = _seed_provider(db)
    login("super@example.com")
    csrf = csrf_from_page("/admin/ai-gateway")

    class _FakeGateway:
        suspended = set()

        async def check_connectivity(self, name):
            assert name == "gemini"
            return {"status": "reachable", "error_category": None}

        def snapshot(self):
            return {
                "active_requests": 0,
                "queue_depth": 0,
                "benchmark_calls_today": 0,
                "providers": {},
                "stats": {},
            }

        def _invalidate_members(self):
            return None

    monkeypatch.setattr("app.admin.ai_gateway_views._gateway", lambda: _FakeGateway())
    response = client.post(
        "/admin/ai-gateway/providers/check",
        data={"csrf_token": csrf, "provider_name": "gemini"},
        follow_redirects=False,
    )
    assert response.status_code == 303
    assert "ai_gateway_connectivity_ok" in response.headers["location"]
    db.expire_all()
    row = db.scalar(select(AIProvider).where(AIProvider.name == "gemini"))
    assert row.approved is False
    assert row.free_tier_verified is False
    assert row.health_status == "HEALTHY"
    assert row.discovery_status == "PENDING"

    logs = db.scalars(
        select(AdminAuditLog).where(
            AdminAuditLog.action == audit.AI_GATEWAY_PROVIDER_CONNECTIVITY_CHECKED
        )
    ).all()
    assert len(logs) == 1
    assert logs[0].changed_fields == {
        "status": "reachable",
        "error_category": None,
        "inventory_changed": False,
        "approval_changed": False,
    }


def test_reset_circuit_clears_persisted_block_metadata(
    client, db, super_admin, login, csrf_from_page
):
    provider = _seed_provider(db)
    provider.provider_metadata = {"blocked_until": 9999999999.0, "recover_at": 123.0}
    provider.last_error_code = "rate_limit"
    provider.health_status = "OPEN"
    db.commit()
    login("super@example.com")
    csrf = csrf_from_page("/admin/ai-gateway")
    response = client.post(
        "/admin/ai-gateway/providers/reset-circuit",
        data={"csrf_token": csrf, "provider_name": "gemini"},
        follow_redirects=False,
    )
    assert response.status_code == 303
    db.expire_all()
    row = db.scalar(select(AIProvider).where(AIProvider.name == "gemini"))
    assert row.health_status == "UNKNOWN"
    assert row.last_error_code is None
    assert "blocked_until" not in (row.provider_metadata or {})
    assert "recover_at" not in (row.provider_metadata or {})
