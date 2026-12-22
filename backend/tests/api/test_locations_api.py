"""Regression tests for the location API router.

Covers the lazy service-singleton factory in
app/modules/locations/router.py. A previous refactor named the memoized
global and the factory function both `_service`, so the function shadowed
the variable and every call returned the function itself, causing
`AttributeError: 'function' object has no attribute ...` and HTTP 502.

The tests patch the service methods so they never touch the database or
the network — they exercise the router plumbing only.
"""

from __future__ import annotations

import sys

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.modules.locations.schemas import (
    PincodeLookupResponse,
    PincodeVillagesResponse,
)

client = TestClient(app)


def _village(name: str) -> PincodeLookupResponse:
    return PincodeLookupResponse(
        pin_code="524308",
        state="Andhra Pradesh",
        district="Sri Potti Sriramulu Nellore",
        mandal="Atmakur",
        village=name,
        location=None,
        source="LGD Villages with PIN Codes (data.gov.in)",
        attribution="© Directorate of Census Operations, Government of India (GODL)",
    )


@pytest.fixture(autouse=True)
def _patch_service(monkeypatch):
    from app.modules.locations import service as service_module

    async def fake_villages(self, pin_code: str) -> PincodeVillagesResponse:
        return PincodeVillagesResponse(
            pin_code=pin_code,
            villages=[_village("Vasili"), _village("Hasanapuram")],
        )

    async def fake_lookup(self, pin_code: str) -> PincodeLookupResponse:
        return _village("Vasili")

    monkeypatch.setattr(service_module.LocationsService, "pincode_villages", fake_villages)
    monkeypatch.setattr(service_module.LocationsService, "pincode_lookup", fake_lookup)
    # Ensure the router re-creates its singleton with patched methods.
    # Note: `import ... as` would bind to the APIRouter attribute the
    # package __init__ re-exports; sys.modules holds the real module.
    router_module = sys.modules["app.modules.locations.router"]
    monkeypatch.setattr(router_module, "_locations_service", None)


def test_pincode_villages_returns_list():
    resp = client.get("/api/v1/locations/pincode/524308/villages")
    assert resp.status_code == 200
    data = resp.json()["data"]
    assert data["pin_code"] == "524308"
    assert [v["village"] for v in data["villages"]] == ["Vasili", "Hasanapuram"]
    assert all(v["mandal"] == "Atmakur" for v in data["villages"])


def test_pincode_lookup_returns_address():
    resp = client.get("/api/v1/locations/pincode/524308")
    assert resp.status_code == 200
    data = resp.json()["data"]
    assert data["village"] == "Vasili"
    assert data["district"] == "Sri Potti Sriramulu Nellore"


@pytest.mark.parametrize(
    "pin",
    ["abc123", "12345", "012345", "1234567"],
)
def test_invalid_pin_rejected_cleanly(pin):
    resp = client.get(f"/api/v1/locations/pincode/{pin}")
    assert resp.status_code == 400


def test_pin_with_no_matches_returns_empty_list(monkeypatch):
    from app.modules.locations import service as service_module

    async def none_villages(self, pin_code: str):
        return PincodeVillagesResponse(pin_code=pin_code, villages=[])

    monkeypatch.setattr(service_module.LocationsService, "pincode_villages", none_villages)
    router_module = sys.modules["app.modules.locations.router"]
    monkeypatch.setattr(router_module, "_locations_service", None)
    resp = client.get("/api/v1/locations/pincode/999999/villages")
    assert resp.status_code == 200
    assert resp.json()["data"]["villages"] == []
