import pytest
from fastapi.testclient import TestClient
from app.main import app
import os

# Ensure admin is enabled for this test
os.environ["ADMIN_ENABLED"] = "true"
os.environ["ADMIN_SESSION_SECRET"] = "gg4yYff9-d7xdxGd7FbgAoh-APyYuIovChMpSh9vSlvHJE4-Vq_zvO8zHDXPPTl6"

client = TestClient(app)

def test_static_assets_serve():
    assets = ["/admin/static/favicon.png", "/admin/static/css/admin.css", "/admin/static/js/admin.js"]
    for asset in assets:
        response = client.get(asset)
        assert response.status_code == 200, f"Failed to load {asset}"

def test_favicon_content_type():
    response = client.get("/admin/static/favicon.png")
    assert response.headers["content-type"] == "image/png"
