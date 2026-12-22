"""
Integration tests for the locations router.

Verifies HTTP status codes, request validation and response envelope
format without spinning up the full application.
"""

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.modules.locations.router import router
from app.shared.responses import ApiResponse


app = FastAPI()
app.include_router(router)

client = TestClient(app)


def _fresh_service(monkeypatch):
    """Reset the module-level LocationsService singleton per test.

    The service caches Nominatim responses for 30 minutes; without a
    reset, a mocked response from one test would serve (or poison) a
    later test.
    """
    import app.modules.locations.service as locations_service

    new_service = locations_service.LocationsService()

    # `router` is an APIRouter object; `_service` is a module-level
    # global in app.modules.locations.router, so patch the module.
    import sys

    locations_router_module = sys.modules["app.modules.locations.router"]
    monkeypatch.setattr(
        locations_router_module, "_service", lambda: new_service
    )
    return new_service


# ============================================================
# /pincode/{pin_code}
# ============================================================


def test_valid_pincode_returns_200_with_data(
    monkeypatch,
):
    """524308 resolves to Andhra Pradesh / Nellore / Atmakur."""
    import httpx
    from app.modules.locations.service import LocationsService

    class FakeClient:
        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            pass

        async def get(self, url, **kwargs):
            return _nominatim_response(
                [
                    {
                        "address": {
                            "state": "Andhra Pradesh",
                            "state_district": "Sri Potti Sriramulu Nellore",
                            "municipality": "Atmakur",
                            "village": "Vasili",
                            "postcode": "524308",
                        },
                        "lat": "14.45",
                        "lon": "79.98",
                    }
                ]
            )

    _fresh_service(monkeypatch)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: FakeClient(),
    )

    response = client.get("/locations/pincode/524308")

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["pin_code"] == "524308"
    assert body["data"]["state"] == "Andhra Pradesh"
    assert body["data"]["district"] == "Sri Potti Sriramulu Nellore"
    assert body["data"]["mandal"] == "Atmakur"
    assert body["data"]["village"] == "Vasili"


def test_pincode_too_short_returns_400():
    """Five-digit strings are rejected before hitting the service."""
    response = client.get("/locations/pincode/52430")
    assert response.status_code == 400
    assert "six digits" in response.json()["detail"]


def test_pincode_too_long_returns_400():
    """Seven-digit strings are rejected before hitting the service."""
    response = client.get("/locations/pincode/5243080")
    assert response.status_code == 400
    assert "six digits" in response.json()["detail"]


def test_pincode_leading_zero_returns_400():
    """PIN codes starting with 0 are rejected."""
    response = client.get("/locations/pincode/052308")
    assert response.status_code == 400
    assert "may not start with 0" in response.json()["detail"]


def test_pincode_non_digits_returns_400():
    """Alphabetic characters are rejected with 400."""
    response = client.get("/locations/pincode/ABCDEF")
    assert response.status_code == 400
    assert "only digits" in response.json()["detail"]


def test_unknown_pincode_returns_404(
    monkeypatch,
):
    """A valid-format but nonexistent PIN returns 404."""
    import httpx

    class FakeClient:
        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            pass

        async def get(self, url, **kwargs):
            return _nominatim_response([])

    _fresh_service(monkeypatch)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: FakeClient(),
    )

    response = client.get("/locations/pincode/999999")
    assert response.status_code == 404
    assert "999999" in response.json()["detail"]


# ============================================================
# /pincode/{pin_code}/villages
# ============================================================


def test_pincode_villages_returns_all_lgd_villages(
    monkeypatch,
):
    """Multi-village PIN returns every village from the LGD index."""
    from app.modules.locations.repository import (
        LGD_ATTRIBUTION,
        LGD_SOURCE,
    )
    from app.modules.locations.schemas import PincodeLookupResponse

    class FakeRepo:
        def list_pin_code_villages(self, pin_code):
            return [
                PincodeLookupResponse(
                    pin_code="524308",
                    state="Andhra Pradesh",
                    district="Sri Potti Sriramulu Nellore",
                    mandal="Atmakur",
                    village="Vasili",
                    location=None,
                    source=LGD_SOURCE,
                    attribution=LGD_ATTRIBUTION,
                ),
                PincodeLookupResponse(
                    pin_code="524308",
                    state="Andhra Pradesh",
                    district="Sri Potti Sriramulu Nellore",
                    mandal="Atmakur",
                    village="Pamuru",
                    location=None,
                    source=LGD_SOURCE,
                    attribution=LGD_ATTRIBUTION,
                ),
            ]

        def lookup_pin_code(self, pin_code):
            return None

    svc = _fresh_service(monkeypatch)
    svc._repo = FakeRepo()

    response = client.get("/locations/pincode/524308/villages")

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["pin_code"] == "524308"
    assert len(body["data"]["villages"]) == 2
    villages = [v["village"] for v in body["data"]["villages"]]
    assert "Vasili" in villages
    assert "Pamuru" in villages
    assert all(v["source"] == LGD_SOURCE for v in body["data"]["villages"])


def test_pincode_villages_too_short_returns_400():
    response = client.get("/locations/pincode/52430/villages")
    assert response.status_code == 400
    assert "six digits" in response.json()["detail"]


def test_pincode_villages_too_long_returns_400():
    response = client.get("/locations/pincode/5243080/villages")
    assert response.status_code == 400
    assert "six digits" in response.json()["detail"]


def test_pincode_villages_leading_zero_returns_400():
    response = client.get("/locations/pincode/052308/villages")
    assert response.status_code == 400
    assert "may not start with 0" in response.json()["detail"]


def test_pincode_villages_non_digits_returns_400():
    response = client.get("/locations/pincode/ABCDEF/villages")
    assert response.status_code == 400
    assert "only digits" in response.json()["detail"]


# ============================================================
# /admin-match
# ============================================================


def test_admin_match_returns_all_lgd_matches(
    monkeypatch,
):
    """Village with multiple PIN codes returns every row from LGD index."""
    from app.modules.locations.repository import (
        LGD_ATTRIBUTION,
        LGD_SOURCE,
    )
    from app.modules.locations.schemas import PincodeLookupResponse

    class FakeRepo:
        def find_villages(self, *, state=None, district=None, mandal=None, village=None):
            return [
                PincodeLookupResponse(
                    pin_code="524308",
                    state="Andhra Pradesh",
                    district="Sri Potti Sriramulu Nellore",
                    mandal="Atmakur",
                    village="Vasili",
                    location=None,
                    source=LGD_SOURCE,
                    attribution=LGD_ATTRIBUTION,
                ),
                PincodeLookupResponse(
                    pin_code="524322",
                    state="Andhra Pradesh",
                    district="Sri Potti Sriramulu Nellore",
                    mandal="Atmakur",
                    village="Vasili",
                    location=None,
                    source=LGD_SOURCE,
                    attribution=LGD_ATTRIBUTION,
                ),
            ]

        def lookup_pin_code(self, pin_code):
            return None

    svc = _fresh_service(monkeypatch)
    svc._repo = FakeRepo()

    response = client.get(
        "/locations/admin-match?village=Vasili&mandal=Atmakur"
        "&district=Sri+Potti+Sriramulu+Nellore&state=Andhra+Pradesh"
    )

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["total"] == 2
    pins = {m["pin_code"] for m in body["data"]["matches"]}
    assert pins == {"524308", "524322"}
    assert all(m["village"] == "Vasili" for m in body["data"]["matches"])
    assert all(m["source"] == LGD_SOURCE for m in body["data"]["matches"])


def test_admin_match_no_params_returns_400():
    """At least one admin component is required."""
    response = client.get("/locations/admin-match")
    assert response.status_code == 400
    assert "At least one" in response.json()["detail"]


def test_admin_match_no_matches_returns_empty(
    monkeypatch,
):
    class FakeRepo:
        def find_villages(self, *, state=None, district=None, mandal=None, village=None):
            return []

        def lookup_pin_code(self, pin_code):
            return None

    svc = _fresh_service(monkeypatch)
    svc._repo = FakeRepo()

    response = client.get("/locations/admin-match?village=Unknown")

    assert response.status_code == 200
    body = response.json()
    assert body["data"]["total"] == 0
    assert body["data"]["matches"] == []


# ============================================================
# /reverse
# ============================================================


def test_reverse_geocode_returns_address_components(
    monkeypatch,
):
    """GPS coordinates resolve to address + PIN code."""
    class FakeClient:
        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            pass

        async def get(self, url, **kwargs):
            return _nominatim_response(
                {
                    "address": {
                        "state": "Andhra Pradesh",
                        "state_district": "Sri Potti Sriramulu Nellore",
                        "county": "Sri Potti Sriramulu Nellore",
                        "village": "Vasili",
                        "municipality": "Atmakur",
                        "postcode": "524308",
                    },
                    "display_name": "Vasili, Nellore, Andhra Pradesh",
                }
            )

    _fresh_service(monkeypatch)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: FakeClient(),
    )

    response = client.get("/locations/reverse?latitude=14.45&longitude=79.98")

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["latitude"] == 14.45
    assert body["data"]["longitude"] == 79.98
    assert body["data"]["state"] == "Andhra Pradesh"
    assert body["data"]["pin_code"] == "524308"
    assert body["data"]["mandal"] == "Atmakur"


def test_reverse_geocode_invalid_latitude_returns_422():
    """Latitude outside [-90, 90] returns 422."""
    response = client.get("/locations/reverse?latitude=100&longitude=79.98")
    assert response.status_code == 422


def test_reverse_geocode_invalid_longitude_returns_422():
    """Longitude outside [-180, 180] returns 422."""
    response = client.get("/locations/reverse?latitude=14.45&longitude=200")
    assert response.status_code == 422


def test_reverse_geocode_missing_params_returns_422():
    """Missing latitude or longitude returns 422."""
    response = client.get("/locations/reverse?latitude=14.45")
    assert response.status_code == 422

    response = client.get("/locations/reverse?longitude=79.98")
    assert response.status_code == 422


# ============================================================
# /search
# ============================================================


def test_search_returns_ranked_results(
    monkeypatch,
):
    class FakeClient:
        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            pass

        async def get(self, url, **kwargs):
            return _nominatim_response(
                [
                    {
                        "address": {
                            "state": "Andhra Pradesh",
                            "state_district": "Sri Potti Sriramulu Nellore",
                            "municipality": "Atmakur",
                            "village": "Atmakur",
                            "postcode": "524322",
                        },
                        "lat": "14.45",
                        "lon": "79.98",
                    },
                ]
            )

    _fresh_service(monkeypatch)
    monkeypatch.setattr(
        "app.modules.locations.service.httpx.AsyncClient",
        lambda timeout: FakeClient(),
    )

    response = client.get("/locations/search?q=Atmakur")

    assert response.status_code == 200
    body = response.json()
    assert body["success"] is True
    assert body["data"]["query"] == "Atmakur"
    assert body["data"]["total"] == 1
    assert body["data"]["results"][0]["village"] == "Atmakur"


def test_search_too_short_returns_422():
    """Query shorter than the 3-char minimum is rejected by FastAPI."""
    response = client.get("/locations/search?q=AB")
    assert response.status_code == 422


def test_search_limit_bounds():
    """limit > 50 is rejected."""
    response = client.get("/locations/search?q=Atmakur&limit=100")
    assert response.status_code == 422


# ============================================================
# Helpers
# ============================================================


class _FakeResponse:
    def __init__(self, data):
        self._data = data

    def raise_for_status(self):
        pass

    def json(self):
        return self._data


def _nominatim_response(data):
    return _FakeResponse(data)
