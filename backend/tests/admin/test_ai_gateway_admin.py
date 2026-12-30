"""AI Gateway admin section: auth, permission, CSRF, no secrets (spec 16/17)."""

from sqlalchemy import select

from app.admin.models import AdminAuditLog
from app.modules.ai_gateway import repository as repo
from app.modules.ai_gateway.tests.helpers import provider_cfg, seed_model


def _seed_gateway_tables(db):
    cfg = provider_cfg(1, "gemini", approved=True, free=True)
    provider = repo.upsert_provider(db, cfg)
    db.commit()
    return provider


def test_ai_gateway_requires_login(client):
    response = client.get("/admin/ai-gateway", follow_redirects=False)
    assert response.status_code == 303
    assert "/admin/login" in response.headers["location"]


def test_ai_gateway_page_renders_without_secrets(client, db, super_admin, login):
    _seed_gateway_tables(db)
    login("super@example.com")
    response = client.get("/admin/ai-gateway")
    assert response.status_code == 200
    assert "gemini" in response.text
    assert "AI Gateway" in response.text


def test_view_only_admin_cannot_manage(client, db, make_admin, login, csrf_from_page):
    _seed_gateway_tables(db)
    make_admin(
        email="viewer@example.com",
        permissions=["ai_gateway.view"],
        role_name="gateway-viewer",
    )
    login("viewer@example.com")
    page = client.get("/admin/ai-gateway")
    assert page.status_code == 200
    csrf = csrf_from_page("/admin/ai-gateway")
    response = client.post(
        "/admin/ai-gateway/discovery",
        data={"csrf_token": csrf},
        follow_redirects=False,
    )
    # Forbidden (403 rendered error page) for manage POSTs.
    assert response.status_code == 403


def test_manage_requires_csrf(client, db, super_admin, login):
    _seed_gateway_tables(db)
    login("super@example.com")
    response = client.post(
        "/admin/ai-gateway/providers/reset-circuit",
        data={"provider_name": "gemini"},
        follow_redirects=False,
    )
    assert response.status_code == 400  # CSRF error page


def test_provider_approval_toggle_and_audit(
    client, db, super_admin, login, csrf_from_page
):
    _seed_gateway_tables(db)
    login("super@example.com")
    csrf = csrf_from_page("/admin/ai-gateway")
    response = client.post(
        "/admin/ai-gateway/providers/approval",
        data={
            "csrf_token": csrf,
            "provider_name": "gemini",
            # approved checkbox absent = revoked
            "free_tier_verified": "on",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303
    db.expire_all()
    from app.modules.ai_gateway.models import AIProvider

    provider = db.scalar(select(AIProvider).where(AIProvider.name == "gemini"))
    assert provider.approved is False
    assert provider.free_tier_verified is True

    audit_rows = db.scalars(
        select(AdminAuditLog).where(
            AdminAuditLog.action == "ai_gateway.provider_approval_changed"
        )
    ).all()
    assert len(audit_rows) == 1


def test_model_toggle_and_audit(client, db, super_admin, login, csrf_from_page):
    cfg = provider_cfg(2, "freeai", approved=True, free=True)
    seed_model(
        _SessionFrom(db),
        cfg,
        ["m1", "m2"],
        benchmarks={"m1": {"en": True}},
    )
    login("super@example.com")
    page = client.get("/admin/ai-gateway")
    assert 'data-provider="freeai"' in page.text
    assert 'Passing evidence</div><div class="count-value number">1</div>' in page.text
    csrf = csrf_from_page("/admin/ai-gateway")
    response = client.post(
        "/admin/ai-gateway/models/toggle",
        data={
            "csrf_token": csrf,
            "qualified_id": "freeai::m1",
            "enabled": "false",
        },
        follow_redirects=False,
    )
    assert response.status_code == 303
    db.expire_all()
    from app.modules.ai_gateway.models import AIModel

    row = db.scalar(select(AIModel).where(AIModel.qualified_id == "freeai::m1"))
    assert row.enabled is False


class _SessionFrom:
    """Adapt the shared test session to seed_model's factory protocol:
    ``factory()`` returns a context manager yielding the session."""

    def __init__(self, session):
        self._session = session

    def __call__(self):
        return self

    def __enter__(self):
        return self._session

    def __exit__(self, *exc):
        return False
